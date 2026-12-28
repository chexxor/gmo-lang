//// Screenplay: a stranger shares a package with a stranger.
////
//// The question this scenario answers, act by act:
////
////   Act 1  Alice signs and publishes - a genesis record, the module by
////          its CID, pointer and signed bytes at the anchor she names.
////   Act 2  The minimum-information census: what the wire carries, and
////          the one thing it never carries. The envelope holds the
////          record and the signatures only; verification needs the key,
////          and the ladder refuses an unknown key by name (W2). The
////          public key is the one irreducibly out-of-band piece of the
////          share - "just publish the name" gets a stranger the name,
////          the anchor and the bytes, never the trust.
////   Act 3  Bob's first contact: told the name, the anchor origin and
////          the key - nothing else - he climbs the ladder, lands the
////          record, fetches the module by CID and imports it. The visit
////          record pins that the ladder actually climbed: a vacuous pass
////          would ask nobody.
////   Act 4  Bob, offline: the witness tier answers, the store imports,
////          and the origin is never asked.
////
//// The refusals that make the share safe, each a named class, never a
//// silent pass:
////   - the name alone is not enough: KeyMismatch, never a silent pin;
////   - a stranger's other key refuses by name, with no fall-through;
////   - two anchors disagree at the same seq: a split view, persisted as
////     evidence under the fork directory, refused as Stale.

import eyg/analysis/type_/isomorphic as t
import eyg/hub/cache
import eyg/interpreter/value as v
import eyg/ir/cid
import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/bit_array
import gleam/crypto
import gleam/dict
import gleam/http/request
import gleam/http/response
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleeunit/should
import kryptos/eddsa
import loam/anchor
import loam/execute
import loam/ns
import loam/ns_cache
import loam/ns_errors
import loam/ns_record
import loam/record_store
import loam/resolver
import loam/sandbox
import loam/store
import loam/system
import loam/witness
import midas/continuation
import midas/effect
import multiformats/cid/v1
import multiformats/hashes
import ogre/operation
import ogre/origin

const alice_anchor = "alice.example"

const mirror_origin = "mirror.example"

const mallory_anchor = "mallory.example"

// The keyid the record carries. The tests use one consistent spelling;
// the ceremony that would mint it from the key material is the CLI's.
const alice_key = "stranger-key"

const mallory_key = "mallory-key"

pub fn the_stranger_shares_with_a_stranger_test() {
  // -- Act 1: Alice signs and publishes --------------------------------
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let module = ir.string("Hello from a stranger")
  let module_bytes = dag_json.to_block(module)
  let module_cid = module_cid_of(module)
  let record = alice_record(module_cid)
  let record_cid = record_cid_of(record)
  let assert Ok(canonical) = ns_record.canonical(record)
  let assert Ok(signature) = ns_record.sign(record, private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])

  // -- Act 2: the census --------------------------------------------------
  // The wire carries the record and the signatures - and never the key.
  // An envelope with no key to verify against refuses, and the same
  // envelope verifies with Alice's key: the share needs the public key
  // out of band, by design, not by accident.
  should.be_error(ns_record.verify_envelope(envelope, []))
  should.equal(
    ns_record.verify_envelope(envelope, [#(alice_key, public_key)]),
    Ok(Nil),
  )

  // The web, as Alice published it: pointer and signed bytes at her
  // anchor, the module at an origin. Any origin will do - the bytes are
  // believed by their CID, not their home.
  let routes = [
    #(
      alice_anchor <> anchor.pointer_path("hello"),
      Serve(
        200,
        bit_array.from_string(
          anchor.pointer_to_json(anchor.Pointer(rec: record_cid, key: alice_key)),
        ),
      ),
    ),
    #(alice_anchor <> anchor.record_path(record_cid), Serve(200, envelope)),
    #(
      mirror_origin <> "/modules/" <> v1.to_string(module_cid),
      Serve(200, module_bytes),
    ),
  ]

  // -- Act 3: Bob's first contact -----------------------------------------
  // Bob was told three things: the name, the anchor origin, and Alice's
  // public key. Nothing else. The ladder answers the rest - the pointer,
  // the record, the releases, the chain.
  let bob_keys = [#(alice_key, public_key)]
  let anchors = [resolver.HttpsAnchor(origin.https(alice_anchor))]
  let first_run = {
    use outcome <- system.then(resolver.lookup(
      anchors,
      "hello",
      record_blocks(),
      seen_cache(),
      bob_keys,
    ))
    use landed <- system.then(case outcome {
      Ok(_) -> land_record(record, record_cid, canonical)
      Error(_) -> system.Done(Error("the ladder refused the first contact"))
    })
    use fetched <- system.then(case landed {
      Ok(Nil) -> fetch_verified(module_cid)
      Error(reason) -> system.Done(Error(reason))
    })
    use stored <- system.then(case fetched {
      Ok(bytes) -> store.put(module_store(), module_cid, bytes)
      Error(reason) -> system.Done(Error(reason))
    })
    // The import: the module resolves through the store, offline - the
    // hub is a convenience the stranger never needs.
    use imported <- system.then(case stored {
      Ok(Nil) -> {
        use pair <- system.then(execute.lookup_reference(
          module_cid,
          bob_state(),
        ))
        system.Done(Ok(pair.0))
      }
      Error(reason) -> system.Done(Error(reason))
    })
    system.Done(#(outcome, imported))
  }
  let sandbox0 =
    sandbox.sandbox()
    |> sandbox.with_network(responder(routes), [])
  let assert #(sandbox.Returned(first), sandbox1) =
    sandbox.run(first_run, sandbox0)
  // The ladder climbed in order: the anchor (pointer, then record), then
  // the origin. The visit record is newest-first, exactly as the
  // acceptance scenario records it.
  should.equal(sandbox1.network_state, [
    mirror_origin,
    alice_anchor,
    alice_anchor,
  ])

  let #(outcome, imported) = first
  let assert Ok(resolved) = outcome
  should.equal(resolved.source, resolver.FromAnchor)
  should.be_true(resolved.first_contact)
  should.equal(resolved.record, record)
  should.equal(resolved.cid, record_cid)
  let assert Ok(_module) = imported

  // -- Act 4: Bob, offline -------------------------------------------------
  // The network is dead: the anchor answers nothing, and the responder
  // records every fetch. The witness tier answers the lookup from what
  // Bob landed, the import asks nobody, and the origin is never asked.
  let dead_routes = [
    #(alice_anchor <> anchor.pointer_path("hello"), Down),
    #(alice_anchor <> anchor.record_path(record_cid), Down),
    #(mirror_origin <> "/modules/" <> v1.to_string(module_cid), Down),
  ]
  let second_run = {
    use outcome2 <- system.then(resolver.lookup(
      anchors,
      "hello",
      record_blocks(),
      seen_cache(),
      bob_keys,
    ))
    use pair2 <- system.then(execute.lookup_reference(module_cid, bob_state()))
    system.Done(#(outcome2, pair2))
  }
  let assert #(sandbox.Returned(second), sandbox2) =
    sandbox.run(
      second_run,
      sandbox1 |> sandbox.with_network(responder(dead_routes), []),
    )
  // The one attempt the ladder made, and the origin was never asked.
  should.equal(sandbox2.network_state, [alice_anchor])

  let #(outcome2, pair2) = second
  let assert Ok(resolved2) = outcome2
  should.equal(resolved2.source, resolver.FromWitness)
  should.be_false(resolved2.first_contact)
  should.be_false(resolved2.key_changed)
  let assert Ok(_module2) = pair2.0
}

pub fn the_name_alone_is_not_enough_test() {
  // The share's boundary, stated by the code: publish the name on the
  // web and a stranger hears it - the anchor is asked, the pointer and
  // the record are served - but the ladder refuses to pin a key it was
  // never told. A stranger with the name and nothing else gets a named
  // refusal, KeyMismatch, never a silent first-use pin. The public key
  // is the one piece of the share that must travel out of band.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record = alice_record(cid_of_nothing())
  let record_cid = record_cid_of(record)
  let assert Ok(signature) = ns_record.sign(record, private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])
  let routes = [
    #(
      alice_anchor <> anchor.pointer_path("hello"),
      Serve(
        200,
        bit_array.from_string(
          anchor.pointer_to_json(anchor.Pointer(rec: record_cid, key: alice_key)),
        ),
      ),
    ),
    #(alice_anchor <> anchor.record_path(record_cid), Serve(200, envelope)),
  ]
  let workflow =
    resolver.lookup(
      [resolver.HttpsAnchor(origin.https(alice_anchor))],
      "hello",
      record_blocks(),
      seen_cache(),
      // Bob knows the name. He was never told the key.
      [],
    )
  let sandbox0 =
    sandbox.sandbox() |> sandbox.with_network(responder(routes), [])
  let assert #(sandbox.Returned(outcome), sandbox1) =
    sandbox.run(workflow, sandbox0)
  should.equal(outcome, Error(ns_errors.KeyMismatch))
  // The refusal came from the wire, not from a local short-circuit: the
  // anchor was asked for the pointer and the record, and only then did
  // the unknown keyid refuse.
  should.equal(sandbox1.network_state, [alice_anchor, alice_anchor])
  // And the key does the work when it is told: the same routes, the same
  // name, Alice's key added - first contact, from the anchor.
  let second =
    resolver.lookup(
      [resolver.HttpsAnchor(origin.https(alice_anchor))],
      "hello",
      record_blocks(),
      seen_cache(),
      [#(alice_key, public_key)],
    )
  let assert #(sandbox.Returned(Ok(resolved)), _) =
    sandbox.run(second, sandbox0 |> sandbox.with_network(responder(routes), []))
  should.be_true(resolved.first_contact)
  should.equal(resolved.source, resolver.FromAnchor)
}

pub fn a_strangers_other_key_refuses_by_name_test() {
  // Mallory serves the same name from her own anchor, under her own key -
  // the classic impersonation: Alice's package, re-published by a
  // stranger. Bob's pin is Alice's. The refusal names the mismatch and
  // stops where it stands: no fall-through to another anchor, and never
  // to the hub. The bytes never reach him, because the name refuses.
  let #(_, alice_public) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(mallory_private, _mallory_public) =
    eddsa.generate_key_pair(eddsa.Ed25519)
  let module_cid = module_cid_of(ir.string("Hello from a stranger"))
  // Mallory's record: the same release, her key.
  let mallory_record =
    ns.Record(
      ..alice_record(module_cid),
      keys: ns.Keys(active: mallory_key, threshold: 1, next: None),
    )
  let mallory_cid = record_cid_of(mallory_record)
  let assert Ok(mallory_signature) =
    ns_record.sign(mallory_record, mallory_private)
  let assert Ok(mallory_envelope) =
    ns_record.envelope(mallory_record, [mallory_signature])
  let routes = [
    #(
      mallory_anchor <> anchor.pointer_path("hello"),
      Serve(
        200,
        bit_array.from_string(
          anchor.pointer_to_json(anchor.Pointer(
            rec: mallory_cid,
            key: mallory_key,
          )),
        ),
      ),
    ),
    #(
      mallory_anchor <> anchor.record_path(mallory_cid),
      Serve(200, mallory_envelope),
    ),
  ]
  let workflow =
    resolver.lookup(
      [resolver.HttpsAnchor(origin.https(mallory_anchor))],
      "hello",
      record_blocks(),
      seen_cache(),
      // Bob's one and only pin: Alice's key.
      [#(alice_key, alice_public)],
    )
  let sandbox0 =
    sandbox.sandbox() |> sandbox.with_network(responder(routes), [])
  let assert #(sandbox.Returned(outcome), sandbox1) =
    sandbox.run(workflow, sandbox0)
  should.equal(outcome, Error(ns_errors.KeyMismatch))
  // Mallory was asked twice - pointer and record - and nothing else:
  // the refusal is by name, and it stops.
  should.equal(sandbox1.network_state, [mallory_anchor, mallory_anchor])
}

pub fn two_anchors_disagree_and_bob_hears_about_it_test() {
  // Alice's anchor and Mallory's anchor disagree at the same seq: Bob
  // landed Alice's record, and now Mallory serves a different record
  // for the same name at the same seq - a compromised mirror serving a
  // conflicting view, signed with Alice's key so the signature does not
  // catch it. The seq and the CID do. The refusal is Stale, hard, no
  // fall-through; the pair that split lands as a named split view under
  // the fork directory - the refusal is the security action, the
  // persistence the evidence.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let module_cid = module_cid_of(ir.string("Hello from a stranger"))
  let record = alice_record(module_cid)
  let record_cid = record_cid_of(record)
  let assert Ok(canonical) = ns_record.canonical(record)
  // The fork: same seq, same name, same key - different issued, so
  // different bytes, so a different CID.
  let fork = ns.Record(..record, issued: 2000)
  let fork_cid = record_cid_of(fork)
  let assert Ok(fork_signature) = ns_record.sign(fork, private_key)
  let assert Ok(fork_envelope) = ns_record.envelope(fork, [fork_signature])
  let routes = [
    #(
      mallory_anchor <> anchor.pointer_path("hello"),
      Serve(
        200,
        bit_array.from_string(
          anchor.pointer_to_json(anchor.Pointer(rec: fork_cid, key: alice_key)),
        ),
      ),
    ),
    #(mallory_anchor <> anchor.record_path(fork_cid), Serve(200, fork_envelope)),
  ]
  let workflow = {
    // Bob has Alice's record: landed under its CID, pinned in the cache.
    use _landed <- system.then(land_record(record, record_cid, canonical))
    use outcome <- system.then(
      resolver.lookup(
        [resolver.HttpsAnchor(origin.https(mallory_anchor))],
        "hello",
        record_blocks(),
        seen_cache(),
        [#(alice_key, public_key)],
      ),
    )
    // The fork directory is the cache's own fork: `.../eyg/names` forks
    // into `.../eyg/forks`, the rule that lives in `loam/witness` alone.
    use view <- system.then(witness.read_split_view(
      witness.forks_beside("/eyg/names"),
      "hello",
    ))
    system.Done(#(outcome, view))
  }
  let sandbox0 =
    sandbox.sandbox() |> sandbox.with_network(responder(routes), [])
  let assert #(sandbox.Returned(#(outcome, view)), _) =
    sandbox.run(workflow, sandbox0)
  should.equal(outcome, Error(ns_errors.Stale(Some(ns_errors.Fork))))
  let assert Some(persisted) = view
  should.equal(persisted.name, "hello")
  should.equal(persisted.seq, 1)
  // The pair names both sides: what Bob saw first, what the anchor served.
  should.equal(persisted.first, record_cid)
  should.equal(persisted.second, fork_cid)
}

// ---------------------------------------------------------------------------
// The cast: Alice's record, Bob's state, and the mocked network.
// ---------------------------------------------------------------------------

/// Alice's genesis record: one release, one key, no predecessor.
fn alice_record(module_cid: v1.Cid) -> ns.Record {
  ns.Record(
    spec: ns.spec,
    name: "hello",
    seq: 1,
    prev: None,
    issued: 1000,
    expires: None,
    releases: dict.from_list([
      #("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: [])),
    ]),
    latest: "1.0.0",
    keys: ns.Keys(active: alice_key, threshold: 1, next: None),
    gateways: [],
    domain: None,
  )
}

/// A record whose release names nothing: the census tests only need
/// bytes that hash and sign, not a reachable module.
fn cid_of_nothing() -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<0:8>>),
  )
}

fn record_blocks() -> record_store.Store {
  record_store.Store("/eyg/record-blocks")
}

fn seen_cache() -> ns_cache.Cache {
  ns_cache.Cache("/eyg/names")
}

fn module_store() -> store.Store {
  store.Store("/eyg/blocks")
}

/// Bob's import state: the cache already carries the module, so
/// lookup_reference answers from it and no host is asked.
fn bob_state() -> execute.State {
  execute.State(
    origin: origin.https(mirror_origin),
    cache: cache.Cache(
      ..cache.empty(),
      modules: dict.from_list([
        #(
          module_cid_of(ir.string("Hello from a stranger")),
          cache.Module(v.String("Hello from a stranger"), t.String),
        ),
      ]),
    ),
    store: None,
    records: None,
    offline: False,
    lock: None,
  )
}

/// The record's CID, computed the way the toolchain computes it: over
/// the canonical bytes, through the Hash effect.
fn record_cid_of(record: ns.Record) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(record))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

/// The module's CID: dag-json code, sha256-32, over the module's
/// canonical bytes - the same construction `cid.from_tree` serves
/// everywhere else, so the bytes and the name cannot disagree.
fn module_cid_of(module: ir.Node(Nil)) -> v1.Cid {
  cid.from_tree(module, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(calculated) { calculated })
}

/// Land the record's canonical bytes under its CID and pin the witness -
/// the caller-side mutations the resolver deliberately does not perform.
fn land_record(
  record: ns.Record,
  cid: v1.Cid,
  canonical: BitArray,
) -> system.Effect(Result(Nil, String)) {
  use landed <- system.then(record_store.put(record_blocks(), cid, canonical))
  use pinned <- system.then(case landed {
    Ok(Nil) ->
      ns_cache.put(seen_cache(), record.name, ns_cache.entry(record, cid))
    Error(reason) -> system.Done(Error(reason))
  })
  system.Done(pinned)
}

/// Fetch the module from the origin and verify it: the bytes must hash
/// to the name the record carries. A wrong origin serves wrong bytes,
/// and the CID refuses them.
fn fetch_verified(cid: v1.Cid) -> system.Effect(Result(BitArray, String)) {
  let request =
    operation.get("/modules/" <> v1.to_string(cid))
    |> operation.to_request(origin.https(mirror_origin))
  use result <- system.then(system.fetch(request))
  case result {
    Error(_) -> system.Done(Error("the module origin did not answer"))
    Ok(response) ->
      case response.status {
        200 -> {
          use calculated <- system.then(store.cid_of_bytes(response.body))
          case calculated {
            Error(reason) -> system.Done(Error(reason))
            Ok(calculated_cid) ->
              case v1.to_string(calculated_cid) == v1.to_string(cid) {
                True -> system.Done(Ok(response.body))
                False ->
                  system.Done(Error(
                    "the origin served bytes that are not " <> v1.to_string(cid),
                  ))
              }
          }
        }
        status ->
          system.Done(Error("the origin answered " <> int.to_string(status)))
      }
  }
}

// ---------------------------------------------------------------------------
// The mocked network: routes keyed by host + path, every host asked about
// recorded - so a test can say whether a run was offline by construction.
// ---------------------------------------------------------------------------

type Route {
  Serve(status: Int, body: BitArray)
  Down
}

fn responder(routes: List(#(String, Route))) {
  fn(req: request.Request(BitArray), visited: List(String)) {
    let asked = [req.host, ..visited]
    case list.key_find(routes, req.host <> req.path) {
      Ok(Serve(status, body)) -> #(
        Ok(response.Response(status: status, headers: [], body: body)),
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
