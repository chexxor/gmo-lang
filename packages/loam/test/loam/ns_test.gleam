import gleam/dict
import gleam/option.{type Option, None, Some}
import loam/ns
import multiformats/cid/v1
import multiformats/hashes

// The pure half of the M2 Verify list, one test per rule: name mismatch,
// seq regression, same-seq fork, token fork, the chain, the key lifecycle's
// pure part, and the expiry gate. The signature and codec halves are chunk
// a2; the resolver halves (offline-with-cache, git anchor) are chunk b/c.

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn record(
  name: String,
  seq: Int,
  prev: Option(v1.Cid),
  releases: List(#(String, ns.ReleaseEntry)),
  latest: String,
) -> ns.Record {
  ns.Record(
    spec: ns.spec,
    name: name,
    seq: seq,
    prev: prev,
    issued: 1000,
    expires: None,
    releases: dict.from_list(releases),
    latest: latest,
    keys: ns.Keys(active: "key-a", threshold: 1, next: None),
    gateways: [],
  )
}

/// Helper to create a release entry with no accepts.
pub fn release(cid: v1.Cid) -> ns.ReleaseEntry {
  ns.ReleaseEntry(cid: cid, accepts: [])
}

pub fn a_well_formed_first_record_verifies_test() {
  let first = record("math", 1, None, [#("1.0.0", release(cid(1)))], "1.0.0")
  assert ns.verify_first(first) == Ok(Nil)
}

pub fn a_record_for_another_spec_is_refused_test() {
  let good = record("math", 1, None, [#("1.0.0", release(cid(1)))], "1.0.0")
  let bad = ns.Record(..good, spec: "eyg/pkg/1")
  assert ns.record_problem(bad) == Some(ns.WrongSpec("eyg/pkg/1"))
}

pub fn bad_names_are_refused_test() {
  assert ns.name_problem("") != None
  assert ns.name_problem("a/b") != None
  assert ns.name_problem("a\\b") != None
  assert ns.name_problem("x..y") != None
  assert ns.name_problem("math") == None
}

pub fn a_name_mismatch_record_is_refused_test() {
  // The aliasing defence: a record is only evidence for the name it carries.
  let rec = record("math", 1, None, [#("1.0.0", release(cid(1)))], "1.0.0")
  assert ns.validate(rec, "math", 1500) == Ok(Nil)
  assert ns.validate(rec, "maths", 1500) == Error(ns.NameMismatch)
}

pub fn an_expired_record_fails_new_lookups_test() {
  let base = record("math", 1, None, [#("1.0.0", release(cid(1)))], "1.0.0")
  let expiring = ns.Record(..base, expires: Some(2000))
  // Expiry gates NEW lookups: before the hour it passes, at and after it fails.
  assert ns.validate(expiring, "math", 1999) == Ok(Nil)
  assert ns.validate(expiring, "math", 2000) == Error(ns.Expired)
  assert ns.validate(expiring, "math", 2001) == Error(ns.Expired)
  // A record without `expires` never expires - local and team anchors omit it.
  assert ns.validate(base, "math", 999_999) == Ok(Nil)
}

pub fn a_seq_regression_is_refused_test() {
  let old =
    record("math", 5, Some(cid(10)), [#("1.0.0", release(cid(1)))], "1.0.0")
  let new =
    record("math", 4, Some(cid(10)), [#("1.0.0", release(cid(1)))], "1.0.0")
  assert ns.verify_transition(old, cid(10), new, cid(11))
    == Error(ns.SeqRegression)
}

pub fn a_same_seq_different_cid_record_is_a_fork_test() {
  let old =
    record("math", 5, Some(cid(10)), [#("1.0.0", release(cid(1)))], "1.0.0")
  let new =
    record("math", 5, Some(cid(10)), [#("1.0.0", release(cid(2)))], "1.0.0")
  assert ns.verify_transition(old, cid(10), new, cid(11)) == Error(ns.Fork)
}

pub fn a_same_seq_same_cid_repeat_passes_test() {
  // A mirror serving the same record again is a re-announcement, not a fork.
  let old =
    record("math", 5, Some(cid(10)), [#("1.0.0", release(cid(1)))], "1.0.0")
  let new =
    record("math", 5, Some(cid(10)), [#("1.0.0", release(cid(1)))], "1.0.0")
  assert ns.verify_transition(old, cid(10), new, cid(10)) == Ok(Nil)
}

pub fn a_changed_token_cid_mapping_is_a_fork_test() {
  let old =
    record(
      "math",
      3,
      Some(cid(10)),
      [
        #("1.0.0", release(cid(1))),
        #("1.1.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
      ],
      "1.1.0",
    )
  let new =
    record(
      "math",
      4,
      Some(cid(11)),
      [
        #("1.0.0", release(cid(7))),
        #("1.1.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
      ],
      "1.1.0",
    )
  assert ns.verify_transition(old, cid(11), new, cid(12))
    == Error(ns.TokenFork("1.0.0"))
}

pub fn added_tokens_are_allowed_test() {
  // Releases are append-only per token: new tokens may be added.
  let old =
    record("math", 3, Some(cid(11)), [#("1.0.0", release(cid(1)))], "1.0.0")
  let new =
    record(
      "math",
      4,
      Some(cid(11)),
      [
        #("1.0.0", release(cid(1))),
        #("1.1.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
      ],
      "1.1.0",
    )
  assert ns.verify_transition(old, cid(11), new, cid(12)) == Ok(Nil)
}

pub fn a_pruned_token_is_not_a_fork_test() {
  // The roadmap's own allowance: "old tokens may be pruned but never
  // rewritten". A vanished token is pruning; a changed CID is a fork.
  let old =
    record(
      "math",
      3,
      Some(cid(11)),
      [
        #("1.0.0", release(cid(1))),
        #("0.9.0", ns.ReleaseEntry(cid: cid(9), accepts: [])),
      ],
      "1.0.0",
    )
  let new =
    record("math", 4, Some(cid(11)), [#("1.0.0", release(cid(1)))], "1.0.0")
  assert ns.verify_transition(old, cid(11), new, cid(12)) == Ok(Nil)
}

pub fn a_broken_chain_is_refused_test() {
  let old =
    record("math", 3, Some(cid(11)), [#("1.0.0", release(cid(1)))], "1.0.0")
  let wrong_prev =
    record("math", 4, Some(cid(99)), [#("1.0.0", release(cid(1)))], "1.0.0")
  assert ns.verify_transition(old, cid(11), wrong_prev, cid(12))
    == Error(ns.BrokenChain)
}

pub fn an_unannounced_key_change_is_refused_test() {
  let old =
    record("math", 3, Some(cid(11)), [#("1.0.0", release(cid(1)))], "1.0.0")
  let rotated =
    ns.Record(
      ..record("math", 4, Some(cid(11)), [#("1.0.0", release(cid(1)))], "1.0.0"),
      keys: ns.Keys(active: "key-b", threshold: 1, next: None),
    )
  assert ns.verify_transition(old, cid(11), rotated, cid(12))
    == Error(ns.KeyChangeWithoutCommitment)
  // With the predecessor's pre-commitment in place, the pure rule passes.
  let committed =
    ns.Record(
      ..old,
      keys: ns.Keys(active: "key-a", threshold: 1, next: Some("key-b")),
    )
  assert ns.verify_transition(committed, cid(11), rotated, cid(12)) == Ok(Nil)
}

pub fn an_unknown_latest_token_is_refused_test() {
  let bad = record("math", 1, None, [#("1.0.0", release(cid(1)))], "9.9.9")
  assert ns.verify_first(bad) == Error(ns.LatestUnknown("9.9.9"))
}

pub fn an_empty_release_map_is_refused_test() {
  let bad = record("math", 1, None, [], "1.0.0")
  assert ns.verify_first(bad) == Error(ns.NoReleases)
}

// -- ns/2: the carriage ladder against its spec (T14) ----------------------

pub fn an_ns2_record_with_gateways_is_well_formed_test() {
  let base = record("math", 1, None, [#("1.0.0", release(cid(1)))], "1.0.0")
  let ns2 =
    ns.Record(..base, spec: ns.spec_ns2, gateways: ["https://hub.example"])
  assert ns.record_problem(ns2) == None
}

pub fn an_ns2_record_may_carry_an_empty_ladder_test() {
  // Required, not non-empty: a name whose carriage is the anchors alone.
  let base = record("math", 1, None, [#("1.0.0", release(cid(1)))], "1.0.0")
  let ns2 = ns.Record(..base, spec: ns.spec_ns2, gateways: [])
  assert ns.record_problem(ns2) == None
}

pub fn an_ns1_record_carrying_gateways_is_refused_test() {
  // The ladder is an ns/2 field: an ns/1 record claiming one is confused.
  let base = record("math", 1, None, [#("1.0.0", release(cid(1)))], "1.0.0")
  let confused = ns.Record(..base, gateways: ["https://hub.example"])
  assert ns.record_problem(confused) == Some(ns.GatewaysNeedNs2)
}

pub fn gateways_do_not_constrain_the_chain_test() {
  // The list is mutable across records, never within them: a successor may
  // reorder, add or drop gateways - the chain rules never look at them.
  let old = record("math", 1, None, [#("1.0.0", release(cid(1)))], "1.0.0")
  let ns2_old =
    ns.Record(..old, spec: ns.spec_ns2, gateways: ["https://a.example"])
  let reordered =
    ns.Record(..ns2_old, seq: 2, prev: Some(cid(11)), gateways: [
      "https://b.example",
      "https://a.example",
    ])
  assert ns.verify_transition(ns2_old, cid(11), reordered, cid(12)) == Ok(Nil)
  let emptied = ns.Record(..ns2_old, seq: 2, prev: Some(cid(11)), gateways: [])
  assert ns.verify_transition(ns2_old, cid(11), emptied, cid(12)) == Ok(Nil)
}
