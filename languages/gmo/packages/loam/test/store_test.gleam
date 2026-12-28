//// The block store's contract, run in the sandbox file system: a block lands
//// only when its bytes hash to its name, and a miss is a miss, not an error.

import gleam/list
import gleam/string
import gleeunit/should
import loam/sandbox
import loam/store
import loam/system
import multiformats/cid/v1

fn test_store() {
  store.Store("/eyg/blocks")
}

fn cid_of(bytes: BitArray) {
  let workflow = {
    use calculated <- system.then(store.cid_of_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(calculation), _) =
    sandbox.run(workflow, sandbox.sandbox())
  case calculation {
    Ok(cid) -> cid
    Error(_) -> panic as "cid_of: hashing failed in the test"
  }
}

pub fn put_get_round_trip_test() {
  let bytes = <<1, 2, 3>>
  let cid = cid_of(bytes)
  let workflow = {
    use outcome <- system.then(store.put(test_store(), cid, bytes))
    use contents <- system.then(store.get(test_store(), cid))
    system.Done(#(outcome, contents))
  }
  let assert #(sandbox.Returned(#(outcome, contents)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Ok(Nil) = outcome
  let assert store.Found(loaded) = contents
  should.be_true(loaded == bytes)
}

pub fn put_refuses_bytes_that_do_not_hash_to_the_cid_test() {
  // The CID of different bytes must not accept these bytes.
  let wrong = cid_of(<<9, 9, 9>>)
  let workflow = {
    use outcome <- system.then(store.put(test_store(), wrong, <<1, 2, 3>>))
    use contents <- system.then(store.get(test_store(), wrong))
    system.Done(#(outcome, contents))
  }
  let assert #(sandbox.Returned(#(outcome, contents)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Error(_) = outcome
  should.be_true(contents == store.Missing)
}

pub fn get_of_a_missing_block_is_missing_test() {
  let workflow = store.get(test_store(), cid_of(<<7, 7>>))
  let assert #(sandbox.Returned(contents), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(contents == store.Missing)
}

pub fn get_of_a_corrupted_block_is_not_a_miss_test() {
  // A block whose bytes do not hash to its name, written straight into the
  // store path - past `put`'s verification. `get` re-computes on read
  // (M1): the corruption is reported, never folded into a miss.
  let cid = cid_of(<<1, 2, 3>>)
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits(store.path_for(test_store(), cid), <<9, 9, 9>>)
  let workflow = store.get(test_store(), cid)
  let assert #(sandbox.Returned(read), _) = sandbox.run(workflow, sandbox)
  case read {
    store.Corrupt(reason) ->
      should.be_true(string.contains(reason, "does not hash to its name"))
    _ -> panic as "the corrupted block is reported as corrupted"
  }
}

pub fn remove_deletes_once_test() {
  let bytes = <<4, 5>>
  let cid = cid_of(bytes)
  let workflow = {
    use landed <- system.then(store.put(test_store(), cid, bytes))
    use first <- system.then(store.remove(test_store(), cid))
    use second <- system.then(store.remove(test_store(), cid))
    system.Done(#(landed, first, second))
  }
  let assert #(sandbox.Returned(#(landed, first, second)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Ok(Nil) = landed
  should.be_true(first == Ok(True))
  // Removing an absent block is not an error: GC by delete is idempotent.
  should.be_true(second == Ok(False))
}

pub fn all_lists_the_blocks_that_landed_test() {
  let first = cid_of(<<1>>)
  let second = cid_of(<<2, 2>>)
  let workflow = {
    use _ <- system.then(store.put(test_store(), first, <<1>>))
    use _ <- system.then(store.put(test_store(), second, <<2, 2>>))
    system.then(store.all(test_store()), system.Done)
  }
  let assert #(sandbox.Returned(blocks), _) =
    sandbox.run(workflow, sandbox.sandbox())
  // Two blocks, both parseable as CIDs, neither the stray-file case.
  should.be_true(list.length(blocks) == 2)
  should.be_true(list.contains(blocks, first))
  should.be_true(list.contains(blocks, second))
}

pub fn path_for_uses_the_cid_as_the_filename_test() {
  let cid = cid_of(<<8>>)
  let expected = "/eyg/blocks/" <> v1.to_string(cid)
  should.be_true(store.path_for(test_store(), cid) == expected)
}
