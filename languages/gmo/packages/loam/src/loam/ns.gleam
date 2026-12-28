//// Signed namespace records: the types and the pure rules (M2 chunk a1).
////
//// A namespace record is what a name resolves to, signed by the publisher's
//// ed25519 key and anchored (git for local names, DNS for public ones). This
//// module holds the shape and the rules that can be checked without a codec,
//// a key or a clock the resolver does not trust: the schema, the name rules,
//// the transition rules that make rollback and fork visible, and the expiry
//// gate that applies to NEW lookups only.
////
//// The DAG-CBOR envelope and the ed25519 signature are chunk a2 (gated on
//// the gbor-as-loam-dependency question). The record CID - the hash of the
//// canonical bytes - is computed there and handed to `verify_transition`
//// here, so the chain rule stays pure.

import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import multiformats/cid/v1

/// The record spec. A record carrying any other spec is refused before any
/// other rule runs.
pub const spec: String = "eyg/ns/1"

/// The ns/2 spec string: the gateway + domain extension (spec/ns_format.md,
/// "The `eyg/ns/2` extension", drafted 2026-12-16, sign-off pending). An
/// ns/2 record carries `gateways` - the carriage ladder, required and
/// possibly empty - and `domain` optional until the domain tier exists.
/// The extension changes no frozen rule: chain, append-only tokens, signing
/// state, expiry and the raw-field signatures all carry over, and the first
/// ns/2 record of a name chains onto the last ns/1 record through `prev`.
pub const spec_ns2: String = "eyg/ns/2"

/// The signing-key state a record carries. `active` is the key that signed it,
/// `threshold` the number of signatures a record must carry, and `next` the
/// pre-commitment of the successor key: an unannounced key change is
/// detectable because the previous record committed to the successor first.
pub type Keys {
  Keys(active: String, threshold: Int, next: Option(String))
}

/// A release entry: the content CID the token names and the interface CIDs
/// this release accepts. The accepts list is a publisher claim about the
/// release - which interface blocks this release is compatible with.
pub type ReleaseEntry {
  ReleaseEntry(cid: v1.Cid, accepts: List(v1.Cid))
}

/// One signed namespace record.
///
/// `releases` maps a version token to a release entry. Releases are
/// append-only per token: a token's CID may never change, and accepts entries
/// may be added but never removed (order-insensitive superset). `latest` names
/// the token the record currently points at and must be one of the tokens
/// `releases` carries.
pub type Record {
  Record(
    spec: String,
    name: String,
    seq: Int,
    prev: Option(v1.Cid),
    issued: Int,
    expires: Option(Int),
    releases: Dict(String, ReleaseEntry),
    latest: String,
    keys: Keys,
    /// The carriage ladder (spec/ns_format.md, ns/2): an ordered list of
    /// gateway URLs, any origin serving CID-verified bytes. Required in
    /// ns/2 (may be empty); absent in ns/1, where it decodes empty. Never a
    /// discovery input - phase-2 carriage only (roadmap resolution 7).
    gateways: List(String),
    /// The domain this record binds to (spec/ns_format.md, ns/2 `domain`):
    /// the signed half of the bidirectional binding - DNS names the key and
    /// the record names the domain. Optional until the domain tier exists
    /// (decision 11a, option (a): one bump carries both fields); absent in
    /// ns/1, where carrying one is a confused record. The bidirectional
    /// proof lives in `loam/domain_binding.gleam`; its enforcement in the
    /// resolver is gated on the M1.5 grammar merge.
    domain: Option(String),
  )
}

/// Why a record was refused. These are the record-side causes; the resolver's
/// taxonomy (Transient / Absent / Unauthorized / Stale / Corrupt, chunk b)
/// classifies them where a lookup turns into a report.
pub type Problem {
  /// The record carries a spec other than `eyg/ns/1` or `eyg/ns/2`.
  WrongSpec(String)
  /// An `eyg/ns/1` record carries a gateway list: the carriage ladder is
  /// an ns/2 field, so a record claiming one under ns/1 is a confused
  /// record - publish it as ns/2.
  GatewaysNeedNs2
  /// An `eyg/ns/1` record carries a domain: the domain field is an ns/2
  /// field, so a record claiming one under ns/1 is a confused record -
  /// publish it as ns/2.
  DomainNeedNs2
  /// The domain field is malformed: not a DNS hostname in shape (empty,
  /// a path separator, '..', a scheme or port, a non-ASCII code point, or
  /// an empty label). The same family as `BadName` - a hostile shape, not a
  /// broken mirror.
  BadDomain(String)
  /// The bidirectional binding failed: the record names a domain, but that
  /// domain's anchor binding does not name this record and its live key.
  /// "A record claiming a domain it cannot be found at is not a valid
  /// record" (spec/ns_format.md, ns/2 `domain`) - an authority failure.
  /// Raised by `loam/domain_binding.check`; the resolver's wiring of it is
  /// gated on the M1.5 grammar merge (trigger: the first qualified/domain
  /// name reaching the parser).
  DomainNotBound(String)
  /// The name is empty, or carries a path separator or '..'.
  BadName(String)
  /// The record's name is not the name that was queried - the aliasing
  /// defence: a record is only evidence for the name it carries.
  NameMismatch
  /// `seq` went backwards: rollback against the last-seen record.
  SeqRegression
  /// A record sits at the same seq as the one before it but is not the same
  /// record: a fork. Same seq and same CID is a re-announcement, not a fork.
  Fork
  /// A token the old record carried now names a different CID: releases are
  /// append-only, so a changed mapping is a fork.
  TokenFork(String)
  /// The record does not chain onto the record it claims to follow.
  BrokenChain
  /// `latest` names a token the record does not carry.
  LatestUnknown(String)
  /// The record carries no releases at all.
  NoReleases
  /// The record is expired: an online lookup of a new CID hard-fails.
  /// Anything already pinned (lockfile, store, `#cid`) is not affected -
  /// expiry gates names, never bytes.
  Expired
  /// The signing key changed, but the previous record's `keys.next` did not
  /// pre-commit to the successor.
  KeyChangeWithoutCommitment
}

/// The name rules the record registry uses: no empty name, no path separator,
/// no '..'. A record for a name that could walk out of a directory is refused
/// before anything is written; the same rules hold for a signed record.
pub fn name_problem(name: String) -> Option(String) {
  let has_separator = string.contains(name, "/") || string.contains(name, "\\")
  let has_parent = string.contains(name, "..")
  case name, has_separator, has_parent {
    "", _, _ -> Some("a package name cannot be empty")
    _, True, _ ->
      Some("a package name cannot contain a path separator: " <> name)
    _, _, True -> Some("a package name cannot contain '..': " <> name)
    _, _, _ -> None
  }
}

/// Domain normalisation, the same rule the DNS track uses
/// (`dns_anchor.normalize_name`): DNS names are case-insensitive and the
/// root dot is noise, so lowercase and strip one trailing dot. A name
/// ending in several dots leaves a trailing dot behind, and the empty-label
/// check in `domain_problem` refuses it.
pub fn normalize_domain(domain: String) -> String {
  domain |> string.lowercase() |> string.remove_suffix(matching: ".")
}

/// The domain rules (spec/ns_format.md, ns/2 `domain`): a DNS hostname in
/// shape. After normalisation the domain must be non-empty, every code
/// point must be a lowercase letter, digit, hyphen or dot (the same
/// character gate as the DNS track's `is_dns_hostname` - a non-ASCII domain
/// is refused here too; the punycode dependency lands with the domain tier,
/// trigger: the first Unicode domain reaching the resolver - an escalation),
/// and no label may be empty (no leading dot, no '..', no trailing dot after
/// normalisation). No scheme, port or userinfo ever: a domain field is a
/// domain, not a URL - ':' and '@' are refused by the character gate.
pub fn domain_problem(domain: String) -> Option(String) {
  let normalized = normalize_domain(domain)
  case normalized {
    "" -> Some("a domain cannot be empty")
    _ ->
      case list.any(string.split(normalized, "."), fn(label) { label == "" }) {
        True -> Some("a domain cannot carry an empty label: " <> domain)
        False ->
          case is_hostname_shape(normalized) {
            True -> None
            False -> Some("a domain must be a DNS hostname: " <> domain)
          }
      }
  }
}

/// The DNS hostname shape, checked on code points: every code point a
/// lowercase letter, digit, hyphen or dot. Mirrors the DNS track's gate
/// (`dns_anchor.is_dns_hostname`); the two must not drift - if that gate
/// changes, this one changes with it (trigger: the first Unicode domain,
/// when the punycode escalation lands and both gates move together).
fn is_hostname_shape(name: String) -> Bool {
  list.all(string.to_utf_codepoints(name), fn(cp) {
    let value = string.utf_codepoint_to_int(cp)
    value >= 97
    && value <= 122
    || value >= 48
    && value <= 57
    || value == 45
    || value == 46
  })
}

/// The record's own shape, checked before any transition or lookup: the
/// spec (ns/1 or ns/2), the carriage ladder and the domain field against
/// their spec, the name rules, releases that exist, `latest` among them.
pub fn record_problem(record: Record) -> Option(Problem) {
  case record.spec {
    _ if record.spec != spec && record.spec != spec_ns2 ->
      Some(WrongSpec(record.spec))
    _ ->
      case record.gateways {
        // The carriage ladder is an ns/2 field: an ns/1 record carrying
        // one is a confused record - publish it as ns/2.
        [] -> domain_after_spec(record)
        _ ->
          case record.spec {
            _ if record.spec == spec -> Some(GatewaysNeedNs2)
            _ -> domain_after_spec(record)
          }
      }
  }
}

fn domain_after_spec(record: Record) -> Option(Problem) {
  case record.domain {
    // The domain field is an ns/2 field: an ns/1 record carrying one is a
    // confused record - publish it as ns/2.
    None -> shape_after_spec(record)
    Some(domain) ->
      case record.spec {
        _ if record.spec == spec -> Some(DomainNeedNs2)
        _ ->
          case domain_problem(domain) {
            Some(reason) -> Some(BadDomain(reason))
            None -> shape_after_spec(record)
          }
      }
  }
}

fn shape_after_spec(record: Record) -> Option(Problem) {
  case name_problem(record.name) {
    Some(reason) -> Some(BadName(reason))
    None ->
      case dict.is_empty(record.releases) {
        True -> Some(NoReleases)
        False ->
          case dict.get(record.releases, record.latest) {
            Error(Nil) -> Some(LatestUnknown(record.latest))
            Ok(_) -> None
          }
      }
  }
}

/// The aliasing defence in one line: a record is only evidence for the name
/// it carries. The resolver asks this before it believes anything else.
pub fn matches_name(record: Record, queried: String) -> Bool {
  record.name == queried
}

/// Expiry gates names, never bytes: at or past `expires`, an online lookup of
/// a new CID hard-fails. Records without `expires` never expire (local and
/// team anchors omit it); anything already pinned executes forever, with no
/// clock trust - so this is only ever called on the lookup path, never on the
/// pinned path.
pub fn expired(record: Record, now: Int) -> Bool {
  case record.expires {
    None -> False
    Some(until) -> now >= until
  }
}

/// The lookup gate: the taxonomable form of `expired` for chunk b's resolver.
pub fn lookup_gate(record: Record, now: Int) -> Result(Nil, Problem) {
  case expired(record, now) {
    True -> Error(Expired)
    False -> Ok(Nil)
  }
}

/// The record-level check the resolver runs on every record it is handed:
/// the shape (`record_problem`), the name against the queried name, and the
/// expiry gate at `now`. It takes a clock and `verify_transition` does not:
/// a transition is true whenever it was signed, and only the lookup path
/// trusts the time.
pub fn validate(
  record: Record,
  queried: String,
  now: Int,
) -> Result(Nil, Problem) {
  case record_problem(record) {
    Some(problem) -> Error(problem)
    None ->
      case matches_name(record, queried) {
        False -> Error(NameMismatch)
        True -> lookup_gate(record, now)
      }
  }
}

/// The first record of a name chains onto nothing: `prev` must be `None`.
pub fn verify_first(record: Record) -> Result(Nil, Problem) {
  case record_problem(record), record.prev {
    Some(problem), _ -> Error(problem)
    None, Some(_) -> Error(BrokenChain)
    None, None -> Ok(Nil)
  }
}

/// A record against the record it follows, and against the CIDs of both
/// records' canonical bytes (computed by the record module, chunk a2; passed
/// in here so the chain rule stays pure). The rules, each with a test:
///
/// - the same CID means the same record served again - a mirror, not a
///   transition, and it passes;
/// - the name must match the old record's: a record never changes its name;
/// - `seq` must move forward: a regression is rollback, and a repeat at the
///   same seq under a different CID is a fork;
/// - the token->CID mapping is append-only: a token the old record carried
///   may never change CID. New tokens may be added. Pruning is the roadmap's
///   own allowance ("old tokens may be pruned but never rewritten") and is
///   recorded here rather than decided here;
/// - `prev` must be the old record's CID - the chain binds every record to
///   exactly one predecessor;
/// - the signing key may only change to the successor the previous record
///   pre-committed to through `keys.next`.
///
/// The signature rules themselves (rotation signed by old AND new keys,
/// threshold signatures over the canonical bytes) are chunk a2.
pub fn verify_transition(
  old: Record,
  old_cid: v1.Cid,
  new: Record,
  new_cid: v1.Cid,
) -> Result(Nil, Problem) {
  case record_problem(new) {
    Some(problem) -> Error(problem)
    None ->
      case new_cid == old_cid {
        True -> Ok(Nil)
        False -> transition_rules(old, old_cid, new)
      }
  }
}

fn transition_rules(
  old: Record,
  old_cid: v1.Cid,
  new: Record,
) -> Result(Nil, Problem) {
  case old.name == new.name {
    False -> Error(NameMismatch)
    True ->
      case new.seq < old.seq {
        True -> Error(SeqRegression)
        False ->
          case new.seq == old.seq {
            True -> Error(Fork)
            False ->
              case token_mapping_held(old, new) {
                Some(token) -> Error(TokenFork(token))
                None ->
                  case new.prev == Some(old_cid) {
                    False -> Error(BrokenChain)
                    True -> key_commitment_held(old, new)
                  }
              }
          }
      }
  }
}

/// Every token the old record carried must still name the same CID in the new
/// one, and its accepts list must be a superset (order-insensitive). A token
/// that vanished is the roadmap's pruning allowance, not a fork; a token that
/// changed CID or lost accepts entries is.
fn token_mapping_held(old: Record, new: Record) -> Option(String) {
  check_tokens(dict.to_list(old.releases), new.releases)
}

fn check_tokens(
  entries: List(#(String, ReleaseEntry)),
  releases: Dict(String, ReleaseEntry),
) -> Option(String) {
  case entries {
    [] -> None
    [#(token, old_entry), ..rest] ->
      case dict.get(releases, token) {
        Error(Nil) -> check_tokens(rest, releases)
        Ok(new_entry) ->
          case
            old_entry.cid == new_entry.cid
            && accepts_superset(old_entry.accepts, new_entry.accepts)
          {
            True -> check_tokens(rest, releases)
            False -> Some(token)
          }
      }
  }
}

/// Check that `old` is a subset of `new` (order-insensitive).
fn accepts_superset(old: List(v1.Cid), new: List(v1.Cid)) -> Bool {
  list.all(old, fn(cid) { list.contains(new, cid) })
}

/// The pure part of the key lifecycle: when the active key changes, the
/// previous record must have pre-committed to the successor through
/// `keys.next`, so an unannounced key change is detectable. The signatures
/// that prove a rotation are chunk a2.
fn key_commitment_held(old: Record, new: Record) -> Result(Nil, Problem) {
  case old.keys.active == new.keys.active {
    True -> Ok(Nil)
    False ->
      case old.keys.next == Some(new.keys.active) {
        True -> Ok(Nil)
        False -> Error(KeyChangeWithoutCommitment)
      }
  }
}
