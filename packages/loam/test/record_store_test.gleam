//// The record block store's contract, run in the sandbox file system: a
//// record lands only when its canonical bytes hash to the record CID, a
//// miss is a miss, and corruption is reported, never folded into a miss.
////
//// The record CID lives in the DAG-CBOR codec namespace, beside but
//// separate from the module store's namespace: the last test pins that the
//// two can never collide, which is why record blocks have their own store.

import gleam/dict
import gleam/option.{type Option, None}
import gleam/string
import gleeunit/should
import loam/ns
import loam/ns_record
import loam/record_store
import loam/sandbox
import loam/store
import loam/system
import multiformats/cid/v1
import multiformats/hashes

fn test_store() {
  record_store.Store("/eyg/record-blocks")
}

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn record(seq: Int, prev: Option(v1.Cid)) -> ns.Record {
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

/// The record's canonical bytes - the content its CID names. `canonical` is
/// pure, so it runs outside the workflow like a fixture.
fn canonical(record: ns.Record) -> BitArray {
  let assert Ok(bytes) = ns_record.canonical(record)
  bytes
}

fn run_record_cid(record: ns.Record) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(record))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

pub fn a_record_block_round_trips_test() {
  let record = record(1, None)
  let bytes = canonical(record)
  let cid = run_record_cid(record)
  let workflow = {
    use outcome <- system.then(record_store.put(test_store(), cid, bytes))
    use contents <- system.then(record_store.get(test_store(), cid))
    system.Done(#(outcome, contents))
  }
  let assert #(sandbox.Returned(#(outcome, contents)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Ok(Nil) = outcome
  let assert record_store.Found(loaded) = contents
  should.be_true(loaded == bytes)
}

pub fn put_refuses_bytes_that_do_not_hash_to_the_cid_test() {
  // The record CID of a different record must not accept these bytes: the
  // block lands under no name it does not verify against.
  let wrong_cid = run_record_cid(record(2, None))
  let workflow = {
    use outcome <- system.then(record_store.put(
      test_store(),
      wrong_cid,
      canonical(record(1, None)),
    ))
    use contents <- system.then(record_store.get(test_store(), wrong_cid))
    system.Done(#(outcome, contents))
  }
  let assert #(sandbox.Returned(#(outcome, contents)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Error(_) = outcome
  should.be_true(contents == record_store.Missing)
}

pub fn get_of_a_missing_block_is_missing_test() {
  let workflow = record_store.get(test_store(), run_record_cid(record(1, None)))
  let assert #(sandbox.Returned(contents), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(contents == record_store.Missing)
}

pub fn get_of_a_corrupted_block_is_not_a_miss_test() {
  // Bytes that do not hash to the record CID, written straight into the
  // store path - past `put`'s verification. `get` re-computes on read: the
  // corruption is reported, never folded into a miss.
  let cid = run_record_cid(record(1, None))
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits(record_store.path_for(test_store(), cid), <<
      9,
      9,
      9,
    >>)
  let workflow = record_store.get(test_store(), cid)
  let assert #(sandbox.Returned(read), _) = sandbox.run(workflow, sandbox)
  case read {
    record_store.Corrupt(reason) ->
      should.be_true(string.contains(reason, "does not hash to its name"))
    _ -> panic as "the corrupted block is reported as corrupted"
  }
}

pub fn the_record_cid_lives_in_a_different_codec_namespace_test() {
  // The record CID is the DAG-CBOR hash of the canonical bytes; the module
  // store hashes the same bytes with the IR codec. Two codecs, two
  // namespaces: a record block can never land in the module store, and a
  // module CID can never name a record. This is why record blocks have
  // their own verified store.
  let record = record(1, None)
  let bytes = canonical(record)
  let record_cid = run_record_cid(record)
  let workflow = {
    use module_cid <- system.then(store.cid_of_bytes(bytes))
    system.Done(module_cid)
  }
  let assert #(sandbox.Returned(Ok(module_cid)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.not_equal(v1.to_string(record_cid), v1.to_string(module_cid))
}
