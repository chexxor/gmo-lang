//// The cache is the witness: rollback and fork caught from memory, TOFU
//// fingerprint, and the per-name storage the resolver reads and writes.
//// The pure rules first (they are the security-critical half), then the
//// storage round trips in the sandbox.

import gleam/dict
import gleam/option.{None, Some}
import gleeunit/should
import loam/ns
import loam/ns_cache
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

fn seen(seq: Int, cid_n: Int, key: String) -> ns_cache.Seen {
  ns_cache.Seen(seq: seq, record_cid: cid(cid_n), key: key)
}

fn record(seq: Int, key: String) -> ns.Record {
  ns.Record(
    spec: ns.spec,
    name: "math",
    seq: seq,
    prev: None,
    issued: 1000,
    expires: None,
    releases: dict.from_list([
      #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
    ]),
    latest: "1.0.0",
    keys: ns.Keys(active: key, threshold: 1, next: None),
    gateways: [],
    domain: None,
  )
}

fn test_cache() {
  ns_cache.Cache("/eyg/names")
}

pub fn first_contact_is_nothing_to_compare_test() {
  should.be_true(ns_cache.is_first_contact(None))
  should.be_false(ns_cache.is_first_contact(Some(seen(1, 1, "k"))))
}

pub fn entry_takes_the_seq_cid_and_active_key_test() {
  let e = ns_cache.entry(record(7, "key-a"), cid(3))
  should.be_true(e.seq == 7)
  should.be_true(e.record_cid == cid(3))
  should.be_true(ns_cache.fingerprint(e) == "key-a")
}

pub fn a_seq_regression_is_caught_from_memory_test() {
  let s = Some(seen(5, 1, "k"))
  let rec = record(4, "k")
  should.be_true(
    ns_cache.seen_problem(s, rec, cid(2)) == Some(ns.SeqRegression),
  )
}

pub fn a_same_seq_different_cid_is_a_fork_test() {
  let s = Some(seen(5, 1, "k"))
  let rec = record(5, "k")
  should.be_true(ns_cache.seen_problem(s, rec, cid(2)) == Some(ns.Fork))
}

pub fn a_same_seq_same_cid_passes_the_precheck_test() {
  let s = Some(seen(5, 1, "k"))
  let rec = record(5, "k")
  should.be_true(ns_cache.seen_problem(s, rec, cid(1)) == None)
}

pub fn a_higher_seq_passes_the_precheck_test() {
  let s = Some(seen(5, 1, "k"))
  let rec = record(6, "k")
  should.be_true(ns_cache.seen_problem(s, rec, cid(2)) == None)
}

pub fn a_key_change_is_a_signal_not_a_failure_test() {
  let s = seen(5, 1, "key-a")
  let rec = record(6, "key-b")
  should.be_true(ns_cache.key_changed(s, rec))
  // The precheck still sees nothing wrong: a rotation may be legitimate,
  // and believing one needs the old record's pre-commitment - the resolver
  // escalates with the fetched old record, the witness does not decide.
  should.be_true(ns_cache.seen_problem(Some(s), rec, cid(2)) == None)
}

pub fn put_get_round_trip_test() {
  let s = seen(3, 2, "key-a")
  let workflow = {
    use landed <- system.then(ns_cache.put(test_cache(), "math", s))
    use found <- system.then(ns_cache.get(test_cache(), "math"))
    system.Done(#(landed, found))
  }
  let assert #(sandbox.Returned(#(landed, found)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  landed |> should.be_ok
  should.be_true(found == Some(s))
}

pub fn get_of_a_missing_name_is_none_test() {
  let workflow = ns_cache.get(test_cache(), "nowhere")
  let assert #(sandbox.Returned(found), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(found == None)
}

pub fn put_refuses_names_that_could_walk_out_test() {
  let s = seen(1, 1, "k")
  let workflow = {
    use first <- system.then(ns_cache.put(test_cache(), "../evil", s))
    use second <- system.then(ns_cache.put(test_cache(), "a/b", s))
    use third <- system.then(ns_cache.put(test_cache(), "", s))
    system.Done(#(first, second, third))
  }
  let assert #(sandbox.Returned(#(first, second, third)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  result_is_error(first)
  result_is_error(second)
  result_is_error(third)
}

pub fn a_later_put_replaces_the_seen_entry_test() {
  let workflow = {
    use _ <- system.then(ns_cache.put(test_cache(), "math", seen(1, 1, "k")))
    use _ <- system.then(ns_cache.put(test_cache(), "math", seen(9, 2, "k")))
    ns_cache.get(test_cache(), "math")
  }
  let assert #(sandbox.Returned(found), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(found == Some(seen(9, 2, "k")))
}

pub fn a_corrupt_cache_file_is_a_miss_test() {
  let sb =
    sandbox.with_file(sandbox.sandbox(), "/eyg/names/broken.json", "{not json")
  let workflow = ns_cache.get(test_cache(), "broken")
  let assert #(sandbox.Returned(found), _) = sandbox.run(workflow, sb)
  should.be_true(found == None)
}

fn result_is_error(outcome: Result(a, String)) {
  should.be_true(case outcome {
    Ok(_) -> False
    Error(_) -> True
  })
}
