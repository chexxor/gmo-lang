//// The attestation record's contract: the signed form of an attestation
//// statement.
////
//// The record is three fields - the statement's canonical bytes, the
//// issuer's raw ed25519 public key, the issuance time - and the envelope is
//// that map plus `sigs`. The tests pin what the layer claims for itself:
//// the canonical bytes are deterministic and the CID names them; signatures
//// cover the record taken from the RECEIVED bytes (the ns_record raw-field
//// rule: unknown fields stay inside the signed bytes, so tampering refuses);
//// verification is "at least one signature against the key the record
//// names"; and trust is NOT here - the module decides nothing about whom to
//// believe.

import gbor
import gleam/bit_array
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import gleeunit/should
import kryptos/eddsa
import loam/attestation
import loam/attestation_record
import loam/cbor
import loam/sandbox
import loam/system
import multiformats/cid/v1
import multiformats/hashes

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn statement() -> attestation.Statement {
  attestation.repro_statement(
    cid(1),
    cid(2),
    cid(1),
    "1",
    "javascript",
    1_734_336_000,
  )
}

fn statement_bytes() -> BitArray {
  let assert Ok(bytes) = attestation.canonical(statement())
  bytes
}

fn record() -> attestation_record.AttestationRecord {
  attestation_record.AttestationRecord(
    statement: statement_bytes(),
    // 32 raw bytes - the length the ed25519 issuer check requires. The
    // zero point is not a real key; these fixtures never verify against it
    // except to pin that the issuer field is read as raw bytes.
    issuer: <<0:256>>,
    issued: 1_734_336_000,
  )
}

fn record_with_issuer(
  public_key: eddsa.PublicKey,
) -> attestation_record.AttestationRecord {
  attestation_record.AttestationRecord(
    statement: statement_bytes(),
    issuer: eddsa.public_key_to_bytes(public_key),
    issued: 1_734_336_000,
  )
}

// ---------------------------------------------------------------------------
// canonical bytes and the CID
// ---------------------------------------------------------------------------

pub fn canonical_bytes_are_deterministic_test() {
  let assert Ok(first) = attestation_record.canonical(record())
  let assert Ok(second) = attestation_record.canonical(record())
  should.be_true(first == second)
}

pub fn the_record_cid_names_the_canonical_bytes_test() {
  let assert Ok(bytes) = attestation_record.canonical(record())
  let cid_workflow = {
    use named <- system.then(attestation_record.record_cid(record()))
    system.Done(named)
  }
  let assert #(sandbox.Returned(Ok(named)), _) =
    sandbox.run(cid_workflow, sandbox.sandbox())
  let hash_workflow = {
    use calculated <- system.then(cbor.cid_of_canonical_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(hash_workflow, sandbox.sandbox())
  should.equal(v1.to_string(named), v1.to_string(calculated))
}

// ---------------------------------------------------------------------------
// signing and verifying
// ---------------------------------------------------------------------------

pub fn a_signed_envelope_round_trips_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record = record_with_issuer(public_key)
  let assert Ok(signature) = attestation_record.sign(record, private_key)
  let assert Ok(envelope) = attestation_record.envelope(record, [signature])
  // It decodes: the record and the signature come back whole.
  let assert Ok(#(decoded, signatures)) = attestation_record.decode(envelope)
  should.equal(decoded, record)
  should.equal(signatures, [signature])
  // And it verifies: one signature against the key the record names.
  should.equal(attestation_record.verify(envelope), Ok(Nil))
}

pub fn an_envelope_without_signatures_refuses_test() {
  let assert Ok(envelope) = attestation_record.envelope(record(), [])
  should.equal(
    attestation_record.verify(envelope),
    Error("the attestation carries no signature"),
  )
}

pub fn a_tampered_statement_refuses_test() {
  // The signature covers the record; a record whose statement is another
  // one's bytes carries a signature that does not cover it. The other
  // statement is the ns-accept statement - same issuer key, different
  // content.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record_with_issuer(public_key)
  let assert Ok(signature) = attestation_record.sign(signed, private_key)
  let other =
    attestation.ns_accept_statement(cid(9), 1, option.None, 1_734_336_000)
  let assert Ok(other_bytes) = attestation.canonical(other)
  let tampered =
    attestation_record.AttestationRecord(
      statement: other_bytes,
      issuer: eddsa.public_key_to_bytes(public_key),
      issued: 1_734_336_000,
    )
  let assert Ok(envelope) = attestation_record.envelope(tampered, [signature])
  case attestation_record.verify(envelope) {
    Error(reason) ->
      should.be_true(string.contains(reason, "no signature verifies"))
    Ok(Nil) -> panic as "the tampered statement must not verify"
  }
}

pub fn a_swapped_issuer_key_refuses_test() {
  // Signed by one key, the record names another: the signature does not
  // verify against the key the record carries.
  let #(_, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record = record_with_issuer(public_key)
  let assert Ok(signature) = attestation_record.sign(record, private_key)
  let assert Ok(envelope) = attestation_record.envelope(record, [signature])
  case attestation_record.verify(envelope) {
    Error(reason) ->
      should.be_true(string.contains(reason, "no signature verifies"))
    Ok(Nil) -> panic as "the swapped issuer key must not verify"
  }
}

pub fn a_record_naming_a_non_ed25519_key_verifies_nothing_test() {
  // The issuer field is not an ed25519 public key: the record verifies
  // nothing, and the refusal says so.
  let bad =
    attestation_record.AttestationRecord(
      statement: statement_bytes(),
      issuer: <<1, 2, 3>>,
      issued: 1_734_336_000,
    )
  let assert Ok(envelope) = attestation_record.envelope(bad, [<<9:64>>])
  case attestation_record.verify(envelope) {
    Error(reason) ->
      should.be_true(string.contains(reason, "not an ed25519 public key"))
    Ok(Nil) -> panic as "a non-ed25519 issuer key must not verify"
  }
}

// ---------------------------------------------------------------------------
// the raw-field rule: signatures cover the received bytes
// ---------------------------------------------------------------------------

pub fn unknown_fields_stay_inside_the_signed_bytes_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let base = record_with_issuer(public_key)
  // The extended record: the three fields plus an unknown one. The signed
  // bytes are the map without `sigs` - which INCLUDES the unknown field -
  // and the signature is over those bytes.
  let pairs = [
    #(gbor.CBString("issued"), gbor.CBInt(base.issued)),
    #(gbor.CBString("issuer"), gbor.CBBinary(base.issuer)),
    #(gbor.CBString("statement"), gbor.CBBinary(base.statement)),
    #(gbor.CBString("extra"), gbor.CBString("value")),
  ]
  let assert Ok(signed_map) = cbor.canonical_map(pairs)
  let assert Ok(signed) = cbor.to_bit_array(signed_map)
  let signature = eddsa.sign(private_key, signed)
  let assert Ok(envelope) = signed_envelope(pairs, signature)
  // It verifies: the field the signature covered is still there.
  should.equal(attestation_record.verify(envelope), Ok(Nil))
  // Tampering the unknown field refuses: it was inside the signed bytes.
  let tampered_pairs = [
    #(gbor.CBString("issued"), gbor.CBInt(base.issued)),
    #(gbor.CBString("issuer"), gbor.CBBinary(base.issuer)),
    #(gbor.CBString("statement"), gbor.CBBinary(base.statement)),
    #(gbor.CBString("extra"), gbor.CBString("TAMPERED")),
  ]
  let assert Ok(tampered) = signed_envelope(tampered_pairs, signature)
  case attestation_record.verify(tampered) {
    Error(reason) ->
      should.be_true(string.contains(reason, "no signature verifies"))
    Ok(Nil) -> panic as "a tampered unknown field must not verify"
  }
}

fn signed_envelope(
  pairs: List(#(gbor.CBOR, gbor.CBOR)),
  signature: BitArray,
) -> Result(BitArray, String) {
  let sigs = #(gbor.CBString("sigs"), gbor.CBArray([gbor.CBBinary(signature)]))
  case cbor.canonical_map(list.append(pairs, [sigs])) {
    Error(reason) -> Error(reason)
    Ok(map) -> cbor.to_bit_array(map)
  }
}

// ---------------------------------------------------------------------------
// the statement and the issuer, as the tooling reads them
// ---------------------------------------------------------------------------

pub fn statement_of_decodes_the_carried_statement_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record = record_with_issuer(public_key)
  let assert Ok(signature) = attestation_record.sign(record, private_key)
  let assert Ok(envelope) = attestation_record.envelope(record, [signature])
  let assert Ok(decoded) = attestation_record.statement_of(envelope)
  let assert Ok(canonical) = attestation.canonical(decoded)
  should.equal(canonical, record.statement)
}

pub fn issuer_hex_is_total_test() {
  let #(_, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record = record_with_issuer(public_key)
  let hex = attestation_record.issuer_hex(record)
  let assert Ok(bytes) = bit_array.base16_decode(hex)
  should.equal(bytes, eddsa.public_key_to_bytes(public_key))
  should.equal(bit_array.base16_encode(bytes), hex)
}

// ---------------------------------------------------------------------------
// the canonicality rule
// ---------------------------------------------------------------------------

pub fn a_canonical_statement_is_canonical_test() {
  should.equal(attestation.is_canonical(statement_bytes()), Ok(Nil))
  let #(_, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  should.equal(
    attestation_record.statement_is_canonical(record_with_issuer(public_key)),
    Ok(Nil),
  )
}

pub fn a_statement_that_is_not_canonical_is_refused_test() {
  // The fixture statement's map with its keys in non-canonical order: it
  // decodes to the same statement, but it is not what the canonical encoder
  // writes - two answers for one statement. Both the statement layer and the
  // record layer refuse it.
  let assert Ok(non_canonical) = reordered_statement()
  case attestation.is_canonical(non_canonical) {
    Error(reason) ->
      should.be_true(string.contains(reason, "not the canonical encoding"))
    Ok(Nil) -> panic as "the non-canonical statement must be refused"
  }
  let #(_, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record =
    attestation_record.AttestationRecord(
      statement: non_canonical,
      issuer: eddsa.public_key_to_bytes(public_key),
      issued: 1_734_336_000,
    )
  case attestation_record.statement_is_canonical(record) {
    Error(_) -> Nil
    Ok(Nil) ->
      panic as "the record carrying a non-canonical statement must be refused"
  }
}

/// The fixture statement's map with its keys in non-canonical order.
fn reordered_statement() -> Result(BitArray, String) {
  use value <- result.try(cbor.decode(statement_bytes()))
  use map <- result.try(cbor.as_map(value))
  cbor.to_bit_array(gbor.CBMap(list.reverse(map)))
}
