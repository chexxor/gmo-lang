//// The signed half of a namespace record: canonical DAG-CBOR bytes, the
//// record CID, ed25519 signatures and the envelope that carries them
//// (M2 chunk a2).
////
//// spec/ns_format.md freezes the shape this module implements:
////
//// - canonical record bytes are DAG-CBOR with map keys sorted by their
////   ENCODED bytes. gbor's encoder preserves the order it is given, so the
////   sorting is the constructor's job - `loam/cbor` does it once, for every
////   map, and this module builds the record's field pairs on top;
//// - the record CID is the SHA-256 of those bytes in a v1 CID carrying the
////   DAG-CBOR multicodec (0x71). It is built directly, not through
////   `eyg/ir/cid.from_block`, which hardcodes the DAG-JSON codec for IR
////   blocks - a record is not an IR block;
//// - every CID inside the record is a tag-42 link: a byte string whose bytes
////   are the multibase identity prefix (0x00) followed by the v1 CID bytes,
////   under CBOR tag 42;
//// - signatures are ed25519 over the canonical record bytes - over the
////   record, not over the envelope, so what the publisher vouches for is
////   the record content;
//// - verification runs over the RECEIVED bytes: the signatures are checked
////   over the canonical record bytes as they arrived (the envelope's map
////   minus `sigs`), never over bytes re-derived from a decoded record, so
////   a record carrying unknown fields still verifies - spec/ns_format.md,
////   "Extension rule";
//// - the envelope is the record's map plus a `sigs` array, sorted with the
////   rest of the keys.
////
//// What this module deliberately does NOT do: it does not decide which
//// keyid string names which public key (spec/ns_format.md does not freeze
//// the keyid encoding, and `verify_envelope` takes the key material
//// alongside the keyids for that reason), and it does not run the chain
//// rules - those are `ns.verify_transition`'s, and they need the
//// predecessor record, which is the resolver's input, not this module's.

import gbor
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import kryptos/eddsa
import loam/cbor
import loam/ns
import loam/system
import multiformats/cid/v1

/// The DAG-CBOR multicodec. The record CID carries this code; it is the one
/// `loam/cbor` builds CIDs with, kept here under the record's name because
/// the record was first.
pub const record_code: Int = cbor.dag_cbor_code

/// The record's canonical bytes: the record fields as a DAG-CBOR map, keys
/// sorted by their encoded bytes. The same record always produces the same
/// bytes, and those bytes are what the CID hashes and the signatures cover.
pub fn canonical(record: ns.Record) -> Result(BitArray, String) {
  use pairs <- result.try(record_pairs(record))
  use map <- result.try(cbor.canonical_map(pairs))
  cbor.to_bit_array(map)
}

/// The record's CID: SHA-256 over the canonical bytes, in a v1 CID with the
/// DAG-CBOR multicodec. This is what an anchor publishes and what `prev`
/// carries (spec/ns_format.md, "The encoding").
pub fn record_cid(record: ns.Record) -> system.Effect(Result(v1.Cid, String)) {
  case canonical(record) {
    Error(reason) -> system.Done(Error(reason))
    Ok(bytes) -> cid_of_canonical_bytes(bytes)
  }
}

/// The CID canonical bytes hash to: the same construction `record_cid`
/// makes from a record, over bytes the caller already holds. The record
/// store verifies its blocks with this - a record block lands only when its
/// bytes hash to the record CID it is stored under.
pub fn cid_of_canonical_bytes(
  bytes: BitArray,
) -> system.Effect(Result(v1.Cid, String)) {
  cbor.cid_of_canonical_bytes(bytes)
}

/// ed25519 over the canonical record bytes. The signature proves the
/// publisher signed these bytes; it says nothing about whether the bytes
/// answer the question asked - that is `ns.matches_name` and `ns.validate`'s
/// job (spec/ns_format.md, "The aliasing defence").
pub fn sign(
  record: ns.Record,
  private_key: eddsa.PrivateKey,
) -> Result(BitArray, String) {
  use bytes <- result.try(canonical(record))
  Ok(eddsa.sign(private_key, bytes))
}

pub fn verify(
  public_key: eddsa.PublicKey,
  record: ns.Record,
  signature: BitArray,
) -> Bool {
  case canonical(record) {
    Error(_) -> False
    Ok(bytes) -> eddsa.verify(public_key, bytes, signature)
  }
}

/// The envelope: the record's map plus a `sigs` array of ed25519 signatures
/// over the canonical record bytes, sorted with the rest of the keys. The
/// signatures cover the record, not the envelope, so the record content is
/// what they vouch for.
pub fn envelope(
  record: ns.Record,
  signatures: List(BitArray),
) -> Result(BitArray, String) {
  use pairs <- result.try(record_pairs(record))
  let sigs = #(
    gbor.CBString("sigs"),
    gbor.CBArray(list.map(signatures, gbor.CBBinary)),
  )
  use map <- result.try(cbor.canonical_map(list.append(pairs, [sigs])))
  cbor.to_bit_array(map)
}

/// The envelope's contents: the record and its signatures. The signatures
/// come back separately because they are bound to the canonical bytes of the
/// decoded record, not to the envelope's own bytes.
pub fn decode(bytes: BitArray) -> Result(#(ns.Record, List(BitArray)), String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
  use record <- result.try(record_from_map(map))
  use signatures <- result.try(signatures_from_map(map))
  Ok(#(record, signatures))
}

/// Decode bare canonical record bytes - a map WITHOUT `sigs`, the form the
/// block store holds under a record CID, because the CID names the hash of
/// the canonical bytes. The envelope reader (`decode`) is the signed-
/// evidence form; this is the content form. Envelope bytes also decode here:
/// the extra `sigs` key is simply not a record field, and the CID check is
/// what binds whatever arrives to the address it claims.
pub fn decode_record(bytes: BitArray) -> Result(ns.Record, String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
  record_from_map(map)
}

/// The canonical record bytes the signatures cover, taken from the RECEIVED
/// bytes rather than re-derived from a decoded record: the document's map
/// with the `sigs` pair removed, re-canonicalised. Bare record bytes carry
/// no `sigs`, so they pass through as their own canonical form. This is the
/// raw-field preservation spec/ns_format.md's extension rule requires of
/// the version that introduces unknown fields: unknown fields stay inside
/// the signed bytes, so an evolved record still verifies, and a tampered
/// unknown field still refuses.
pub fn signed_record_bytes(bytes: BitArray) -> Result(BitArray, String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
  signed_bytes_of_map(map)
}

fn signed_bytes_of_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(BitArray, String) {
  let pairs =
    list.filter(map, fn(pair) {
      case pair.0 {
        gbor.CBString("sigs") -> False
        _ -> True
      }
    })
  use canonical <- result.try(cbor.canonical_map(pairs))
  cbor.to_bit_array(canonical)
}

/// Verify an envelope against the keys that may have signed it:
///
/// - the signatures must verify over the canonical record bytes taken from
///   the RECEIVED bytes - the envelope's map minus `sigs`, never bytes
///   re-derived from the decoded record. Unknown fields therefore stay
///   verifiable (spec/ns_format.md's extension rule), and tampering with
///   any field, known or unknown, changes the covered bytes and refuses;
/// - the record inside must decode - the typed record drops unknown fields,
///   which is what the extension rule promises;
/// - at least `record.keys.threshold` signatures must verify against one of
///   the supplied keys;
/// - at least one must verify against the key the record names as active, so
///   a record is always signed by the key it claims signed it.
///
/// The keys arrive as (keyid, public key) pairs because spec/ns_format.md
/// does not freeze the keyid encoding; what the check needs is that a
/// signature verifies and that the active keyid is among the signers. The
/// chain rules (seq, tokens, prev, key commitment) are
/// `ns.verify_transition`'s and need the predecessor record.
pub fn verify_envelope(
  bytes: BitArray,
  keys: List(#(String, eddsa.PublicKey)),
) -> Result(Nil, String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
  use signed_bytes <- result.try(signed_bytes_of_map(map))
  use signatures <- result.try(signatures_from_map(map))
  use record <- result.try(record_from_map(map))
  let verifies = fn(public_key: eddsa.PublicKey, signature: BitArray) -> Bool {
    eddsa.verify(public_key, signed_bytes, signature)
  }
  let valid =
    list.filter(signatures, fn(signature) {
      list.any(keys, fn(pair) { verifies(pair.1, signature) })
    })
  case list.length(valid) >= record.keys.threshold {
    False ->
      Error(
        "the envelope carries "
        <> int.to_string(list.length(valid))
        <> " verifying signature(s); the record requires "
        <> int.to_string(record.keys.threshold),
      )
    True ->
      case
        list.any(valid, fn(signature) {
          list.any(keys, fn(pair) {
            pair.0 == record.keys.active && verifies(pair.1, signature)
          })
        })
      {
        False ->
          Error(
            "no signature verifies against the record's active key "
            <> record.keys.active,
          )
        True -> Ok(Nil)
      }
  }
}

// -- encoding ---------------------------------------------------------------

fn record_pairs(
  record: ns.Record,
) -> Result(List(#(gbor.CBOR, gbor.CBOR)), String) {
  use releases <- result.try(releases_to_cbor(record.releases))
  use keys <- result.try(keys_to_cbor(record.keys))
  let pairs = [
    #(gbor.CBString("spec"), gbor.CBString(record.spec)),
    #(gbor.CBString("name"), gbor.CBString(record.name)),
    #(gbor.CBString("seq"), gbor.CBInt(record.seq)),
    #(gbor.CBString("prev"), cbor.option_cid_to_cbor(record.prev)),
    #(gbor.CBString("issued"), gbor.CBInt(record.issued)),
    #(gbor.CBString("expires"), cbor.option_int_to_cbor(record.expires)),
    #(gbor.CBString("releases"), releases),
    #(gbor.CBString("latest"), gbor.CBString(record.latest)),
    #(gbor.CBString("keys"), keys),
  ]
  // The carriage ladder and the domain field are ns/2 fields (spec/
  // ns_format.md, "The `eyg/ns/2` extension"): ns/1 bytes stay exactly what
  // they have always been, so existing chains keep their CIDs. In ns/2 the
  // list rides the signed bytes like every other field - a gateway change is
  // a record change under the churn rule, one signature per change - and so
  // does the domain: a `domain` change is a record change under the same
  // rule (spec/ns_format.md, ns/2 `domain`). The domain rides only when it
  // is present ("string or absent"): an ns/2 record without one carries no
  // `domain` key at all, never a null.
  case record.spec {
    _ if record.spec == ns.spec_ns2 ->
      Ok(
        pairs
        |> list.append([
          #(
            gbor.CBString("gateways"),
            gbor.CBArray(list.map(record.gateways, gbor.CBString)),
          ),
        ])
        |> list.append(domain_pairs(record.domain)),
      )
    _ -> Ok(pairs)
  }
}

fn domain_pairs(domain: Option(String)) -> List(#(gbor.CBOR, gbor.CBOR)) {
  case domain {
    None -> []
    Some(value) -> [#(gbor.CBString("domain"), gbor.CBString(value))]
  }
}

fn releases_to_cbor(
  releases: Dict(String, ns.ReleaseEntry),
) -> Result(gbor.CBOR, String) {
  use pairs <- result.try(
    releases
    |> dict.to_list()
    |> list.try_map(fn(entry) {
      use encoded <- result.try(release_entry_to_cbor(entry.1))
      Ok(#(gbor.CBString(entry.0), encoded))
    }),
  )
  cbor.canonical_map(pairs)
}

fn release_entry_to_cbor(entry: ns.ReleaseEntry) -> Result(gbor.CBOR, String) {
  let accepts_array = gbor.CBArray(list.map(entry.accepts, cbor.cid_to_cbor))
  cbor.canonical_map([
    #(gbor.CBString("accepts"), accepts_array),
    #(gbor.CBString("cid"), cbor.cid_to_cbor(entry.cid)),
  ])
}

fn keys_to_cbor(keys: ns.Keys) -> Result(gbor.CBOR, String) {
  cbor.canonical_map([
    #(gbor.CBString("active"), gbor.CBString(keys.active)),
    #(gbor.CBString("next"), cbor.option_string_to_cbor(keys.next)),
    #(gbor.CBString("threshold"), gbor.CBInt(keys.threshold)),
  ])
}

// -- decoding ---------------------------------------------------------------

fn record_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(ns.Record, String) {
  use spec <- result.try(cbor.string_field(map, "spec"))
  use name <- result.try(cbor.string_field(map, "name"))
  use seq <- result.try(cbor.int_field(map, "seq"))
  use prev <- result.try(cbor.option_cid_field(map, "prev"))
  use issued <- result.try(cbor.int_field(map, "issued"))
  use expires <- result.try(cbor.option_int_field(map, "expires"))
  use releases <- result.try(releases_from_map(map))
  use latest <- result.try(cbor.string_field(map, "latest"))
  use keys <- result.try(keys_from_map(map))
  use gateways <- result.try(gateways_from_map(map, spec))
  use domain <- result.try(domain_from_map(map))
  Ok(ns.Record(
    spec: spec,
    name: name,
    seq: seq,
    prev: prev,
    issued: issued,
    expires: expires,
    releases: releases,
    latest: latest,
    keys: keys,
    gateways: gateways,
    domain: domain,
  ))
}

/// The carriage ladder: required in ns/2 - the field must be present, and
/// may be empty - and optional elsewhere. An ns/1 record that carries one
/// decodes it and `ns.record_problem` refuses the confused shape; a
/// malformed list is refused here, because bytes that do not decode are not
/// carriage the resolver can use.
fn gateways_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  spec: String,
) -> Result(List(String), String) {
  case cbor.field(map, "gateways") {
    Error(_) ->
      case spec {
        _ if spec == ns.spec_ns2 ->
          Error("an eyg/ns/2 record must carry the gateways field")
        _ -> Ok([])
      }
    Ok(value) ->
      case value {
        gbor.CBArray(entries) ->
          list.try_map(entries, fn(entry) {
            case entry {
              gbor.CBString(url) -> Ok(url)
              _ -> Error("a gateway entry is not a string")
            }
          })
        _ -> Error("the gateways field is not an array")
      }
  }
}

/// The domain field: optional in every spec ("string or absent", spec/
/// ns_format.md, ns/2 `domain`). Absent decodes to None; a string decodes
/// to Some; anything else - null, an integer, a map - is refused here,
/// because bytes that do not decode are not evidence the resolver can use.
/// An ns/1 record that carries one decodes it and `ns.record_problem`
/// refuses the confused shape; the decode stays tolerant so the refusal
/// names the record, not the parser.
fn domain_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(Option(String), String) {
  case cbor.field(map, "domain") {
    Error(_) -> Ok(None)
    Ok(value) ->
      case value {
        gbor.CBString(domain) -> Ok(Some(domain))
        _ -> Error("the domain field is not a string")
      }
  }
}

fn releases_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(Dict(String, ns.ReleaseEntry), String) {
  use value <- result.try(cbor.field(map, "releases"))
  use pairs <- result.try(cbor.as_map_value(value))
  list.try_map(pairs, fn(entry) {
    case entry {
      #(gbor.CBString(token), link) ->
        result.try(release_entry_from_cbor(link), fn(release) {
          Ok(#(token, release))
        })
      _ -> Error("a release token is not a string")
    }
  })
  |> result.map(dict.from_list)
}

fn release_entry_from_cbor(
  value: gbor.CBOR,
) -> Result(ns.ReleaseEntry, String) {
  use pairs <- result.try(cbor.as_map_value(value))
  use cid <- result.try(cid_field(pairs, "cid"))
  use accepts <- result.try(cid_array_field(pairs, "accepts"))
  Ok(ns.ReleaseEntry(cid: cid, accepts: accepts))
}

fn cid_field(
  pairs: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(v1.Cid, String) {
  use value <- result.try(cbor.field(pairs, name))
  cbor.cbor_to_cid(value)
}

fn cid_array_field(
  pairs: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(List(v1.Cid), String) {
  use value <- result.try(cbor.field(pairs, name))
  case value {
    gbor.CBArray(entries) ->
      list.try_map(entries, fn(entry) { cbor.cbor_to_cid(entry) })
    _ -> Error("the field " <> name <> " is not an array")
  }
}

fn keys_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(ns.Keys, String) {
  use value <- result.try(cbor.field(map, "keys"))
  use pairs <- result.try(cbor.as_map_value(value))
  use active <- result.try(cbor.string_field(pairs, "active"))
  use threshold <- result.try(cbor.int_field(pairs, "threshold"))
  use next <- result.try(cbor.option_string_field(pairs, "next"))
  Ok(ns.Keys(active: active, threshold: threshold, next: next))
}

fn signatures_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(List(BitArray), String) {
  use value <- result.try(cbor.field(map, "sigs"))
  case value {
    gbor.CBArray(entries) ->
      list.try_map(entries, fn(entry) {
        case entry {
          gbor.CBBinary(bytes) -> Ok(bytes)
          _ -> Error("a signature is not a byte string")
        }
      })
    _ -> Error("the signatures are not an array")
  }
}
