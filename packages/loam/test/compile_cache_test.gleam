//// The compile cache's contract, run in the sandbox file system: an entry
//// comes back byte-identical, a corrupt entry is a miss and never handed
//// over, and every key component separates entries.

import eyg/ir/dag_json
import gleam/option.{None, Some}
import gleeunit/should
import loam/compile_cache
import loam/sandbox
import loam/system
import multiformats/cid/v1

fn test_cache() {
  compile_cache.Cache("/home/test/eyg/compile")
}

fn test_key() {
  compile_cache.Key(
    program: dag_json.vacant_cid,
    compiler: "1",
    target: "javascript",
    contract: None,
    foreign: "",
    backend: "basic-1",
  )
}

pub fn round_trip_test() {
  let workflow = {
    use stored <- system.then(compile_cache.store(
      test_cache(),
      test_key(),
      "let x = 3",
    ))
    use hit <- system.then(compile_cache.fetch(test_cache(), test_key()))
    system.Done(#(stored, hit))
  }
  let assert #(sandbox.Returned(#(stored, hit)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Ok(Nil) = stored
  should.equal(Ok("let x = 3"), hit)
}

pub fn a_miss_is_a_miss_not_an_error_test() {
  let workflow = {
    use hit <- system.then(compile_cache.fetch(test_cache(), test_key()))
    system.Done(hit)
  }
  let assert #(sandbox.Returned(hit), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.equal(Error(Nil), hit)
}

pub fn a_corrupt_entry_is_a_miss_test() {
  // The frame's checksum does not match the payload: the bytes are never
  // handed over.
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(
      compile_cache.path_for(test_cache(), test_key()),
      "deadbeef\nlet x = 3",
    )
  let workflow = {
    use hit <- system.then(compile_cache.fetch(test_cache(), test_key()))
    system.Done(hit)
  }
  let assert #(sandbox.Returned(hit), _) = sandbox.run(workflow, sandbox)
  should.equal(Error(Nil), hit)
}

pub fn a_corrupt_entry_is_overwritten_by_the_next_store_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(
      compile_cache.path_for(test_cache(), test_key()),
      "deadbeef\nlet x = 3",
    )
  let workflow = {
    use stored <- system.then(compile_cache.store(
      test_cache(),
      test_key(),
      "let x = 3",
    ))
    use hit <- system.then(compile_cache.fetch(test_cache(), test_key()))
    system.Done(#(stored, hit))
  }
  let assert #(sandbox.Returned(#(stored, hit)), _) =
    sandbox.run(workflow, sandbox)
  let assert Ok(Nil) = stored
  should.equal(Ok("let x = 3"), hit)
}

pub fn every_key_component_separates_entries_test() {
  let base = test_key()
  let base_cid = v1.to_string(compile_cache.key_cid(base))
  let differs = fn(key: compile_cache.Key) {
    v1.to_string(compile_cache.key_cid(key)) != base_cid
  }
  should.be_true(differs(compile_cache.Key(..base, compiler: "2")))
  should.be_true(differs(compile_cache.Key(..base, target: "erlang")))
  should.be_true(differs(compile_cache.Key(..base, backend: "basic-2")))
  should.be_true(differs(compile_cache.Key(..base, foreign: "f/x/y/z/1")))
  should.be_true(differs(
    compile_cache.Key(..base, contract: Some(dag_json.vacant_cid)),
  ))
}
