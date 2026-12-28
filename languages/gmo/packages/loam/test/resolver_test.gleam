//// The resolver ladder (M2 chunk b): mirrors in order, then the witness
//// tier, under the taxonomy's one rule - authority failures never fall
//// through; transport failures always do. One test per fall-through and
//// per hard-fail decision the ladder makes, over a mocked network that
//// also records which hosts it was asked about.

import gleam/bit_array
import gleam/dict
import gleam/http/request
import gleam/http/response
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import kryptos/eddsa
import loam/anchor
import loam/dns_anchor
import loam/ns
import loam/ns_cache
import loam/ns_errors
import loam/ns_record
import loam/record_store
import loam/resolver
import loam/sandbox
import loam/system
import loam/well_known
import loam/witness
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

fn record_at(seq: Int, prev: Option(v1.Cid)) -> ns.Record {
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

fn cid_in_sandbox(record: ns.Record) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(record))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

type Route {
  Serve(status: Int, body: BitArray)
  /// A JSON answer: the well-known binding document requires the
  /// `application/json` content-type (no sniffing), so its route carries it.
  ServeJson(status: Int, body: BitArray)
  Down
}

/// The responder keys routes by host + path and records every host it was
/// asked about, so a test can say whether the ladder stopped where it
/// should. An unmapped path is a 404 - the Absent class.
fn responder(routes: List(#(String, Route))) {
  fn(req: request.Request(BitArray), visited: List(String)) {
    let asked = [req.host, ..visited]
    case list.key_find(routes, req.host <> req.path) {
      Ok(Serve(status, body)) -> #(
        Ok(response.Response(status: status, headers: [], body: body)),
        asked,
      )
      Ok(ServeJson(status, body)) -> #(
        Ok(response.Response(
          status: status,
          headers: [#("content-type", "application/json")],
          body: body,
        )),
        asked,
      )
      Ok(Down) -> #(Error(effect.NetworkError("down")), asked)
      Error(Nil) -> #(
        Ok(response.Response(status: 404, headers: [], body: <<>>)),
        asked,
      )
    }
  }
}

fn test_store() {
  record_store.Store("/eyg/record-blocks")
}

fn test_cache() {
  ns_cache.Cache("/eyg/names")
}

fn no_prelude(_store: record_store.Store, _cache: ns_cache.Cache) {
  system.Done(Nil)
}

/// Seed the witness and the store with a record, as a previous resolution
/// would have: the envelope landed under its CID, the entry pinned.
fn seed_seen(record: ns.Record) {
  let pinned_cid = cid_in_sandbox(record)
  // The store block under a record CID is the record's CANONICAL bytes -
  // the CID names the hash of those bytes, and store.put refuses anything
  // else. The envelope is transport evidence; it is not the block.
  let assert Ok(canonical_bytes) = ns_record.canonical(record)
  fn(store_dir: record_store.Store, cache_dir: ns_cache.Cache) {
    let workflow = {
      use _landed <- system.then(record_store.put(
        store_dir,
        pinned_cid,
        canonical_bytes,
      ))
      use _pinned <- system.then(ns_cache.put(
        cache_dir,
        record.name,
        ns_cache.entry(record, pinned_cid),
      ))
      system.Done(Nil)
    }
    workflow
  }
}

fn run_lookup(
  anchors: List(String),
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
  routes: List(#(String, Route)),
  prelude: fn(record_store.Store, ns_cache.Cache) -> system.Effect(a),
) -> #(Result(resolver.Outcome, ns_errors.Class), List(String)) {
  run_ladder(
    list.map(anchors, fn(host) { resolver.HttpsAnchor(origin.https(host)) }),
    name,
    keys,
    routes,
    prelude,
  )
}

/// The same ladder over tagged anchors: the DNS-track tests (M2 chunk e2)
/// hand it a mix of `DohAnchor` and `HttpsAnchor` entries.
fn run_ladder(
  anchors: List(resolver.Anchor),
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
  routes: List(#(String, Route)),
  prelude: fn(record_store.Store, ns_cache.Cache) -> system.Effect(a),
) -> #(Result(resolver.Outcome, ns_errors.Class), List(String)) {
  let workflow = {
    use _seeded <- system.then(prelude(test_store(), test_cache()))
    use outcome <- system.then(resolver.lookup(
      anchors,
      name,
      test_store(),
      test_cache(),
      keys,
    ))
    system.Done(outcome)
  }
  let assert #(sandbox.Returned(outcome), final) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), responder(routes), []),
    )
  #(outcome, final.network_state)
}

/// The TXT RDATA a zone publishes for a pointer: the pointer JSON quoted,
/// its own quotes and backslashes escaped the way TXT RDATA escapes them.
fn txt_value(pointer_json: String) -> String {
  let escaped = string.replace(in: pointer_json, each: "\\", with: "\\\\")
  let escaped = string.replace(in: escaped, each: "\"", with: "\\\"")
  "\"" <> escaped <> "\""
}

/// The DoH JSON body: a NOERROR answer carrying one TXT record.
fn doh_body(txt: String) -> BitArray {
  bit_array.from_string(
    json.to_string(
      json.object([
        #("Status", json.int(0)),
        #(
          "Answer",
          json.array(
            from: [
              json.object([
                #("name", json.string("_eyg.math.")),
                #("type", json.int(16)),
                #("TTL", json.int(300)),
                #("data", json.string(txt)),
              ]),
            ],
            of: fn(entry) { entry },
          ),
        ),
      ]),
    ),
  )
}

fn anchor_routes(
  host: String,
  name: String,
  record: ns.Record,
  envelope: BitArray,
  pointer_key: String,
) -> List(#(String, Route)) {
  let record_cid = cid_in_sandbox(record)
  [
    #(
      host <> anchor.pointer_path(name),
      Serve(
        200,
        bit_array.from_string(
          anchor.pointer_to_json(anchor.Pointer(
            rec: record_cid,
            key: pointer_key,
          )),
        ),
      ),
    ),
    #(host <> anchor.record_path(record_cid), Serve(200, envelope)),
  ]
}

pub fn first_contact_is_tofu_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let first = record_at(1, None)
  let assert Ok(signature) = ns_record.sign(first, private_key)
  let assert Ok(envelope) = ns_record.envelope(first, [signature])
  let record_cid = cid_in_sandbox(first)
  let #(outcome, _) =
    run_lookup(
      ["anchor1.example"],
      "math",
      [#("key-a", public_key)],
      [
        #(
          "anchor1.example" <> anchor.pointer_path("math"),
          Serve(
            200,
            bit_array.from_string(
              anchor.pointer_to_json(anchor.Pointer(
                rec: record_cid,
                key: "key-a",
              )),
            ),
          ),
        ),
        #(
          "anchor1.example" <> anchor.record_path(record_cid),
          Serve(200, envelope),
        ),
      ],
      no_prelude,
    )
  let assert Ok(result) = outcome
  should.be_true(result.first_contact)
  should.be_false(result.key_changed)
  should.equal(result.source, resolver.FromAnchor)
  should.equal(result.record, first)
  should.equal(result.cid, record_cid)
}

pub fn an_update_validates_against_the_predecessor_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let old = record_at(1, None)
  let old_cid = cid_in_sandbox(old)
  let new = record_at(2, Some(old_cid))
  let assert Ok(new_envelope) =
    ns_record.envelope(new, [
      ns_record.sign(new, private_key) |> result_unwrap,
    ])
  let #(outcome, _) =
    run_lookup(
      ["anchor1.example"],
      "math",
      [#("key-a", public_key)],
      anchor_routes("anchor1.example", "math", new, new_envelope, "key-a"),
      seed_seen(old),
    )
  let assert Ok(result) = outcome
  should.be_false(result.first_contact)
  should.be_false(result.key_changed)
  should.equal(result.record, new)
}

pub fn a_rollback_is_stale_test() {
  // The witness pins seq 2; the anchor serves seq 1. The pre-check from
  // memory alone sees it - no fetch needed - and the ladder hard-fails.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let pinned = record_at(2, None)
  let rollback = record_at(1, None)
  let assert Ok(rollback_envelope) =
    ns_record.envelope(rollback, [
      ns_record.sign(rollback, private_key) |> result_unwrap,
    ])
  let #(outcome, _) =
    run_lookup(
      ["anchor1.example"],
      "math",
      [#("key-a", public_key)],
      anchor_routes(
        "anchor1.example",
        "math",
        rollback,
        rollback_envelope,
        "key-a",
      ),
      seed_seen(pinned),
    )
  should.equal(
    outcome,
    Error(ns_errors.Stale(Some(ns_errors.Rollback(seen: 2, offered: 1)))),
  )
}

pub fn a_same_seq_fork_is_stale_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let pinned = record_at(2, None)
  // Same seq, different bytes: a different record at the same seq is a
  // fork, and the witness sees it from memory alone.
  let fork = ns.Record(..record_at(2, None), issued: 2000)
  let assert Ok(fork_envelope) =
    ns_record.envelope(fork, [
      ns_record.sign(fork, private_key) |> result_unwrap,
    ])
  let #(outcome, _) =
    run_lookup(
      ["anchor1.example"],
      "math",
      [#("key-a", public_key)],
      anchor_routes("anchor1.example", "math", fork, fork_envelope, "key-a"),
      seed_seen(pinned),
    )
  should.equal(outcome, Error(ns_errors.Stale(Some(ns_errors.Fork))))
}

pub fn a_same_seq_fork_persists_the_split_view_test() {
  // The fork is refused - Stale, hard, no fall-through - and the pair that
  // split lands as a named split view under the fork directory: the refusal
  // is the security action, the persistence the evidence, and the class is
  // Stale whether or not the pair lands.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let pinned = record_at(2, None)
  let fork = ns.Record(..record_at(2, None), issued: 2000)
  let assert Ok(fork_envelope) =
    ns_record.envelope(fork, [
      ns_record.sign(fork, private_key) |> result_unwrap,
    ])
  let routes =
    anchor_routes("anchor1.example", "math", fork, fork_envelope, "key-a")
  let workflow = {
    use _seeded <- system.then(seed_seen(pinned)(test_store(), test_cache()))
    use outcome <- system.then(
      resolver.lookup(
        [resolver.HttpsAnchor(origin.https("anchor1.example"))],
        "math",
        test_store(),
        test_cache(),
        [#("key-a", public_key)],
      ),
    )
    // The fork directory is the cache's own fork: `.../eyg/names` forks
    // into `.../eyg/forks`, the rule that lives in `loam/witness` alone.
    use view <- system.then(witness.read_split_view(
      witness.forks_beside("/eyg/names"),
      "math",
    ))
    system.Done(#(outcome, view))
  }
  let assert #(sandbox.Returned(#(outcome, view)), _) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), responder(routes), []),
    )
  should.equal(outcome, Error(ns_errors.Stale(Some(ns_errors.Fork))))
  let assert Some(persisted) = view
  should.equal(persisted.name, "math")
  should.equal(persisted.seq, 2)
  // The pair names both sides: what was seen first, what the anchor served.
  should.equal(persisted.first, cid_in_sandbox(pinned))
  should.equal(persisted.second, cid_in_sandbox(fork))
}

pub fn a_token_fork_is_stale_test() {
  // The token mapping is append-only: a token the predecessor carried that
  // now names a different CID is a fork. The pre-check cannot see it - it
  // needs the predecessor's releases - so the ladder fetches the
  // predecessor and runs the full transition check.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let old = record_at(1, None)
  let old_cid = cid_in_sandbox(old)
  let forked =
    ns.Record(
      ..record_at(3, Some(old_cid)),
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: cid(9), accepts: [])),
        #("2.0.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
      ]),
    )
  let assert Ok(forked_envelope) =
    ns_record.envelope(forked, [
      ns_record.sign(forked, private_key) |> result_unwrap,
    ])
  let #(outcome, _) =
    run_lookup(
      ["anchor1.example"],
      "math",
      [#("key-a", public_key)],
      anchor_routes("anchor1.example", "math", forked, forked_envelope, "key-a"),
      seed_seen(old),
    )
  should.equal(outcome, Error(ns_errors.Stale(Some(ns_errors.TokenFork))))
}

pub fn a_precommitted_rotation_validates_and_signals_test() {
  // The old record pre-committed to key-b through keys.next; the new
  // record's active key is key-b. The transition validates, and the ladder
  // reports the key change as a signal, not a failure.
  let #(_private_a, public_a) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(private_b, public_b) = eddsa.generate_key_pair(eddsa.Ed25519)
  let old =
    ns.Record(
      ..record_at(1, None),
      keys: ns.Keys(active: "key-a", threshold: 1, next: Some("key-b")),
    )
  let old_cid = cid_in_sandbox(old)
  let new =
    ns.Record(
      ..record_at(2, Some(old_cid)),
      keys: ns.Keys(active: "key-b", threshold: 1, next: None),
    )
  let assert Ok(new_envelope) =
    ns_record.envelope(new, [
      ns_record.sign(new, private_b) |> result_unwrap,
    ])
  let #(outcome, _) =
    run_lookup(
      ["anchor1.example"],
      "math",
      [#("key-a", public_a), #("key-b", public_b)],
      anchor_routes("anchor1.example", "math", new, new_envelope, "key-b"),
      seed_seen(old),
    )
  let assert Ok(result) = outcome
  should.be_true(result.key_changed)
  should.equal(result.record, new)
}

pub fn an_unannounced_key_change_is_unauthorized_test() {
  // The old record pre-committed to nothing; the new record signs with
  // another key. The transition rule refuses, and the refusal is a hard
  // fail: an unannounced key change is the detectable form of an unknown
  // key.
  let #(_private_a, public_a) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(private_b, public_b) = eddsa.generate_key_pair(eddsa.Ed25519)
  let old = record_at(1, None)
  let old_cid = cid_in_sandbox(old)
  let new =
    ns.Record(
      ..record_at(2, Some(old_cid)),
      keys: ns.Keys(active: "key-b", threshold: 1, next: None),
    )
  let assert Ok(new_envelope) =
    ns_record.envelope(new, [
      ns_record.sign(new, private_b) |> result_unwrap,
    ])
  let #(outcome, _) =
    run_lookup(
      ["anchor1.example"],
      "math",
      [#("key-a", public_a), #("key-b", public_b)],
      anchor_routes("anchor1.example", "math", new, new_envelope, "key-b"),
      seed_seen(old),
    )
  should.equal(outcome, Error(ns_errors.Unauthorized))
}

pub fn an_authority_failure_stops_the_ladder_test() {
  // The first anchor serves a record whose signature does not verify: an
  // authority failure. The ladder stops where it stands - the second,
  // healthy anchor is never asked.
  let #(_private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(other_private, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let first = record_at(1, None)
  let assert Ok(envelope) =
    ns_record.envelope(first, [
      ns_record.sign(first, other_private) |> result_unwrap,
    ])
  let #(outcome, visited) =
    run_lookup(
      ["anchor1.example", "anchor2.example"],
      "math",
      [#("key-a", public_key)],
      anchor_routes("anchor1.example", "math", first, envelope, "key-a"),
      no_prelude,
    )
  should.equal(outcome, Error(ns_errors.Unauthorized))
  // The second anchor was never asked: the authority failure stopped the
  // ladder where it stands. Every request in the trace is anchor1's - the
  // pointer, then the record.
  should.be_false(list.contains(visited, "anchor2.example"))
}

pub fn a_key_mismatch_stops_the_ladder_test() {
  // The anchor's record names a key the client has not pinned: the
  // key-mismatch refusal - W2's `eyg trust` names it at the command line.
  // The ladder stops where it stands: a record signed by a different key
  // is not evidence for this name, and no other anchor or tier is asked.
  let #(other_private, other_public) = eddsa.generate_key_pair(eddsa.Ed25519)
  let first = record_at(1, None)
  let assert Ok(envelope) =
    ns_record.envelope(first, [
      ns_record.sign(first, other_private) |> result_unwrap,
    ])
  let #(outcome, visited) =
    run_ladder(
      [
        resolver.HttpsAnchor(origin.https("anchor1.example")),
        resolver.HttpsAnchor(origin.https("anchor2.example")),
      ],
      "math",
      [#("key-pinned", other_public)],
      anchor_routes("anchor1.example", "math", first, envelope, "key-a"),
      no_prelude,
    )
  should.equal(outcome, Error(ns_errors.KeyMismatch))
  // anchor2 was never asked: the mismatch stopped the ladder.
  should.be_false(list.contains(visited, "anchor2.example"))
}

pub fn a_transient_anchor_falls_through_to_the_next_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let first = record_at(1, None)
  let assert Ok(envelope) =
    ns_record.envelope(first, [
      ns_record.sign(first, private_key) |> result_unwrap,
    ])
  let routes = [
    #("anchor1.example" <> anchor.pointer_path("math"), Down),
    ..anchor_routes("anchor2.example", "math", first, envelope, "key-a")
  ]
  let #(outcome, visited) =
    run_lookup(
      ["anchor1.example", "anchor2.example"],
      "math",
      [#("key-a", public_key)],
      routes,
      no_prelude,
    )
  let assert Ok(result) = outcome
  should.equal(result.source, resolver.FromAnchor)
  let assert [first_host, ..] = list.reverse(visited)
  should.equal(first_host, "anchor1.example")
  should.be_true(list.contains(visited, "anchor2.example"))
}

pub fn the_witness_tier_answers_when_every_mirror_falls_test() {
  // Every anchor is down. The witness names the last-seen record, the
  // store carries its bytes, and the bytes re-verify: the ladder serves
  // them, marked FromWitness. This is what "offline-with-cache" means.
  let #(_private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let pinned = record_at(1, None)
  let pinned_cid = cid_in_sandbox(pinned)
  let routes = [
    #("anchor1.example" <> anchor.pointer_path("math"), Down),
    #("anchor2.example" <> anchor.pointer_path("math"), Down),
  ]
  let #(outcome, _) =
    run_lookup(
      ["anchor1.example", "anchor2.example"],
      "math",
      [#("key-a", public_key)],
      routes,
      seed_seen(pinned),
    )
  let assert Ok(result) = outcome
  should.equal(result.source, resolver.FromWitness)
  should.equal(result.record, pinned)
  should.equal(result.cid, pinned_cid)
  should.be_false(result.first_contact)
}

pub fn the_witness_tier_without_a_witness_reports_the_fall_through_test() {
  let routes = [
    #("anchor1.example" <> anchor.pointer_path("math"), Down),
  ]
  should.equal(
    run_lookup(["anchor1.example"], "math", [], routes, no_prelude).0,
    Error(ns_errors.Transient),
  )
}

pub fn an_update_with_a_lost_predecessor_is_unauthorized_test() {
  // The witness names a predecessor the store lost and no mirror serves:
  // the transition check cannot run, and the ladder fails closed rather
  // than believe an unvalidated successor.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let old = record_at(1, None)
  let old_cid = cid_in_sandbox(old)
  // Pin the witness WITHOUT landing the bytes: the store will miss.
  let prelude = fn(_store_dir: record_store.Store, cache_dir: ns_cache.Cache) {
    let workflow = {
      use _pinned <- system.then(ns_cache.put(
        cache_dir,
        old.name,
        ns_cache.entry(old, old_cid),
      ))
      system.Done(Nil)
    }
    workflow
  }
  let new = record_at(2, Some(old_cid))
  let assert Ok(new_envelope) =
    ns_record.envelope(new, [
      ns_record.sign(new, private_key) |> result_unwrap,
    ])
  let #(outcome, _) =
    run_lookup(
      ["anchor1.example"],
      "math",
      [#("key-a", public_key)],
      anchor_routes("anchor1.example", "math", new, new_envelope, "key-a"),
      prelude,
    )
  // The predecessor's bytes are nowhere: fail closed.
  should.equal(outcome, Error(ns_errors.Unauthorized))
  // The old envelope exists only as a fixture - the point is the store miss.
}

pub fn no_anchors_at_all_is_absent_test() {
  should.equal(
    run_lookup([], "math", [], [], no_prelude).0,
    Error(ns_errors.Absent),
  )
}

// -- the DNS track on the ladder (M2 chunk e2) ------------------------------

pub fn the_dns_track_answers_through_the_mirrors_test() {
  // The DNS entry serves the pointer over DoH; the record bytes come from
  // the ladder's HTTPS anchor. The ladder climbs both and reports a live
  // first contact.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let first = record_at(1, None)
  let assert Ok(signature) = ns_record.sign(first, private_key)
  let assert Ok(envelope) = ns_record.envelope(first, [signature])
  let record_cid = cid_in_sandbox(first)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      "doh.example" <> dns_anchor.query_path("math"),
      Serve(200, doh_body(txt_value(anchor.pointer_to_json(pointer)))),
    ),
    #("mirror.example" <> anchor.record_path(record_cid), Serve(200, envelope)),
  ]
  let #(outcome, visited) =
    run_ladder(
      [
        resolver.DohAnchor(origin.https("doh.example")),
        resolver.HttpsAnchor(origin.https("mirror.example")),
      ],
      "math",
      [#("key-a", public_key)],
      routes,
      no_prelude,
    )
  let assert Ok(result) = outcome
  should.be_true(result.first_contact)
  should.equal(result.source, resolver.FromAnchor)
  should.equal(result.record, first)
  should.equal(result.cid, record_cid)
  // The ladder asked the DNS entry first, then the HTTPS mirror.
  let assert [first_host, ..] = list.reverse(visited)
  should.equal(first_host, "doh.example")
  should.be_true(list.contains(visited, "mirror.example"))
}

pub fn a_dns_failure_falls_through_to_the_https_track_test() {
  // The DoH resolver answers 503: a transport fact, the Transient class.
  // The ladder moves to the HTTPS anchor, which serves everything.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let first = record_at(1, None)
  let assert Ok(envelope) =
    ns_record.envelope(first, [
      ns_record.sign(first, private_key) |> result_unwrap,
    ])
  let routes = [
    #("doh.example" <> dns_anchor.query_path("math"), Serve(503, <<>>)),
    ..anchor_routes("anchor1.example", "math", first, envelope, "key-a")
  ]
  let #(outcome, visited) =
    run_ladder(
      [
        resolver.DohAnchor(origin.https("doh.example")),
        resolver.HttpsAnchor(origin.https("anchor1.example")),
      ],
      "math",
      [#("key-a", public_key)],
      routes,
      no_prelude,
    )
  let assert Ok(result) = outcome
  should.equal(result.source, resolver.FromAnchor)
  let assert [first_host, ..] = list.reverse(visited)
  should.equal(first_host, "doh.example")
  should.be_true(list.contains(visited, "anchor1.example"))
}

pub fn the_dns_track_never_serves_record_bytes_test() {
  // The witness names a predecessor the store lost. The predecessor fetch
  // walks the anchors: the HTTPS entry misses, and the DNS entry is
  // skipped - the DNS track serves the pointer only, never the bytes -
  // even though its zone carries the old envelope at the record path. A
  // predecessor that cannot be produced is a security event: Unauthorized.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let old = record_at(1, None)
  let old_cid = cid_in_sandbox(old)
  let new = record_at(2, Some(old_cid))
  let assert Ok(new_envelope) =
    ns_record.envelope(new, [
      ns_record.sign(new, private_key) |> result_unwrap,
    ])
  let assert Ok(old_envelope) =
    ns_record.envelope(old, [
      ns_record.sign(old, private_key) |> result_unwrap,
    ])
  // Pin the witness WITHOUT landing the bytes: the store will miss.
  let prelude = fn(_store_dir: record_store.Store, cache_dir: ns_cache.Cache) {
    let workflow = {
      use _pinned <- system.then(ns_cache.put(
        cache_dir,
        old.name,
        ns_cache.entry(old, old_cid),
      ))
      system.Done(Nil)
    }
    workflow
  }
  let routes = [
    // The DoH zone carries the old record at the record path - if the
    // predecessor fetch asked the DNS entry for bytes, it would find them.
    #("doh.example" <> anchor.record_path(old_cid), Serve(200, old_envelope)),
    ..anchor_routes("mirror.example", "math", new, new_envelope, "key-a")
  ]
  let #(outcome, visited) =
    run_ladder(
      [
        resolver.HttpsAnchor(origin.https("mirror.example")),
        resolver.DohAnchor(origin.https("doh.example")),
      ],
      "math",
      [#("key-a", public_key)],
      routes,
      prelude,
    )
  // The store miss plus the HTTPS miss and the DNS skip: fail closed,
  // never believe an unvalidated successor.
  should.equal(outcome, Error(ns_errors.Unauthorized))
  // The DNS entry was never asked for record bytes.
  should.be_false(list.contains(visited, "doh.example"))
}

pub fn a_dns_authority_failure_stops_the_ladder_test() {
  // The DNS track's pointer is sound, but the record it names is signed
  // with an unknown key: an authority failure through the shared ladder.
  // The ladder stops where it stands - the third anchor is never asked,
  // even though the DNS track could have used it as a byte mirror.
  let #(_private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(other_private, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let first = record_at(1, None)
  let assert Ok(envelope) =
    ns_record.envelope(first, [
      ns_record.sign(first, other_private) |> result_unwrap,
    ])
  let record_cid = cid_in_sandbox(first)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      "doh.example" <> dns_anchor.query_path("math"),
      Serve(200, doh_body(txt_value(anchor.pointer_to_json(pointer)))),
    ),
    #("anchor2.example" <> anchor.record_path(record_cid), Serve(200, envelope)),
  ]
  let #(outcome, visited) =
    run_ladder(
      [
        resolver.DohAnchor(origin.https("doh.example")),
        resolver.HttpsAnchor(origin.https("anchor2.example")),
        resolver.HttpsAnchor(origin.https("anchor3.example")),
      ],
      "math",
      [#("key-a", public_key)],
      routes,
      no_prelude,
    )
  should.equal(outcome, Error(ns_errors.Unauthorized))
  // anchor3 was never asked: the authority failure stopped the ladder.
  should.be_false(list.contains(visited, "anchor3.example"))
}

pub fn the_well_known_track_answers_from_the_ladder_test() {
  // The well-known entry serves both the binding and the record bytes under
  // `/.well-known/eyg/` (T15): the ladder climbs it alone and reports a
  // live first contact.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let first = record_at(1, None)
  let assert Ok(signature) = ns_record.sign(first, private_key)
  let assert Ok(envelope) = ns_record.envelope(first, [signature])
  let record_cid = cid_in_sandbox(first)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      "well.example" <> well_known.pointer_path("math"),
      ServeJson(200, bit_array.from_string(anchor.pointer_to_json(pointer))),
    ),
    #(
      "well.example" <> well_known.record_path(record_cid),
      Serve(200, envelope),
    ),
  ]
  let #(outcome, visited) =
    run_ladder(
      [resolver.WellKnownAnchor(origin.https("well.example"))],
      "math",
      [#("key-a", public_key)],
      routes,
      no_prelude,
    )
  let assert Ok(result) = outcome
  should.be_true(result.first_contact)
  should.equal(result.source, resolver.FromAnchor)
  should.equal(result.record, first)
  should.equal(result.cid, record_cid)
  // Both documents came from the well-known host: the binding and the bytes.
  should.equal(list.length(visited), 2)
  should.be_true(list.contains(visited, "well.example"))
}

pub fn a_well_known_miss_falls_through_to_the_https_track_test() {
  // The well-known host answers 404 for the name: the Absent class falls
  // through, and the HTTPS anchor behind it answers.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let first = record_at(1, None)
  let assert Ok(signature) = ns_record.sign(first, private_key)
  let assert Ok(envelope) = ns_record.envelope(first, [signature])
  let record_cid = cid_in_sandbox(first)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      "anchor.example" <> anchor.pointer_path("math"),
      Serve(200, bit_array.from_string(anchor.pointer_to_json(pointer))),
    ),
    #("anchor.example" <> anchor.record_path(record_cid), Serve(200, envelope)),
  ]
  let #(outcome, _) =
    run_ladder(
      [
        resolver.WellKnownAnchor(origin.https("well.example")),
        resolver.HttpsAnchor(origin.https("anchor.example")),
      ],
      "math",
      [#("key-a", public_key)],
      routes,
      no_prelude,
    )
  let assert Ok(result) = outcome
  should.equal(result.record, first)
}

fn result_unwrap(result: Result(a, String)) -> a {
  case result {
    Ok(value) -> value
    Error(reason) -> panic as reason
  }
}
