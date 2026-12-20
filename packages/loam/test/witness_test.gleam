//// The head-witness sidecar and the split-view rule (T18): the pure rules
//// first - they are the security-critical half - then the store round trips
//// in the sandbox. No calendar is contacted anywhere: the sidecar is
//// evidence the publisher carries, and inclusion is never a resolution
//// requirement.

import gleam/dict
import gleam/option.{None, Some}
import gleeunit/should
import loam/ns
import loam/ns_cache
import loam/sandbox
import loam/system
import loam/witness
import multiformats/cid/v1
import multiformats/hashes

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
    ]),
    latest: "1.0.0",
    keys: ns.Keys(active: "key-a", threshold: 1, next: None),
    gateways: [],
    domain: None,
  )
}

fn seen(seq: Int, cid_n: Int) -> ns_cache.Seen {
  ns_cache.Seen(seq: seq, record_cid: cid(cid_n), key: "key-a")
}

fn test_store() {
  witness.Store("/eyg/witness")
}

fn fork_dir() {
  witness.forks_beside("/eyg/names")
}

// -- the digest: derived from the CID, never typed in ----------------------

pub fn the_digest_is_the_cid_multihash_test() {
  // The record CID is the SHA-256 of the canonical bytes in a CIDv1
  // wrapper, so the digest the calendar stamps IS the CID's multihash -
  // one hash, two spellings, never a second field to disagree with.
  should.be_true(witness.digest_of(cid(7)) == <<7:8>>)
}

// -- the sidecar binding ----------------------------------------------------

pub fn a_sidecar_bound_to_its_record_passes_test() {
  let sc = witness.sidecar(cid(1), <<1, 2, 3>>, "proof.ots", 1000)
  should.be_true(witness.sidecar_problem(sc, cid(1)) == None)
  should.be_true(sc.digest == <<1:8>>)
}

pub fn a_sidecar_for_another_record_witnesses_nothing_test() {
  let sc = witness.sidecar(cid(1), <<1, 2, 3>>, "proof.ots", 1000)
  should.be_true(witness.sidecar_problem(sc, cid(2)) != None)
}

pub fn a_sidecar_with_another_digest_is_refused_test() {
  let sc =
    witness.Sidecar(
      record_cid: cid(1),
      digest: <<9:8>>,
      ots: <<1, 2, 3>>,
      witness: "proof.ots",
      attached_at: 1000,
    )
  should.be_true(witness.sidecar_problem(sc, cid(1)) != None)
}

pub fn an_empty_proof_proves_nothing_test() {
  let sc = witness.sidecar(cid(1), <<>>, "proof.ots", 1000)
  should.be_true(witness.sidecar_problem(sc, cid(1)) != None)
}

pub fn a_sidecar_naming_no_witness_is_refused_test() {
  let sc = witness.sidecar(cid(1), <<1, 2, 3>>, "", 1000)
  should.be_true(witness.sidecar_problem(sc, cid(1)) != None)
}

// -- the split view ---------------------------------------------------------

pub fn two_records_at_the_same_seq_are_a_split_view_test() {
  let s = seen(5, 1)
  let view = witness.split_view(s, record(5), cid(2))
  should.be_true(
    view
    == Some(witness.SplitView(
      name: "math",
      first: cid(1),
      second: cid(2),
      seq: 5,
    )),
  )
}

pub fn a_lower_seq_is_rollback_not_split_view_test() {
  should.be_true(witness.split_view(seen(5, 1), record(4), cid(2)) == None)
}

pub fn a_higher_seq_is_the_chain_moving_not_split_view_test() {
  should.be_true(witness.split_view(seen(5, 1), record(6), cid(2)) == None)
}

pub fn the_same_record_again_is_a_mirror_not_split_view_test() {
  should.be_true(witness.split_view(seen(5, 1), record(5), cid(1)) == None)
}

// -- the seq high-water -----------------------------------------------------

pub fn a_v1_pin_has_no_high_water_test() {
  should.be_true(witness.rollback_problem(None, 1) == None)
}

pub fn a_record_below_the_high_water_is_a_rollback_test() {
  should.be_true(witness.rollback_problem(Some(7), 6) == Some(ns.SeqRegression))
}

pub fn a_record_at_the_high_water_passes_test() {
  should.be_true(witness.rollback_problem(Some(7), 7) == None)
}

pub fn a_record_above_the_high_water_passes_test() {
  should.be_true(witness.rollback_problem(Some(7), 8) == None)
}

// -- the store: sidecars and fork pairs, as JSON files ---------------------

pub fn sidecar_put_get_round_trip_test() {
  let sc = witness.sidecar(cid(1), <<1, 2, 3>>, "proof.ots", 1000)
  let workflow = {
    use landed <- system.then(witness.put_sidecar(test_store(), "math", sc))
    use found <- system.then(witness.read_sidecar(test_store(), "math"))
    system.Done(#(landed, found))
  }
  let assert #(sandbox.Returned(#(landed, found)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  landed |> should.be_ok
  should.be_true(found == Some(sc))
}

pub fn a_missing_sidecar_is_none_test() {
  let workflow = witness.read_sidecar(test_store(), "nowhere")
  let assert #(sandbox.Returned(found), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(found == None)
}

pub fn a_corrupt_sidecar_file_is_a_miss_not_a_crash_test() {
  let workflow = {
    use _ <- system.then(system.write_file("/eyg/witness/math.json", "not json"))
    witness.read_sidecar(test_store(), "math")
  }
  let assert #(sandbox.Returned(found), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(found == None)
}

pub fn sidecar_put_refuses_names_that_could_walk_out_test() {
  let sc = witness.sidecar(cid(1), <<1, 2, 3>>, "proof.ots", 1000)
  let workflow = {
    use first <- system.then(witness.put_sidecar(test_store(), "../evil", sc))
    use second <- system.then(witness.put_sidecar(test_store(), "a/b", sc))
    system.Done(#(first, second))
  }
  let assert #(sandbox.Returned(#(first, second)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  first |> should.be_error
  second |> should.be_error
}

pub fn split_view_put_get_round_trip_test() {
  let view =
    witness.SplitView(name: "math", first: cid(1), second: cid(2), seq: 5)
  let workflow = {
    use landed <- system.then(witness.put_split_view(fork_dir(), view))
    use found <- system.then(witness.read_split_view(fork_dir(), "math"))
    system.Done(#(landed, found))
  }
  let assert #(sandbox.Returned(#(landed, found)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  landed |> should.be_ok
  should.be_true(found == Some(view))
}

pub fn the_fork_directory_rides_beside_the_evidence_root_test() {
  // `.../eyg/names` and `.../eyg/witness` both fork into `.../eyg/forks`:
  // one evidence root, no second path to get wrong.
  should.be_true(witness.forks_beside("/eyg/names") == "/eyg/forks")
  should.be_true(witness.fork_directory(test_store()) == "/eyg/forks")
}

pub fn a_missing_split_view_is_none_test() {
  let workflow = witness.read_split_view(fork_dir(), "nowhere")
  let assert #(sandbox.Returned(found), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(found == None)
}

pub fn a_corrupt_split_view_file_is_a_miss_not_a_crash_test() {
  let workflow = {
    use _ <- system.then(system.write_file("/eyg/forks/math.json", "{"))
    witness.read_split_view(fork_dir(), "math")
  }
  let assert #(sandbox.Returned(found), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(found == None)
}
