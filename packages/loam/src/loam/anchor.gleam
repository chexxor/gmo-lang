//// Git anchor, version A: signed records over raw HTTPS. (M2 chunk c)
////
//// DECIDED 2026-12-15 (.ai-work/package-manager/M2-escalations.md section
//// 2): A for v1; version B (the full git protocol with descent checking)
//// stays behind its trigger - if anchor hosts cannot serve raw record
//// bytes, or a deployment forbids it, B's descent checking becomes worth
//// its new effect, and T4 says that path must handle unverifiable descent
//// explicitly.
////
//// Version A in one paragraph: the record is the security unit, the host
//// is transport. The client GETs the pointer, GETs the record bytes, and
//// the record's own `prev` CID chain + monotonic `seq` + ed25519 signature
//// carry the descent and rollback proof cryptographically - no git
//// objects, no host cooperation needed for the proof. A compromised host
//// can freeze or withhold a record (the resolver keeps the last-seen one
//// and reports Stale), but cannot forge a transition: the signature and
//// the chain fail first. There is no object graph to be shallow about, so
//// the T4 iceberg cannot happen.
////
//// The URL conventions are this module's, not the spec's - spec/ns_format
//// .md freezes the pointer's FIELDS (record CID + keyid, nothing else) and
//// the two named tracks (DNS TXT at `_eyg.<name>`, git blob/ref), not the
//// HTTPS paths:
////
//// - the pointer lives at `/_eyg/<name>`, mirroring the DNS track's `_eyg`
////   label;
//// - the record bytes live at `/records/<cid>`, mirroring the hub's
////   `/modules/<cid>`;
//// - the pointer's wire encoding is JSON, because the DoH track parses
////   JSON and a git track can carry the same bytes as a blob.
////
//// What this module does NOT do: the resolver ladder (mirrors in order,
//// tiers, the cache witness and TOFU pinning). `resolve` takes the keys
//// the client already trusts; first contact is the ladder's job, and an
//// anchor naming an unpinned key is Unauthorized, not a pinning event.

import gleam/dynamic/decode
import gleam/http/request
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import kryptos/eddsa
import loam/ns
import loam/ns_errors
import loam/ns_record
import loam/system
import multiformats/cid/v1
import ogre/operation
import ogre/origin

/// The anchor's pointer: the record's CID and the signing key, nothing else
/// (spec/ns_format.md, "The anchor pointer").
pub type Pointer {
  Pointer(rec: v1.Cid, key: String)
}

/// What a successful resolution returns: the record, the CID the pointer
/// named (recomputed from the decoded record and matched), the envelope's
/// signatures, and the envelope bytes themselves - the caller lands them in
/// the block store under the CID, and the resolver ladder re-verifies a
/// successor against its predecessor's bytes.
pub type Resolved {
  Resolved(
    record: ns.Record,
    cid: v1.Cid,
    signatures: List(BitArray),
    envelope: BitArray,
  )
}

/// The path an anchor serves a name's pointer at.
pub fn pointer_path(name: String) -> String {
  "/_eyg/" <> name
}

/// The path an anchor serves a record's bytes at.
pub fn record_path(cid: v1.Cid) -> String {
  "/records/" <> v1.to_string(cid)
}

pub fn pointer_to_json(pointer: Pointer) -> String {
  json.to_string(
    json.object([
      #("rec", json.string(v1.to_string(pointer.rec))),
      #("key", json.string(pointer.key)),
    ]),
  )
}

type RawPointer {
  RawPointer(rec: String, key: String)
}

fn pointer_decoder() {
  use rec <- decode.field("rec", decode.string)
  use key <- decode.field("key", decode.string)
  decode.success(RawPointer(rec:, key:))
}

/// Parse an anchor's pointer bytes. The fields are frozen by
/// spec/ns_format.md; anything else about the document is not a pointer.
pub fn pointer_from_bits(bytes: BitArray) -> Result(Pointer, String) {
  use raw <- result.try(
    json.parse_bits(bytes, pointer_decoder())
    |> result.map_error(fn(_) {
      "the pointer does not decode as {rec, key} JSON"
    }),
  )
  use #(cid, _) <- result.try(
    v1.from_string(raw.rec)
    |> result.replace_error("the pointer's rec is not a CID: " <> raw.rec),
  )
  Ok(Pointer(rec: cid, key: raw.key))
}

/// Fetch a name's pointer from an anchor. The taxonomy's transport classes:
/// a network failure is Transient; 404 is Absent; every other non-200
/// answer is Transient too - the host answered, but not with a record, and
/// trying another mirror is what the taxonomy's fall-through rule says.
pub fn fetch_pointer(
  anchor: origin.Origin,
  name: String,
) -> system.Effect(Result(Pointer, ns_errors.Class)) {
  use result <- system.then(system.fetch(pointer_request(anchor, name)))
  case result {
    Error(_) -> system.Done(Error(ns_errors.Transient))
    Ok(response) ->
      case classify(response.status) {
        Error(class) -> system.Done(Error(class))
        Ok(Nil) ->
          system.Done(
            pointer_from_bits(response.body)
            |> result.map_error(fn(_) { ns_errors.Corrupt }),
          )
      }
  }
}

/// Fetch a record's bytes from an anchor, at the path the pointer's CID
/// names. The bytes are NOT verified here - verification is `resolve`'s
/// job, once the pointer and the bytes are both in hand.
pub fn fetch_record(
  anchor: origin.Origin,
  cid: v1.Cid,
) -> system.Effect(Result(BitArray, ns_errors.Class)) {
  use result <- system.then(system.fetch(record_request(anchor, cid)))
  case result {
    Error(_) -> system.Done(Error(ns_errors.Transient))
    Ok(response) ->
      case classify(response.status) {
        Error(class) -> system.Done(Error(class))
        Ok(Nil) -> system.Done(Ok(response.body))
      }
  }
}

/// Resolve a name at an anchor, version A:
///
/// 1. fetch the pointer (`/_eyg/<name>`);
/// 2. fetch the record bytes (`/records/<pointer.rec>`);
/// 3. decode the envelope - undecodable bytes are Corrupt;
/// 4. the record must answer the name asked (the aliasing defence) -
///    Unauthorized otherwise, never a fall-through;
/// 5. the pointer must name a live key: the record's active key, or its
///    announced successor during a rotation - Corrupt otherwise;
/// 6. the CID of the RECEIVED canonical bytes must equal the pointer's
///    `rec` - recomputed over the bytes that arrived, not over bytes
///    re-derived from the decoded record - Corrupt otherwise;
/// 7. the envelope must carry `threshold` verifying signatures, one from
///    the active key (`ns_record.verify_envelope`), and the client must
///    know the pointer's key - Unauthorized otherwise.
///
/// The cache witness (rollback, fork, key swap against last-seen) is the
/// resolver ladder's check, not this module's: it needs the last-seen
/// record, which lives in the witness store, not in the anchor's answer.
pub fn resolve(
  anchor: origin.Origin,
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
) -> system.Effect(Result(Resolved, ns_errors.Class)) {
  use fetched <- system.then(fetch_pointer(anchor, name))
  case fetched {
    Error(class) -> system.Done(Error(class))
    Ok(pointer) ->
      system.then(fetch_record(anchor, pointer.rec), fn(bytes) {
        case bytes {
          Error(class) -> system.Done(Error(class))
          Ok(bytes) -> verify(pointer, name, bytes, keys)
        }
      })
  }
}

/// The verification ladder over a pointer and the record bytes it names:
/// decode, aliasing defence, live key, CID recomputation, signatures -
/// steps 3 to 7 of `resolve`'s list. `resolve` fetches and then runs this;
/// a transport that obtains the bytes another way - the DoH track takes the
/// pointer from a TXT answer and the bytes from a mirror - runs this
/// directly, so the checks are written once.
pub fn resolve_bytes(
  pointer: Pointer,
  name: String,
  bytes: BitArray,
  keys: List(#(String, eddsa.PublicKey)),
) -> system.Effect(Result(Resolved, ns_errors.Class)) {
  verify(pointer, name, bytes, keys)
}

fn verify(
  pointer: Pointer,
  name: String,
  bytes: BitArray,
  keys: List(#(String, eddsa.PublicKey)),
) -> system.Effect(Result(Resolved, ns_errors.Class)) {
  case ns_record.decode(bytes) {
    Error(_) -> system.Done(Error(ns_errors.Corrupt))
    Ok(#(record, signatures)) ->
      case ns.matches_name(record, name) {
        False -> system.Done(Error(ns_errors.Unauthorized))
        True ->
          case pointer_names_a_live_key(pointer, record) {
            False -> system.Done(Error(ns_errors.Corrupt))
            True ->
              case ns_record.signed_record_bytes(bytes) {
                Error(_) -> system.Done(Error(ns_errors.Corrupt))
                Ok(signed) ->
                  system.then(
                    ns_record.cid_of_canonical_bytes(signed),
                    fn(computed) {
                      case computed {
                        Error(_) -> system.Done(Error(ns_errors.Corrupt))
                        Ok(cid) ->
                          case v1.to_string(cid) == v1.to_string(pointer.rec) {
                            False -> system.Done(Error(ns_errors.Corrupt))
                            True ->
                              signatures_ok(pointer, bytes, keys)
                              |> result.map(fn(_) {
                                Resolved(
                                  record: record,
                                  cid: pointer.rec,
                                  signatures: signatures,
                                  envelope: bytes,
                                )
                              })
                              |> system.Done()
                          }
                      }
                    },
                  )
              }
          }
      }
  }
}

/// The pointer names the record's active signing key - or, during a
/// rotation, the successor the previous record pre-committed to through
/// `keys.next`. A pointer naming any other key does not describe this
/// record's signing state.
fn pointer_names_a_live_key(pointer: Pointer, record: ns.Record) -> Bool {
  pointer.key == record.keys.active
  || case record.keys.next {
    Some(next) -> pointer.key == next
    None -> False
  }
}

/// The envelope must verify (threshold signatures, one from the active
/// key), and the client must know the key the anchor names - an anchor
/// pointing at a key this client has never pinned is `KeyMismatch`: the
/// refusal W2 names at the command line, hard, with no fall-through. A
/// known key whose signatures do not verify stays Unauthorized. TOFU is the
/// resolver ladder's first-contact rule; neither branch is a pinning event.
fn signatures_ok(
  pointer: Pointer,
  envelope: BitArray,
  keys: List(#(String, eddsa.PublicKey)),
) -> Result(Nil, ns_errors.Class) {
  let known = list.key_find(keys, pointer.key)
  case known {
    Error(Nil) -> Error(ns_errors.KeyMismatch)
    Ok(_) ->
      ns_record.verify_envelope(envelope, keys)
      |> result.replace_error(ns_errors.Unauthorized)
  }
}

fn classify(status: Int) -> Result(Nil, ns_errors.Class) {
  case status {
    200 -> Ok(Nil)
    404 -> Error(ns_errors.Absent)
    _ -> Error(ns_errors.Transient)
  }
}

fn pointer_request(
  anchor: origin.Origin,
  name: String,
) -> request.Request(BitArray) {
  operation.get(pointer_path(name))
  |> operation.to_request(anchor)
}

fn record_request(
  anchor: origin.Origin,
  cid: v1.Cid,
) -> request.Request(BitArray) {
  operation.get(record_path(cid))
  |> operation.to_request(anchor)
}
