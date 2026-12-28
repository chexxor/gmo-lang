//// Git anchor version A (M2 chunk c): the resolve ladder over a mocked
//// network - pointer, then record bytes, then the checks that make the
//// bytes evidence. One test per taxonomy class the module maps, plus the
//// rotation window.

import gbor
import gleam/bit_array
import gleam/dict
import gleam/http/request
import gleam/http/response
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleeunit/should
import kryptos/eddsa
import loam/anchor
import loam/cbor
import loam/ns
import loam/ns_errors
import loam/ns_record
import loam/sandbox
import loam/system
import midas/effect
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn record(seq: Int) -> ns.Record {
  ns.Record(
    spec: ns.spec,
    name: "math",
    seq: seq,
    prev: None,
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

/// The route table: path -> (status, body). An unmapped path is a 404 -
/// the Absent class - and a network that refuses everything is the
/// Transient class.
fn responder(routes: List(#(String, #(Int, BitArray)))) {
  fn(req: request.Request(BitArray), _) {
    case list.key_find(routes, req.path) {
      Ok(#(status, body)) -> #(
        Ok(response.Response(status: status, headers: [], body: body)),
        Nil,
      )
      Error(Nil) -> #(
        Ok(response.Response(status: 404, headers: [], body: <<>>)),
        Nil,
      )
    }
  }
}

fn refusing_network(_req: request.Request(BitArray), state: Nil) {
  #(Error(effect.NetworkError("the anchor is down")), state)
}

fn run_resolve(
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
  routes: List(#(String, #(Int, BitArray))),
) -> Result(anchor.Resolved, ns_errors.Class) {
  let workflow = {
    use resolved <- system.then(anchor.resolve(
      origin.https("anchor.example"),
      name,
      keys,
    ))
    system.Done(resolved)
  }
  let assert #(sandbox.Returned(resolved), _) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), responder(routes), Nil),
    )
  resolved
}

fn run_resolve_on_a_dead_anchor(
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
) -> Result(anchor.Resolved, ns_errors.Class) {
  let workflow = {
    use resolved <- system.then(anchor.resolve(
      origin.https("anchor.example"),
      name,
      keys,
    ))
    system.Done(resolved)
  }
  let assert #(sandbox.Returned(resolved), _) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), refusing_network, Nil),
    )
  resolved
}

fn pointer_routes(
  queried: String,
  _signed: ns.Record,
  envelope: BitArray,
  pointer_key: String,
  rec: v1.Cid,
) -> List(#(String, #(Int, BitArray))) {
  [
    #(
      anchor.pointer_path(queried),
      #(
        200,
        bit_array.from_string(
          anchor.pointer_to_json(anchor.Pointer(rec: rec, key: pointer_key)),
        ),
      ),
    ),
    #(anchor.record_path(rec), #(200, envelope)),
  ]
}

pub fn the_pointer_json_round_trips_test() {
  let pointer = anchor.Pointer(rec: cid(7), key: "key-a")
  let assert Ok(parsed) =
    anchor.pointer_from_bits(
      bit_array.from_string(anchor.pointer_to_json(pointer)),
    )
  should.equal(parsed, pointer)
}

pub fn a_pointer_that_is_not_json_is_refused_test() {
  should.be_error(anchor.pointer_from_bits(<<1, 2, 3>>))
}

// -- the extension rule over the anchor track ----------------------------

fn run_cid_of_bytes(bytes: BitArray) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(ns_record.cid_of_canonical_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

/// The envelope of a record carrying one unknown field: #(extended
/// canonical record bytes, envelope). The field is inside the signed bytes,
/// so a reader that re-derived bytes from the decoded record would refuse
/// this envelope; one that verifies over the received bytes accepts it.
fn extended_envelope(
  signed: ns.Record,
  private_key: eddsa.PrivateKey,
) -> Result(#(BitArray, BitArray), String) {
  use canonical <- result.try(ns_record.canonical(signed))
  use value <- result.try(cbor.decode(canonical))
  use pairs <- result.try(cbor.as_map(value))
  let extended_pairs =
    list.append(pairs, [#(gbor.CBString("future"), gbor.CBInt(42))])
  use extended_map <- result.try(cbor.canonical_map(extended_pairs))
  use extended <- result.try(cbor.to_bit_array(extended_map))
  let signature = eddsa.sign(private_key, extended)
  let sigs = #(gbor.CBString("sigs"), gbor.CBArray([gbor.CBBinary(signature)]))
  use envelope_map <- result.try(
    cbor.canonical_map(list.append(extended_pairs, [sigs])),
  )
  use envelope <- result.try(cbor.to_bit_array(envelope_map))
  Ok(#(extended, envelope))
}

pub fn a_record_carrying_an_unknown_field_resolves_test() {
  // The extension rule end to end: the anchor serves a record with a field
  // this reader does not know. The pointer's `rec` names the CID of the
  // RECEIVED canonical bytes - unknown field included - and the signatures
  // cover those bytes, so resolution succeeds and the typed record reads
  // with the unknown field dropped.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(#(extended, envelope)) = extended_envelope(signed, private_key)
  let record_cid = run_cid_of_bytes(extended)
  let resolved =
    run_resolve(
      "math",
      [#("key-a", public_key)],
      pointer_routes("math", signed, envelope, "key-a", record_cid),
    )
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
  should.equal(result.cid, record_cid)
}

pub fn resolve_fetches_the_pointer_then_the_record_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let resolved =
    run_resolve(
      "math",
      [#("key-a", public_key)],
      pointer_routes("math", signed, envelope, "key-a", record_cid),
    )
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
  should.equal(result.cid, record_cid)
  should.equal(result.signatures, [signature])
  should.equal(result.envelope, envelope)
}

pub fn an_unregistered_name_is_absent_test() {
  // No route serves the pointer: the responder's 404 is the taxonomy's
  // Absent class - the anchor simply does not know the name.
  should.equal(run_resolve("math", [], []), Error(ns_errors.Absent))
}

pub fn a_dead_anchor_is_transient_test() {
  should.equal(
    run_resolve_on_a_dead_anchor("math", []),
    Error(ns_errors.Transient),
  )
}

pub fn an_anchor_error_status_is_transient_test() {
  let routes = [
    #(anchor.pointer_path("math"), #(500, <<>>)),
  ]
  should.equal(run_resolve("math", [], routes), Error(ns_errors.Transient))
}

pub fn a_pointer_to_the_wrong_record_is_corrupt_test() {
  // The pointer names a CID whose bytes are a DIFFERENT record: the
  // envelope decodes, the name matches, the key is live - but the record's
  // CID does not recompute to the pointer's `rec`.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let wrong_cid = cid(99)
  let resolved =
    run_resolve(
      "math",
      [#("key-a", public_key)],
      pointer_routes("math", signed, envelope, "key-a", wrong_cid),
    )
  should.equal(resolved, Error(ns_errors.Corrupt))
}

pub fn a_record_for_another_name_is_unauthorized_test() {
  // The aliasing defence: a record is only evidence for the name it
  // carries. The bytes are sound; they answer a different question.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = ns.Record(..record(1), name: "other")
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let resolved =
    run_resolve(
      "math",
      [#("key-a", public_key)],
      pointer_routes("math", signed, envelope, "key-a", record_cid),
    )
  should.equal(resolved, Error(ns_errors.Unauthorized))
}

pub fn a_signature_from_an_unknown_key_is_unauthorized_test() {
  let #(private_b, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(_, public_a) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_b)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let resolved =
    run_resolve(
      "math",
      [#("key-a", public_a)],
      pointer_routes("math", signed, envelope, "key-a", record_cid),
    )
  should.equal(resolved, Error(ns_errors.Unauthorized))
}

pub fn an_anchor_naming_an_unpinned_key_is_key_mismatch_test() {
  // TOFU is the resolver ladder's job, not the anchor's: a pointer naming
  // a key the client has never pinned is the key-mismatch refusal - hard,
  // named, never a fall-through, and never a pinning event.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(_, other_public) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let resolved =
    run_resolve(
      "math",
      [#("key-b", other_public)],
      pointer_routes("math", signed, envelope, "key-a", record_cid),
    )
  should.equal(resolved, Error(ns_errors.KeyMismatch))
  // The signature itself is sound - only the pinning is missing.
  should.be_true(public_key != other_public)
}

pub fn a_pointer_naming_a_key_outside_the_rotation_is_corrupt_test() {
  // The record's active key is key-a and it pre-committed to nothing; a
  // pointer naming key-z does not describe this record's signing state.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let resolved =
    run_resolve(
      "math",
      [#("key-a", public_key)],
      pointer_routes("math", signed, envelope, "key-z", record_cid),
    )
  should.equal(resolved, Error(ns_errors.Corrupt))
}

pub fn a_rotation_window_pointer_to_the_successor_resolves_test() {
  // During a rotation the pointer may name the successor the record
  // pre-committed to through keys.next; the envelope must still carry a
  // signature from the ACTIVE key (ns_record.verify_envelope's rule).
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed =
    ns.Record(
      ..record(1),
      keys: ns.Keys(active: "key-a", threshold: 1, next: Some("key-b")),
    )
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let resolved =
    run_resolve(
      "math",
      [#("key-a", public_key), #("key-b", public_key)],
      pointer_routes("math", signed, envelope, "key-b", record_cid),
    )
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
}

pub fn an_envelope_below_the_threshold_is_unauthorized_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed =
    ns.Record(
      ..record(1),
      keys: ns.Keys(active: "key-a", threshold: 2, next: None),
    )
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let resolved =
    run_resolve(
      "math",
      [#("key-a", public_key)],
      pointer_routes("math", signed, envelope, "key-a", record_cid),
    )
  should.equal(resolved, Error(ns_errors.Unauthorized))
}
