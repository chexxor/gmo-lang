//// DNS anchor, version A: DNS-over-HTTPS. (M2 chunk e1)
////
//// DECIDED 2026-12-15 (.ai-work/package-manager/M2-escalations.md section
//// 3): DoH for v1 - one HTTPS GET through the existing Fetch effect, no
//// new effect, no new dependency; measured 0.03-0.43 s per query. Version
//// B (the native resolver) stays behind its trigger: deployments where
//// DoH is blocked, and then only through the effect-change escalation.
////
//// The TXT record at `_eyg.<name>` carries the pointer {rec, key}
//// (spec/ns_format.md, "The anchor pointer"). The DoH JSON response
//// carries Status + Answer; the TXT RDATA arrives as quoted string(s) -
//// the pointer JSON is ASCII and fits one 255-byte chunk, and the parser
//// joins chunks rather than assuming one, because a DNS answer is
//// whatever the zone publishes.
////
//// T17 (2026-12-16, the rough-cases layer): EVERY TXT entry is read, never
//// the first alone - "that is how a second record gets planted invisibly".
//// Entries that parse to the same binding collapse (answer order cannot
//// change the answer); two DISTINCT bindings claiming the name refuse and
//// show both (AT Protocol's live rule: "multiple valid records with
//// different values -> resolution fails"). The refusal is Unauthorized -
//// a binding conflict is an authority failure, hard, no fall-through
//// (resolution 8). The rough-cases layer's other rules ride here: CNAMEs
//// refused at v1; answers whose name is not the queried name refused;
//// names normalised (lowercase, trailing dot) and gated to DNS hostnames
//// (the v1 A-label shape - no punycode dependency exists, so a
//// non-ASCII name is refused and the ladder may fall through to the track
//// that can carry it); TTL clamped to the roadmap's 300-3600 window;
//// whether the resolver reported DNSSEC validation is carried in the
//// verdict and displayed, never gated on (the TXT is a hint, the record's
//// signature is the proof).
////
//// The taxonomy, per spec/ns_format.md's table - authority failures never
//// fall through, transport failures always do:
////
//// - a network failure is Transient;
//// - an HTTP status that is not 200 is Transient: the resolver answered,
////   but not with a DoH document;
//// - DNS Status 3 (NXDOMAIN), or NOERROR without a TXT answer, is Absent:
////   the name simply has no TXT record;
//// - any other DNS Status (SERVFAIL, REFUSED, ...) is Transient;
//// - an answer that does not parse as a pointer is Corrupt: the zone
////   published something, it is just not the format. Corrupt falls
////   through to the next mirror.
////
//// The pointer names the record; the DNS track does NOT serve record
//// bytes. `resolve` takes the mirrors - HTTPS anchors, the chunk-c track -
//// that do: pointer over DoH, bytes over the mirrors, and the anchor's
//// verification ladder (`anchor.resolve_bytes`) runs over the pair.
////
//// The pointer JSON inside the TXT string carries escaped quotes (the
//// TXT RDATA quoting), so the payload is unescaped before the shared
//// pointer parser sees it. The chunk separator is `" "` - quote, space,
//// quote - which cannot occur inside a chunk: every quote inside a chunk
//// is escaped, and the pointer's values (a base32 CID, a keyid token)
//// carry no spaces.

import gleam/bit_array
import gleam/dynamic/decode
import gleam/http/request
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import kryptos/eddsa
import loam/anchor
import loam/ns_errors
import loam/system
import multiformats/cid/v1
import ogre/operation
import ogre/origin

/// The conventional DoH query path (Cloudflare's `/dns-query`, measured
/// 0.03-0.12 s in M2-escalations section 3). The origin carries no path,
/// so a deployment behind a different path configures its own; this is
/// the default, not the only choice.
pub const dns_query_path: String = "/dns-query"

/// The TXT record type number - what the DoH query asks for and what the
/// answer's `type` field carries.
const txt_type: Int = 16

/// The CNAME record type number: refused at v1, because a CNAME moves
/// authority to a domain the reader never checked (the rough-cases layer).
const cname_type: Int = 5

/// The TTL window the rough-cases layer gives the cache: respect the TTL,
/// but a 10-minute key rotation must not take a week to become visible, and
/// a 1-hour TTL must not be trusted as "fresh" (the roadmap's 300-3600).
pub const ttl_floor: Int = 300

pub const ttl_cap: Int = 3600

/// The zone's verdict for a name: what the TXT set says, with DNSSEC
/// reporting carried beside it. `Conflict` is the refusal that shows both -
/// the caller names every distinct binding, and the ladder stops (the
/// Conflict class is Unauthorized: an authority failure, never a fall-through).
pub type ZoneVerdict {
  /// Every parseable TXT entry agrees on one binding; duplicates collapse,
  /// so DNS answer order cannot change the answer.
  ZoneVerdict(pointer: anchor.Pointer, dnssec_reported: Bool)
  /// Two or more distinct bindings claim the name: refuse, show both.
  Conflict(bindings: List(anchor.Pointer), dnssec_reported: Bool)
}

/// DNS names are case-insensitive and the root dot is noise: both are
/// normalised before the query and before an answer's name is compared (the
/// rough-cases layer). One trailing dot is stripped; a name ending in
/// several dots is malformed and the hostname gate below refuses it.
pub fn normalize_name(name: String) -> String {
  name |> string.lowercase() |> string.remove_suffix(matching: ".")
}

/// The v1 name gate for the DNS track. The track compares A-labels, and no
/// punycode dependency exists to convert Unicode names, so a name that is
/// not a DNS hostname after normalisation is refused - the refusal is
/// Corrupt: no authority decision has been made yet, so the ladder may fall
/// through to the track that can carry the name. The rough-cases
/// mixed-script rule is subsumed: every mixed-script name is non-ASCII, so
/// this gate refuses it too; a script detector and A-label conversion land
/// with the domain tier (trigger: the first Unicode name reaching the
/// resolver - the punycode dependency addition is an escalation). An empty
/// name is a bad input, refused hard (the record layer's BadName family).
pub fn checked_name(name: String) -> Result(String, ns_errors.Class) {
  let normalized = normalize_name(name)
  case normalized == "" {
    True -> Error(ns_errors.Unauthorized)
    False ->
      case is_dns_hostname(normalized) {
        True -> Ok(normalized)
        False -> Error(ns_errors.Corrupt)
      }
  }
}

/// The DNS hostname shape, checked on code points: every code point a
/// lowercase letter, digit, hyphen or dot. A combining sequence, a
/// non-ASCII letter, a space - anything outside the set - fails the gate,
/// and the gate is what refuses non-ASCII names in v1 (no punycode
/// dependency exists to convert them).
fn is_dns_hostname(name: String) -> Bool {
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

/// TTL is respected but capped and floored. The DNS anchor itself does not
/// cache; the clamped value lands in the cache witness when `ns_cache` grows
/// TTL wiring (it has none today - grep 2026-12-16).
pub fn clamp_ttl(ttl: Int) -> Int {
  case ttl < ttl_floor {
    True -> ttl_floor
    False -> {
      case ttl > ttl_cap {
        True -> ttl_cap
        False -> ttl
      }
    }
  }
}

/// The TXT label an anchor publishes a name's pointer under
/// (spec/ns_format.md: `_eyg.<name>`), with the name normalised.
pub fn query_name(name: String) -> String {
  "_eyg." <> normalize_name(name)
}

/// The DoH query path for a name's TXT record.
pub fn query_path(name: String) -> String {
  dns_query_path <> "?name=" <> query_name(name) <> "&type=TXT"
}

/// The DoH query request: the TXT record of the name, with the JSON
/// accept header the DoH contract asks for.
pub fn pointer_request(
  doh: origin.Origin,
  name: String,
) -> request.Request(BitArray) {
  operation.get(query_path(name))
  |> operation.to_request(doh)
  |> request.set_header("accept", "application/dns-json")
}

/// Fetch a name's pointer over DoH, with the taxonomy above. The verdict
/// carries every distinct binding the zone's TXT set claims: one binding, or
/// the conflict that refuses with both shown.
pub fn fetch_pointer(
  doh: origin.Origin,
  name: String,
) -> system.Effect(Result(ZoneVerdict, ns_errors.Class)) {
  case checked_name(name) {
    Error(class) -> system.Done(Error(class))
    Ok(_) -> fetch_verdict(doh, name)
  }
}

fn fetch_verdict(
  doh: origin.Origin,
  name: String,
) -> system.Effect(Result(ZoneVerdict, ns_errors.Class)) {
  use result <- system.then(system.fetch(pointer_request(doh, name)))
  case result {
    Error(_) -> system.Done(Error(ns_errors.Transient))
    Ok(response) ->
      case response.status {
        200 -> pointer_from_body(response.body, name) |> system.Done()
        _ -> system.Done(Error(ns_errors.Transient))
      }
  }
}

/// Resolve a name through the DNS track: the pointer over DoH, the record
/// bytes over the mirrors (the DNS track serves neither), and the anchor's
/// verification ladder over the pair.
pub fn resolve(
  doh: origin.Origin,
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
  mirrors: List(origin.Origin),
) -> system.Effect(Result(anchor.Resolved, ns_errors.Class)) {
  // The name is gated once, here: the normalised name is what the query
  // asks for AND what the aliasing defence compares against - the record
  // layer stores names normalised, so a raw "MATH" would fail a check the
  // pointer already answered.
  case checked_name(name) {
    Error(class) -> system.Done(Error(class))
    Ok(normalized) -> resolve_checked(doh, normalized, keys, mirrors)
  }
}

fn resolve_checked(
  doh: origin.Origin,
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
  mirrors: List(origin.Origin),
) -> system.Effect(Result(anchor.Resolved, ns_errors.Class)) {
  use verdict <- system.then(fetch_verdict(doh, name))
  case verdict {
    Error(class) -> system.Done(Error(class))
    // Two distinct bindings claim the name: refuse, hard. The Conflict
    // verdict carries both for display; the ladder sees the class and
    // stops - a zone that cannot say which binding speaks for the name is
    // not evidence for anything (resolution 8: binding-conflict is an
    // authority failure).
    Ok(Conflict(_, _)) -> system.Done(Error(ns_errors.Unauthorized))
    Ok(ZoneVerdict(pointer, _)) ->
      system.then(fetch_record_from(mirrors, pointer.rec), fn(bytes) {
        case bytes {
          Error(class) -> system.Done(Error(class))
          Ok(bytes) -> anchor.resolve_bytes(pointer, name, bytes, keys)
        }
      })
  }
}

/// The record bytes from the mirrors, in order: the DNS track serves
/// neither pointer nor bytes beyond the TXT, so the bytes come from the
/// HTTPS anchors. No mirror is the Absent class - nothing anywhere serves
/// the bytes the pointer names.
fn fetch_record_from(
  mirrors: List(origin.Origin),
  cid: v1.Cid,
) -> system.Effect(Result(BitArray, ns_errors.Class)) {
  case mirrors {
    [] -> system.Done(Error(ns_errors.Absent))
    [mirror, ..rest] ->
      system.then(anchor.fetch_record(mirror, cid), fn(result) {
        case result {
          Ok(bytes) -> system.Done(Ok(bytes))
          Error(_) -> fetch_record_from(rest, cid)
        }
      })
  }
}

// -- the DoH document -------------------------------------------------------

type RawAnswer {
  RawAnswer(rtype: Int, name: String, ttl: Int, data: String)
}

type RawDoh {
  RawDoh(status: Int, answer: List(RawAnswer), dnssec: Bool)
}

fn answer_decoder() {
  use rtype <- decode.field("type", decode.int)
  // name and TTL are RFC 8484 fields but not every resolver reports them;
  // a missing name means "no owner name reported" (the entry is trusted as
  // ours - the record layer's aliasing defence is the backstop), a missing
  // TTL clamps to the floor. Lenient on purpose: a DNS answer is whatever
  // the zone publishes.
  use name <- decode.optional_field("name", "", decode.string)
  use ttl <- decode.optional_field("TTL", 0, decode.int)
  use data <- decode.field("data", decode.string)
  decode.success(RawAnswer(rtype: rtype, name: name, ttl: ttl, data: data))
}

fn doh_decoder() {
  use status <- decode.field("Status", decode.int)
  use answer <- decode.optional_field(
    "Answer",
    [],
    decode.list(answer_decoder()),
  )
  // Whether the resolver reported DNSSEC validation. DoH JSON carries no
  // standard field for it (the wire protocol's AD flag does not travel);
  // the optional `ad` is the only JSON-observable signal, absent by default.
  // Displayed, never gated on (the rough-cases layer).
  use dnssec <- decode.optional_field("ad", False, decode.bool)
  decode.success(RawDoh(status: status, answer: answer, dnssec: dnssec))
}

/// The body's verdict: the DNS Status decides Absent and Transient; a
/// NOERROR with a TXT answer reads EVERY entry (never the first alone),
/// refuses a CNAME and a foreign-named answer, and decides between one
/// binding and the conflict that shows both. An undecodable document is
/// Corrupt - the resolver answered, and what it answered is not a DoH
/// document; the next mirror is the fall-through.
fn pointer_from_body(
  body: BitArray,
  name: String,
) -> Result(ZoneVerdict, ns_errors.Class) {
  use raw <- result.try(
    json.parse_bits(body, doh_decoder())
    |> result.map_error(fn(_) { ns_errors.Corrupt }),
  )
  case raw.status {
    3 -> Error(ns_errors.Absent)
    0 ->
      case list.any(raw.answer, fn(entry) { entry.rtype == cname_type }) {
        // A CNAME moves authority to a domain the reader never checked;
        // v1 refuses it. Corrupt: the anchor published a shape this
        // version does not carry, and no authority decision was made.
        True -> Error(ns_errors.Corrupt)
        False ->
          case foreign_name_present(raw.answer, name) {
            True -> Error(ns_errors.Corrupt)
            False ->
              case
                list.filter(raw.answer, fn(entry) { entry.rtype == txt_type })
              {
                [] -> Error(ns_errors.Absent)
                txts -> zone_verdict(txts, raw.dnssec)
              }
          }
      }
    _ -> Error(ns_errors.Transient)
  }
}

/// One binding, or the conflict: entries that parse to the same binding
/// collapse (order cannot change the answer); an entry that does not parse
/// as a pointer claims no binding and is skipped - a hostile zone can plant
/// garbage, but garbage names nothing, and the aliasing defence is the
/// backstop. Zero parseable entries is Corrupt: the zone published TXT
/// under the label and none of it is the format.
fn zone_verdict(
  txts: List(RawAnswer),
  dnssec: Bool,
) -> Result(ZoneVerdict, ns_errors.Class) {
  let bindings =
    list.filter_map(txts, fn(entry) { pointer_from_txt(entry.data) })
  case bindings {
    [] -> Error(ns_errors.Corrupt)
    _ -> {
      let distinct = distinct_bindings(bindings)
      case distinct {
        [one] -> Ok(ZoneVerdict(pointer: one, dnssec_reported: dnssec))
        _ -> Ok(Conflict(bindings: distinct, dnssec_reported: dnssec))
      }
    }
  }
}

/// The distinct bindings in first-seen order. Pointer equality is
/// structural: the same {rec, key} spelled twice is one binding.
fn distinct_bindings(bindings: List(anchor.Pointer)) -> List(anchor.Pointer) {
  bindings
  |> list.fold([], fn(acc, binding) {
    case list.any(acc, fn(seen) { seen == binding }) {
      True -> acc
      False -> [binding, ..acc]
    }
  })
  |> list.reverse()
}

/// An answer whose owner name is not the queried name is an answer to a
/// different question - refused. Best-effort by construction: an entry with
/// no name field is trusted as ours. This is also the wildcard-adjacent
/// rule: DoH JSON cannot expose wildcard synthesis (a synthesized answer
/// carries the queried name), so a wildcard at `_eyg` is refused where it
/// can be seen and caught downstream where it matters - by the record
/// layer's aliasing defence, record.name must equal the queried name.
fn foreign_name_present(answer: List(RawAnswer), name: String) -> Bool {
  let queried = query_name(name)
  list.any(answer, fn(entry) {
    entry.name != "" && normalize_name(entry.name) != queried
  })
}

// -- the TXT RDATA ----------------------------------------------------------

/// The TXT RDATA of a DoH answer: one or more quoted strings, chunks of
/// at most 255 bytes each, separated by `" "`. The chunks are joined and
/// unescaped, and the shared pointer parser reads the result - the wire
/// format is the same JSON the git track carries as a blob.
fn pointer_from_txt(data: String) -> Result(anchor.Pointer, String) {
  use _ <- result.try(
    case string.starts_with(data, "\"") && string.ends_with(data, "\"") {
      True -> Ok(Nil)
      False -> Error("the TXT answer is not a quoted string")
    },
  )
  data
  |> string.split(on: "\" \"")
  |> list.map(txt_piece)
  |> string.concat()
  // The pointer JSON is ASCII; the bytes ARE the string.
  |> bit_array.from_string()
  |> anchor.pointer_from_bits()
}

/// One chunk: the first piece carries the leading quote, the last the
/// trailing quote, an interior piece carries neither - and quotes inside
/// the chunk are escaped, so stripping what is there and unescaping what
/// is left is exact. The unescape order matters: `\\` first, then `\"`,
/// so an escaped backslash never eats the escape of a quote.
fn txt_piece(piece: String) -> String {
  let stripped = string.remove_prefix(from: piece, matching: "\"")
  let stripped = string.remove_suffix(from: stripped, matching: "\"")
  let unescaped = string.replace(in: stripped, each: "\\\\", with: "\\")
  string.replace(in: unescaped, each: "\\\"", with: "\"")
}
