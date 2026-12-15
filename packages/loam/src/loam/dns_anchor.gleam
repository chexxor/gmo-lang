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

/// The TXT label an anchor publishes a name's pointer under
/// (spec/ns_format.md: `_eyg.<name>`).
pub fn query_name(name: String) -> String {
  "_eyg." <> name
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

/// Fetch a name's pointer over DoH, with the taxonomy above.
pub fn fetch_pointer(
  doh: origin.Origin,
  name: String,
) -> system.Effect(Result(anchor.Pointer, ns_errors.Class)) {
  use result <- system.then(system.fetch(pointer_request(doh, name)))
  case result {
    Error(_) -> system.Done(Error(ns_errors.Transient))
    Ok(response) ->
      case response.status {
        200 -> pointer_from_body(response.body) |> system.Done()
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
  use pointer <- system.then(fetch_pointer(doh, name))
  case pointer {
    Error(class) -> system.Done(Error(class))
    Ok(pointer) ->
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
  RawAnswer(rtype: Int, data: String)
}

type RawDoh {
  RawDoh(status: Int, answer: List(RawAnswer))
}

fn answer_decoder() {
  use rtype <- decode.field("type", decode.int)
  use data <- decode.field("data", decode.string)
  decode.success(RawAnswer(rtype: rtype, data: data))
}

fn doh_decoder() {
  use status <- decode.field("Status", decode.int)
  use answer <- decode.optional_field(
    "Answer",
    [],
    decode.list(answer_decoder()),
  )
  decode.success(RawDoh(status: status, answer: answer))
}

/// The body's verdict: the DNS Status decides Absent and Transient; a
/// NOERROR with a TXT answer decides between the pointer and Corrupt. An
/// undecodable document is Corrupt - the resolver answered, and what it
/// answered is not a DoH document; the next mirror is the fall-through.
fn pointer_from_body(
  body: BitArray,
) -> Result(anchor.Pointer, ns_errors.Class) {
  use raw <- result.try(
    json.parse_bits(body, doh_decoder())
    |> result.map_error(fn(_) { ns_errors.Corrupt }),
  )
  case raw.status {
    3 -> Error(ns_errors.Absent)
    0 ->
      case list.filter(raw.answer, fn(entry) { entry.rtype == txt_type }) {
        [] -> Error(ns_errors.Absent)
        [first, ..] ->
          pointer_from_txt(first.data)
          |> result.map_error(fn(_) { ns_errors.Corrupt })
      }
    _ -> Error(ns_errors.Transient)
  }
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
