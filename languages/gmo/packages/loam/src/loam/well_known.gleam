//// The well-known anchor track: `/.well-known/eyg/` files on a plain
//// static host. (T15, goal mxqo8w4m-t3rqqt, 2026-12-16.)
////
//// The only anchor a plain static host can serve: it changes the anchor
//// from "must know how to edit TXT" to "upload a file". Two files per
//// name, under the well-known prefix:
////
//// - `/.well-known/eyg/<name>` - the binding document: the frozen pointer
////   JSON {rec, key}. The pointer's FIELDS are spec's (spec/ns_format.md,
////   "The anchor pointer"); the URL conventions are this module's, exactly
////   as `/_eyg/<name>` is the git track's and `_eyg.<name>` is the DNS
////   track's.
//// - `/.well-known/eyg/records/<cid>` - the record bytes themselves.
////
//// The pointer/record split is the DNS track's size rule kept: the TXT
//// carries the small binding (its 255-octet cap), HTTP carries the record
//// with its release map. The pointer format does NOT change for this
//// track - `spec/ns_format.md` ("What `eyg/ns/2` does not add") keeps the
//// pointer frozen, and the anchor-kind work rides `spec/lock_format.md`.
////
//// The rough-cases layer's rules (response 9 chunk 2, 2026-12-16), and
//// where each lands:
////
//// - JSON content-type required, no sniffing: a document without
////   `application/json` is refused Corrupt - the host answered, and what
////   it answered is not the format. The CNAME precedent classifies it: a
////   shape this version does not carry falls through to the next mirror.
//// - 64 KB hard cap BEFORE parsing: a body over the cap is Corrupt without
////   the parser ever seeing it.
//// - redirects: loam's Fetch has no redirect handling (the status passes
////   through), so this module walks the chain itself - at most 3 hops,
////   every hop https (a downgrade is refused), every hop within the same
////   registrable domain as the anchor. A hop over the budget, to another
////   domain, to http, or without a usable Location is Corrupt - the
////   binding moved somewhere this track will not vouch for.
//// - a 401 challenge is visible to the caller and is a normal failure
////   here: every non-200, non-redirect, non-404 status is Transient.
//// - cache discipline (Matrix's): 24 h default when Cache-Control is
////   absent, 48 h hard maximum, errors cached up to an hour with
////   exponential backoff. The cache holds the POINTER - the hint - never
////   the record bytes: the record is evidence, verified on every arrival
////   by its CID (roadmap resolution 7's rule, applied to carriage).
////
//// The taxonomy, unchanged from the other tracks: authority failures never
//// fall through; transport failures always do. A name that could walk out
//// of the URL path is a security event (Unauthorized), not a transport
//// failure.
////
//// The registrable-domain check compares the last two labels of each
//// hostname. That over-approximates for multi-label public suffixes
//// (`example.co.uk` and `evil.co.uk` share the last two labels); the fix
//// is a public-suffix-list dependency, which is an escalation, and its
//// trigger is the first multi-label public suffix in the wild. v1 ships
//// the two-label rule and says so.

import filepath
import gleam/bit_array
import gleam/dynamic/decode
import gleam/http
import gleam/http/request
import gleam/http/response
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import kryptos/eddsa
import loam/anchor
import loam/ns
import loam/ns_errors
import loam/os
import loam/system
import multiformats/cid/v1
import ogre/operation
import ogre/origin

/// The well-known prefix this track serves under (RFC 8615's registry,
/// extended per-name: the convention is this module's, not the spec's).
pub const well_known_path: String = "/.well-known/eyg"

/// The 64 KB hard cap, enforced BEFORE parsing (the rough-cases layer).
pub const max_document_bytes: Int = 65_536

/// The redirect budget: at most 3 hops, all within the same registrable
/// domain, all https.
pub const max_redirect_hops: Int = 3

/// The cache discipline: 24 h default when Cache-Control is absent, 48 h
/// hard maximum, errors cached up to an hour, exponential backoff.
pub const default_ttl: Int = 86_400

pub const max_ttl: Int = 172_800

pub const error_ttl: Int = 3600

pub const backoff_base_seconds: Int = 60

/// The path the binding document for a name lives at.
pub fn pointer_path(name: String) -> String {
  well_known_path <> "/" <> name
}

/// The path a record's bytes live at.
pub fn record_path(cid: v1.Cid) -> String {
  well_known_path <> "/records/" <> v1.to_string(cid)
}

/// The path a public key is served at: the key transport of the resolve
/// ceremony. A subscriber who was told a fingerprint fetches the key here
/// and checks the hash before trusting anything the wire says - the key
/// travels, the fingerprint decides.
pub fn key_path(key_id: String) -> String {
  well_known_path <> "/keys/" <> key_id
}

/// The path a module's bytes are served at: the latest release's module,
/// fetched by CID on first contact so a resolved name is usable offline.
pub fn module_path(cid: v1.Cid) -> String {
  well_known_path <> "/modules/" <> v1.to_string(cid)
}

/// The registrable domain of a hostname: its last two labels. A hostname
/// with fewer than two labels is its own domain. The two-label rule
/// over-approximates for multi-label public suffixes (the module header
/// names the trigger that earns the fix).
pub fn registrable_domain(host: String) -> String {
  host
  |> string.split(".")
  |> list.reverse()
  |> list.take(2)
  |> list.reverse()
  |> string.join(".")
}

// ---------------------------------------------------------------------------
// the fetch: one walker, two documents
// ---------------------------------------------------------------------------

/// A fetch target: an origin, a path, and the query the Location carried
/// (a redirect's query rides along; a pointer's never has one).
type Target {
  Target(origin: origin.Origin, path: String, query: Option(String))
}

/// What a fetched document must pass before its bytes leave the module.
type Checks {
  /// The binding document: JSON content-type required (no sniffing), 64 KB
  /// cap before parsing.
  Binding
  /// The record bytes: CID-verified on arrival by the verification ladder,
  /// so no content-type or cap rule is re-decided here.
  Record
}

/// Fetch a name's binding document. The taxonomy: a network failure is
/// Transient; 404 is Absent; every other non-200, non-redirect answer is
/// Transient (a 401 challenge included - visible to the caller, a normal
/// failure offline); a document that fails the content-type or cap rule,
/// or a redirect chain the rules refuse, is Corrupt.
pub fn fetch_pointer(
  anchor: origin.Origin,
  name: String,
) -> system.Effect(Result(anchor.Pointer, ns_errors.Class)) {
  use answer <- system.then(fetch_pointer_answer(anchor, name))
  case answer {
    #(pointer, _) -> system.Done(pointer)
  }
}

/// Fetch a record's bytes at the well-known record path. The bytes are NOT
/// verified here - verification is `resolve`'s job, once the pointer and
/// the bytes are both in hand.
pub fn fetch_record(
  anchor: origin.Origin,
  cid: v1.Cid,
) -> system.Effect(Result(BitArray, ns_errors.Class)) {
  use walked <- system.then(walk(
    Target(anchor, record_path(cid), None),
    0,
    Record,
  ))
  case walked {
    Error(class) -> system.Done(Error(class))
    Ok(resp) -> system.Done(Ok(resp.body))
  }
}

/// Resolve a name at a well-known anchor: the binding document, the record
/// bytes, and the anchor's verification ladder over the pair - the same
/// ladder the git and DNS tracks run, because the bytes are the bytes.
pub fn resolve(
  anchor: origin.Origin,
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
) -> system.Effect(Result(anchor.Resolved, ns_errors.Class)) {
  use fetched <- system.then(fetch_pointer(anchor, name))
  case fetched {
    Error(class) -> system.Done(Error(class))
    Ok(pointer) ->
      system.then(fetch_record(anchor, pointer.rec), fn(bytes) {
        case bytes {
          Error(class) -> system.Done(Error(class))
          Ok(bytes) -> anchor.resolve_bytes(pointer, name, bytes, keys)
        }
      })
  }
}

/// The pointer fetch, measured: the pointer AND the TTL the answer's
/// Cache-Control earns. The error path carries no TTL - errors cache by
/// backoff, not by freshness.
fn fetch_pointer_answer(
  anchor: origin.Origin,
  name: String,
) -> system.Effect(#(Result(anchor.Pointer, ns_errors.Class), Int)) {
  case ns.name_problem(name) {
    // A name that could walk out of the URL path is a security event, not
    // a transport failure (the record layer's BadName family).
    Some(_) -> system.Done(#(Error(ns_errors.Unauthorized), 0))
    None -> {
      use walked <- system.then(walk(
        Target(anchor, pointer_path(name), None),
        0,
        Binding,
      ))
      case walked {
        Error(class) -> system.Done(#(Error(class), 0))
        Ok(resp) ->
          case anchor.pointer_from_bits(resp.body) {
            Error(_) -> system.Done(#(Error(ns_errors.Corrupt), 0))
            Ok(pointer) ->
              system.Done(#(Ok(pointer), document_ttl(resp.headers)))
          }
      }
    }
  }
}

/// The walker: GET the target, classify the status, apply the document
/// rules to a 200, and walk redirects within the budget.
fn walk(
  target: Target,
  hops: Int,
  checks: Checks,
) -> system.Effect(Result(response.Response(BitArray), ns_errors.Class)) {
  let Target(anchor, path, query) = target
  let req =
    operation.get(path)
    |> operation.to_request(anchor)
    |> request_with_accept(checks)
  let req = case query {
    Some(query) -> request.Request(..req, query: Some(query))
    None -> req
  }
  use fetched <- system.then(system.fetch(req))
  case fetched {
    Error(_) -> system.Done(Error(ns_errors.Transient))
    Ok(resp) ->
      case resp.status {
        200 ->
          case document_ok(resp, checks) {
            Error(class) -> system.Done(Error(class))
            Ok(Nil) -> system.Done(Ok(resp))
          }
        301 -> follow(resp, anchor, hops, checks)
        302 -> follow(resp, anchor, hops, checks)
        303 -> follow(resp, anchor, hops, checks)
        307 -> follow(resp, anchor, hops, checks)
        308 -> follow(resp, anchor, hops, checks)
        404 -> system.Done(Error(ns_errors.Absent))
        _ -> system.Done(Error(ns_errors.Transient))
      }
  }
}

/// The binding fetch asks for JSON; the record bytes are CBOR evidence and
/// ask for nothing.
fn request_with_accept(
  req: request.Request(BitArray),
  checks: Checks,
) -> request.Request(BitArray) {
  case checks {
    Binding -> request.set_header(req, "accept", "application/json")
    Record -> req
  }
}

/// The rules a 200 answer must pass: for the binding, the JSON
/// content-type (no sniffing - a missing or foreign type is refused, not
/// guessed at) and the 64 KB cap before parsing. The record bytes pass.
fn document_ok(
  resp: response.Response(BitArray),
  checks: Checks,
) -> Result(Nil, ns_errors.Class) {
  case checks {
    Record -> Ok(Nil)
    Binding ->
      case content_type_is_json(resp) {
        False -> Error(ns_errors.Corrupt)
        True ->
          case bit_array.byte_size(resp.body) > max_document_bytes {
            True -> Error(ns_errors.Corrupt)
            False -> Ok(Nil)
          }
      }
  }
}

/// The media type before any `;` parameter, case-insensitive:
/// `application/json; charset=utf-8` is JSON; `text/plain` is not; a
/// missing header is not.
fn content_type_is_json(resp: response.Response(BitArray)) -> Bool {
  case response.get_header(resp, "content-type") {
    Error(Nil) -> False
    Ok(value) ->
      case list.first(string.split(value, ";")) {
        Error(Nil) -> False
        Ok(media) -> string.lowercase(string.trim(media)) == "application/json"
      }
  }
}

/// One redirect hop: the budget, the Location header, and the target's
/// rules. Every violation is Corrupt - the anchor published a shape this
/// track does not carry (the CNAME precedent), and the ladder may fall
/// through to the mirror that does.
fn follow(
  resp: response.Response(BitArray),
  from: origin.Origin,
  hops: Int,
  checks: Checks,
) -> system.Effect(Result(response.Response(BitArray), ns_errors.Class)) {
  case hops >= max_redirect_hops {
    True -> system.Done(Error(ns_errors.Corrupt))
    False ->
      case response.get_header(resp, "location") {
        Error(Nil) -> system.Done(Error(ns_errors.Corrupt))
        Ok(location) ->
          case redirect_target(from, location) {
            Error(Nil) -> system.Done(Error(ns_errors.Corrupt))
            Ok(#(target, path, query)) ->
              walk(
                Target(origin: target, path: path, query: query),
                hops + 1,
                checks,
              )
          }
      }
  }
}

/// The target of a Location header: https, a usable host, the anchor's
/// registrable domain, no userinfo. An absolute-path Location ("/...")
/// resolves against the anchor - a static host's common shape; a
/// protocol-relative ("//host") or relative Location is refused, so the
/// target is always a full origin plus a path.
fn redirect_target(
  from: origin.Origin,
  location: String,
) -> Result(#(origin.Origin, String, Option(String)), Nil) {
  case
    string.starts_with(location, "/") && !string.starts_with(location, "//")
  {
    True -> Ok(#(from, location, None))
    False ->
      case uri.parse(location) {
        Error(Nil) -> Error(Nil)
        Ok(uri.Uri(
          scheme: Some(scheme),
          userinfo: None,
          host: Some(host),
          port: port,
          path: path,
          query: query,
          fragment: _,
        )) ->
          case string.lowercase(scheme) == "https" {
            False -> Error(Nil)
            True ->
              case registrable_domain(host) == registrable_domain(from.host) {
                False -> Error(Nil)
                True ->
                  Ok(#(
                    origin.Origin(scheme: http.Https, host: host, port: port),
                    case path {
                      "" -> "/"
                      _ -> path
                    },
                    query,
                  ))
              }
          }
        Ok(_) -> Error(Nil)
      }
  }
}

// ---------------------------------------------------------------------------
// the cache discipline: freshness for the hint, backoff for the failure
// ---------------------------------------------------------------------------

/// The TTL a binding answer earns: its `Cache-Control: max-age` when it
/// carries one, the 24 h default when it does not, clamped to the 48 h hard
/// maximum. `s-maxage` and other directives are not honoured - v1 reads
/// one directive and says so.
pub fn document_ttl(headers: List(#(String, String))) -> Int {
  case max_age_seconds(headers) {
    Some(age) -> clamp_ttl(age)
    None -> clamp_ttl(default_ttl)
  }
}

/// The TTL clamp: never negative, never over the hard maximum.
pub fn clamp_ttl(ttl: Int) -> Int {
  case ttl < 0 {
    True -> 0
    False -> {
      case ttl > max_ttl {
        True -> max_ttl
        False -> ttl
      }
    }
  }
}

/// The backoff for a failed fetch: `60 * 2^attempt` seconds, capped at the
/// hour. The cap is what "errors cached up to an hour" means here - an
/// error entry never suppresses a retry for longer.
pub fn backoff_seconds(attempt: Int) -> Int {
  let step = case attempt < 0 {
    True -> 0
    False -> {
      case attempt > 6 {
        True -> 6
        False -> attempt
      }
    }
  }
  let value = backoff_base_seconds * two_to(step)
  case value > error_ttl {
    True -> error_ttl
    False -> value
  }
}

/// 2^step for the clamped step (0..6): integer doubling, no float round-trip
/// (`int.power` is float-exponent and answers Result(Float, Nil)).
fn two_to(step: Int) -> Int {
  case step {
    0 -> 1
    _ -> 2 * two_to(step - 1)
  }
}

fn max_age_seconds(headers: List(#(String, String))) -> Option(Int) {
  case list.key_find(headers, "cache-control") {
    Error(Nil) -> None
    Ok(value) ->
      value
      |> string.split(",")
      |> list.filter_map(parse_max_age)
      |> list.first()
      |> option_from()
  }
}

fn parse_max_age(directive: String) -> Result(Int, Nil) {
  let directive = string.lowercase(string.trim(directive))
  case string.starts_with(directive, "max-age=") {
    False -> Error(Nil)
    True ->
      case
        int.parse(
          string.trim(string.slice(directive, 8, string.length(directive))),
        )
      {
        Error(_) -> Error(Nil)
        Ok(age) -> Ok(age)
      }
  }
}

/// The Result-to-Option bridge this stdlib spells by hand: `list.first`
/// and the parsers here answer with Results, the cache answers with
/// Options.
fn option_from(result: Result(a, Nil)) -> Option(a) {
  case result {
    Ok(value) -> Some(value)
    Error(Nil) -> None
  }
}

// ---------------------------------------------------------------------------
// the cache store: one JSON file per (host, name), under the data directory
// ---------------------------------------------------------------------------

/// What the store remembers for a name at a host: the pointer with its
/// expiry, or the failure with its backoff window and the attempt count
/// the next window builds on.
type Stored {
  StoredPointer(pointer: anchor.Pointer, expires_at: Int)
  StoredFailure(class: ns_errors.Class, retry_after: Int, attempt: Int)
}

/// The well-known cache: JSON files under `.../eyg/well_known`, keyed by
/// host and name. The cache holds the hint, never the evidence - record
/// bytes are fetched fresh and CID-verified on every arrival.
pub type Cache {
  Cache(directory: String)
}

/// The cache directory: `.../eyg/well_known`, beside the names witness.
pub fn open(dirs: os.Directories) -> Cache {
  Cache(filepath.join(filepath.join(dirs.data_dir, "eyg"), "well_known"))
}

/// The cache key: the host and the name, one file. A key that could walk
/// out of the directory is refused before any path is built - the name by
/// the record layer's own rules, the host by shape.
fn cache_key_problem(host: String, name: String) -> Option(String) {
  case ns.name_problem(name) {
    Some(reason) -> Some(reason)
    None ->
      case
        string.contains(host, "/")
        || string.contains(host, "\\")
        || string.contains(host, "..")
      {
        True -> Some("the anchor host is not a plain hostname")
        False -> None
      }
  }
}

fn path_for(cache: Cache, host: String, name: String) -> String {
  filepath.join(cache.directory, host <> "__" <> name <> ".json")
}

/// The pointer for a name at a host, when a fresh entry remembers one.
/// A corrupt file, a missing file, an invalid name - all are a miss, never
/// a crash (the witness store's rule, applied to the hint store).
fn read_stored(
  cache: Cache,
  host: String,
  name: String,
) -> system.Effect(Option(Stored)) {
  case cache_key_problem(host, name) {
    Some(_) -> system.Done(None)
    None -> {
      use contents <- system.then(system.read_file(path_for(cache, host, name)))
      system.Done(case contents {
        Error(_) -> None
        Ok(text) -> decode_stored(text)
      })
    }
  }
}

/// The cached pointer fetch: a fresh entry answers without network; a
/// fresh failure answers without network (the backoff window holds); a
/// miss or an expired entry fetches, then stores what the fetch earned.
/// A cache write that fails is a miss next time, never a failed resolve.
pub fn fetch_pointer_cached(
  cache: Cache,
  anchor: origin.Origin,
  name: String,
) -> system.Effect(Result(anchor.Pointer, ns_errors.Class)) {
  use now <- system.then(system.now())
  use stored <- system.then(read_stored(cache, anchor.host, name))
  case stored {
    Some(StoredPointer(pointer, expires_at)) ->
      case expires_at > now {
        True -> system.Done(Ok(pointer))
        False -> fetch_and_store(cache, anchor, name, 0, now)
      }
    Some(StoredFailure(class, retry_after, attempt)) ->
      case retry_after > now {
        True -> system.Done(Error(class))
        False -> fetch_and_store(cache, anchor, name, attempt + 1, now)
      }
    None -> fetch_and_store(cache, anchor, name, 0, now)
  }
}

fn fetch_and_store(
  cache: Cache,
  anchor: origin.Origin,
  name: String,
  attempt: Int,
  now: Int,
) -> system.Effect(Result(anchor.Pointer, ns_errors.Class)) {
  use answer <- system.then(fetch_pointer_answer(anchor, name))
  case answer {
    #(Ok(pointer), ttl_seconds) -> {
      use _ <- system.then(put_pointer(
        cache,
        anchor.host,
        name,
        pointer,
        ttl_seconds,
        now,
      ))
      system.Done(Ok(pointer))
    }
    #(Error(class), _) -> {
      use _ <- system.then(put_failure(
        cache,
        anchor.host,
        name,
        class,
        attempt,
        now,
      ))
      system.Done(Error(class))
    }
  }
}

/// Store a pointer with the TTL the answer earned. `ttl_seconds` is what
/// Cache-Control speaks; `now` is what `system.now` speaks - Unix
/// milliseconds - and the entry stores the expiry in milliseconds.
pub fn put_pointer(
  cache: Cache,
  host: String,
  name: String,
  pointer: anchor.Pointer,
  ttl_seconds: Int,
  now: Int,
) -> system.Effect(Result(Nil, String)) {
  case cache_key_problem(host, name) {
    Some(reason) -> system.Done(Error(reason))
    None ->
      write_entry(
        cache,
        host,
        name,
        encode_pointer_entry(pointer, now, now + ttl_seconds * 1000),
      )
  }
}

/// Store a failure with its backoff window: the entry suppresses a retry
/// until `now + backoff_seconds(attempt)` - `now` in milliseconds, the
/// window converted to milliseconds - and never for longer than the hour.
pub fn put_failure(
  cache: Cache,
  host: String,
  name: String,
  class: ns_errors.Class,
  attempt: Int,
  now: Int,
) -> system.Effect(Result(Nil, String)) {
  case cache_key_problem(host, name) {
    Some(reason) -> system.Done(Error(reason))
    None ->
      write_entry(
        cache,
        host,
        name,
        encode_failure_entry(
          class,
          now,
          now + backoff_seconds(attempt) * 1000,
          attempt,
        ),
      )
  }
}

fn write_entry(
  cache: Cache,
  host: String,
  name: String,
  contents: String,
) -> system.Effect(Result(Nil, String)) {
  let path = path_for(cache, host, name)
  use created <- system.then(system.create_directory(cache.directory))
  case created {
    Error(reason) ->
      system.Done(Error("the cache directory could not be created: " <> reason))
    Ok(Nil) ->
      system.then(system.write_file(path, contents), fn(written) {
        written
        |> result.replace_error("the cache entry could not be written")
        |> result.map(fn(_) { Nil })
        |> system.Done()
      })
  }
}

// -- the cache file's encoding ------------------------------------------------

fn encode_pointer_entry(
  pointer: anchor.Pointer,
  fetched_at: Int,
  expires_at: Int,
) -> String {
  json.to_string(
    json.object([
      #("kind", json.string("pointer")),
      #("rec", json.string(v1.to_string(pointer.rec))),
      #("key", json.string(pointer.key)),
      #("fetched_at", json.int(fetched_at)),
      #("expires_at", json.int(expires_at)),
    ]),
  )
}

fn encode_failure_entry(
  class: ns_errors.Class,
  fetched_at: Int,
  retry_after: Int,
  attempt: Int,
) -> String {
  json.to_string(
    json.object([
      #("kind", json.string("failure")),
      #("class", json.string(class_to_wire(class))),
      #("fetched_at", json.int(fetched_at)),
      #("retry_after", json.int(retry_after)),
      #("attempt", json.int(attempt)),
    ]),
  )
}

/// The class on the wire: the taxonomy's five names, kebab-cased. A class
/// that does not read back is a corrupt file - a miss, not a crash.
fn class_to_wire(class: ns_errors.Class) -> String {
  case class {
    ns_errors.Transient -> "transient"
    ns_errors.Absent -> "absent"
    ns_errors.Unauthorized -> "unauthorized"
    ns_errors.KeyMismatch -> "key-mismatch"
    ns_errors.Stale(_) -> "stale"
    ns_errors.Corrupt -> "corrupt"
  }
}

fn class_from_wire(text: String) -> Result(ns_errors.Class, Nil) {
  case text {
    "transient" -> Ok(ns_errors.Transient)
    "absent" -> Ok(ns_errors.Absent)
    "unauthorized" -> Ok(ns_errors.Unauthorized)
    "key-mismatch" -> Ok(ns_errors.KeyMismatch)
    "stale" -> Ok(ns_errors.Stale(None))
    "corrupt" -> Ok(ns_errors.Corrupt)
    _ -> Error(Nil)
  }
}

type RawStored {
  RawStored(
    kind: String,
    rec: String,
    key: String,
    class: String,
    fetched_at: Int,
    expires_at: Int,
    retry_after: Int,
    attempt: Int,
  )
}

/// One lenient decoder reads every field; the kind decides which fields
/// must have been there. A file missing a field its kind needs is a miss,
/// not a crash (the witness store's rule, applied to the hint store).
fn stored_decoder() {
  use kind <- decode.field("kind", decode.string)
  use rec <- decode.optional_field("rec", "", decode.string)
  use key <- decode.optional_field("key", "", decode.string)
  use class <- decode.optional_field("class", "", decode.string)
  use fetched_at <- decode.optional_field("fetched_at", 0, decode.int)
  use expires_at <- decode.optional_field("expires_at", 0, decode.int)
  use retry_after <- decode.optional_field("retry_after", 0, decode.int)
  use attempt <- decode.optional_field("attempt", 0, decode.int)
  decode.success(RawStored(
    kind: kind,
    rec: rec,
    key: key,
    class: class,
    fetched_at: fetched_at,
    expires_at: expires_at,
    retry_after: retry_after,
    attempt: attempt,
  ))
}

fn decode_stored(text: String) -> Option(Stored) {
  case json.parse(text, stored_decoder()) {
    Error(_) -> None
    Ok(raw) ->
      case raw.kind {
        "pointer" ->
          case v1.from_string(raw.rec) {
            Error(_) -> None
            Ok(#(cid, _)) ->
              case raw.key == "" {
                True -> None
                False ->
                  Some(StoredPointer(
                    pointer: anchor.Pointer(rec: cid, key: raw.key),
                    expires_at: raw.expires_at,
                  ))
              }
          }
        "failure" ->
          class_from_wire(raw.class)
          |> result.map(fn(class) {
            StoredFailure(
              class: class,
              retry_after: raw.retry_after,
              attempt: raw.attempt,
            )
          })
          |> option_from()
        _ -> None
      }
  }
}
