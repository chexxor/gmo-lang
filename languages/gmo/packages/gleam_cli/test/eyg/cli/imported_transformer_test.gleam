//// Imported transformers (Tier 1, `notes/transformer-macros-plan.md`
//// §3.2, §5 M4): a CID-pinned transformer in the local store expands
//// offline under the step budget; an unpinned `@package:version`
//// import is refused without a fetch; an imported transformer may
//// use the helpers its home module defined above it (M1 of
//// `docs/world/proposed/macros-via-packets.md`), but not ones
//// defined below it.
////
//// The default sandbox refuses every network fetch, so these
//// fixtures ARE the offline machine: a green test cannot have
//// touched the hub.

import eyg/cli/eval
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/report
import eyg/ir/dag_json
import gleam/list
import gleam/string
import loam/os
import loam/sandbox
import loam/store
import loam/system
import multiformats/cid/v1
import ogre/origin
import touch_grass/source

const now = 1_734_336_000_000

fn dirs() -> os.Directories {
  os.Directories(
    config_dir: "/project/.eyg/config",
    cache_dir: "/project/.eyg/cache",
    data_dir: "/project/.eyg/data",
  )
}

fn macros_config() -> config.Config {
  config.with_macros(
    config.Config(
      client: client.Client(origin: origin.https("hub.test"), mirrors: []),
      dirs: dirs(),
      styled: False,
      opt_in: config.off,
    ),
    True,
  )
}

/// The bytes a module written as this source hashes to, and the CID
/// they hash to — the same path `eyg add` lands, so the store's
/// verification runs on the real bytes.
fn module_block(code: String) -> #(BitArray, v1.Cid) {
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

fn project_with(blocks: List(#(v1.Cid, BitArray))) -> sandbox.Sandbox(Nil) {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
  list.fold(blocks, sandbox, fn(sb, pair) {
    sandbox.with_file_bits(
      sb,
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(pair.0),
      pair.1,
    )
  })
}

fn eval_in(sb: sandbox.Sandbox(Nil), program: String) {
  eval.execute(source.Code(program), macros_config(), report.Text)
  |> sandbox.run(sb)
}

fn plain_config() -> config.Config {
  config.Config(
    client: client.Client(origin: origin.https("hub.test"), mirrors: []),
    dirs: dirs(),
    styled: False,
    opt_in: config.off,
  )
}

fn eval_in_plain(sb: sandbox.Sandbox(Nil), program: String) {
  eval.execute(source.Code(program), plain_config(), report.Text)
  |> sandbox.run(sb)
}

const merge_home: String =
  "let merge = {transformer: (a, b) -> { Ok(Apply({func: Apply({func: Var(\"merge_records\"), arg: a}), arg: b})) }, effects: []}\n1"

pub fn an_imported_transformer_expands_offline_from_the_store_test() {
  let #(bytes, cid) = module_block(merge_home)
  let program =
    "let merge = #"
    <> v1.to_string(cid)
    <> "\nlet merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }\n"
    <> "merge({x: 1, y: 2, z: 3}, {x: 10, y: 20, z: 30})"
  let assert #(sandbox.Returned(Ok(0)), run) =
    eval_in(project_with([#(cid, bytes)]), program)
  let assert [printed] = run.stdout
  assert printed == "{x: 10, y: 20, z: 30}"
}

pub fn an_imported_transformer_without_the_macros_flag_names_the_flag_test() {
  // Without --macros the import evaluates to `{}` and the
  // call fails with `function expected got: {}`; the flag-off
  // check names the flag instead (M2).
  let #(bytes, cid) = module_block(merge_home)
  let program =
    "let merge = #" <> v1.to_string(cid) <> "\nmerge({x: 1}, {x: 2})"
  let assert #(sandbox.Returned(Error("")), run) =
    eval_in_plain(project_with([#(cid, bytes)]), program)
  let assert [report] = run.stdout
  assert string.contains(report, "--macros")
}

pub fn a_local_transformer_without_the_macros_flag_names_the_flag_test() {
  let program =
    "let merge = {transformer: (a, b) -> { Ok(Int(1)) }, effects: []}\nmerge(1, 2)"
  let assert #(sandbox.Returned(Error("")), run) =
    eval_in_plain(sandbox.sandbox() |> sandbox.with_cwd("/project"), program)
  let assert [report] = run.stdout
  assert string.contains(report, "--macros")
}

pub fn a_transformer_definition_never_called_runs_without_the_macros_flag_test() {
  // Flag-off keeps its old behaviour for definitions the
  // program never calls: the stripped tree runs as before.
  let program =
    "let merge = {transformer: (a, b) -> { Ok(Int(1)) }, effects: []}\n7"
  let assert #(sandbox.Returned(Ok(0)), run) =
    eval_in_plain(sandbox.sandbox() |> sandbox.with_cwd("/project"), program)
  let assert [printed] = run.stdout
  assert printed == "7"
}

pub fn an_unpinned_import_is_refused_without_fetching_test() {
  // No lockfile, no store block: the import must be refused by
  // name before any fetch (the sandbox would refuse one anyway).
  let program =
    "let merge = @somepkg:1\n"
    <> "let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }\n"
    <> "merge({x: 1, y: 2, z: 3}, {x: 10, y: 20, z: 30})"
  let assert #(sandbox.Returned(Error("")), run) =
    eval_in(sandbox.sandbox() |> sandbox.with_cwd("/project"), program)
  let assert [report] = run.stdout
  assert string.contains(report, "macro import merge is not pinned")
}

pub fn an_imported_transformer_using_a_home_helper_expands_test() {
  // The home module defines `helper` above its transformer; the
  // helper travels with the transformer (M1) and is in scope
  // for checking and evaluation.
  let home =
    "let helper = (x) -> { !int_add(x, 1) }\n"
    <> "let merge = {transformer: (a, b) -> { Ok(Int(helper(1))) }, effects: []}\n1"
  let #(bytes, cid) = module_block(home)
  let program = "let merge = #" <> v1.to_string(cid) <> "\nmerge(1, 2)"
  let assert #(sandbox.Returned(Ok(0)), run) =
    eval_in(project_with([#(cid, bytes)]), program)
  let assert [printed] = run.stdout
  assert printed == "2"
}

pub fn an_imported_transformer_using_a_later_helper_fails_by_name_test() {
  // Helpers are in scope only above their transformer, in the
  // home module's source order: a helper defined below it is
  // not preceding, so the body does not check.
  let home =
    "let merge = {transformer: (a, b) -> { Ok(Int(helper(1))) }, effects: []}\n"
    <> "let helper = (x) -> { !int_add(x, 1) }\n1"
  let #(bytes, cid) = module_block(home)
  let program = "let merge = #" <> v1.to_string(cid) <> "\nmerge(1, 2)"
  let assert #(sandbox.Returned(Error("")), run) =
    eval_in(project_with([#(cid, bytes)]), program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `merge` does not check")
}

pub fn an_imported_transformer_over_the_step_budget_fails_test() {
  // A pure computation deeper than the 10_000-step budget: the
  // imported transformer is evaluated under `step_budget`, so
  // the expansion fails by name instead of running the chain.
  let chain =
    string.repeat("!int_add(1, ", 3000) <> "1" <> string.repeat(")", 3000)
  let home =
    "let chainy = {transformer: (a) -> { let n = "
    <> chain
    <> "\nOk(Int(n)) }, effects: []}\n1"
  let #(bytes, cid) = module_block(home)
  let program = "let chainy = #" <> v1.to_string(cid) <> "\nchainy(0)"
  let assert #(sandbox.Returned(Error("")), run) =
    eval_in(project_with([#(cid, bytes)]), program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `chainy`")
  assert string.contains(report, "budget")
}
