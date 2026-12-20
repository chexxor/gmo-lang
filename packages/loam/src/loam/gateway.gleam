//// The phase-2 carriage ladder (T14, roadmap resolution 7): once a CID is
//// in hand - from a verified record, a lockfile pin, or any other tier -
//// the record's gateway list is the ordered origin ladder for the bytes it
//// names.
////
//// The list is carriage, never evidence and never a discovery input: the
//// ladder takes a CID, not a name, and verifies the CID on arrival at
//// every gateway - a gateway that serves bytes whose CID does not match is
//// skipped, not trusted ("a locator is never an authority", the roadmap's
//// first invariant). Phase 1 (discovery) stays the anchors' job: trust
//// pin, DNS TXT, well-known, git. The two phases never mix - which is what
//// dissolves the bootstrap circularity: phase-2 inputs (CID, record bytes)
//// are verified, not discovered.
////
//// The wire convention is the record tier's: a gateway entry is an origin
//// (spec/ns_format.md's ns/2 extension: an ordered list of URL strings,
//// any origin serving CID-verified bytes - entries are origins, not URLs
//// with paths), and the bytes are fetched at the record path the anchor
//// module defines - `/records/<cid>`, the convention `eyg package publish`
//// POSTs to. Gateway types with a different spelling (GHCR/OCI
//// digest-addressed blobs, IPFS pinning) are derivations that land with
//// the first gateway of that type; the OCI digest is derived from the CID's
//// multihash at fetch time, never a schema field (spec/ns_format.md, ns/2:
//// storing it would be a redundant second spelling of the same hash).
////
//// The arrival check is the caller's: `record_carriage` verifies with the
//// record construction (envelope or canonical bytes, both DAG-CBOR), which
//// is what record-tier bytes verify with. Release-byte carriage under a
//// different CID construction rides with the release ladder (trigger: the
//// first gateway serving release bytes).
////
//// The all-fail taxonomy: a gateway that cannot be fetched is skipped and
//// the ladder moves on (transport failures always do). If every gateway
//// falls through, the class says what happened: bytes arrived but none
//// verified is Corrupt - something served the name and wrong bytes, the
//// hostile-carrier shape, rejected; nothing arrived at all is Absent -
//// nothing serves these bytes.

import loam/anchor
import loam/ns_errors
import loam/ns_record
import loam/system
import multiformats/cid/v1
import ogre/operation
import ogre/origin

/// The phase-2 carriage ladder: try the gateways in order, fetch the bytes
/// the CID names at each, verify the CID on arrival, and land the first
/// verified answer. `arrived_cid` is the caller's arrival check - what the
/// received bytes must hash to - so the ladder carries any CID-addressed
/// byte class; the record tier's is `record_arrived_cid`.
pub fn carriage(
  cid: v1.Cid,
  gateways: List(String),
  arrived_cid: fn(BitArray) -> system.Effect(Result(v1.Cid, String)),
) -> system.Effect(Result(BitArray, ns_errors.Class)) {
  carriage_go(gateways, cid, arrived_cid, False)
}

fn carriage_go(
  gateways: List(String),
  cid: v1.Cid,
  arrived_cid: fn(BitArray) -> system.Effect(Result(v1.Cid, String)),
  bytes_arrived: Bool,
) -> system.Effect(Result(BitArray, ns_errors.Class)) {
  case gateways {
    [] ->
      case bytes_arrived {
        True -> system.Done(Error(ns_errors.Corrupt))
        False -> system.Done(Error(ns_errors.Absent))
      }
    [entry, ..rest] ->
      system.then(fetch_entry(entry, cid), fn(fetched) {
        case fetched {
          // The gateway is unreachable, answered with a status that is not
          // a record, or is not an origin at all: skip it and move on.
          Error(_) -> carriage_go(rest, cid, arrived_cid, bytes_arrived)
          Ok(bytes) ->
            system.then(arrived_cid(bytes), fn(computed) {
              case computed {
                // The bytes do not decode as record bytes, or do not hash
                // to the CID: wrong bytes from this carrier - skip, never
                // trust, and remember that something arrived.
                Error(_) -> carriage_go(rest, cid, arrived_cid, True)
                Ok(arrived) ->
                  case v1.to_string(arrived) == v1.to_string(cid) {
                    False -> carriage_go(rest, cid, arrived_cid, True)
                    True -> system.Done(Ok(bytes))
                  }
              }
            })
        }
      })
  }
}

/// One gateway entry: an origin string (the ns/2 shape), fetched at the
/// record path the CID names. A malformed entry is skipped, not fatal: a
/// signed record should never carry one (publish validates every entry),
/// and resolution does not stop on a bad list entry - the next gateway is
/// the next chance.
fn fetch_entry(
  entry: String,
  cid: v1.Cid,
) -> system.Effect(Result(BitArray, ns_errors.Class)) {
  case origin.from_string_strict(entry) {
    Error(_) -> system.Done(Error(ns_errors.Transient))
    Ok(site) -> {
      let request =
        operation.get(anchor.record_path(cid))
        |> operation.to_request(site)
      system.then(system.fetch(request), fn(result) {
        case result {
          Error(_) -> system.Done(Error(ns_errors.Transient))
          Ok(response) ->
            case response.status {
              200 -> system.Done(Ok(response.body))
              _ -> system.Done(Error(ns_errors.Transient))
            }
        }
      })
    }
  }
}

/// The record-tier arrival check: the received bytes hash to the CID in the
/// record construction. The anchor serves the ENVELOPE (the signed evidence
/// form); the block store holds the canonical bytes; both are DAG-CBOR and
/// `signed_record_bytes` strips `sigs` when present, so either form verifies
/// against the record's CID - the same tolerance the resolver's predecessor
/// fetch has.
pub fn record_arrived_cid(
  bytes: BitArray,
) -> system.Effect(Result(v1.Cid, String)) {
  case ns_record.signed_record_bytes(bytes) {
    Error(reason) -> system.Done(Error(reason))
    Ok(signed) -> ns_record.cid_of_canonical_bytes(signed)
  }
}

/// The record tier's carriage: the record bytes for `cid` from the gateway
/// list - record re-announcement (roadmap resolution 7), for whenever the
/// record's CID is known independently of the list that carries it (the
/// v1.1 pin's recordCID does exactly that).
pub fn record_carriage(
  cid: v1.Cid,
  gateways: List(String),
) -> system.Effect(Result(BitArray, ns_errors.Class)) {
  carriage(cid, gateways, record_arrived_cid)
}
