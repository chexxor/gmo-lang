//// The publisher ceremony of the record tier (plan P1).
////
//// `eyg cultivar init` signs a name's genesis record and places it at the
//// anchor; `eyg cultivar publish` extends the chain - seq bumps, releases
//// append - and re-signs; `eyg cultivar show` renders the local chain and
//// re-verifies every link. The record machinery is `loam/ns_record.gleam`,
//// the anchor's URL conventions are `loam/anchor.gleam`', and this module
//// is the CLI surface over them: the hub stays a legacy name tier, never an
//// authority (`guides/use/publishing_modules.md`).
////
//// Two rules shape everything below:
////
//// - **Keys never leave the signatory store** (P1 contract (d)): this module
////   signs with `eyg/cli/internal/store`'s key material and never writes a
////   private key anywhere - not into a record, not to stdout, not to an
////   anchor.
//// - **The chain is verified before it is extended**: a tampered local
////   envelope refuses `publish` and `show` with the problem named, instead
////   of building a successor on top of a fork. The rules are
////   `ns.verify_transition`'s; this module only names them at the command
////   line, where the refusal can say which token forked.

import eyg/cli/internal/config
import eyg/cli/internal/keyids
import eyg/cli/internal/names
import eyg/cli/internal/store
import filepath
import gleam/bit_array
import gleam/dict
import gleam/http
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import loam/anchor
import loam/ns
import loam/ns_record
import loam/os
import loam/record_store
import loam/system
import loam/witness
import midas/effect
import multiformats/cid/v1
import ogre/operation
import ogre/origin
import simplifile

/// One `eyg cultivar` invocation. `key` is the signatory alias (None: the
/// signatory whose key the record names as active); `anchor` is where the
/// record is placed (None: print where the signed bytes live and the
/// placement instructions instead - the print-and-instruct path); `token_env` names the environment variable holding
/// the anchor's bearer token (default `EYG_ANCHOR_TOKEN`); `releases` are
/// `token=<cid>` pairs to carry; `latest` is the token the record points
/// at; `gateways` are the carriage ladder's origins - every entry validated
/// (https + one probe fetch) before the record is signed, and a non-empty
/// list publishes the record as `eyg/ns/2`; `domain` is the record's
/// domain binding (ns/2 `domain`) - validated for shape and normalised
/// before signing, and present it publishes the record as `eyg/ns/2` too.
/// The bidirectional proof of the binding (`loam/domain_binding.check`) is
/// not run at publish time: its enforcement is gated on the M1.5 merge.
/// `witness` is the head-witness sidecar's proof file (T18): a `.ots`
/// file read before signing and attached to the signed record's CID after
/// it lands. No calendar submission happens here - inclusion is never a
/// resolution requirement, and the submission wire format is unverified
/// (`loam/witness.gleam`'s header).
pub type Request {
  Request(
    name: String,
    keys: List(String),
    threshold: Option(Int),
    next: Option(String),
    rotate: Option(String),
    anchor: Option(String),
    token_env: Option(String),
    releases: List(#(String, String)),
    latest: Option(String),
    gateways: List(String),
    domain: Option(String),
    witness: Option(String),
  )
}

/// A stored envelope: the bytes as they landed, the CID they hash to, and
/// the record inside.
type Stored {
  Stored(cid: v1.Cid, record: ns.Record, bytes: BitArray)
}

/// The token environment variable the anchor's bearer token is read from
/// when `--token-env` does not name one.
const default_token_env = "EYG_ANCHOR_TOKEN"

// ---------------------------------------------------------------------------
// init
// ---------------------------------------------------------------------------

/// Sign the genesis record of `request.name` and place it at the anchor.
/// Genesis is one-shot: a name that already has a local record is refused -
/// `eyg cultivar publish` extends a chain, `init` never re-mints it.
pub fn init(
  request: Request,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  case ns.name_problem(request.name), names.surface_problem(request.name) {
    Some(reason), _ -> system.Done(Error(reason))
    _, Some(reason) -> system.Done(Error(reason))
    None, None -> {
      // The gateway list and the domain field are validated before anything
      // is signed: a bad edit does not land (roadmap resolution 12a).
      use validated <- system.then(validate_gateways(request.gateways))
      use Nil <- system.try(validated)
      use validated_domain <- system.then(validate_domain(request.domain))
      use domain <- system.try(validated_domain)
      // The witness proof is read before anything is signed: a bad edit
      // does not land (the same rule as the ladder and the domain).
      use witness_read <- system.then(read_witness(request.witness))
      use witness_bytes <- system.try(witness_read)
      let name_dir = names_dir(dirs, request.name)
      use existing <- system.then(read_chain(name_dir))
      use existing <- system.try(existing)
      use Nil <- system.try(case existing {
        [] -> Ok(Nil)
        _ ->
          Error(
            "a record for "
            <> request.name
            <> " already exists locally; `eyg cultivar publish` extends it - `eyg cultivar init` makes genesis, once",
          )
      })
      use signatories <- system.then(signatories_for(dirs, request.keys, None))
      use signatories <- system.try(signatories)
      use Nil <- system.try(check_threshold(request.threshold, signatories))
      use releases <- system.try(
        case apply_releases(dict.new(), request.releases) {
          Ok(releases) ->
            case dict.is_empty(releases) {
              True ->
                Error(
                  "`eyg cultivar init` needs at least one release: --release <token>=<cid> (a record with no releases is not a record)",
                )
              False -> Ok(releases)
            }
          Error(reason) -> Error(reason)
        },
      )
      use latest <- system.try(first_latest(request.latest, releases))
      use now <- system.then(system.now())
      let record =
        ns.Record(
          spec: record_spec(request.gateways, domain),
          name: request.name,
          seq: 1,
          prev: None,
          issued: now,
          expires: None,
          releases:,
          latest:,
          keys: ns.Keys(
            active: key_id(first_signatory(signatories)),
            threshold: option.unwrap(request.threshold, 1),
            next: request.next,
          ),
          gateways: request.gateways,
          domain: domain,
        )
      use cid <- system.then(ns_record.record_cid(record))
      use cid <- system.try(cid)
      use envelope <- system.try(sign_envelope_multi(record, signatories))
      use canonical <- system.try(ns_record.canonical(record))
      use placed <- system.then(land(
        request,
        dirs,
        name_dir,
        cid,
        key_id(first_signatory(signatories)),
        envelope,
        canonical,
      ))
      use placed <- system.try(placed)
      use attached <- system.then(attach_sidecar(
        dirs,
        request.name,
        cid,
        request.witness,
        witness_bytes,
        now,
      ))
      use Nil <- system.try(attached)
      use Nil <- system.then(
        system.stdout(init_summary(
          request,
          record,
          cid,
          placed,
          name_dir,
          key_id(first_signatory(signatories)),
        )),
      )
      system.Done(Ok(0))
    }
  }
}

fn init_summary(
  request: Request,
  record: ns.Record,
  cid: v1.Cid,
  placed: Bool,
  name_dir: String,
  keyid: String,
) -> String {
  "created record "
  <> request.name
  <> "\n  seq: 1"
  <> "\n  cid: "
  <> v1.to_string(cid)
  <> "\n  key: "
  <> record.keys.active
  <> "\n  latest: "
  <> record.latest
  <> case request.gateways {
    [] -> ""
    _ -> "\n"
  }
  <> gateways_line(request.gateways)
  <> domain_line(request.domain)
  <> witness_line(request.witness)
  <> placement_line(request, placed, name_dir, cid, keyid)
}

// ---------------------------------------------------------------------------
// publish
// ---------------------------------------------------------------------------

/// Extend the record for `request.name`: seq bumps, the release map appends,
/// the new record is signed by the key the record names as active (or the
/// `--key` signatory, which must then be that key) and placed at the anchor.
/// The whole local chain is re-verified first - a tampered envelope refuses
/// the publish with the problem named, never gets a successor.
pub fn publish(
  request: Request,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  case ns.name_problem(request.name) {
    Some(reason) -> system.Done(Error(reason))
    None -> {
      // The gateway list and the domain field are validated before anything
      // is signed: a bad edit does not land (roadmap resolution 12a).
      use validated <- system.then(validate_gateways(request.gateways))
      use Nil <- system.try(validated)
      use validated_domain <- system.then(validate_domain(request.domain))
      use domain <- system.try(validated_domain)
      // The witness proof is read before anything is signed: a bad edit
      // does not land (the same rule as the ladder and the domain).
      use witness_read <- system.then(read_witness(request.witness))
      use witness_bytes <- system.try(witness_read)
      let name_dir = names_dir(dirs, request.name)
      use chain <- system.then(read_chain(name_dir))
      use chain <- system.try(chain)
      use head <- system.try(head_of(request.name, chain))
      use Nil <- system.try(verify_chain(chain))
      use signatories <- system.then(signatories_for(
        dirs,
        request.keys,
        Some(head.record.keys.active),
      ))
      use signatories <- system.try(signatories)
      use Nil <- system.try(check_threshold(request.threshold, signatories))
      let active = case request.rotate {
        None -> head.record.keys.active
        Some(alias) -> {
          case list.find(signatories, fn(s) { s.alias == alias }) {
            Ok(rotating) -> key_id(rotating)
            Error(_) -> head.record.keys.active
          }
        }
      }
      use Nil <- system.try(case request.rotate {
        None -> Ok(Nil)
        Some(alias) ->
          case list.find(signatories, fn(s) { s.alias == alias }) {
            Ok(_rotating) ->
              case
                list.any(signatories, fn(s) {
                  key_id(s) == head.record.keys.active
                })
              {
                True -> Ok(Nil)
                False ->
                  Error(
                    "a rotation must be signed by both keys: pass --key "
                    <> alias
                    <> " and --key for the current active key",
                  )
              }
            Error(_) ->
              Error(
                "--rotate "
                <> alias
                <> " is not among the --key signatories; a rotation is dual-signed",
              )
          }
      })
      use releases <- system.try(apply_releases(
        head.record.releases,
        request.releases,
      ))
      use latest <- system.try(latest_token(
        request.latest,
        releases,
        head.record.latest,
      ))
      use now <- system.then(system.now())
      let record =
        ns.Record(
          spec: record_spec(request.gateways, domain),
          name: head.record.name,
          seq: head.record.seq + 1,
          prev: Some(head.cid),
          issued: now,
          expires: head.record.expires,
          releases:,
          latest:,
          keys: ns.Keys(
            active:,
            threshold: option.unwrap(
              request.threshold,
              head.record.keys.threshold,
            ),
            next: case request.next {
              Some(next) -> Some(next)
              None -> head.record.keys.next
            },
          ),
          gateways: request.gateways,
          domain: domain,
        )
      use cid <- system.then(ns_record.record_cid(record))
      use cid <- system.try(cid)
      use Nil <- system.try(
        ns.verify_transition(head.record, head.cid, record, cid)
        |> result.map_error(problem_text),
      )
      use envelope <- system.try(sign_envelope_multi(record, signatories))
      use canonical <- system.try(ns_record.canonical(record))
      use placed <- system.then(land(
        request,
        dirs,
        name_dir,
        cid,
        active,
        envelope,
        canonical,
      ))
      use placed <- system.try(placed)
      use attached <- system.then(attach_sidecar(
        dirs,
        request.name,
        cid,
        request.witness,
        witness_bytes,
        now,
      ))
      use Nil <- system.try(attached)
      use Nil <- system.then(
        system.stdout(publish_summary(
          request,
          record,
          cid,
          placed,
          name_dir,
          active,
        )),
      )
      system.Done(Ok(0))
    }
  }
}

fn publish_summary(
  request: Request,
  record: ns.Record,
  cid: v1.Cid,
  placed: Bool,
  name_dir: String,
  keyid: String,
) -> String {
  let added = case request.releases {
    [] -> "  releases: unchanged\n"
    _ ->
      "  releases added:\n"
      <> string.join(
        list.map(request.releases, fn(pair) {
          "    " <> pair.0 <> "  " <> pair.1
        }),
        "\n",
      )
      <> "\n"
  }
  "published "
  <> request.name
  <> "\n  seq: "
  <> int.to_string(record.seq)
  <> "\n  cid: "
  <> v1.to_string(cid)
  <> "\n"
  <> gateways_line(request.gateways)
  <> domain_line(request.domain)
  <> witness_line(request.witness)
  <> added
  <> placement_line(request, placed, name_dir, cid, keyid)
}

/// The spec string the record carries: the carriage ladder and the domain
/// field are ns/2 fields, so a record with a non-empty gateway list or a
/// domain publishes as `eyg/ns/2` and a record without either keeps
/// `eyg/ns/1` - its bytes are exactly what they have always been, and
/// existing chains keep their CIDs.
fn record_spec(gateways: List(String), domain: Option(String)) -> String {
  case gateways, domain {
    [], None -> ns.spec
    _, _ -> ns.spec_ns2
  }
}

fn gateways_line(gateways: List(String)) -> String {
  case gateways {
    [] -> ""
    urls ->
      "  gateways:\n"
      <> string.join(list.map(urls, fn(url) { "    " <> url }), "\n")
      <> "\n"
  }
}

fn domain_line(domain: Option(String)) -> String {
  case domain {
    None -> ""
    Some(value) -> "  domain: " <> value <> "\n"
  }
}

fn witness_line(witness_file: Option(String)) -> String {
  case witness_file {
    None -> ""
    Some(path) -> "  witness: " <> path <> "\n"
  }
}

/// The witness proof file, read before anything is signed: a file that
/// cannot be read is refused here, so a bad edit does not land. Absent:
/// Nothing, and the ceremony signs without a sidecar - inclusion is never
/// a resolution requirement (T18), and a record is a record with or without
/// an external witness.
fn read_witness(
  witness_file: Option(String),
) -> system.Effect(Result(Option(BitArray), String)) {
  case witness_file {
    None -> system.Done(Ok(None))
    Some(path) ->
      // The proof is binary: the same read the envelope path uses (size
      // from the file info, then the range), never the text read.
      system.then(system.file_info(path), fn(info) {
        case info {
          Error(_) ->
            system.Done(Error("the witness file could not be read: " <> path))
          Ok(metadata) ->
            system.then(
              system.read_file_range(path, 0, metadata.size),
              fn(contents) {
                case contents {
                  Error(_) ->
                    system.Done(Error(
                      "the witness file could not be read: " <> path,
                    ))
                  Ok(bytes) -> system.Done(Ok(Some(bytes)))
                }
              },
            )
        }
      })
  }
}

/// Attach the sidecar after the record lands: the proof is bound to the
/// record CID this ceremony signed (the digest is derived from the CID,
/// never typed), and the binding is checked before the file is written.
/// The witness label is the file's path - where the proof came from, as the
/// publisher carries it. Verifying the proof against the calendar is NOT
/// here: it needs the OTS verifier (trigger named in `loam/witness.gleam`).
fn attach_sidecar(
  dirs: os.Directories,
  name: String,
  cid: v1.Cid,
  witness_file: Option(String),
  witness_bytes: Option(BitArray),
  attached_at: Int,
) -> system.Effect(Result(Nil, String)) {
  case witness_file, witness_bytes {
    Some(path), Some(bytes) -> {
      let sidecar_record = witness.sidecar(cid, bytes, path, attached_at)
      case witness.sidecar_problem(sidecar_record, cid) {
        Some(reason) -> system.Done(Error(reason))
        None -> {
          use put <- system.then(witness.put_sidecar(
            witness.open(dirs),
            name,
            sidecar_record,
          ))
          system.try(put, fn(_) { system.Done(Ok(Nil)) })
        }
      }
    }
    _, _ -> system.Done(Ok(Nil))
  }
}

/// Publish-time domain validation (the shape half of the ns/2 `domain`
/// field, spec/ns_format.md): the domain must be a DNS hostname in shape
/// (`ns.domain_problem`), and it is normalised before signing - DNS names
/// are case-insensitive and the root dot is noise, so the signed record
/// carries the same normalised form the resolver compares against. The
/// bidirectional proof is NOT run here: there is no domain-tier binding to
/// check against yet, and its enforcement is gated on the M1.5 merge
/// (trigger: the first qualified/domain name reaching the parser).
fn validate_domain(
  domain: Option(String),
) -> system.Effect(Result(Option(String), String)) {
  case domain {
    None -> system.Done(Ok(None))
    Some(raw) ->
      case ns.domain_problem(raw) {
        Some(reason) -> system.Done(Error(reason))
        None -> system.Done(Ok(Some(ns.normalize_domain(raw))))
      }
  }
}

/// Publish-time gateway validation (roadmap resolution 12a): every entry
/// is checked before the record is signed, so a bad edit does not land - a
/// syntactic check (the entry must parse as an origin, and it must be an
/// https one: the carriage ladder fetches over https only) plus one probe
/// fetch. The probe is a reachability check: any HTTP answer proves the
/// gateway is alive, a network failure proves it is not. What a gateway
/// serves under a CID is the ladder's business at resolution time, and
/// verified there (the CID is checked on arrival, never trusted).
fn validate_gateways(
  gateways: List(String),
) -> system.Effect(Result(Nil, String)) {
  case gateways {
    [] -> system.Done(Ok(Nil))
    [entry, ..rest] ->
      system.then(validate_gateway(entry), fn(validated) {
        case validated {
          Error(reason) -> system.Done(Error(reason))
          Ok(Nil) -> validate_gateways(rest)
        }
      })
  }
}

fn validate_gateway(entry: String) -> system.Effect(Result(Nil, String)) {
  case origin.from_string_strict(entry) {
    Error(_) ->
      system.Done(Error(
        "the gateway '"
        <> entry
        <> "' is not an origin (expected something like https://gateway.example.org)",
      ))
    Ok(site) ->
      case site.scheme {
        http.Http ->
          system.Done(Error(
            "the gateway '"
            <> entry
            <> "' is not https: the carriage ladder fetches over https only",
          ))
        http.Https -> {
          let request = operation.get("/") |> operation.to_request(site)
          system.then(system.fetch(request), fn(result) {
            case result {
              Error(_) ->
                system.Done(Error(
                  "the gateway '"
                  <> entry
                  <> "' did not answer the probe fetch: check the origin before signing the record over it",
                ))
              Ok(_) -> system.Done(Ok(Nil))
            }
          })
        }
      }
  }
}

/// Local state first, anchor second, and rollback if the anchor refuses:
/// the envelope and the canonical block are removed again, so a failed
/// placement leaves nothing half-landed and `init` can be retried. The POST
/// is idempotent - the same bytes under the same CID - so a retry is safe
/// even when the POST landed and the PUT did not.
fn land(
  request: Request,
  dirs: os.Directories,
  name_dir: String,
  cid: v1.Cid,
  keyid: String,
  envelope: BitArray,
  canonical: BitArray,
) -> system.Effect(Result(Bool, String)) {
  use written <- system.then(write_envelope(name_dir, cid, envelope))
  use Nil <- system.try(written)
  use landed <- system.then(record_store.put(
    record_store.open(dirs),
    cid,
    canonical,
  ))
  use Nil <- system.try(landed)
  case request.anchor {
    None -> system.Done(Ok(False))
    Some(anchor_text) ->
      system.then(
        place(
          anchor_text,
          request.name,
          cid,
          keyid,
          envelope,
          request.token_env,
        ),
        fn(placed) {
          case placed {
            Ok(Nil) -> system.Done(Ok(True))
            Error(reason) ->
              system.then(rollback(name_dir, dirs, cid), fn(_) {
                system.Done(Error(reason))
              })
          }
        },
      )
  }
}

fn rollback(
  name_dir: String,
  dirs: os.Directories,
  cid: v1.Cid,
) -> system.Effect(Nil) {
  use _ <- system.then(system.delete_file(envelope_path(name_dir, cid)))
  system.then(
    system.delete_file(record_store.path_for(record_store.open(dirs), cid)),
    fn(_) { system.Done(Nil) },
  )
}

fn place(
  anchor_text: String,
  name: String,
  cid: v1.Cid,
  keyid: String,
  envelope: BitArray,
  token_env: Option(String),
) -> system.Effect(Result(Nil, String)) {
  case origin.from_string(anchor_text) {
    Error(_) ->
      system.Done(Error(
        "the directory '"
        <> anchor_text
        <> "' is not an origin (expected something like https://directory.example.org)",
      ))
    Ok(anchor) ->
      system.then(system.env(token_name(token_env)), fn(token) {
        // POST the record bytes first, PUT the pointer last - never the
        // reverse: a pointer naming bytes that are not there yet is a broken
        // resolution, while bytes without a pointer are an orphan nobody
        // resolves (`spec/ns_format.md`, the anchor's write order).
        use posted <- system.then(post_record(anchor, cid, envelope, token))
        use Nil <- system.try(posted)
        use pointed <- system.then(put_pointer(anchor, name, cid, keyid, token))
        use Nil <- system.try(pointed)
        system.Done(Ok(Nil))
      })
  }
}

fn post_record(
  anchor: origin.Origin,
  cid: v1.Cid,
  envelope: BitArray,
  token: Option(String),
) -> system.Effect(Result(Nil, String)) {
  let operation =
    operation.post(anchor.record_path(cid))
    |> operation.set_body(envelope)
    |> with_token(token)
  send(operation, anchor, "the record bytes")
}

fn put_pointer(
  anchor: origin.Origin,
  name: String,
  cid: v1.Cid,
  keyid: String,
  token: Option(String),
) -> system.Effect(Result(Nil, String)) {
  let body =
    bit_array.from_string(
      anchor.pointer_to_json(anchor.Pointer(rec: cid, key: keyid)),
    )
  let operation =
    operation.Operation(
      method: http.Put,
      path: anchor.pointer_path(name),
      query: None,
      headers: [],
      body:,
    )
    |> with_token(token)
  send(operation, anchor, "the pointer")
}

fn with_token(
  operation: operation.Operation(BitArray),
  token: Option(String),
) -> operation.Operation(BitArray) {
  case token {
    Some(token) ->
      operation.set_header(operation, "authorization", "Bearer " <> token)
    None -> operation
  }
}

fn send(
  operation: operation.Operation(BitArray),
  anchor: origin.Origin,
  what: String,
) -> system.Effect(Result(Nil, String)) {
  let request = operation.to_request(operation, anchor)
  system.then(system.fetch(request), fn(result) {
    case result {
      Error(reason) ->
        system.Done(Error(
          "the directory could not be reached: "
          <> effect.describe_fetch_error(reason),
        ))
      Ok(response) ->
        case response.status {
          200 | 201 | 204 -> system.Done(Ok(Nil))
          status ->
            system.Done(Error(
              "the directory refused "
              <> what
              <> ": HTTP "
              <> int.to_string(status),
            ))
        }
    }
  })
}

/// Placement, as the last lines of the summary. When the record was placed,
/// say where. When it was not - no `--directory`, so there is no origin to write
/// to - print where the exact signed bytes now live and the two writes that
/// place them, in the anchor's order: the envelope bytes first at
/// `/records/<cid>`, the pointer last at `/_eyg/<name>`. That is the
/// print-and-instruct path for an anchor the tool cannot reach (a DNS TXT
/// record, a git repo): the bytes are on disk, byte for byte, and the
/// publisher - or a tool with reach - performs the writes.
fn placement_line(
  request: Request,
  placed: Bool,
  name_dir: String,
  cid: v1.Cid,
  keyid: String,
) -> String {
  case request.anchor, placed {
    Some(anchor), True -> "\n  placed at: " <> anchor <> "\n"
    _, _ ->
      "\n"
      <> "  not placed - no --directory given\n"
      <> "  signed envelope: "
      <> envelope_path(name_dir, cid)
      <> "\n"
      <> "  to place it, in this order:\n"
      <> "    1. POST the envelope bytes to  /records/"
      <> v1.to_string(cid)
      <> "\n"
      <> "    2. PUT  {\"rec\": \""
      <> v1.to_string(cid)
      <> "\", \"key\": \""
      <> keyid
      <> "\"}  to  /_eyg/"
      <> request.name
      <> "\n"
  }
}

fn token_name(token_env: Option(String)) -> String {
  case token_env {
    Some("") -> default_token_env
    Some(name) -> name
    None -> default_token_env
  }
}

// ---------------------------------------------------------------------------
// show
// ---------------------------------------------------------------------------

/// Render the local chain for a name: every stored envelope, its signatures
/// re-verified against the local signatory store, and every link re-checked
/// with `ns.verify_transition`. A chain that verifies exits 0; a tampered one
/// is rendered with the refusal named and exits 1.
pub fn show(
  name: String,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  case ns.name_problem(name) {
    Some(reason) -> system.Done(Error(reason))
    None -> {
      use chain <- system.then(read_chain(names_dir(dirs, name)))
      use chain <- system.try(chain)
      use Nil <- system.try(case chain {
        [] ->
          Error(
            "no local record for " <> name <> ": run `eyg cultivar init` first",
          )
        _ -> Ok(Nil)
      })
      use signatories <- system.then(store.all_signatories(dirs))
      use signatories <- system.try(signatories)
      use Nil <- system.then(
        system.stdout(render_chain(name, chain, signatories)),
      )
      let broken = verify_chain(chain)
      let unverifiable =
        list.any(chain, fn(stored) {
          sig_status(stored, signatories) != Verified
        })
      system.Done(
        Ok(case broken, unverifiable {
          Error(_), _ -> 1
          Ok(Nil), True -> 1
          Ok(Nil), False -> 0
        }),
      )
    }
  }
}

// ---------------------------------------------------------------------------
// blame
// ---------------------------------------------------------------------------

/// `eyg blame <name>`: the attribution report for a name's supersession
/// chain. The chain is the records' own: each record names its predecessor
/// (`prev`, a CID - the supersedes link) and the key that signed it
/// (`keys.active`), and blame walks that chain and renders, per record, the
/// authorship it names.
///
/// The limits are stated, not hidden:
///
/// - Attribution is per record. A record names its signer; blocks carry no
///   authorship field, and per-line or per-block authorship is unavailable -
///   content is addressed by CID, so there is no line to blame.
/// - Authorship metadata is a hint, not a signature. The record's signature
///   proves the named key signed the record; whether that key belongs to the
///   author the chain names is not verified here, and no listing upgrades it.
/// - Attribution lives outside the content hash: the chain is record bytes,
///   never block bytes. Landing attribution changes no block.
///
/// Exit: 0 when the chain is structurally sound; 1 when it is broken (a fork,
/// a regression, a changed mapping) or a record's signature is refused - an
/// attribution whose signature contradicts its author named is a broken
/// attribution. A record whose key has no local signatory still blames: the
/// chain's claim stands, rendered as unverifiable.
pub fn blame(
  name: String,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  case ns.name_problem(name) {
    Some(reason) -> system.Done(Error(reason))
    None -> {
      use chain <- system.then(read_chain(names_dir(dirs, name)))
      use chain <- system.try(chain)
      use Nil <- system.try(case chain {
        [] ->
          Error(
            "no local record for " <> name <> ": run `eyg cultivar init` first",
          )
        _ -> Ok(Nil)
      })
      use signatories <- system.then(store.all_signatories(dirs))
      use signatories <- system.try(signatories)
      use Nil <- system.then(
        system.stdout(render_attribution(name, chain, signatories)),
      )
      let refused =
        list.any(chain, fn(stored) {
          case sig_status(stored, signatories) {
            Refused(_) -> True
            Unverifiable | Verified -> False
          }
        })
      system.Done(
        Ok(case verify_chain(chain), refused {
          Error(_), _ -> 1
          Ok(Nil), True -> 1
          Ok(Nil), False -> 0
        }),
      )
    }
  }
}

fn render_attribution(
  name: String,
  chain: List(Stored),
  signatories: List(store.Signatory),
) -> String {
  let chain_line = case verify_chain(chain) {
    Ok(Nil) ->
      "chain: " <> int.to_string(list.length(chain)) <> " record(s), verified"
    Error(problem) -> "chain: BROKEN - " <> problem
  }
  let records =
    list.map(chain, fn(stored) {
      "  seq "
      <> int.to_string(stored.record.seq)
      <> "  "
      <> v1.to_string(stored.cid)
      <> "  issued "
      <> int.to_string(stored.record.issued)
      <> "  author: "
      <> stored.record.keys.active
      <> "  signature: "
      <> sig_text(sig_status(stored, signatories))
    })
  string.join(
    [
      "attribution for " <> name,
      chain_line,
      "scope: per record - each record names its signer. Blocks carry no",
      "  authorship: content is addressed by CID, and per-line or per-block",
      "  authorship is unavailable.",
      "note: authorship metadata is a hint, not a signature - the signature",
      "  proves the named key signed the record; the key's identity is not",
      "  verified here.",
      "",
    ]
      |> list.append(records)
      |> list.append([""]),
    "\n",
  )
}

fn sig_text(status: SigStatus) -> String {
  case status {
    Verified -> "verifies"
    Unverifiable -> "unverifiable (no local signatory)"
    Refused(reason:) -> "REFUSED: " <> reason
  }
}

type SigStatus {
  Verified
  Unverifiable
  Refused(reason: String)
}

fn sig_status(stored: Stored, signatories: List(store.Signatory)) -> SigStatus {
  let keyid = stored.record.keys.active
  case list.find(signatories, fn(signatory) { key_id(signatory) == keyid }) {
    Error(Nil) -> Unverifiable
    Ok(signatory) ->
      case
        ns_record.verify_envelope(stored.bytes, [
          #(keyid, signatory.keypair.public_key),
        ])
      {
        Ok(Nil) -> Verified
        Error(reason) -> Refused(reason:)
      }
  }
}

fn render_chain(
  name: String,
  chain: List(Stored),
  signatories: List(store.Signatory),
) -> String {
  let chain_line = case verify_chain(chain) {
    Ok(Nil) ->
      "chain: " <> int.to_string(list.length(chain)) <> " record(s), verified"
    Error(problem) -> "chain: BROKEN - " <> problem
  }
  let records =
    list.map(chain, fn(stored) { render_stored(stored, signatories) })
  string.join(
    ["name: " <> name, chain_line, ""]
      |> list.append(records)
      |> list.append([""]),
    "\n",
  )
}

fn render_stored(stored: Stored, signatories: List(store.Signatory)) -> String {
  let record = stored.record
  let prev = case record.prev {
    None -> "-"
    Some(cid) -> v1.to_string(cid)
  }
  let sigs = case sig_status(stored, signatories) {
    Verified -> "verifies"
    Unverifiable -> "no local signatory for " <> record.keys.active
    Refused(reason) -> "REFUSED: " <> reason
  }
  let releases =
    list.map(
      record.releases
        |> dict.to_list
        |> list.sort(fn(a, b) { string.compare(a.0, b.0) }),
      fn(entry) {
        "    "
        <> entry.0
        <> "  "
        <> v1.to_string(entry.1.cid)
        <> "  accepts: ["
        <> string.join(list.map(entry.1.accepts, v1.to_string), ", ")
        <> "]"
      },
    )
  string.join(
    [
      "seq " <> int.to_string(record.seq) <> "  " <> v1.to_string(stored.cid),
      "  issued: " <> int.to_string(record.issued),
      "  prev:   " <> prev,
      "  latest: " <> record.latest,
      "  keys:   active="
        <> record.keys.active
        <> " threshold="
        <> int.to_string(record.keys.threshold)
        <> " next="
        <> option_text(record.keys.next),
      "  sigs:   " <> sigs,
      "  releases:",
    ]
      |> list.append(releases),
    "\n",
  )
}

fn option_text(value: Option(String)) -> String {
  case value {
    None -> "-"
    Some(text) -> text
  }
}

// ---------------------------------------------------------------------------
// the local chain store
// ---------------------------------------------------------------------------

/// The publisher's local record directory: `<data_dir>/eyg/name-records/<name>`,
/// beside the resolver's record blocks and the name witnesses. A name that
/// could walk out of the directory is refused by the record registry's own
/// name rules before any path is built.
fn names_dir(dirs: os.Directories, name: String) -> String {
  filepath.join(
    filepath.join(filepath.join(dirs.data_dir, "eyg"), "name-records"),
    name,
  )
}

fn envelope_path(name_dir: String, cid: v1.Cid) -> String {
  filepath.join(name_dir, v1.to_string(cid) <> ".cbor")
}

/// Write the envelope, creating the name's directory first.
fn write_envelope(
  name_dir: String,
  cid: v1.Cid,
  envelope: BitArray,
) -> system.Effect(Result(Nil, String)) {
  use created <- system.then(system.create_directory(name_dir))
  use Nil <- system.try(created)
  system.then(
    system.write_file_bits(envelope_path(name_dir, cid), envelope),
    fn(written) {
      case written {
        Error(reason) ->
          system.Done(Error(
            "the record envelope could not be written: "
            <> simplifile.describe_error(reason),
          ))
        Ok(Nil) -> system.Done(Ok(Nil))
      }
    },
  )
}

/// Every envelope stored for a name, in seq order, each one's bytes verified
/// against the CID its file name claims. An envelope that does not hash to
/// its name is refused here - a tampered file never enters a chain.
fn read_chain(name_dir: String) -> system.Effect(Result(List(Stored), String)) {
  system.then(system.read_directory(name_dir), fn(files) {
    case files {
      Error(simplifile.Enoent) -> system.Done(Ok([]))
      Error(reason) ->
        system.Done(Error(
          "the local record directory could not be read: "
          <> simplifile.describe_error(reason),
        ))
      Ok(files) ->
        read_envelopes(
          name_dir,
          list.filter(files, string.ends_with(_, ".cbor")),
          [],
        )
    }
  })
}

fn read_envelopes(
  name_dir: String,
  files: List(String),
  acc: List(Stored),
) -> system.Effect(Result(List(Stored), String)) {
  case files {
    [] ->
      system.Done(
        Ok(list.sort(acc, fn(a, b) { int.compare(a.record.seq, b.record.seq) })),
      )
    [file, ..rest] ->
      system.then(read_envelope(name_dir, file), fn(stored) {
        case stored {
          Error(reason) -> system.Done(Error(reason))
          Ok(stored) -> read_envelopes(name_dir, rest, [stored, ..acc])
        }
      })
  }
}

fn read_envelope(
  name_dir: String,
  file: String,
) -> system.Effect(Result(Stored, String)) {
  let path = filepath.join(name_dir, file)
  let claimed =
    file
    |> string.drop_end(5)
    |> v1.from_string
    |> result.map_error(fn(_) {
      "'"
      <> file
      <> "' is not a record envelope: the name does not decode as a CID"
    })
  case claimed {
    Error(reason) -> system.Done(Error(reason))
    Ok(#(cid, _)) ->
      system.then(system.file_info(path), fn(info) {
        case info {
          Error(_) ->
            system.Done(Error(
              "the record envelope '" <> file <> "' cannot be read",
            ))
          Ok(metadata) ->
            system.then(
              system.read_file_range(path, 0, metadata.size),
              fn(contents) {
                case contents {
                  Error(_) ->
                    system.Done(Error(
                      "the record envelope '" <> file <> "' cannot be read",
                    ))
                  Ok(bytes) -> check_envelope(file, cid, bytes)
                }
              },
            )
        }
      })
  }
}

/// The envelope's bytes must decode, and the CID of the bytes the signatures
/// cover must equal the CID the file name claims - the same received-bytes
/// rule `loam/anchor.gleam` runs on a resolved record, applied to the
/// publisher's own store.
fn check_envelope(
  file: String,
  cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(Stored, String)) {
  case ns_record.decode(bytes) {
    Error(reason) ->
      system.Done(Error(
        "the record envelope '" <> file <> "' does not decode: " <> reason,
      ))
    Ok(#(record, _)) ->
      case ns_record.signed_record_bytes(bytes) {
        Error(reason) ->
          system.Done(Error(
            "the record envelope '" <> file <> "' does not hash: " <> reason,
          ))
        Ok(signed) ->
          system.then(ns_record.cid_of_canonical_bytes(signed), fn(computed) {
            case computed {
              Error(reason) ->
                system.Done(Error(
                  "the record envelope '"
                  <> file
                  <> "' does not hash: "
                  <> reason,
                ))
              Ok(computed) ->
                case v1.to_string(computed) == v1.to_string(cid) {
                  False ->
                    system.Done(Error(
                      "the record envelope '"
                      <> file
                      <> "' does not hash to the CID its name claims: the file is tampered",
                    ))
                  True -> system.Done(Ok(Stored(cid: cid, record:, bytes:)))
                }
            }
          })
      }
  }
}

fn head_of(name: String, chain: List(Stored)) -> Result(Stored, String) {
  case list.last(chain) {
    Ok(head) -> Ok(head)
    Error(Nil) ->
      Error("no local record for " <> name <> ": run `eyg cultivar init` first")
  }
}

/// The chain as stored, link by link: consecutive envelopes must satisfy
/// `ns.verify_transition`, and the first record must pass `ns.verify_first`.
/// A tampered envelope - a fork at one seq, a token that changed CID, a seq
/// that went backwards, a chain that skips - refuses here with the problem
/// named, before anything is signed, served or extended.
fn verify_chain(chain: List(Stored)) -> Result(Nil, String) {
  case chain {
    [] -> Ok(Nil)
    [first, ..rest] ->
      case ns.verify_first(first.record) |> result.map_error(problem_text) {
        Error(problem) -> Error(problem)
        Ok(Nil) -> verify_links(rest, first)
      }
  }
}

/// Link by link from the head onwards: every record after the first must be
/// a transition of the one before it. The first-record rule runs once, on
/// the head - a successor never passes it, because a successor carries a
/// `prev`.
fn verify_links(chain: List(Stored), old: Stored) -> Result(Nil, String) {
  case chain {
    [] -> Ok(Nil)
    [new, ..rest] ->
      case ns.verify_transition(old.record, old.cid, new.record, new.cid) {
        Error(problem) -> Error(problem_text(problem))
        Ok(Nil) -> verify_links(rest, new)
      }
  }
}

// ---------------------------------------------------------------------------
// records and signatures
// ---------------------------------------------------------------------------

/// The key id the record tier names a signing key with - the one derivation
/// `eyg cultivar` and `eyg trust` share (`internal/keyids.gleam`), so a pin
/// always matches the record it is meant to vouch for.
fn key_id(signatory: store.Signatory) -> String {
  keyids.of_public_key(signatory.keypair.public_key)
}

/// The release map with `request.releases` applied: a new token appends, a
/// token that already names the same CID is a no-op, and a token that names
/// a DIFFERENT CID is refused before anything is signed - the fork rule
/// (`ns.verify_transition`'s token rule) named at the command line.
fn apply_releases(
  old: dict.Dict(String, ns.ReleaseEntry),
  pairs: List(#(String, String)),
) -> Result(dict.Dict(String, ns.ReleaseEntry), String) {
  case pairs {
    [] -> Ok(old)
    [pair, ..rest] -> {
      let token = pair.0
      let cid_text = pair.1
      case string.is_empty(token) {
        True -> Error("a release token cannot be empty")
        False ->
          case v1.from_string(cid_text) {
            Error(_) ->
              Error(
                "'"
                <> token
                <> "="
                <> cid_text
                <> "' is not a release: the CID does not decode",
              )
            Ok(#(cid, _)) ->
              case dict.get(old, token) {
                Ok(existing) ->
                  case v1.to_string(existing.cid) == v1.to_string(cid) {
                    True -> apply_releases(old, rest)
                    False ->
                      Error(
                        "the token "
                        <> token
                        <> " already names a different CID: releases are append-only, and a changed mapping is a fork",
                      )
                  }
                Error(Nil) ->
                  apply_releases(
                    dict.insert(old, token, ns.ReleaseEntry(cid:, accepts: [])),
                    rest,
                  )
              }
          }
      }
    }
  }
}

/// `--latest <token>` must be a token the record carries; without it, genesis
/// points at the first `--release` and publish keeps the predecessor's token.
fn first_latest(
  asked: Option(String),
  releases: dict.Dict(String, ns.ReleaseEntry),
) -> Result(String, String) {
  case asked {
    Some(token) -> latest_token(Some(token), releases, "")
    None ->
      case dict.keys(releases) |> list.first {
        Ok(token) -> Ok(token)
        Error(Nil) -> Error("the record carries no releases")
      }
  }
}

fn latest_token(
  asked: Option(String),
  releases: dict.Dict(String, ns.ReleaseEntry),
  kept: String,
) -> Result(String, String) {
  case asked {
    None ->
      case dict.keys(releases) |> list.contains(kept) {
        True -> Ok(kept)
        False ->
          Error("the token " <> kept <> " is not among the record's releases")
      }
    Some(token) ->
      case dict.keys(releases) |> list.contains(token) {
        True -> Ok(token)
        False ->
          Error(
            "latest names the token "
            <> token
            <> ", which the record does not carry; carry it with --release "
            <> token
            <> "=<cid> first",
          )
      }
  }
}

/// Sign the record with every signatory and wrap it in its envelope.
/// The envelope is re-verified against all signing keys before it is
/// ever written or placed, so a threshold the signatories do not meet
/// refuses here rather than landing.
fn sign_envelope_multi(
  record: ns.Record,
  signatories: List(store.Signatory),
) -> Result(BitArray, String) {
  case list.any(signatories, fn(s) { key_id(s) == record.keys.active }) {
    False ->
      Error(
        "no --key signatory holds the record's active key "
        <> record.keys.active
        <> "; the active key must sign every record",
      )
    True -> {
      use signatures <- result.try(
        list.try_map(signatories, fn(s) {
          ns_record.sign(record, s.keypair.private_key)
        }),
      )
      use envelope <- result.try(ns_record.envelope(record, signatures))
      use Nil <- result.try(ns_record.verify_envelope(
        envelope,
        list.map(signatories, fn(s) { #(key_id(s), s.keypair.public_key) }),
      ))
      Ok(envelope)
    }
  }
}

fn first_signatory(signatories: List(store.Signatory)) -> store.Signatory {
  case signatories {
    [first, ..] -> first
    [] -> panic as "signatories_for never returns an empty list"
  }
}

/// A threshold must be met by the signatories actually signing:
/// a record whose threshold exceeds its signer count could never verify.
fn check_threshold(
  threshold: Option(Int),
  signatories: List(store.Signatory),
) -> Result(Nil, String) {
  case threshold {
    None -> Ok(Nil)
    Some(n) ->
      case n >= 1 && n <= list.length(signatories) {
        True -> Ok(Nil)
        False ->
          Error(
            "--threshold "
            <> int.to_string(n)
            <> " needs between 1 and "
            <> int.to_string(list.length(signatories))
            <> " signatory(ies); pass one --key per signer",
          )
      }
  }
}

/// The signatories to sign with: every `--key <alias>`, or - with no
/// `--key` - the signatory whose key the record names as active
/// (`active_keyid`), or the one and only local signatory.
fn signatories_for(
  dirs: os.Directories,
  aliases: List(String),
  active_keyid: Option(String),
) -> system.Effect(Result(List(store.Signatory), String)) {
  case aliases {
    [] ->
      system.then(store.all_signatories(dirs), fn(all) {
        case all {
          Error(reason) -> system.Done(Error(reason))
          Ok(all) ->
            case active_keyid {
              Some(keyid) ->
                case
                  list.find(all, fn(signatory) { key_id(signatory) == keyid })
                {
                  Ok(signatory) -> system.Done(Ok([signatory]))
                  Error(Nil) ->
                    system.Done(Error(
                      "the record's active key "
                      <> keyid
                      <> " has no signatory in the local store; run `eyg signatory list`, or pass --key <alias>",
                    ))
                }
              None ->
                case all {
                  [] ->
                    system.Done(Error(
                      "No signatories created. Run `eyg signatory initial <alias>` first.",
                    ))
                  [only] -> system.Done(Ok([only]))
                  _ ->
                    system.Done(Error(
                      "Multiple signatories exist; pass --key <alias> to choose the signer.",
                    ))
                }
            }
        }
      })
    _ -> {
      use Nil <- system.try(case list.unique(aliases) == aliases {
        True -> Ok(Nil)
        False -> Error("a --key alias given twice")
      })
      system.fold(aliases, Ok([]), fn(acc, alias) {
        use signatory <- system.then(store.read_signatory(alias, dirs))
        case acc, signatory {
          Ok(so_far), Ok(signatory) ->
            system.Done(Ok(list.append(so_far, [signatory])))
          Error(reason), _ -> system.Done(Error(reason))
          _, Error(reason) -> system.Done(Error(reason))
        }
      })
    }
  }
}

// ---------------------------------------------------------------------------
// the taxonomy's sentences
// ---------------------------------------------------------------------------

fn problem_text(problem: ns.Problem) -> String {
  case problem {
    ns.WrongSpec(spec) -> "the record carries the wrong spec: " <> spec
    ns.GatewaysNeedNs2 ->
      "the record carries a gateway list under eyg/ns/1: the carriage ladder is an eyg/ns/2 field"
    ns.DomainNeedNs2 ->
      "the record carries a domain under eyg/ns/1: the domain field is an eyg/ns/2 field"
    ns.BadDomain(reason) -> "the record's domain is refused: " <> reason
    ns.DomainNotBound(reason) ->
      "the record's domain binding is refused: " <> reason
    ns.BadName(reason) -> "the record's name is refused: " <> reason
    ns.NameMismatch -> "the record is not evidence for the name queried"
    ns.SeqRegression ->
      "seq went backwards: a rollback against the last-seen record"
    ns.Fork -> "two different records at the same seq: a fork"
    ns.TokenFork(token) ->
      "the token "
      <> token
      <> " names a different CID than before: releases are append-only, and a changed mapping is a fork"
    ns.BrokenChain ->
      "the record does not chain onto its predecessor: prev does not name the predecessor's CID"
    ns.LatestUnknown(token) ->
      "latest names the token " <> token <> ", which the record does not carry"
    ns.NoReleases -> "the record carries no releases"
    ns.Expired -> "the record is expired"
    ns.KeyChangeWithoutCommitment ->
      "the signing key changed, but the previous record did not pre-commit to the successor through keys.next"
  }
}
