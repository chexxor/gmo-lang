//// What the CLI still does with a class name today.
////
//// `guides/internals/class_dictionaries.md` claims that a program writing a class name where
//// a dictionary belongs fails in `check`, `eval` and `run` exactly as it always
//// did, and that only the new `elaborate` command turns that name into a selection.
//// These tests keep those claims true; `eyg elaborate` is pinned in
//// `test/eyg/cli/elaborate_test.gleam`.

import eyg/cli/add
import eyg/cli/check
import eyg/cli/elaborate
import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/pack
import eyg/cli/report
import eyg/cli/run
import gleam/list
import gleam/option.{Some}
import gleam/string
import loam/os
import loam/sandbox
import loam/sandbox/fs
import multiformats/cid/v1
import touch_grass/source

const call_with_hole: String =
  "let sum_pair = (d, x, y) -> { d.append(x, y) }\nsum_pair(monoid, 1, 2)"

const monoid_table: String =
  "[{\"label\": \"monoid\", \"parameter\": 1, \"tail\": 2, \"fields\": ["
  <> "[\"empty\", [\"var\", 1]],"
  <> "[\"append\", [\"fun\", [\"var\", 1], \"empty\", [\"fun\", [\"var\", 1], \"empty\", [\"var\", 1]]]]"
  <> "]}]"

/// A class-using module with its instance in scope: the 0.2 probe's publisher
/// module, elaborated to `sum_pair(monoid_int, 1, 2)` whose value is 1.
const class_module: String =
  "let sum_pair = (d, x, y) -> { d.append(x, y) }\n"
  <> "let monoid_int = {empty: 0, append: (a, b) -> { a }}\n"
  <> "sum_pair(monoid, 1, 2)"

/// The same closed program as one that prints: without a table the class name
/// is an undefined variable, with one the selection resolves and the run prints
/// 1.
const closed_hole_program: String =
  "let sum_pair = (d, x, y) -> { d.append(x, y) }\n"
  <> "let monoid_int = {empty: 0, append: (a, b) -> { a }}\n"
  <> "perform StandardOut(!int_to_string(sum_pair(monoid, 1, 2)))"

fn h10_config() -> config.Config {
  config.Config(
    client: helpers.config.client,
    dirs: os.Directories(
      config_dir: "/home/test",
      cache_dir: "/home/test",
      data_dir: "/home/test",
    ),
    styled: False,
    opt_in: config.off,
  )
}

/// Pack one entry with the class table - the 0.2 probe's publisher side, after
/// C3: the bundle carries the resolved selection, not the hole.
fn pack_with_classes(
  entry: String,
  out: String,
  sandbox: sandbox.Sandbox(a),
) -> #(BitArray, v1.Cid, sandbox.Sandbox(a)) {
  let config =
    config.with_classes(h10_config(), Some(source.Code(monoid_table)))
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    pack.execute(source.File(entry), out, config)
    |> sandbox.run(sandbox)
  let assert [root_text, ..] = sandbox.stdout
  let assert Ok(#(root, <<>>)) = v1.from_string(root_text)
  let assert Ok(bundle) = fs.read_bits(sandbox.file_system, out)
  #(bundle, root, sandbox)
}

fn run_with_classes(
  input: source.Input,
  sandbox: sandbox.Sandbox(a),
) -> #(sandbox.Outcome(Result(Int, String)), sandbox.Sandbox(a)) {
  let config =
    config.with_classes(h10_config(), Some(source.Code(monoid_table)))
  run.execute(input, config, report.Text) |> sandbox.run(sandbox)
}

pub fn check_still_reports_a_class_name_as_an_undefined_variable_test() {
  let assert #(sandbox.Returned(output), sandbox) =
    check.execute(
      source.Code(call_with_hole),
      helpers.config,
      report.Text,
      False,
    )
    |> sandbox.run(sandbox.sandbox())
  assert Ok(1) == output
  let assert [message] = sandbox.stderr
  assert string.contains(message, "missing variable 'monoid'")
}

pub fn eval_still_reports_a_class_name_as_an_undefined_variable_test() {
  let assert #(sandbox.Returned(output), sandbox) =
    eval.execute(source.Code(call_with_hole), helpers.config, report.Text)
    |> sandbox.run(sandbox.sandbox())
  assert Ok(1) == output
  let assert [message] = sandbox.stderr
  assert string.contains(message, "variable undefined: monoid")
}

pub fn run_still_reports_a_class_name_as_an_undefined_variable_test() {
  let assert #(sandbox.Returned(output), sandbox) =
    run.execute(source.Code(call_with_hole), helpers.config, report.Text)
    |> sandbox.run(sandbox.sandbox())
  assert Ok(1) == output
  let assert [message] = sandbox.stderr
  assert string.contains(message, "variable undefined: monoid")
}

/// The one command that reads the class name as a hole is `elaborate`, and it only
/// does so for a class the caller declared.
pub fn only_elaborate_reads_a_class_name_as_a_hole_test() {
  let assert #(sandbox.Returned(output), sandbox) =
    elaborate.execute(
      source.Code(call_with_hole),
      source.Code(monoid_table),
      helpers.config,
    )
    |> sandbox.run(sandbox.sandbox())
  assert Error("") == output
  let assert [report] = list.reverse(sandbox.stdout)
  // a hole with no instance in scope, not an undefined variable
  assert string.contains(report, "missing dictionary 'monoid_int'")
}

// ---------------------------------------------------------------------------
// H10 - the --classes pipeline resolves module references
// ---------------------------------------------------------------------------

/// The 0.2(ii) probe's with-table case, pinned: a consumer that imports a
/// landed package elaborates and runs under `--classes`. Before H10 the pass
/// type-checked the program before reference resolution and reported `missing
/// reference @mod` for an import that exists; the reference table now carries
/// every reference the program writes, resolved through the lookup ladder, and
/// the run prints the module's value.
pub fn run_under_classes_resolves_a_package_import_test() {
  // Alice packs the class-using module with the table (the C3 path): the
  // bundle carries the resolved selection.
  let alice =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/alice")
    |> sandbox.with_files([#("/home/alice/mod.eyg", class_module)])
  let #(bundle, _cid, _alice) =
    pack_with_classes("mod.eyg", "/out/mod.eygpkg", alice)

  // Bob lands it and his app imports it by name.
  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/mod.eygpkg", bundle)
    |> sandbox.with_files([
      #(
        "/home/bob/app/main.eyg",
        "let value = @mod\nperform StandardOut(!int_to_string(value))\n",
      ),
    ])
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/mod.eygpkg", Some("mod"), h10_config())
    |> sandbox.run(bob)

  let assert #(sandbox.Returned(Ok(0)), bob) =
    run_with_classes(source.File("app/main.eyg"), bob)
  // The run prints the module's value...
  assert list.any(bob.stdout, fn(line) { line == "1" })
  // ...and the pass no longer reports the import missing.
  assert False
    == list.any(bob.stdout, fn(line) {
      string.contains(line, "missing reference")
    })
}

/// A consumer importing a plain module elaborates and runs under `--classes`
/// for a relative import too: the reference table resolves `./plainmod.eyg`
/// through the file system the same way `eyg check` does, and the run prints
/// the dependency's value.
pub fn run_under_classes_resolves_a_relative_import_test() {
  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_files([
      #("/home/bob/app/plainmod.eyg", "42\n"),
      #(
        "/home/bob/app/main.eyg",
        "let value = import \"./plainmod.eyg\"\n"
          <> "perform StandardOut(!int_to_string(value))\n",
      ),
    ])
  let assert #(sandbox.Returned(Ok(0)), bob) =
    run_with_classes(source.File("app/main.eyg"), bob)
  assert list.any(bob.stdout, fn(line) { line == "42" })
  assert False
    == list.any(bob.stdout, fn(line) {
      string.contains(line, "missing reference")
    })
}

/// Closed programs behave exactly as today under `--classes`: the same program
/// without the table fails at the class name, and with the table the selection
/// resolves and the run prints the same value the closed elaboration always
/// chose. H10 changes what the pass does with imports, not what it does with a
/// program that has none.
pub fn closed_programs_behave_exactly_as_today_under_classes_test() {
  let closed = sandbox.sandbox() |> sandbox.with_cwd("/home/bob")
  // Without the table: the class name is an undefined variable, as always.
  let assert #(sandbox.Returned(Ok(1)), closed) =
    run.execute(source.Code(closed_hole_program), h10_config(), report.Text)
    |> sandbox.run(closed)
  assert list.any(closed.stderr, fn(line) {
    string.contains(line, "variable undefined: monoid")
  })
  // With the table: the selection resolves, and the run prints 1.
  let assert #(sandbox.Returned(Ok(0)), closed) =
    run_with_classes(source.Code(closed_hole_program), closed)
  assert list.any(closed.stdout, fn(line) { line == "1" })
}
