//// The lockfile wiring of the run/check/eval/script paths (M1.75): the
//// `eyg.lock` beside the entry source rides into `execute.State`, and the
//// lock tier resolves a pinned name through the pinned CID - records and
//// the hub only after. The sandbox gives the causal chain: with the network
//// refusing every fetch, a resolution can only have come from the lock's
//// CID through the store.

import eyg/cli/check
import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/report
import eyg/ir/dag_json
import gleam/dict
import gleam/option.{None}
import gleam/string
import loam/lock
import loam/sandbox
import loam/store
import loam/system
import multiformats/cid/v1
import touch_grass/source

// The module CID of `"hi from dep"`, computed with `eyg cid` on 2026-12-15 -
// the literal lock_test names. It stands for a record that points somewhere
// else: the lock must win over it, and its bytes are nowhere on disk.
const cid_other = "baguqeeraqjlqlvekqorbdg4ignhaymjeojwryijrw7jy2yrhtoidvbtejswa"

/// The bytes `eyg add` would land for a module written as this source, and
/// the CID those bytes hash to.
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

fn pin_json(name: String, cid: v1.Cid) -> String {
  let locked =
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
  lock.encode(locked) <> "\n"
}

/// The project the tests drive: `/project/main.eyg` references `@hello`, the
/// lockfile pins `hello`, and the store holds the module the pin names.
/// Extra files (a record, a broken lockfile) ride on top.
fn project(files: List(#(String, String))) -> sandbox.Sandbox(_) {
  let #(bytes, cid) = module_bytes("\"Hello from the pin\"")
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_file_bits(
      "/project/eyg/blocks/" <> v1.to_string(cid),
      bytes,
    )
    |> sandbox.with_files([
      #("/project/main.eyg", "@hello"),
      #("/project/eyg.lock", pin_json("hello", cid)),
    ])
  sandbox.with_files(sandbox, files)
}

pub fn eval_resolves_a_pinned_name_from_the_store_test() {
  let sandbox = project([])
  let assert #(sandbox.Returned(result), sandbox) =
    eval.execute(source.File("./main.eyg"), helpers.config, report.Text)
    |> sandbox.run(sandbox)
  let assert Ok(0) = result
  // The module the pin names, evaluated: no record exists, and the network
  // refuses every fetch - the value can only have come through the lock.
  let assert [output] = sandbox.stdout
  assert string.trim_end(output) == "\"Hello from the pin\""
  assert [] == sandbox.stderr
}

pub fn the_lock_tier_wins_over_a_record_test() {
  // A record for `hello` pointing at a CID that is not on disk: if records
  // were consulted first, the lookup would miss the store and fail at the
  // refused hub. The lock tier sits above records - the pin wins.
  let record =
    "{\"name\": \"hello\", \"module\": \""
    <> cid_other
    <> "\", \"trust\": \"unkeyed\", \"added_at\": 0}"
  let sandbox =
    project([
      #("/project/eyg/records/hello.json", record),
    ])
  let assert #(sandbox.Returned(result), sandbox) =
    eval.execute(source.File("./main.eyg"), helpers.config, report.Text)
    |> sandbox.run(sandbox)
  let assert Ok(0) = result
  let assert [output] = sandbox.stdout
  assert string.trim_end(output) == "\"Hello from the pin\""
}

pub fn a_lockfile_that_is_not_a_lockfile_is_a_refusal_test() {
  // A typo must not silently drop pins: the broken lockfile is named, and
  // the check exits 1 without resolving anything.
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_files([
      #("/project/main.eyg", "@hello"),
      #("/project/eyg.lock", "not a lockfile at all"),
    ])
  let assert #(sandbox.Returned(result), _sandbox) =
    check.execute(source.File("./main.eyg"), helpers.config, report.Text)
    |> sandbox.run(sandbox)
  let assert Error(reason) = result
  assert string.contains(reason, "lockfile")
}
