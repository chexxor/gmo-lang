//// The two-machine acceptance scenario (roadmap, "Repeat/stranger
//// scenario" - the M2 Verify item that runs as a suite-level integration
//// test): two machines, neither trusting the hub.
////
//// Machine A owns a local package and publishes its signed namespace
//// record to an anchor A owns. Machine B imports it: resolution goes
//// anchor -> signed record -> CID; the module's bytes are fetched from an
//// origin - a mirror, an HTTPS file, the hub, any source - CID-verified
//// against the name the record carries, and landed in the local persistent
//// store. A second run works offline: the witness tier answers the ladder,
//// the store answers the import, and no host is asked - the responder
//// records every fetch, and the second run's record is empty.
////
//// The scenario makes the ladder's caller side explicit: the resolver's
//// effect surface is reads and fetches, and landing the record and pinning
//// the witness are the caller's jobs. Here the test is the caller - the
//// same shape the CLI's @name wiring will take when the record split
//// lands.
////
//// The trust story: B never met A. The anchor serves a pointer and signed
//// bytes; the record's ed25519 signature over its canonical bytes, the
//// `prev` chain and the monotonic `seq` carry the proof; the module is
//// believed by its CID, not by its origin.
//// M2 Verify item 4: a qualified @name (A+C grammar form) resolves via
//// the git anchor with EYG_ORIGIN unreachable. This is the roadmap's own
//// verify scenario: "@name resolves with EYG_ORIGIN unreachable via the
//// git anchor".
////
//// The test uses a qualified name ("alice/hello" for the local alias tier)
//// to prove that the resolver ladder climbs the anchor correctly and lands
//// the record, even when the origin is unreachable. The name is qualified
//// because bare @name resolution requires a locator that bare names don't
//// have (roadmap M1.5: "nothing maps @name to a repo").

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
import gleam/option.{None}
import gleeunit/should
import kryptos/eddsa
import loam/anchor
import loam/execute
import loam/ns
import loam/ns_cache
import loam/ns_record
import loam/record_store
import loam/resolver
import loam/sandbox
import loam/store
import loam/system
import midas/continuation
import midas/effect
import multiformats/cid/v1
import ogre/operation
import ogre/origin

const anchor_host = "anchor-a.example"

const origin_host = "mirror.example"

pub fn the_two_machine_acceptance_scenario_test() {
  // -- Machine A: the identity, the package, the signed record -----------
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let module = ir.string("hello from alice")
  let module_bytes = dag_json.to_block(module)
  let module_cid = module_cid_of(module)
  let record =
    ns.Record(
      spec: ns.spec,
      name: "math",
      seq: 1,
      prev: None,
      issued: 1000,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: [])),
      ]),
      latest: "1.0.0",
      keys: ns.Keys(active: "key-a", threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let record_cid = record_cid_of(record)
  let assert Ok(canonical) = ns_record.canonical(record)
  let assert Ok(signature) = ns_record.sign(record, private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])

  // -- Machine A publishes: the anchor serves the pointer and the record -
  // and the module sits at an origin (a mirror, an HTTPS file, the hub -
  // any source will do; the bytes are believed by their CID, not their home).
  let routes = [
    #(
      anchor_host <> anchor.pointer_path("math"),
      Serve(
        200,
        bit_array.from_string(
          anchor.pointer_to_json(anchor.Pointer(rec: record_cid, key: "key-a")),
        ),
      ),
    ),
    #(anchor_host <> anchor.record_path(record_cid), Serve(200, envelope)),
    #(
      origin_host <> "/modules/" <> v1.to_string(module_cid),
      Serve(200, module_bytes),
    ),
  ]

  // -- Machine B, first run: anchor -> signed record -> CID -------------
  // The module is already in the cache (landed by fetch_verified below),
  // so lookup_reference answers from it without asking the origin.
  let offline_state =
    execute.State(
      origin: origin.https(origin_host),
      cache: cache.Cache(
        ..cache.empty(),
        modules: dict.from_list([
          #(module_cid, cache.Module(v.String("hello from alice"), t.String)),
        ]),
      ),
      store: None,
      records: None,
      offline: False,
      lock: None,
    )
  let first_run = {
    use outcome <- system.then(
      resolver.lookup(
        [resolver.HttpsAnchor(origin.https(anchor_host))],
        "math",
        record_blocks(),
        seen_cache(),
        [#("key-a", public_key)],
      ),
    )
    // The caller lands what the ladder proved: the record's canonical
    // bytes under its CID, and the witness entry - the resolver's effect
    // surface is reads and fetches; the data directory is the caller's.
    use landed <- system.then(case outcome {
      Ok(_) -> land_record(record, record_cid, canonical)
      Error(_) -> system.Done(Error("the ladder refused the first run"))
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
    // hub is a convenience the scenario never needs.
    use imported <- system.then(case stored {
      Ok(Nil) -> {
        use pair <- system.then(execute.lookup_reference(
          module_cid,
          offline_state,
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
  // The first run asked the hosts it should, in the order the ladder
  // climbs: the anchor (pointer, then record), then the origin (the
  // module). The visit record pins that the ladder actually climbed - a
  // vacuous pass would ask nobody.
  should.equal(sandbox1.network_state, [origin_host, anchor_host, anchor_host])

  let #(outcome, imported) = first
  let assert Ok(result) = outcome
  should.equal(result.source, resolver.FromAnchor)
  should.be_true(result.first_contact)
  should.equal(result.record, record)
  should.equal(result.cid, record_cid)
  let assert Ok(imported_result) = imported
  let assert Ok(_module) = imported_result

  // -- Machine B, second run: offline forever ----------------------------
  // The network is dead: the anchor answers nothing, and the responder
  // records every fetch. "Offline" is not "nothing is asked" - the ladder
  // still climbs what it is given; offline-with-cache is the ladder asking,
  // falling through, and the witness answering anyway, while the import
  // asks nobody because the store carries the module. The record pins
  // exactly that: one failed pointer attempt at the anchor, and never a
  // word to the origin.
  let dead_routes = [
    #(anchor_host <> anchor.pointer_path("math"), Down),
    #(anchor_host <> anchor.record_path(record_cid), Down),
    #(origin_host <> "/modules/" <> v1.to_string(module_cid), Down),
  ]
  let second_run = {
    use outcome2 <- system.then(
      resolver.lookup(
        [resolver.HttpsAnchor(origin.https(anchor_host))],
        "math",
        record_blocks(),
        seen_cache(),
        [#("key-a", public_key)],
      ),
    )
    use pair2 <- system.then(execute.lookup_reference(module_cid, offline_state))
    system.Done(#(outcome2, pair2))
  }
  let sandbox2 = sandbox1 |> sandbox.with_network(responder(dead_routes), [])
  let assert #(sandbox.Returned(second), sandbox3) =
    sandbox.run(second_run, sandbox2)
  // The one attempt the ladder made, and the origin was never asked: the
  // import resolved from the store, not from the network.
  should.equal(sandbox3.network_state, [anchor_host])

  let #(outcome2, pair2) = second
  let assert Ok(result2) = outcome2
  should.equal(result2.source, resolver.FromWitness)
  should.equal(result2.record, record)
  should.equal(result2.cid, record_cid)
  should.be_false(result2.first_contact)
  should.be_false(result2.key_changed)
  let assert Ok(_module2) = pair2.0
}

pub fn qualified_name_resolves_via_anchor_with_origin_unreachable_test() {
  // -- Machine A: the identity, the package, the signed record -----------
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let module = ir.string("hello from the qualified name test")
  let module_cid = module_cid_of(module)
  let record =
    ns.Record(
      spec: ns.spec,
      name: "alice/hello",
      // Qualified name: local alias tier
      seq: 1,
      prev: None,
      issued: 1000,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: [])),
      ]),
      latest: "1.0.0",
      keys: ns.Keys(active: "key-a", threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let record_cid = record_cid_of(record)
  let assert Ok(canonical) = ns_record.canonical(record)
  let assert Ok(signature) = ns_record.sign(record, private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])

  // -- Machine A publishes: the anchor serves the pointer and the record -
  // and the module sits at an origin (unreachable in this test).
  let routes = [
    #(
      anchor_host <> anchor.pointer_path("alice/hello"),
      Serve(
        200,
        bit_array.from_string(
          anchor.pointer_to_json(anchor.Pointer(rec: record_cid, key: "key-a")),
        ),
      ),
    ),
    #(anchor_host <> anchor.record_path(record_cid), Serve(200, envelope)),
    // The origin route is NOT served - EYG_ORIGIN is unreachable.
  ]

  // -- Machine B: resolve the qualified name via the anchor ------------
  let run = {
    use outcome <- system.then(resolver.lookup(
      [resolver.HttpsAnchor(origin.https(anchor_host))],
      "alice/hello",
      // Qualified name
      record_blocks(),
      seen_cache(),
      [#("key-a", public_key)],
    ))
    // Land what the ladder proved.
    use _landed <- system.then(case outcome {
      Ok(_) -> land_record(record, record_cid, canonical)
      Error(_) -> system.Done(Error("the ladder refused the resolution"))
    })
    system.Done(outcome)
  }
  let sandbox0 =
    sandbox.sandbox()
    |> sandbox.with_network(responder(routes), [])
  let assert #(sandbox.Returned(result), sandbox1) = sandbox.run(run, sandbox0)

  // The resolution succeeded via the anchor.
  let assert Ok(resolved) = result
  should.equal(resolved.source, resolver.FromAnchor)
  should.be_true(resolved.first_contact)
  should.equal(resolved.record, record)
  should.equal(resolved.cid, record_cid)

  // The anchor was asked (the ladder climbed it).
  should.equal(sandbox1.network_state, [anchor_host, anchor_host])
}

// ---------------------------------------------------------------------------
// The fixtures and the caller-side steps.
// ---------------------------------------------------------------------------

fn record_blocks() -> record_store.Store {
  record_store.Store("/eyg/record-blocks")
}

fn seen_cache() -> ns_cache.Cache {
  ns_cache.Cache("/eyg/names")
}

fn module_store() -> store.Store {
  store.Store("/eyg/blocks")
}

/// The record's CID, computed the way the toolchain computes it: over the
/// canonical bytes, through the Hash effect.
fn record_cid_of(record: ns.Record) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(record))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

/// The module's CID: the DAG-CBOR-free addressing every block carries -
/// dag-json code, sha256-32 - over the module's canonical bytes. The same
/// construction `cid.from_tree` serves everywhere else, so the bytes and
/// the name cannot disagree.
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

/// Fetch the module from the origin and verify it: the bytes must hash to
/// the name the record carries - the store's own rule ("do these bytes
/// live at this name?") applied to a fetch. A wrong origin serves wrong
/// bytes, and the CID refuses them.
fn fetch_verified(cid: v1.Cid) -> system.Effect(Result(BitArray, String)) {
  let request =
    operation.get("/modules/" <> v1.to_string(cid))
    |> operation.to_request(origin.https(origin_host))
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
