//// The signed half of M2's record track, chunk a2: canonical bytes, the
//// record CID, ed25519 signatures, the envelope and the envelope's verify.
//// One test per rule spec/ns_format.md names, plus the round trips that
//// bind them together.

import gbor
import gbor/decode
import gbor/encode
import gleam/crypto
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleeunit/should
import kryptos/eddsa
import loam/ns
import loam/ns_record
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

fn record(seq: Int, prev: Option(v1.Cid)) -> ns.Record {
  ns.Record(
    spec: ns.spec,
    name: "math",
    seq: seq,
    prev: prev,
    issued: 1000,
    expires: None,
    releases: dict.from_list([
      #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
      #("2.0.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
    ]),
    latest: "2.0.0",
    keys: ns.Keys(active: "key-a", threshold: 1, next: None),
  )
}

fn run_cid(record: ns.Record) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(record))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

pub fn the_canonical_form_is_deterministic_test() {
  // The same record, built twice, always produces the same bytes: the CID
  // and the signatures are only stable if the form is.
  should.equal(
    ns_record.canonical(record(1, None)),
    ns_record.canonical(record(1, None)),
  )
}

pub fn the_canonical_form_sorts_keys_by_their_encoded_bytes_test() {
  // CBOR maps are canonical only when keys are ordered by their encoded
  // bytes. The encoded form of a short string is 0x60 + length then UTF-8,
  // so the order falls out of the length and the letters: seq (3) <
  // keys/name/prev/spec (4) < issued/latest (6) < expires (7) < releases
  // (8); within the equal-length groups, by the first differing byte.
  let assert Ok(bytes) = ns_record.canonical(record(1, None))
  let assert Ok(gbor.CBMap(pairs)) = decode.from_bit_array(bytes)
  let keys = list.map(pairs, fn(pair) { pair.0 })
  let assert [
    gbor.CBString("seq"),
    gbor.CBString("keys"),
    gbor.CBString("name"),
    gbor.CBString("prev"),
    gbor.CBString("spec"),
    gbor.CBString("issued"),
    gbor.CBString("latest"),
    gbor.CBString("expires"),
    gbor.CBString("releases"),
  ] = keys
}

pub fn the_record_cid_is_the_hash_of_the_canonical_bytes_test() {
  // The CID carries the DAG-CBOR multicodec, and its digest is exactly the
  // SHA-256 of the canonical bytes - checked against a hash computed
  // independently of the effect path.
  let signed = record(1, Some(cid(9)))
  let assert Ok(bytes) = ns_record.canonical(signed)
  let calculated = run_cid(signed)
  let expected =
    v1.Cid(
      content_type: ns_record.record_code,
      content: hashes.Multihash(
        algorithm: hashes.Sha256,
        digest: crypto.hash(crypto.Sha256, bytes),
      ),
    )
  should.equal(calculated, expected)
  should.equal(calculated, run_cid(signed))
}

pub fn different_records_get_different_cids_test() {
  should.not_equal(run_cid(record(1, None)), run_cid(record(2, None)))
}

pub fn a_signature_verifies_against_the_record_it_signed_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1, None)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  should.be_true(ns_record.verify(public_key, signed, signature))
}

pub fn a_tampered_record_refuses_its_signature_test() {
  // The signature covers the canonical bytes: a different record - even a
  // one-better record, seq 2 instead of seq 1 - refuses the signature.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let assert Ok(signature) = ns_record.sign(record(1, None), private_key)
  should.be_false(ns_record.verify(public_key, record(2, None), signature))
}

pub fn a_wrong_key_refuses_the_signature_test() {
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(_, other_public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let assert Ok(signature) = ns_record.sign(record(1, None), private_key)
  should.be_false(ns_record.verify(other_public_key, record(1, None), signature))
}

pub fn an_envelope_round_trips_the_record_and_its_signatures_test() {
  // The record carries CIDs (prev and the release links, tag-42 encoded);
  // the envelope round trip must bring them back exactly, and the
  // signatures come back beside the record, not inside it.
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1, Some(cid(9)))
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(bytes) = ns_record.envelope(signed, [signature])
  let assert Ok(#(decoded, signatures)) = ns_record.decode(bytes)
  should.equal(decoded, signed)
  should.equal(signatures, [signature])
}

fn record_two_of_two() -> ns.Record {
  ns.Record(
    spec: ns.spec,
    name: "math",
    seq: 1,
    prev: None,
    issued: 1000,
    expires: None,
    releases: dict.from_list([
      #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
      #("2.0.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
    ]),
    latest: "2.0.0",
    keys: ns.Keys(active: "key-a", threshold: 2, next: None),
  )
}

pub fn an_envelope_below_the_threshold_is_refused_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record_two_of_two()
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(bytes) = ns_record.envelope(signed, [signature])
  should.be_error(ns_record.verify_envelope(bytes, [#("key-a", public_key)]))
}

pub fn an_envelope_meeting_the_threshold_verifies_test() {
  // Two keys, two signatures, threshold 2: the envelope carries enough
  // signatures, and one of them is from the record's active key.
  let #(private_a, public_a) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(private_b, public_b) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record_two_of_two()
  let assert Ok(signature_a) = ns_record.sign(signed, private_a)
  let assert Ok(signature_b) = ns_record.sign(signed, private_b)
  let assert Ok(bytes) = ns_record.envelope(signed, [signature_a, signature_b])
  should.be_ok(
    ns_record.verify_envelope(bytes, [
      #("key-a", public_a),
      #("key-b", public_b),
    ]),
  )
}

pub fn an_envelope_without_the_active_key_is_refused_test() {
  // The threshold can be met by signatures that are not the active key's:
  // the record still refuses, because a record is only evidence when the
  // key it names signed it.
  let #(private_b, public_b) = eddsa.generate_key_pair(eddsa.Ed25519)
  let assert Ok(signature) = ns_record.sign(record(1, None), private_b)
  let assert Ok(bytes) = ns_record.envelope(record(1, None), [signature])
  should.be_error(ns_record.verify_envelope(bytes, [#("key-b", public_b)]))
}

pub fn tampering_with_the_envelope_breaks_verification_test() {
  // Replace `issued` with a different integer and re-encode: the decoded
  // record is no longer the record the signature covers, so the signature
  // refuses. The envelope is tamper-evident through the signature, not
  // through a MAC of its own bytes.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1, None)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(bytes) = ns_record.envelope(signed, [signature])
  let assert Ok(gbor.CBMap(pairs)) = decode.from_bit_array(bytes)
  let tampered_pairs =
    list.map(pairs, fn(pair) {
      case pair {
        #(gbor.CBString("issued"), _) -> #(
          gbor.CBString("issued"),
          gbor.CBInt(999),
        )
        other -> other
      }
    })
  let assert Ok(tampered) = encode.to_bit_array(gbor.CBMap(tampered_pairs))
  should.be_error(ns_record.verify_envelope(tampered, [#("key-a", public_key)]))
}

pub fn decode_refuses_bytes_that_are_not_an_envelope_test() {
  should.be_error(ns_record.decode(<<1, 2, 3>>))
}
