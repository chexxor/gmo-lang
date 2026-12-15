//// The signed half of a namespace record: canonical DAG-CBOR bytes, the
//// record CID, ed25519 signatures and the envelope that carries them
//// (M2 chunk a2).
////
//// spec/ns_format.md freezes the shape this module implements:
////
//// - canonical record bytes are DAG-CBOR with map keys sorted by their
////   ENCODED bytes. gbor's encoder preserves the order it is given, so the
////   sorting is the constructor's job, and it happens here, once, for every
////   map;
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
import gbor/decode as gbor_decode
import gbor/encode
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import kryptos/eddsa
import loam/ns
import loam/system
import midas/effect
import multiformats/cid/v1
import multiformats/hashes

/// The DAG-CBOR multicodec. The record CID carries this code.
pub const record_code: Int = 0x71

/// CBOR tag 42 - "IPLD content identifier" in the CBOR tags registry.
const cid_tag: Int = 42

/// The record's canonical bytes: the record fields as a DAG-CBOR map, keys
/// sorted by their encoded bytes. The same record always produces the same
/// bytes, and those bytes are what the CID hashes and the signatures cover.
pub fn canonical(record: ns.Record) -> Result(BitArray, String) {
  use pairs <- result.try(record_pairs(record))
  use map <- result.try(canonical_map(pairs))
  encode.to_bit_array(map)
  |> result.map_error(encode_error)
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
  system.Hash(effect.Sha256, bytes, fn(digest) {
    system.Done(
      Ok(v1.Cid(record_code, hashes.Multihash(hashes.Sha256, digest))),
    )
  })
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
  use map <- result.try(canonical_map(list.append(pairs, [sigs])))
  encode.to_bit_array(map)
  |> result.map_error(encode_error)
}

/// The envelope's contents: the record and its signatures. The signatures
/// come back separately because they are bound to the canonical bytes of the
/// decoded record, not to the envelope's own bytes.
pub fn decode(bytes: BitArray) -> Result(#(ns.Record, List(BitArray)), String) {
  use value <- result.try(decode_cbor(bytes))
  use map <- result.try(as_map(value))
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
  use value <- result.try(decode_cbor(bytes))
  use map <- result.try(as_map(value))
  record_from_map(map)
}

/// Verify an envelope against the keys that may have signed it:
///
/// - the record inside must decode, and its canonical bytes must re-derive
///   from what decoded - tampering with the envelope changes the record,
///   which changes the bytes the signatures cover, which refuses them;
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
  use #(record, signatures) <- result.try(decode(bytes))
  use canonical_bytes <- result.try(canonical(record))
  let verifies = fn(public_key: eddsa.PublicKey, signature: BitArray) -> Bool {
    eddsa.verify(public_key, canonical_bytes, signature)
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
  Ok([
    #(gbor.CBString("spec"), gbor.CBString(record.spec)),
    #(gbor.CBString("name"), gbor.CBString(record.name)),
    #(gbor.CBString("seq"), gbor.CBInt(record.seq)),
    #(gbor.CBString("prev"), option_cid_to_cbor(record.prev)),
    #(gbor.CBString("issued"), gbor.CBInt(record.issued)),
    #(gbor.CBString("expires"), option_int_to_cbor(record.expires)),
    #(gbor.CBString("releases"), releases),
    #(gbor.CBString("latest"), gbor.CBString(record.latest)),
    #(gbor.CBString("keys"), keys),
  ])
}

fn releases_to_cbor(
  releases: Dict(String, v1.Cid),
) -> Result(gbor.CBOR, String) {
  releases
  |> dict.to_list()
  |> list.map(fn(entry) { #(gbor.CBString(entry.0), cid_to_cbor(entry.1)) })
  |> canonical_map()
}

fn keys_to_cbor(keys: ns.Keys) -> Result(gbor.CBOR, String) {
  canonical_map([
    #(gbor.CBString("active"), gbor.CBString(keys.active)),
    #(gbor.CBString("next"), option_string_to_cbor(keys.next)),
    #(gbor.CBString("threshold"), gbor.CBInt(keys.threshold)),
  ])
}

/// Sort a map's pairs by the ENCODED bytes of their keys, and wrap them in a
/// CBMap. CBOR maps are canonical only when keys are ordered by their
/// encoded form; gbor encodes in the order it is given, so the ordering is
/// done here - once, for every map, at the one place that builds maps.
fn canonical_map(
  pairs: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(gbor.CBOR, String) {
  use sorted <- result.try(
    list.try_map(pairs, fn(pair) {
      pair.0
      |> encode.to_bit_array()
      |> result.map(fn(encoded) { #(encoded, pair) })
      |> result.map_error(encode_error)
    }),
  )
  Ok(gbor.CBMap(
    sorted
    |> list.sort(fn(a, b) { bit_array.compare(a.0, b.0) })
    |> list.map(fn(entry) { entry.1 }),
  ))
}

/// A CID in the record is a tag-42 link: the multibase identity prefix
/// (0x00) followed by the v1 CID bytes, as a CBOR byte string under tag 42
/// (spec/ns_format.md, "The encoding").
fn cid_to_cbor(cid: v1.Cid) -> gbor.CBOR {
  gbor.CBTagged(cid_tag, gbor.CBBinary(<<0, v1.to_bytes(cid):bits>>))
}

fn cbor_to_cid(value: gbor.CBOR) -> Result(v1.Cid, String) {
  case value {
    gbor.CBTagged(tag, gbor.CBBinary(bytes)) if tag == cid_tag ->
      case bytes {
        <<0, rest:bits>> ->
          case v1.from_bytes(rest) {
            Ok(#(cid, <<>>)) -> Ok(cid)
            Ok(#(_, trailing)) ->
              Error(
                "the CID link carries "
                <> int.to_string(bit_array.byte_size(trailing))
                <> " trailing byte(s)",
              )
            Error(reason) -> Error(reason)
          }
        _ ->
          Error("the CID link is missing the multibase identity prefix (0x00)")
      }
    _ -> Error("expected a tag-42 CID link")
  }
}

fn option_cid_to_cbor(maybe: Option(v1.Cid)) -> gbor.CBOR {
  case maybe {
    None -> gbor.CBNull
    Some(cid) -> cid_to_cbor(cid)
  }
}

fn option_int_to_cbor(maybe: Option(Int)) -> gbor.CBOR {
  case maybe {
    None -> gbor.CBNull
    Some(value) -> gbor.CBInt(value)
  }
}

fn option_string_to_cbor(maybe: Option(String)) -> gbor.CBOR {
  case maybe {
    None -> gbor.CBNull
    Some(value) -> gbor.CBString(value)
  }
}

fn encode_error(error: encode.EncodeError) -> String {
  case error {
    encode.EncodeError(message) -> message
  }
}

// -- decoding ---------------------------------------------------------------

fn decode_cbor(bytes: BitArray) -> Result(gbor.CBOR, String) {
  gbor_decode.from_bit_array(bytes)
  |> result.map_error(fn(error) {
    "the bytes are not a CBOR envelope: " <> describe(error)
  })
}

fn describe(error: gbor_decode.CborDecodeError) -> String {
  case error {
    gbor_decode.DynamicDecodeError(_) -> "the document does not decode"
    gbor_decode.MajorTypeError(code) ->
      "major type " <> int.to_string(code) <> " is not supported"
    gbor_decode.ReservedError -> "a reserved value was used"
    gbor_decode.UnimplementedError(message) -> message
    gbor_decode.UnassignedError -> "an unassigned tag was used"
  }
}

fn as_map(value: gbor.CBOR) -> Result(List(#(gbor.CBOR, gbor.CBOR)), String) {
  case value {
    gbor.CBMap(pairs) -> Ok(pairs)
    _ -> Error("the envelope is not a CBOR map")
  }
}

fn field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(gbor.CBOR, String) {
  case list.key_find(map, gbor.CBString(name)) {
    Ok(value) -> Ok(value)
    Error(Nil) -> Error("the record is missing the field " <> name)
  }
}

fn int_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(Int, String) {
  use value <- result.try(field(map, name))
  case value {
    gbor.CBInt(number) -> Ok(number)
    _ -> Error("the field " <> name <> " is not an integer")
  }
}

fn string_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(String, String) {
  use value <- result.try(field(map, name))
  case value {
    gbor.CBString(text) -> Ok(text)
    _ -> Error("the field " <> name <> " is not a string")
  }
}

fn option_cid_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(Option(v1.Cid), String) {
  use value <- result.try(field(map, name))
  case value {
    gbor.CBNull -> Ok(None)
    other -> result.map(cbor_to_cid(other), Some)
  }
}

fn option_int_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(Option(Int), String) {
  use value <- result.try(field(map, name))
  case value {
    gbor.CBNull -> Ok(None)
    gbor.CBInt(number) -> Ok(Some(number))
    _ -> Error("the field " <> name <> " is neither an integer nor null")
  }
}

fn option_string_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(Option(String), String) {
  use value <- result.try(field(map, name))
  case value {
    gbor.CBNull -> Ok(None)
    gbor.CBString(text) -> Ok(Some(text))
    _ -> Error("the field " <> name <> " is neither a string nor null")
  }
}

fn record_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(ns.Record, String) {
  use spec <- result.try(string_field(map, "spec"))
  use name <- result.try(string_field(map, "name"))
  use seq <- result.try(int_field(map, "seq"))
  use prev <- result.try(option_cid_field(map, "prev"))
  use issued <- result.try(int_field(map, "issued"))
  use expires <- result.try(option_int_field(map, "expires"))
  use releases <- result.try(releases_from_map(map))
  use latest <- result.try(string_field(map, "latest"))
  use keys <- result.try(keys_from_map(map))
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
  ))
}

fn releases_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(Dict(String, v1.Cid), String) {
  use value <- result.try(field(map, "releases"))
  use pairs <- result.try(as_map_value(value))
  list.try_map(pairs, fn(entry) {
    case entry {
      #(gbor.CBString(token), link) ->
        result.map(cbor_to_cid(link), fn(cid) { #(token, cid) })
      _ -> Error("a release token is not a string")
    }
  })
  |> result.map(dict.from_list)
}

fn keys_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(ns.Keys, String) {
  use value <- result.try(field(map, "keys"))
  use pairs <- result.try(as_map_value(value))
  use active <- result.try(string_field(pairs, "active"))
  use threshold <- result.try(int_field(pairs, "threshold"))
  use next <- result.try(option_string_field(pairs, "next"))
  Ok(ns.Keys(active: active, threshold: threshold, next: next))
}

fn signatures_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(List(BitArray), String) {
  use value <- result.try(field(map, "sigs"))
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

fn as_map_value(
  value: gbor.CBOR,
) -> Result(List(#(gbor.CBOR, gbor.CBOR)), String) {
  case value {
    gbor.CBMap(pairs) -> Ok(pairs)
    _ -> Error("a nested value is not a CBOR map")
  }
}
