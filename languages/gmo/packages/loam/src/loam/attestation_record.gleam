//// The attestation record: the signed form of an attestation statement.
////
//// The container (`loam/attestation`) carries subject, predicateType and
//// predicate - content, content-addressed by the statement's canonical
//// bytes. It carries no issuer, no `issued` and no signature, and the
//// container is closed: the issuer keying, the issuance time and the signed
//// record are this layer's, beside it, on the pattern the namespace record
//// already set (`loam/ns_record`):
////
//// - the record is a DAG-CBOR map - `issued`, `issuer` (the raw ed25519
////   public key bytes), `statement` (the statement's canonical bytes) - and
////   its CID is the hash of those canonical bytes;
//// - the envelope is that map plus a `sigs` array; the signatures cover the
////   record, taken from the RECEIVED bytes minus `sigs`, never bytes
////   re-derived from a decoded record - unknown fields stay inside the
////   signed bytes, so a tampered field, known or unknown, refuses;
//// - verification is "at least one signature verifies against the key the
////   record names as issuer": the key travels with the attestation, and
////   whether that key is TRUSTED is the policy's answer, not this module's.
////
//// What this module deliberately does NOT do: it does not decide trust (the
//// policy file does), it does not store anything (`loam/attestation_store`
//// does), and it does not enforce the predicate catalogue (the tooling ships
//// `repro/v1` and `test/v1`; the container remains generic, and a predicate
//// format published is a compatibility surface, so nothing here refuses a
//// well-formed statement of another kind).

import gbor
import gleam/bit_array
import gleam/list
import gleam/result
import kryptos/eddsa
import loam/attestation
import loam/cbor
import loam/system
import multiformats/cid/v1

/// The attestation record: the statement's canonical bytes, the issuer's
/// public key (raw bytes), and the issuance time in Unix seconds.
pub type AttestationRecord {
  AttestationRecord(
    /// The statement's canonical bytes - the content the statement CID names.
    statement: BitArray,
    /// The issuer's ed25519 public key, raw bytes.
    issuer: BitArray,
    /// Unix seconds.
    issued: Int,
  )
}

/// The record's canonical bytes: the three fields as a DAG-CBOR map, keys
/// sorted by their encoded bytes. The same record always produces the same
/// bytes, and those bytes are what the CID hashes and the signatures cover.
pub fn canonical(record: AttestationRecord) -> Result(BitArray, String) {
  use map <- result.try(
    cbor.canonical_map([
      #(gbor.CBString("issued"), gbor.CBInt(record.issued)),
      #(gbor.CBString("issuer"), gbor.CBBinary(record.issuer)),
      #(gbor.CBString("statement"), gbor.CBBinary(record.statement)),
    ]),
  )
  cbor.to_bit_array(map)
}

/// The record's CID: SHA-256 over the canonical bytes, in a v1 CID with the
/// DAG-CBOR multicodec - the same construction the namespace record uses.
pub fn record_cid(
  record: AttestationRecord,
) -> system.Effect(Result(v1.Cid, String)) {
  case canonical(record) {
    Error(reason) -> system.Done(Error(reason))
    Ok(bytes) -> cbor.cid_of_canonical_bytes(bytes)
  }
}

/// ed25519 over the canonical record bytes. The signature proves the issuer
/// signed these bytes; it says nothing about whether the issuer is trusted -
/// that is the policy's answer.
pub fn sign(
  record: AttestationRecord,
  private_key: eddsa.PrivateKey,
) -> Result(BitArray, String) {
  use bytes <- result.try(canonical(record))
  Ok(eddsa.sign(private_key, bytes))
}

/// The envelope: the record's map plus a `sigs` array of ed25519 signatures
/// over the canonical record bytes, sorted with the rest of the keys. The
/// signatures cover the record, not the envelope.
pub fn envelope(
  record: AttestationRecord,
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

/// The envelope's contents: the record and its signatures.
pub fn decode(
  bytes: BitArray,
) -> Result(#(AttestationRecord, List(BitArray)), String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
  use record <- result.try(record_from_map(map))
  use signatures <- result.try(signatures_from_map(map))
  Ok(#(record, signatures))
}

/// The canonical bytes the signatures cover, taken from the RECEIVED bytes
/// rather than re-derived from a decoded record: the document's map with the
/// `sigs` pair removed, re-canonicalised. Unknown fields stay inside the
/// signed bytes, so an evolved record still verifies, and a tampered unknown
/// field still refuses - the rule `loam/ns_record` set for the record tier.
pub fn signed_bytes(bytes: BitArray) -> Result(BitArray, String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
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

/// Verify an envelope: the signatures must verify over the signed bytes taken
/// from the RECEIVED bytes, and at least one must verify against the key the
/// record names as issuer. The issuer key must be an ed25519 public key - a
/// record whose issuer is not one verifies nothing.
pub fn verify(bytes: BitArray) -> Result(Nil, String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
  use signed <- result.try(signed_bytes_of_map(map))
  use signatures <- result.try(signatures_from_map(map))
  use issuer <- result.try(binary_field(map, "issuer"))
  use public_key <- result.try(issuer_key(issuer))
  case signatures {
    [] -> Error("the attestation carries no signature")
    _ ->
      case
        list.any(signatures, fn(signature) {
          eddsa.verify(public_key, signed, signature)
        })
      {
        True -> Ok(Nil)
        False -> Error("no signature verifies against the record's issuer key")
      }
  }
}

/// The statement an envelope carries, decoded: the subject and the predicate
/// type live there, not in the record.
pub fn statement_of(bytes: BitArray) -> Result(attestation.Statement, String) {
  use record <- result.try(record_field(bytes))
  attestation.decode(record.statement)
}

/// The record's statement, and only if it is canonically encoded: the bytes
/// the record carries must be exactly what the statement re-canonicalises
/// to. A record whose statement is not canonical names two answers for one
/// subject - the bytes it carries and the bytes the encoder writes - and
/// every address derived from one disagrees with the other.
pub fn statement_is_canonical(
  record: AttestationRecord,
) -> Result(Nil, String) {
  attestation.is_canonical(record.statement)
}

/// The issuer key as hex: total to encode, total to decode, and the same
/// form the trust pins and the policy file use.
pub fn issuer_hex(record: AttestationRecord) -> String {
  bit_array.base16_encode(record.issuer)
}

fn record_pairs(
  record: AttestationRecord,
) -> Result(List(#(gbor.CBOR, gbor.CBOR)), String) {
  Ok([
    #(gbor.CBString("issued"), gbor.CBInt(record.issued)),
    #(gbor.CBString("issuer"), gbor.CBBinary(record.issuer)),
    #(gbor.CBString("statement"), gbor.CBBinary(record.statement)),
  ])
}

fn record_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(AttestationRecord, String) {
  use statement <- result.try(binary_field(map, "statement"))
  use issuer <- result.try(binary_field(map, "issuer"))
  use issued <- result.try(cbor.int_field(map, "issued"))
  Ok(AttestationRecord(statement:, issuer:, issued:))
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

fn record_field(bytes: BitArray) -> Result(AttestationRecord, String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
  record_from_map(map)
}

fn binary_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(BitArray, String) {
  use value <- result.try(cbor.field(map, name))
  case value {
    gbor.CBBinary(bytes) -> Ok(bytes)
    _ -> Error("the field " <> name <> " is not a byte string")
  }
}

fn issuer_key(issuer: BitArray) -> Result(eddsa.PublicKey, String) {
  case eddsa.public_key_from_bytes(eddsa.Ed25519, issuer) {
    Ok(key) ->
      case eddsa.public_key_curve(key) == eddsa.Ed25519 {
        True -> Ok(key)
        False -> Error("the issuer key is not ed25519")
      }
    Error(Nil) ->
      Error(
        "the issuer is not an ed25519 public key: it must be the 32 raw bytes of the public point",
      )
  }
}
