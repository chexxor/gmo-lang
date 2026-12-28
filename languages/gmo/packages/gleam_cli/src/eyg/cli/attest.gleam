//// `eyg attest`: the attestation ecosystem tooling (P3).
////
//// The plan's P3, one command over one store: the signed records land under
//// their statements' digests (`loam/attestation_store`), the `(subject,
//// predicateType, issuer)` index over them is derived data - a rebuildable
//// cache, never the only place a claim lives (`loam/attestation_index`) -
//// and trust is a policy the operator writes, never a default the tool
//// picks.
////
//// - `attest show <cid>` lists every attestation filed under a subject CID:
////   the predicate type, the issuance time, the issuer's hex key, the record
////   address, and whether the signature verifies. Listing is a fact, not a
////   verdict. A statement whose digest names an algorithm this toolchain
////   does not know is not listed as one: a note names the algorithm and says
////   it is refused, not counted.
//// - `attest verify <cid> [--policy <file>]` decides trust per attestation,
////   from three facts: the signature verifies (the record's own key), the
////   issuer is in the policy and trusted, and the attestation is within its
////   max age. The verdicts are "trusted", "expired - not trusted", "issuer
////   not in policy - not trusted", "signature invalid - not trusted" and
////   "unknown digest algorithm '<name>' - not trusted"; an unconfigured
////   issuer is REPORTED, never enforced-as-true. Exit 0 only
////   when at least one attestation is trusted.
//// - `attest add <file>` ingests a signed envelope: the signature must
////   verify and the statement must be canonically encoded before the record
////   lands, so tampered statement bytes refuse here and never reach the
////   store.
//// - `attest sign <statement> --key <pem> --out <record>` signs a statement
////   file into an envelope. The statement must be canonically encoded: a
////   signature over non-canonical bytes names two answers for one subject,
////   and the store would refuse both.
////
//// The policy is a config file (v1): `{"issuers": [{"key": "<hex of the raw
//// ed25519 public bytes>", "trusted": true, "maxAge": <seconds>?}]}`.
//// `--policy <file>` names it; the default is `<config dir>/eyg/
//// attest-policy.json`; NO policy file means ZERO trusted issuers - nothing
//// counts, nothing silently upgrades. A policy file that exists but does not
//// parse is refused by name: a broken policy is not "no policy".
////
//// The predicate catalogue this toolchain ships is `license/v1`, `repro/v1`
//// and `test/v1` (`predicate_catalogue` below, pinned by a test). It is
//// documentation, not a gate: the container stays generic, and a predicate
//// format published is a compatibility surface this toolchain does not
//// refuse.

import eyg/cli/internal/config
import filepath
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import kryptos/eddsa
import loam/attestation
import loam/attestation_record
import loam/attestation_store
import loam/cbor
import loam/os
import loam/system
import multiformats/cid/v1

/// The predicate catalogue this toolchain ships. Pinned by a test; not
/// enforced anywhere - the container stays generic.
pub const predicate_catalogue = ["license/v1", "repro/v1", "test/v1"]

// ---------------------------------------------------------------------------
// show
// ---------------------------------------------------------------------------

/// `eyg attest show <cid>`: every attestation filed under the subject CID,
/// with the facts - predicate type, issuance, issuer, record address, and
/// whether the signature verifies. A listing, not a verdict.
pub fn show(
  cid_text: String,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  use cid <- system.then(target_cid(cid_text))
  use cid <- system.try(cid)
  use reads <- system.then(scan(config))
  let subject = v1.to_string(cid)
  let entries = subject_entries(reads, subject)
  let notes =
    list.append(
      unknown_algorithm_notes(reads, subject),
      corrupt_notes(reads, subject),
    )
  // The license question is answered for every subject shown, even the one
  // with no attestations at all: none declared means none assumed.
  let has_license = list.any(entries, fn(entry) { entry.license != None })
  let unlicensed = case has_license {
    True -> []
    False -> ["license: none declared - none assumed"]
  }
  let lines =
    list.append(
      list.append(list.map(entries, fn(entry) { entry_line(entry) }), notes),
      unlicensed,
    )
  let header = "attestations for " <> subject <> ":"
  let body = case entries, notes {
    [], [] ->
      string.join(
        [
          "no attestations are filed under " <> subject,
          "license: none declared - none assumed",
        ],
        "\n",
      )
    _, _ -> string.join(list.prepend(lines, header), "\n")
  }
  use Nil <- system.then(system.stdout(body))
  system.Done(Ok(0))
}

/// One line per attestation: the predicate, the issuance, the issuer, the
/// record address, and the signature fact.
fn entry_line(entry: SubjectEntry) -> String {
  let signature = case entry.signature_valid {
    True -> "signature: valid"
    False -> "signature: INVALID"
  }
  let license = case entry.license {
    None -> ""
    Some(#(license, status)) ->
      "  license: " <> license <> " (" <> status <> ")"
  }
  "  "
  <> entry.predicate_type
  <> "  issued "
  <> int.to_string(entry.issued)
  <> "  issuer "
  <> entry.issuer_hex
  <> "  record "
  <> entry.record_cid
  <> "  "
  <> signature
  <> license
}

/// The attestations filed under one subject, in store-scan order.
type SubjectEntry {
  SubjectEntry(
    predicate_type: String,
    issued: Int,
    issuer_hex: String,
    record_cid: String,
    signature_valid: Bool,
    /// The license/v1 facts - the SPDX identifier and the status - when the
    /// statement carries them, None otherwise. A license/v1 statement whose
    /// predicate does not read lists without the fact: the entry is still a
    /// fact about what is filed, and the reader sees what is missing.
    license: Option(#(String, String)),
  )
}

fn subject_entries(
  reads: List(attestation_store.Read),
  subject: String,
) -> List(SubjectEntry) {
  list.filter_map(reads, fn(read) {
    case read {
      attestation_store.Found(statement_cid: _, record_cid:, bytes:) ->
        case attestation_record.decode(bytes) {
          Error(_) -> Error(Nil)
          Ok(#(record, _)) ->
            case attestation.decode(record.statement) {
              Error(_) -> Error(Nil)
              Ok(statement) ->
                case statement.subject.digest.value == subject {
                  False -> Error(Nil)
                  True ->
                    case attestation.digest_is_known(statement.subject.digest) {
                      // A digest naming an unknown algorithm is not an
                      // attestation for this subject: its value is not a
                      // hash under a known algorithm. The refusal that
                      // names it is a note below, not a silent drop.
                      False -> Error(Nil)
                      True ->
                        Ok(
                          SubjectEntry(
                            predicate_type: statement.predicate_type,
                            issued: record.issued,
                            issuer_hex: attestation_record.issuer_hex(record),
                            record_cid: v1.to_string(record_cid),
                            signature_valid: attestation_record.verify(bytes)
                              == Ok(Nil),
                            license: case
                              attestation.license_predicate(statement)
                            {
                              Ok(facts) -> Some(facts)
                              Error(_) -> None
                            },
                          ),
                        )
                    }
                }
            }
        }
      attestation_store.Corrupt(_) -> Error(Nil)
    }
  })
}

/// One note per statement whose digest names an algorithm this toolchain
/// does not know: the subject's value matches, but the algorithm is not one
/// this toolchain can verify, so the value is not a hash of anything this
/// toolchain can check. The note names the algorithm: a listing that dropped
/// them silently would hide a claim the operator is entitled to see named.
fn unknown_algorithm_notes(
  reads: List(attestation_store.Read),
  subject: String,
) -> List(String) {
  list.filter_map(reads, fn(read) {
    case read {
      attestation_store.Found(statement_cid: _, record_cid: _, bytes:) ->
        case attestation_record.decode(bytes) {
          Error(_) -> Error(Nil)
          Ok(#(record, _)) ->
            case attestation.decode(record.statement) {
              Error(_) -> Error(Nil)
              Ok(statement) ->
                case statement.subject.digest.value == subject {
                  False -> Error(Nil)
                  True ->
                    case attestation.digest_is_known(statement.subject.digest) {
                      True -> Error(Nil)
                      False ->
                        Ok(
                          "  note: a statement filed under this subject declares digest algorithm '"
                          <> statement.subject.digest.algorithm
                          <> "'; this toolchain knows only '"
                          <> attestation.known_digest_algorithm
                          <> "' - refused, not counted",
                        )
                    }
                }
            }
        }
      attestation_store.Corrupt(_) -> Error(Nil)
    }
  })
}

/// A note per corrupt record filed under the subject: the scan separates
/// corruption from a miss, and a listing that silently dropped them would be
/// the store's poison made invisible.
fn corrupt_notes(
  reads: List(attestation_store.Read),
  subject: String,
) -> List(String) {
  list.filter_map(reads, fn(read) {
    case read {
      attestation_store.Corrupt(reason) ->
        case string.contains(reason, subject) {
          True -> Ok("  note: " <> reason)
          False -> Error(Nil)
        }
      attestation_store.Found(statement_cid: _, record_cid: _, bytes: _) ->
        Error(Nil)
    }
  })
}

// ---------------------------------------------------------------------------
// verify
// ---------------------------------------------------------------------------

/// One `eyg attest verify` invocation: the subject CID and the optional
/// policy file.
pub type VerifyRequest {
  VerifyRequest(cid: String, policy: Option(String))
}

/// `eyg attest verify <cid> [--policy <file>]`: the trust verdict on every
/// attestation filed under the CID. Three facts decide: the signature
/// verifies against the record's own issuer key, the issuer is in the policy
/// and trusted, and the attestation is within its max age. Exit 0 only when
/// at least one attestation is trusted; an unconfigured issuer is reported,
/// never enforced-as-true.
pub fn verify(
  request: VerifyRequest,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  use cid <- system.then(target_cid(request.cid))
  use cid <- system.try(cid)
  use policy <- system.then(load_policy(request.policy, config.dirs))
  use policy <- system.try(policy)
  use reads <- system.then(scan(config))
  use now <- system.then(system.now())
  let subject = v1.to_string(cid)
  let verdicts = subject_verdicts(reads, subject, policy, now / 1000)
  let trusted =
    list.count(verdicts, fn(verdict) { verdict.verdict == "trusted" })
  let notes = corrupt_notes(reads, subject)
  let lines =
    list.append(
      list.map(verdicts, fn(verdict) { verdict_line(verdict) }),
      notes,
    )
  let header = "attestations for " <> subject <> ":"
  let body = case lines {
    [] -> "no attestations are filed under " <> subject
    _ -> string.join(list.prepend(lines, header), "\n")
  }
  use Nil <- system.then(system.stdout(body))
  case trusted {
    0 -> system.Done(Error("no attestation for " <> subject <> " is trusted"))
    _ -> system.Done(Ok(0))
  }
}

/// One verdict: the attestation it decides and the verdict string.
type Verdict {
  Verdict(
    predicate_type: String,
    issued: Int,
    issuer_hex: String,
    record_cid: String,
    verdict: String,
  )
}

fn verdict_line(entry: Verdict) -> String {
  "  "
  <> entry.verdict
  <> "  "
  <> entry.predicate_type
  <> "  issued "
  <> int.to_string(entry.issued)
  <> "  issuer "
  <> entry.issuer_hex
  <> "  record "
  <> entry.record_cid
}

fn subject_verdicts(
  reads: List(attestation_store.Read),
  subject: String,
  policy: Policy,
  now_seconds: Int,
) -> List(Verdict) {
  list.filter_map(reads, fn(read) {
    case read {
      attestation_store.Found(statement_cid: _, record_cid:, bytes:) ->
        case attestation_record.decode(bytes) {
          Error(_) -> Error(Nil)
          Ok(#(record, _)) ->
            case attestation.decode(record.statement) {
              Error(_) -> Error(Nil)
              Ok(statement) ->
                case statement.subject.digest.value == subject {
                  False -> Error(Nil)
                  True ->
                    case attestation.digest_is_known(statement.subject.digest) {
                      // The algorithm refusal comes before the trust facts:
                      // a digest naming an unknown algorithm is not an
                      // attestation about this subject, so the signature,
                      // the policy and the age never get to decide it.
                      False ->
                        Ok(Verdict(
                          predicate_type: statement.predicate_type,
                          issued: record.issued,
                          issuer_hex: attestation_record.issuer_hex(record),
                          record_cid: v1.to_string(record_cid),
                          verdict: "unknown digest algorithm '"
                            <> statement.subject.digest.algorithm
                            <> "' - not trusted",
                        ))
                      True ->
                        Ok(Verdict(
                          predicate_type: statement.predicate_type,
                          issued: record.issued,
                          issuer_hex: attestation_record.issuer_hex(record),
                          record_cid: v1.to_string(record_cid),
                          verdict: decide(policy, record, bytes, now_seconds),
                        ))
                    }
                }
            }
        }
      attestation_store.Corrupt(_) -> Error(Nil)
    }
  })
}

/// The verdict, from the three facts, in order: a signature that does not
/// verify decides everything; then the issuer's place in the policy; then
/// the max age. "trusted" is the only verdict that counts.
fn decide(
  policy: Policy,
  record: attestation_record.AttestationRecord,
  bytes: BitArray,
  now_seconds: Int,
) -> String {
  case attestation_record.verify(bytes) {
    Error(_) -> "signature invalid - not trusted"
    Ok(Nil) ->
      case rule_for(policy, attestation_record.issuer_hex(record)) {
        Error(Nil) -> "issuer not in policy - not trusted"
        Ok(rule) ->
          case rule.trusted {
            False -> "issuer not in policy - not trusted"
            True ->
              case rule.max_age {
                None -> "trusted"
                Some(max_age) ->
                  case now_seconds - record.issued > max_age {
                    True -> "expired - not trusted"
                    False -> "trusted"
                  }
              }
          }
      }
  }
}

// ---------------------------------------------------------------------------
// add
// ---------------------------------------------------------------------------

/// `eyg attest add <file>`: land a signed envelope in the local store. The
/// signature must verify and the statement must be canonically encoded
/// before the record lands - tampered statement bytes refuse here, and the
/// store's own verification runs again under it.
pub fn add(
  file: String,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  use bytes <- system.then(read_bits(file))
  use bytes <- system.try(bytes)
  use Nil <- system.try(
    attestation_record.verify(bytes)
    |> result.map_error(fn(reason) {
      "the attestation in " <> file <> " does not verify: " <> reason
    }),
  )
  use #(record, _) <- system.try(attestation_record.decode(bytes))
  use Nil <- system.try(
    attestation_record.statement_is_canonical(record)
    |> result.map_error(fn(reason) {
      "the attestation in " <> file <> " " <> reason
    }),
  )
  use statement <- system.try(attestation.decode(record.statement))
  use statement_cid <- system.then(attestation.statement_cid(statement))
  use statement_cid <- system.try(statement_cid)
  use record_cid <- system.then(record_cid_of(bytes))
  use record_cid <- system.try(record_cid)
  use landed <- system.then(attestation_store.put(
    attestation_store.open(config.dirs),
    statement_cid,
    record_cid,
    bytes,
  ))
  use Nil <- system.try(landed)
  use Nil <- system.then(system.stdout(
    "landed attestation "
    <> v1.to_string(record_cid)
    <> " under statement "
    <> v1.to_string(statement_cid),
  ))
  system.Done(Ok(0))
}

/// The record's address: the CID the signed bytes (the envelope minus `sigs`,
/// re-canonicalised) hash to - the same address the store files it under.
fn record_cid_of(bytes: BitArray) -> system.Effect(Result(v1.Cid, String)) {
  use signed <- system.try(attestation_record.signed_bytes(bytes))
  cbor.cid_of_canonical_bytes(signed)
}

// ---------------------------------------------------------------------------
// sign
// ---------------------------------------------------------------------------

/// One `eyg attest sign` invocation: the statement file, the PEM private key
/// file, and where the envelope lands.
pub type SignRequest {
  SignRequest(statement: String, key: String, out: String)
}

/// `eyg attest sign <statement> --key <pem> --out <record>`: sign a statement
/// file into an envelope. The statement must be canonically encoded; the
/// envelope lands at `--out`, and the record's CID goes to stdout - the
/// address the store will file it under.
pub fn sign(request: SignRequest) -> system.Effect(Result(Int, String)) {
  use bytes <- system.then(read_bits(request.statement))
  use bytes <- system.try(bytes)
  // The statement must be exactly what it re-canonicalises to: a signature
  // over other bytes names two answers for one subject, and the store would
  // refuse both. The rule is the statement layer's, not this command's.
  use Nil <- system.try(
    attestation.is_canonical(bytes)
    |> result.map_error(fn(reason) {
      "the statement file " <> request.statement <> " " <> reason
    }),
  )
  use signed_check <- system.then(sign_canonical(bytes, request))
  use Nil <- system.try(signed_check)
  system.Done(Ok(0))
}

fn sign_canonical(
  bytes: BitArray,
  request: SignRequest,
) -> system.Effect(Result(Nil, String)) {
  use key_text <- system.then(system.read_file(request.key))
  use key_text <- system.try(result.replace_error(
    key_text,
    "the key file could not be read: " <> request.key,
  ))
  use #(private_key, public_key) <- system.try(key_pair(key_text, request.key))
  use now <- system.then(system.now())
  let record =
    attestation_record.AttestationRecord(
      statement: bytes,
      issuer: eddsa.public_key_to_bytes(public_key),
      issued: now / 1000,
    )
  use signature <- system.try(attestation_record.sign(record, private_key))
  use envelope <- system.try(attestation_record.envelope(record, [signature]))
  use record_cid <- system.then(attestation_record.record_cid(record))
  use record_cid <- system.try(record_cid)
  use out_dir <- system.then(create_parent(request.out))
  use Nil <- system.try(out_dir)
  use written <- system.then(system.write_file_bits(request.out, envelope))
  use Nil <- system.try(result.replace_error(
    written,
    "the envelope could not be written",
  ))
  use Nil <- system.then(system.stdout(v1.to_string(record_cid)))
  system.Done(Ok(Nil))
}

fn key_pair(
  key_text: String,
  key_file: String,
) -> Result(#(eddsa.PrivateKey, eddsa.PublicKey), String) {
  case eddsa.from_pem(key_text) {
    Ok(#(private_key, public_key)) ->
      case eddsa.public_key_curve(public_key) == eddsa.Ed25519 {
        True -> Ok(#(private_key, public_key))
        False ->
          Error(
            "the attestation tier signs with ed25519; the key in "
            <> key_file
            <> " is not ed25519",
          )
      }
    Error(Nil) -> Error("the key file is not a PEM private key: " <> key_file)
  }
}

// ---------------------------------------------------------------------------
// the policy
// ---------------------------------------------------------------------------

/// One issuer's rule: the hex of the raw ed25519 public bytes, whether the
/// key is trusted, and an optional max age in seconds.
pub type IssuerRule {
  IssuerRule(key_hex: String, trusted: Bool, max_age: Option(Int))
}

/// The policy: the issuer rules. No policy is the empty policy - zero
/// trusted issuers, nothing silently upgrades.
pub type Policy {
  Policy(issuers: List(IssuerRule))
}

pub fn empty_policy() -> Policy {
  Policy(issuers: [])
}

fn policy_path(dirs: os.Directories) -> String {
  filepath.join(filepath.join(dirs.config_dir, "eyg"), "attest-policy.json")
}

/// The policy, from `--policy <file>` when named - a file that cannot be
/// read or parsed is refused by name - and from the default path otherwise,
/// where a missing file is the empty policy and a broken one is still
/// refused: a policy that exists but does not parse is not "no policy".
fn load_policy(
  explicit: Option(String),
  dirs: os.Directories,
) -> system.Effect(Result(Policy, String)) {
  case explicit {
    None -> {
      use contents <- system.then(system.read_file(policy_path(dirs)))
      case contents {
        Error(_) -> system.Done(Ok(empty_policy()))
        Ok(text) -> policy_result(text, policy_path(dirs))
      }
    }
    Some(path) -> {
      use contents <- system.then(system.read_file(path))
      case contents {
        Error(_) ->
          system.Done(Error("the policy file could not be read: " <> path))
        Ok(text) -> policy_result(text, path)
      }
    }
  }
}

fn policy_result(
  text: String,
  path: String,
) -> system.Effect(Result(Policy, String)) {
  case json.parse(text, policy_decoder()) {
    Error(_) ->
      system.Done(Error(
        "the policy file "
        <> path
        <> " is not a policy: expected {\"issuers\": [{\"key\": \"<hex>\", \"trusted\": true|false, \"maxAge\": <seconds>?}]}",
      ))
    Ok(raw) ->
      system.Done(Ok(Policy(issuers: list.map(raw.issuers, issuer_rule))))
  }
}

fn issuer_rule(raw: RawIssuer) -> IssuerRule {
  IssuerRule(key_hex: raw.key, trusted: raw.trusted, max_age: raw.max_age)
}

type RawIssuer {
  RawIssuer(key: String, trusted: Bool, max_age: Option(Int))
}

type RawPolicy {
  RawPolicy(issuers: List(RawIssuer))
}

fn issuer_decoder() {
  use key <- decode.field("key", decode.string)
  use trusted <- decode.field("trusted", decode.bool)
  use max_age <- decode.optional_field(
    "maxAge",
    None,
    decode.optional(decode.int),
  )
  decode.success(RawIssuer(key:, trusted:, max_age:))
}

fn policy_decoder() {
  use issuers <- decode.field("issuers", decode.list(issuer_decoder()))
  decode.success(RawPolicy(issuers:))
}

/// The rule for one issuer hex, when the policy carries one.
fn rule_for(policy: Policy, key_hex: String) -> Result(IssuerRule, Nil) {
  list.find(policy.issuers, fn(rule) { rule.key_hex == key_hex })
}

// ---------------------------------------------------------------------------
// shared plumbing
// ---------------------------------------------------------------------------

fn scan(config: config.Config) -> system.Effect(List(attestation_store.Read)) {
  attestation_store.scan(attestation_store.open(config.dirs))
}

/// The argument as a CID: the whole word, no leftover - an address is a whole
/// word, not a prefix.
fn target_cid(text: String) -> system.Effect(Result(v1.Cid, String)) {
  case v1.from_string(text) {
    Ok(#(cid, <<>>)) -> system.Done(Ok(cid))
    _ -> system.Done(Error("the argument '" <> text <> "' is not a CID"))
  }
}

/// A file's whole bytes: its size first, then that many bytes.
fn read_bits(path: String) -> system.Effect(Result(BitArray, String)) {
  use info <- system.then(system.file_info(path))
  case info {
    Error(_) -> system.Done(Error("the file could not be read: " <> path))
    Ok(metadata) ->
      case metadata.size {
        0 -> system.Done(Error("the file is empty: " <> path))
        size -> {
          use contents <- system.then(system.read_file_range(path, 0, size))
          system.Done(result.replace_error(
            contents,
            "the file could not be read: " <> path,
          ))
        }
      }
  }
}

fn create_parent(path: String) -> system.Effect(Result(Nil, String)) {
  let dir = filepath.directory_name(path)
  case dir {
    "" -> system.Done(Ok(Nil))
    _ -> {
      use created <- system.then(system.create_directory(dir))
      case created {
        Ok(_) -> system.Done(Ok(Nil))
        Error(_) ->
          system.Done(Error(
            "the output directory could not be created: " <> dir,
          ))
      }
    }
  }
}
