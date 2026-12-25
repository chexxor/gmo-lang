//// The lock tier of `lookup_package` (M1.75): a name pinned in the project
//// lockfile resolves through the pinned CID from the block store - store
//// first, hub after - without consulting records or the hub for the name.
////
//// The sandbox gives the test its causal chain: with no records registry
//// and a network that refuses every fetch, an `Ok` can only have come from
//// the store through the lock's CID, and an `Error` names the hub path the
//// lock did not cover.

import eyg/hub/cache
import eyg/interpreter/break
import eyg/interpreter/value as v
import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/dict
import gleam/option.{None, Some}
import gleeunit/should
import loam/execute
import loam/lock
import loam/sandbox
import loam/store
import loam/system
import multiformats/cid/v1
import ogre/origin
import touch_grass/source

fn test_store() {
  store.Store("/eyg/blocks")
}

/// The bytes `eyg add` would land for a module written as this source: the
/// IR rendered through the DAG-JSON codec, and the CID those bytes hash to.
fn module_bytes(code: String) -> #(BitArray, v1.Cid) {
  let assert Ok(parsed) = source.parse(code, source.Inline)
  let bytes = dag_json.to_block(parsed)
  let workflow = {
    use calculated <- system.then(store.cid_of_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(calculation), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Ok(cid) = calculation
  #(bytes, cid)
}

fn locked_state(locked: option.Option(lock.Lockfile)) -> execute.State {
  execute.State(
    origin.https("eyg.run"),
    cache.empty(),
    store: Some(test_store()),
    records: None,
    offline: False,
    lock: locked,
  )
}

fn pin(name: String, cid: v1.Cid) -> lock.Lockfile {
  lock.Lockfile(
    entries: dict.from_list([
      #(
        name,
        lock.Entry(
          name: name,
          cid: cid,
          record: "local",
          iface: None,
          table: None,
        ),
      ),
    ]),
  )
}

pub fn a_pinned_name_resolves_from_the_store_through_the_pinned_cid_test() {
  let #(bytes, cid) = module_bytes("\"hello from the store\"")
  let workflow = {
    use landed <- system.then(store.put(test_store(), cid, bytes))
    use found <- system.then(execute.lookup_package(
      "greet",
      locked_state(Some(pin("greet", cid))),
    ))
    system.Done(#(landed, found))
  }
  let assert #(sandbox.Returned(#(landed, #(result, _))), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(landed == Ok(Nil))
  // With no records and a network that refuses every fetch, `Ok` can only
  // have come from the store through the lock's CID - and the module it
  // lands is the one the pin names, evaluated to its own value.
  let assert Ok(module) = result
  should.equal(module.value, v.String("hello from the store"))
}

pub fn without_a_lock_the_lookup_names_the_hub_and_the_sandbox_refuses_it_test() {
  let #(bytes, cid) = module_bytes("\"hello\"")
  let workflow = {
    use landed <- system.then(store.put(test_store(), cid, bytes))
    use found <- system.then(execute.lookup_package("greet", locked_state(None)))
    system.Done(#(landed, found))
  }
  let assert #(sandbox.Returned(#(landed, #(result, _))), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(landed == Ok(Nil))
  // The lock tier is what short-circuits the hub: without it the lookup
  // fails as an undefined package reference, the hub having refused.
  let assert Error(break.UndefinedReference(ir.Package("greet"))) = result
}

pub fn a_pin_for_a_block_that_is_not_on_disk_falls_through_to_the_hub_test() {
  // The lock pins a CID that is not in the store: the store miss is not
  // fabricated into content - the lookup falls through to the hub path and
  // the sandbox network refuses it.
  let #(stored_bytes, stored_cid) = module_bytes("\"hello\"")
  let #(_, absent_cid) = module_bytes("\"a different module\"")
  should.be_true(v1.to_string(stored_cid) != v1.to_string(absent_cid))
  let workflow = {
    use landed <- system.then(store.put(test_store(), stored_cid, stored_bytes))
    use found <- system.then(execute.lookup_package(
      "greet",
      locked_state(Some(pin("greet", absent_cid))),
    ))
    system.Done(#(landed, found))
  }
  let assert #(sandbox.Returned(#(_, #(result, _))), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Error(_) = result
}

pub fn a_name_the_lockfile_does_not_pin_falls_through_test() {
  // The lockfile pins `other`, not `greet`: a pin only covers the name it
  // names, and every other name follows the records/hub path as before.
  let #(bytes, cid) = module_bytes("\"hello\"")
  let workflow = {
    use landed <- system.then(store.put(test_store(), cid, bytes))
    use found <- system.then(execute.lookup_package(
      "greet",
      locked_state(Some(pin("other", cid))),
    ))
    system.Done(#(landed, found))
  }
  let assert #(sandbox.Returned(#(_, #(result, _))), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Error(_) = result
}
