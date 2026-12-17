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
import gleam/result
import gleeunit/should
import kryptos/eddsa
import loam/cbor
import loam/ns
import loam/ns_errors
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
    gateways: [],
    domain: None,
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
    gateways: [],
    domain: None,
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

// -- the extension rule: verification over the received bytes ------------
//
// spec/ns_format.md, "Extension rule": the version that introduces unknown
// fields verifies against the received bytes, not re-derived bytes. These
// tests build a record carrying a field this reader does not know and pin
// that it verifies - and that it is not tamperable.

fn record_map_pairs(
  record: ns.Record,
) -> Result(List(#(gbor.CBOR, gbor.CBOR)), String) {
  use canonical <- result.try(ns_record.canonical(record))
  use value <- result.try(cbor.decode(canonical))
  cbor.as_map(value)
}

fn extended_envelope(
  signed: ns.Record,
  private_key: eddsa.PrivateKey,
  extra_key: String,
  extra_value: gbor.CBOR,
) -> Result(BitArray, String) {
  use pairs <- result.try(record_map_pairs(signed))
  let extended_pairs =
    list.append(pairs, [#(gbor.CBString(extra_key), extra_value)])
  use extended_map <- result.try(cbor.canonical_map(extended_pairs))
  use extended <- result.try(cbor.to_bit_array(extended_map))
  let signature = eddsa.sign(private_key, extended)
  envelope_bytes(extended_pairs, [signature])
}

fn envelope_bytes(
  pairs: List(#(gbor.CBOR, gbor.CBOR)),
  signatures: List(BitArray),
) -> Result(BitArray, String) {
  let sigs = #(
    gbor.CBString("sigs"),
    gbor.CBArray(list.map(signatures, gbor.CBBinary)),
  )
  use map <- result.try(cbor.canonical_map(list.append(pairs, [sigs])))
  cbor.to_bit_array(map)
}

pub fn an_envelope_carrying_an_unknown_field_still_verifies_test() {
  // The extension rule: the unknown field is inside the signed bytes, so
  // the envelope verifies over the received bytes, and the typed record
  // reads with the unknown field dropped.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let assert Ok(bytes) =
    extended_envelope(record(1, None), private_key, "future", gbor.CBInt(42))
  should.be_ok(ns_record.verify_envelope(bytes, [#("key-a", public_key)]))
  let assert Ok(#(decoded, _)) = ns_record.decode(bytes)
  should.equal(decoded, record(1, None))
}

pub fn an_unknown_field_is_covered_by_the_signature_test() {
  // Raw-field preservation does not make unknown fields tamperable:
  // changing the unknown field changes the received bytes the signatures
  // cover, so verification refuses.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let assert Ok(bytes) =
    extended_envelope(record(1, None), private_key, "future", gbor.CBInt(42))
  let assert Ok(gbor.CBMap(pairs)) = decode.from_bit_array(bytes)
  let tampered_pairs =
    list.map(pairs, fn(pair) {
      case pair {
        #(gbor.CBString("future"), _) -> #(
          gbor.CBString("future"),
          gbor.CBInt(43),
        )
        other -> other
      }
    })
  let assert Ok(tampered) = encode.to_bit_array(gbor.CBMap(tampered_pairs))
  should.be_error(ns_record.verify_envelope(tampered, [#("key-a", public_key)]))
}

pub fn signed_record_bytes_are_the_signed_bytes_from_the_received_bytes_test() {
  // Bare record bytes: the record's own canonical bytes. Envelope bytes:
  // the same bytes, `sigs` removed.
  let signed = record(1, None)
  let assert Ok(canonical) = ns_record.canonical(signed)
  should.equal(ns_record.signed_record_bytes(canonical), Ok(canonical))
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  should.equal(ns_record.signed_record_bytes(envelope), Ok(canonical))
}

// -- the ns/2 extension: the carriage ladder on the wire (T14) -------------

fn record_ns2(gateways: List(String)) -> ns.Record {
  ns.Record(..record(1, None), spec: ns.spec_ns2, gateways: gateways)
}

/// A map with the ns/1 field set, a chosen spec, and optionally a gateways
/// key: the form a confused or hand-edited record carries, to exercise the
/// decoder's spec-dependent rules without a publisher that would emit it.
fn map_with_spec(spec: String, gateways: Option(List(String))) -> BitArray {
  let releases = unwrap_result(cbor.canonical_map([]))
  let keys =
    unwrap_result(
      cbor.canonical_map([
        #(gbor.CBString("active"), gbor.CBString("key-a")),
        #(gbor.CBString("next"), cbor.option_string_to_cbor(None)),
        #(gbor.CBString("threshold"), gbor.CBInt(1)),
      ]),
    )
  let pairs = [
    #(gbor.CBString("spec"), gbor.CBString(spec)),
    #(gbor.CBString("name"), gbor.CBString("math")),
    #(gbor.CBString("seq"), gbor.CBInt(1)),
    #(gbor.CBString("prev"), cbor.option_cid_to_cbor(None)),
    #(gbor.CBString("issued"), gbor.CBInt(1000)),
    #(gbor.CBString("expires"), cbor.option_int_to_cbor(None)),
    #(gbor.CBString("releases"), releases),
    #(gbor.CBString("latest"), gbor.CBString("1.0.0")),
    #(gbor.CBString("keys"), keys),
  ]
  let pairs = case gateways {
    Some(urls) ->
      list.append(pairs, [
        #(
          gbor.CBString("gateways"),
          gbor.CBArray(list.map(urls, gbor.CBString)),
        ),
      ])
    None -> pairs
  }
  let assert Ok(map) = cbor.canonical_map(pairs)
  let assert Ok(bytes) = cbor.to_bit_array(map)
  bytes
}

fn unwrap_result(result: Result(a, String)) -> a {
  let assert Ok(value) = result
  value
}

pub fn an_ns2_record_round_trips_its_gateways_test() {
  // The ladder rides the signed bytes like every other field: canonical
  // bytes in, the same list out, and the record is well-formed.
  let gateways = ["https://hub.example", "https://mirror.example"]
  let signed = record_ns2(gateways)
  let assert Ok(canonical) = ns_record.canonical(signed)
  let assert Ok(decoded) = ns_record.decode_record(canonical)
  should.equal(decoded.gateways, gateways)
  should.equal(decoded.spec, ns.spec_ns2)
  should.equal(ns.record_problem(decoded), None)
}

pub fn an_ns2_envelope_round_trips_its_gateways_test() {
  // The envelope form carries the ladder too - signatures cover the bytes
  // the ladder lives in, so a gateway change is a record change.
  let gateways = ["https://hub.example"]
  let signed = record_ns2(gateways)
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let assert Ok(#(decoded, _)) = ns_record.decode(envelope)
  should.equal(decoded.gateways, gateways)
}

pub fn ns1_bytes_carry_no_gateways_field_test() {
  // ns/1 bytes stay exactly what they have always been, so existing chains
  // keep their CIDs: the canonical form of an ns/1 record has no `gateways`
  // key at all.
  let assert Ok(canonical) = ns_record.canonical(record(1, None))
  let assert Ok(gbor.CBMap(pairs)) = decode.from_bit_array(canonical)
  should.equal(list.key_find(pairs, gbor.CBString("gateways")), Error(Nil))
}

pub fn an_ns2_record_without_the_gateways_field_is_refused_test() {
  // The ladder is required in ns/2: a record carrying the spec string
  // without the field is not an ns/2 record.
  should.be_error(ns_record.decode_record(map_with_spec(ns.spec_ns2, None)))
}

pub fn an_ns1_record_carrying_gateways_is_a_confused_shape_test() {
  // The field decodes (the typed reader reads what the bytes carry), and
  // `record_problem` refuses the shape: the ladder is an ns/2 field.
  let gateways = ["https://hub.example"]
  let assert Ok(decoded) =
    ns_record.decode_record(map_with_spec(ns.spec, Some(gateways)))
  should.equal(decoded.gateways, gateways)
  should.equal(ns.record_problem(decoded), Some(ns.GatewaysNeedNs2))
}

pub fn gateways_need_ns2_classifies_as_corrupt_test() {
  // A confused shape is a format failure: the bytes are not a record of
  // this spec, and the next mirror is the fall-through.
  should.equal(ns_errors.classify(ns.GatewaysNeedNs2), ns_errors.Corrupt)
}

// -- the ns/2 extension: the domain field on the wire (T16) ----------------

/// A map with the ns/1 field set, a chosen spec, and optionally a domain
/// key: the form a confused or hand-edited record carries, to exercise the
/// decoder's domain rules without a publisher that would emit it.
fn map_with_domain(spec: String, domain: gbor.CBOR) -> BitArray {
  let releases = unwrap_result(cbor.canonical_map([]))
  let keys =
    unwrap_result(
      cbor.canonical_map([
        #(gbor.CBString("active"), gbor.CBString("key-a")),
        #(gbor.CBString("next"), cbor.option_string_to_cbor(None)),
        #(gbor.CBString("threshold"), gbor.CBInt(1)),
      ]),
    )
  let pairs = [
    #(gbor.CBString("spec"), gbor.CBString(spec)),
    #(gbor.CBString("name"), gbor.CBString("math")),
    #(gbor.CBString("seq"), gbor.CBInt(1)),
    #(gbor.CBString("prev"), cbor.option_cid_to_cbor(None)),
    #(gbor.CBString("issued"), gbor.CBInt(1000)),
    #(gbor.CBString("expires"), cbor.option_int_to_cbor(None)),
    #(gbor.CBString("releases"), releases),
    #(gbor.CBString("latest"), gbor.CBString("1.0.0")),
    #(gbor.CBString("keys"), keys),
    #(gbor.CBString("domain"), domain),
  ]
  let assert Ok(map) = cbor.canonical_map(pairs)
  unwrap_result(cbor.to_bit_array(map))
}

pub fn an_ns2_record_with_a_domain_round_trips_test() {
  let with_domain = ns.Record(..record_ns2([]), domain: Some("example.com"))
  let assert Ok(canonical) = ns_record.canonical(with_domain)
  let assert Ok(decoded) = ns_record.decode_record(canonical)
  should.equal(decoded.domain, Some("example.com"))
  should.equal(ns.record_problem(decoded), None)
}

pub fn an_ns2_record_without_a_domain_carries_no_domain_key_test() {
  // "String or absent" (spec/ns_format.md, ns/2 `domain`): absent means no
  // key at all, never a null - the wire stays minimal.
  let assert Ok(canonical) = ns_record.canonical(record_ns2([]))
  let assert Ok(gbor.CBMap(pairs)) = decode.from_bit_array(canonical)
  should.equal(list.key_find(pairs, gbor.CBString("domain")), Error(Nil))
}

pub fn an_ns1_record_with_a_domain_drops_the_field_from_its_bytes_test() {
  // ns/1 bytes stay exactly what they have always been: the domain is an
  // ns/2 field, so an ns/1 record carrying one encodes without it - the
  // confused shape is refused by `record_problem` on the typed record, and
  // the wire never carries a field ns/1 readers would not understand.
  let with_domain = ns.Record(..record(1, None), domain: Some("example.com"))
  let without = record(1, None)
  let assert Ok(canonical_with) = ns_record.canonical(with_domain)
  let assert Ok(canonical_without) = ns_record.canonical(without)
  should.equal(canonical_with, canonical_without)
}

pub fn an_ns1_record_carrying_a_domain_on_the_wire_is_a_confused_shape_test() {
  // The field decodes (the typed reader reads what the bytes carry), and
  // `record_problem` refuses the shape: the domain is an ns/2 field.
  let assert Ok(decoded) =
    ns_record.decode_record(map_with_domain(
      ns.spec,
      gbor.CBString("example.com"),
    ))
  should.equal(decoded.domain, Some("example.com"))
  should.equal(ns.record_problem(decoded), Some(ns.DomainNeedNs2))
}

pub fn a_non_string_domain_field_is_refused_test() {
  // "String or absent": anything else - null, an integer, a map - is not a
  // domain the resolver can use, and the decoder refuses the bytes.
  should.be_error(
    ns_record.decode_record(map_with_domain(ns.spec_ns2, gbor.CBNull)),
  )
  should.be_error(
    ns_record.decode_record(map_with_domain(ns.spec_ns2, gbor.CBInt(7))),
  )
}

pub fn domain_classifications_test() {
  // The three new record-side problems and their classes: a confused shape
  // is a format failure (Corrupt, falls through); a hostile domain shape
  // and a failed bidirectional binding are authority failures (Unauthorized,
  // never fall through - the taxonomy's one rule).
  should.equal(ns_errors.classify(ns.DomainNeedNs2), ns_errors.Corrupt)
  should.equal(
    ns_errors.classify(ns.BadDomain("example.com/path")),
    ns_errors.Unauthorized,
  )
  should.equal(
    ns_errors.classify(ns.DomainNotBound("the binding names another record")),
    ns_errors.Unauthorized,
  )
}

pub fn the_domain_field_rides_under_the_signature_and_the_cid_test() {
  // The domain is a record field under the churn rule: different domains
  // give different canonical bytes and different CIDs, and the signatures
  // cover the domain like every other field.
  let with_domain = ns.Record(..record_ns2([]), domain: Some("example.com"))
  let with_other = ns.Record(..record_ns2([]), domain: Some("other.example"))
  should.be_true(run_cid(with_domain) != run_cid(with_other))
  let #(private_key, _public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let assert Ok(signature) = ns_record.sign(with_domain, private_key)
  let assert Ok(envelope) = ns_record.envelope(with_domain, [signature])
  let assert Ok(canonical) = ns_record.canonical(with_domain)
  // The signed bytes are the canonical bytes - domain included - so a
  // forwarder that re-encoded from a decoded record would drop the field
  // and break verification; the envelope path signs the RECEIVED bytes.
  should.equal(ns_record.signed_record_bytes(envelope), Ok(canonical))
}
