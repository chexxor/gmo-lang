//// The CBOR plumbing shared by every content-addressed document in this
//// runtime: the canonical map builder, the tag-42 CID link, and the decode
//// helpers. It exists because the namespace record (ns_record.gleam) and
//// the interface block (iface.gleam) encode the same way - DAG-CBOR, keys
//// sorted by their ENCODED bytes, CIDs as tag-42 links - and the sorting
//// and the link shape are the subtle parts: a document whose canonical form
//// is not THE canonical form gets a CID nothing else can re-derive.
////
//// The rules this module carries, from spec/ns_format.md:
////
//// - canonical maps: keys sorted by their encoded bytes. gbor's encoder
////   preserves the order it is given, so the sorting is the constructor's
////   job, done here once for every map;
//// - CID links: tag 42, a CBOR byte string whose bytes are the multibase
////   identity prefix (0x00) followed by the v1 CID bytes;
//// - the CID of canonical bytes: SHA-256 in a v1 CID carrying the
////   DAG-CBOR multicodec (0x71) - built directly, not through
////   `eyg/ir/cid.from_block`, which hardcodes the DAG-JSON codec for IR
////   blocks.

import gbor
import gbor/decode as gbor_decode
import gbor/encode
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import loam/system
import midas/effect
import multiformats/cid/v1
import multiformats/hashes

/// The DAG-CBOR multicodec. Record and interface-block CIDs carry this code.
pub const dag_cbor_code: Int = 0x71

/// CBOR tag 42 - "IPLD content identifier" in the CBOR tags registry.
const cid_tag: Int = 42

/// Encode a CBOR value, with the codec's errors turned into the project's
/// plain-String shape.
pub fn to_bit_array(value: gbor.CBOR) -> Result(BitArray, String) {
  encode.to_bit_array(value)
  |> result.map_error(encode_error)
}

/// Sort a map's pairs by the ENCODED bytes of their keys, and wrap them in a
/// CBMap. CBOR maps are canonical only when keys are ordered by their
/// encoded form; gbor encodes in the order it is given, so the ordering is
/// done here - once, for every map, at the one place that builds maps.
pub fn canonical_map(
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

/// A CID in a content-addressed document is a tag-42 link: the multibase
/// identity prefix (0x00) followed by the v1 CID bytes, as a CBOR byte
/// string under tag 42 (spec/ns_format.md, "The encoding").
pub fn cid_to_cbor(cid: v1.Cid) -> gbor.CBOR {
  gbor.CBTagged(cid_tag, gbor.CBBinary(<<0, v1.to_bytes(cid):bits>>))
}

pub fn cbor_to_cid(value: gbor.CBOR) -> Result(v1.Cid, String) {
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

pub fn option_cid_to_cbor(maybe: Option(v1.Cid)) -> gbor.CBOR {
  case maybe {
    None -> gbor.CBNull
    Some(cid) -> cid_to_cbor(cid)
  }
}

pub fn option_int_to_cbor(maybe: Option(Int)) -> gbor.CBOR {
  case maybe {
    None -> gbor.CBNull
    Some(value) -> gbor.CBInt(value)
  }
}

pub fn option_string_to_cbor(maybe: Option(String)) -> gbor.CBOR {
  case maybe {
    None -> gbor.CBNull
    Some(value) -> gbor.CBString(value)
  }
}

/// The CID canonical DAG-CBOR bytes hash to: SHA-256 in a v1 CID with the
/// DAG-CBOR multicodec. Records and interface blocks share this
/// construction - the bytes are canonical by their constructor's rule, and
/// the CID names exactly those bytes.
pub fn cid_of_canonical_bytes(
  bytes: BitArray,
) -> system.Effect(Result(v1.Cid, String)) {
  system.Hash(effect.Sha256, bytes, fn(digest) {
    system.Done(
      Ok(v1.Cid(dag_cbor_code, hashes.Multihash(hashes.Sha256, digest))),
    )
  })
}

pub fn encode_error(error: encode.EncodeError) -> String {
  case error {
    encode.EncodeError(message) -> message
  }
}

// -- decoding ---------------------------------------------------------------

pub fn decode(bytes: BitArray) -> Result(gbor.CBOR, String) {
  gbor_decode.from_bit_array(bytes)
  |> result.map_error(fn(error) {
    "the bytes are not a CBOR document: " <> describe(error)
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

pub fn as_map(
  value: gbor.CBOR,
) -> Result(List(#(gbor.CBOR, gbor.CBOR)), String) {
  case value {
    gbor.CBMap(pairs) -> Ok(pairs)
    _ -> Error("the document is not a CBOR map")
  }
}

pub fn field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(gbor.CBOR, String) {
  case list.key_find(map, gbor.CBString(name)) {
    Ok(value) -> Ok(value)
    Error(Nil) -> Error("the document is missing the field " <> name)
  }
}

pub fn int_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(Int, String) {
  use value <- result.try(field(map, name))
  case value {
    gbor.CBInt(number) -> Ok(number)
    _ -> Error("the field " <> name <> " is not an integer")
  }
}

pub fn string_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(String, String) {
  use value <- result.try(field(map, name))
  case value {
    gbor.CBString(text) -> Ok(text)
    _ -> Error("the field " <> name <> " is not a string")
  }
}

pub fn option_cid_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(Option(v1.Cid), String) {
  use value <- result.try(field(map, name))
  case value {
    gbor.CBNull -> Ok(None)
    other -> result.map(cbor_to_cid(other), Some)
  }
}

pub fn option_int_field(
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

pub fn option_string_field(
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

pub fn as_map_value(
  value: gbor.CBOR,
) -> Result(List(#(gbor.CBOR, gbor.CBOR)), String) {
  case value {
    gbor.CBMap(pairs) -> Ok(pairs)
    _ -> Error("a nested value is not a CBOR map")
  }
}
