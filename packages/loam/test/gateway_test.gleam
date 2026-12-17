//// The phase-2 carriage ladder (T14, roadmap resolution 7) over a mocked
//// network: the record's gateway list is the ordered origin ladder for the
//// bytes a CID names, the CID is verified on arrival at every gateway, and
//// a gateway that serves wrong bytes is skipped, not trusted.
////
//// The pinned property from spec/ns_format.md's ns/2 extension: the hub's
//// disappearance is a non-event - with the hub gone from the network, or
//// gone from the list, the same call lands the same bytes from the next
//// gateway.

import gleam/dict
import gleam/http/request
import gleam/http/response
import gleam/list
import gleam/option.{None}
import gleeunit/should
import kryptos/eddsa
import loam/anchor
import loam/gateway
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

fn record(name: String, gateways: List(String)) -> ns.Record {
  ns.Record(
    spec: ns.spec_ns2,
    name: name,
    seq: 1,
    prev: None,
    issued: 1000,
    expires: None,
    releases: dict.from_list([
      #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
    ]),
    latest: "1.0.0",
    keys: ns.Keys(active: "key-a", threshold: 1, next: None),
    gateways: gateways,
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

fn envelope_of(record: ns.Record, key: eddsa.PrivateKey) -> BitArray {
  let assert Ok(signature) = ns_record.sign(record, key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])
  envelope
}

/// The route table, plus hosts the network refuses outright: an unmapped
/// path is a 404 - this gateway does not carry it - and a refused host is
/// a network failure. Both move the ladder on.
fn mixed_responder(
  refuse_hosts: List(String),
  routes: List(#(String, #(Int, BitArray))),
) {
  fn(req: request.Request(BitArray), _) {
    case list.any(refuse_hosts, fn(host) { req.host == host }) {
      True -> #(Error(effect.NetworkError("the gateway is down")), Nil)
      False ->
        case list.key_find(routes, req.host <> req.path) {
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
}

fn run_record_carriage(
  cid: v1.Cid,
  gateways: List(String),
  routes: List(#(String, #(Int, BitArray))),
) -> Result(BitArray, ns_errors.Class) {
  run_carriage(cid, gateways, gateway.record_arrived_cid, routes, [])
}

fn run_carriage(
  cid: v1.Cid,
  gateways: List(String),
  check: fn(BitArray) -> system.Effect(Result(v1.Cid, String)),
  routes: List(#(String, #(Int, BitArray))),
  refuse_hosts: List(String),
) -> Result(BitArray, ns_errors.Class) {
  let workflow = {
    use result <- system.then(gateway.carriage(cid, gateways, check))
    system.Done(result)
  }
  let assert #(sandbox.Returned(result), _) =
    sandbox.run(
      workflow,
      sandbox.with_network(
        sandbox.sandbox(),
        mixed_responder(refuse_hosts, routes),
        Nil,
      ),
    )
  result
}

fn gw_a() {
  origin.https("gw-a.example")
}

fn gw_b() {
  origin.https("gw-b.example")
}

pub fn the_first_gateway_that_verifies_wins_test() {
  // gw-a serves another record's bytes: skipped, not trusted. gw-b serves
  // the envelope the CID names: the ladder lands it.
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record("math", ["https://gw-a.example", "https://gw-b.example"])
  let other = record("other", [])
  let record_cid = run_cid(signed)
  let routes = [
    #(
      gw_a().host <> anchor.record_path(record_cid),
      #(200, envelope_of(other, private_key)),
    ),
    #(
      gw_b().host <> anchor.record_path(record_cid),
      #(200, envelope_of(signed, private_key)),
    ),
  ]
  let fetched =
    run_record_carriage(
      record_cid,
      ["https://gw-a.example", "https://gw-b.example"],
      routes,
    )
  let assert Ok(bytes) = fetched
  should.equal(bytes, envelope_of(signed, private_key))
}

pub fn wrong_bytes_are_skipped_and_all_wrong_is_corrupt_test() {
  // The hostile-carrier shape: bytes arrive, the CID does not match, the
  // carrier is skipped. With nothing else to try, the class says what
  // happened - Corrupt, not Absent.
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record("math", ["https://gw-a.example"])
  let other = record("other", [])
  let record_cid = run_cid(signed)
  let routes = [
    #(
      gw_a().host <> anchor.record_path(record_cid),
      #(200, envelope_of(other, private_key)),
    ),
  ]
  should.equal(
    run_record_carriage(record_cid, ["https://gw-a.example"], routes),
    Error(ns_errors.Corrupt),
  )
}

pub fn garbage_bytes_are_corrupt_test() {
  // Bytes that do not decode as record bytes at all: the same skip, the
  // same class.
  let signed = record("math", ["https://gw-a.example"])
  let record_cid = run_cid(signed)
  let routes = [
    #(gw_a().host <> anchor.record_path(record_cid), #(200, <<1, 2, 3>>)),
  ]
  should.equal(
    run_record_carriage(record_cid, ["https://gw-a.example"], routes),
    Error(ns_errors.Corrupt),
  )
}

pub fn canonical_bytes_also_verify_test() {
  // The block store holds the canonical bytes, the anchor serves the
  // envelope: either form verifies against the record's CID.
  let signed = record("math", ["https://gw-a.example"])
  let record_cid = run_cid(signed)
  let assert Ok(canonical) = ns_record.canonical(signed)
  let routes = [
    #(gw_a().host <> anchor.record_path(record_cid), #(200, canonical)),
  ]
  let fetched =
    run_record_carriage(record_cid, ["https://gw-a.example"], routes)
  should.equal(fetched, Ok(canonical))
}

pub fn an_unreachable_gateway_moves_on_test() {
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record("math", ["https://gw-a.example", "https://gw-b.example"])
  let record_cid = run_cid(signed)
  let routes = [
    #(
      gw_b().host <> anchor.record_path(record_cid),
      #(200, envelope_of(signed, private_key)),
    ),
  ]
  let fetched =
    run_carriage(
      record_cid,
      ["https://gw-a.example", "https://gw-b.example"],
      gateway.record_arrived_cid,
      routes,
      ["gw-a.example"],
    )
  let assert Ok(bytes) = fetched
  should.equal(bytes, envelope_of(signed, private_key))
}

pub fn a_404_gateway_moves_on_test() {
  // gw-a does not carry the CID (404): move on, do not fail the name.
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record("math", ["https://gw-a.example", "https://gw-b.example"])
  let record_cid = run_cid(signed)
  let routes = [
    #(
      gw_b().host <> anchor.record_path(record_cid),
      #(200, envelope_of(signed, private_key)),
    ),
  ]
  let fetched =
    run_record_carriage(
      record_cid,
      ["https://gw-a.example", "https://gw-b.example"],
      routes,
    )
  let assert Ok(bytes) = fetched
  should.equal(bytes, envelope_of(signed, private_key))
}

pub fn nothing_serving_the_bytes_is_absent_test() {
  // Every gateway answers 404, or the network refuses them all: no bytes
  // ever arrived - Absent, nothing serves these CID.
  let signed = record("math", ["https://gw-a.example", "https://gw-b.example"])
  let record_cid = run_cid(signed)
  should.equal(
    run_record_carriage(record_cid, ["https://gw-a.example"], []),
    Error(ns_errors.Absent),
  )
  should.equal(
    run_carriage(
      record_cid,
      ["https://gw-a.example"],
      gateway.record_arrived_cid,
      [],
      ["gw-a.example"],
    ),
    Error(ns_errors.Absent),
  )
  should.equal(run_record_carriage(record_cid, [], []), Error(ns_errors.Absent))
}

pub fn the_hub_disappearance_is_a_non_event_test() {
  // The pinned property (spec/ns_format.md, ns/2): the hub is gateway zero
  // by convention, and its disappearance changes nothing - with the hub
  // refused by the network, or gone from the list, the same call lands the
  // same bytes from the next gateway.
  let mirror = origin.https("mirror.example")
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record("math", ["https://hub.example", "https://mirror.example"])
  let record_cid = run_cid(signed)
  let routes = [
    #(
      mirror.host <> anchor.record_path(record_cid),
      #(200, envelope_of(signed, private_key)),
    ),
  ]
  // (a) the hub is gone from the network: the ladder moves on to the mirror.
  let fetched =
    run_carriage(
      record_cid,
      ["https://hub.example", "https://mirror.example"],
      gateway.record_arrived_cid,
      routes,
      ["hub.example"],
    )
  let assert Ok(bytes) = fetched
  should.equal(bytes, envelope_of(signed, private_key))
  // (b) the hub is gone from the list: the same bytes, the same build.
  should.equal(
    run_record_carriage(record_cid, ["https://mirror.example"], routes),
    Ok(envelope_of(signed, private_key)),
  )
}

pub fn a_malformed_entry_is_skipped_test() {
  // A signed record should never carry one (publish validates every
  // entry), and resolution does not stop on a bad list entry: the next
  // gateway is the next chance.
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record("math", ["https://gw-b.example"])
  let record_cid = run_cid(signed)
  let routes = [
    #(
      gw_b().host <> anchor.record_path(record_cid),
      #(200, envelope_of(signed, private_key)),
    ),
  ]
  let fetched =
    run_record_carriage(
      record_cid,
      ["not an origin", "https://gw-b.example"],
      routes,
    )
  let assert Ok(bytes) = fetched
  should.equal(bytes, envelope_of(signed, private_key))
}
