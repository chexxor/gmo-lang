//// `resolve_package_cid`: the CID the hub resolves a package name to, the
//// path `eyg lock` pins with the provenance "hub". The sandbox network
//// refuses every fetch, so the refusal paths are the unit's own; the path
//// that reads a release already in the cache pins the CID extraction, and
//// the live hub round trip is the two-machine verify (M1.75).

import eyg/hub/cache
import eyg/interpreter/simple_debug
import gleam/dict
import gleam/option.{None}
import gleam/string
import gleeunit/should
import loam/execute
import loam/sandbox
import multiformats/cid/v1
import ogre/origin
import touch_grass/source

// The module CID of `"hi"`, computed with `eyg cid` on 2026-12-15 - the same
// literal lock_test names, so the two suites cannot drift apart on it.
const cid_a = "baguqeeradgbxb3kyut2p2esfnbrbdurmj5nmatuxzf7ckbbjdixvcswvdrva"

fn test_cid(text: String) -> v1.Cid {
  case v1.from_string(text) {
    Ok(#(cid, _)) -> cid
    Error(_) -> panic as { "the test CID is not a CID: " <> text }
  }
}

fn resolve_state(
  cache: cache.Cache(source.Location),
  offline: Bool,
) -> execute.State {
  execute.State(
    origin.https("eyg.run"),
    cache,
    store: None,
    records: None,
    offline:,
    lock: None,
  )
}

fn resolve(
  cache: cache.Cache(source.Location),
  offline: Bool,
) -> execute.Reason {
  let workflow =
    execute.resolve_package_cid("greet", resolve_state(cache, offline))
  let assert #(sandbox.Returned(#(result, _)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  case result {
    Ok(_) -> panic as "the refusals must not resolve"
    Error(reason) -> reason
  }
}

pub fn an_offline_run_names_the_pull_it_refused_test() {
  let reason = resolve(cache.empty(), True)
  should.be_true(string.contains(
    simple_debug.describe(reason),
    "offline run performs no pull",
  ))
}

pub fn an_unreachable_hub_names_the_package_it_could_not_find_test() {
  // The sandbox network refuses every fetch: the pull fails, the failed
  // refresh leaves nothing recorded, and the name is undefined - the same
  // verdict a hub that serves no such name gives.
  let reason = resolve(cache.empty(), False)
  should.equal(simple_debug.describe(reason), "package undefined: @greet")
}

pub fn a_release_already_in_the_cache_resolves_to_its_module_cid_test() {
  // The hub's latest release, already recorded in the cache's packages: the
  // CID is read from the recorded entry. The refreshing pull is still
  // refused by the sandbox, and a failed refresh leaves the recorded entry
  // standing.
  let module_cid = test_cid(cid_a)
  let populated =
    cache.Cache(
      ..cache.empty(),
      packages: dict.from_list([
        #(
          "greet",
          cache.Entry(
            version: 1,
            module: module_cid,
            cursor: 1,
            sequence: 1,
            cid: module_cid,
          ),
        ),
      ]),
    )
  let workflow =
    execute.resolve_package_cid("greet", resolve_state(populated, False))
  let assert #(sandbox.Returned(#(result, _)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Ok(cid) = result
  should.equal(v1.to_string(cid), cid_a)
}
