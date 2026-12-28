//// Feature-interaction matrix for transformer macros, in
//// constructor form. Each test pins one row of
//// `notes/macro-feature-interaction-matrix.md`: the
//// transformer receives the IR constructor's Syntax shape
//// and may rebuild it, pass it through, or reject it.
//// Rows whose behaviour is already pinned elsewhere
//// (imports, unpinned references, shadowing, introduced
//// binders) cite those tests in the matrix note instead
//// of duplicating them here.

import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/report
import eyg/cli/run
import gleam/string
import loam/sandbox
import touch_grass/source

fn macros_config() -> config.Config {
  config.with_macros(helpers.config, True)
}

fn eval_macros(program: String) {
  eval.execute(source.Code(program), macros_config(), report.Text)
  |> sandbox.run(sandbox.sandbox())
}

fn run_macros(program: String) {
  run.execute(source.Code(program), macros_config(), report.Text)
  |> sandbox.run(sandbox.sandbox())
}

fn printed_ok(program: String) -> String {
  let assert #(sandbox.Returned(Ok(0)), run) = eval_macros(program)
  let assert [printed] = run.stdout
  printed
}

pub fn literals_dispatch_on_constructor_test() {
  let program =
    "let t = {transformer: (a) -> { match a {\n"
    <> "  Int(_) -> { Ok(Int(42)) }\n"
    <> "  Str(_) -> { Ok(Str(\"picked\")) }\n"
    <> "  Binary(_) -> { Ok(Str(\"binary picked\")) }\n"
    <> "  | (other) -> { Error(\"literal expected\") }\n"
    <> "} }, effects: []}\n"
    <> "t(1)"
  assert printed_ok(program) == "42"
  assert printed_ok(program |> string.replace("t(1)", "t(\"x\")"))
    == "\"picked\""
  assert printed_ok(program |> string.replace("t(1)", "t(b\"hi\")"))
    == "\"binary picked\""
}

pub fn variable_returned_by_a_transformer_test() {
  let program =
    "let answer = 7\n"
    <> "let t = {transformer: (a) -> { Ok(Var(\"answer\")) }, effects: []}\n"
    <> "t(0)"
  assert printed_ok(program) == "7"
}

pub fn let_returned_with_a_copied_binder_test() {
  // The binder `x` occurs in the invocation argument, so
  // reusing it in the returned Let passes the binder rule.
  let program =
    "let t = {transformer: (a) -> { Ok(Let({binder: {name: \"x\"}, value: Int(9), body: Var(\"x\")})) }, effects: []}\n"
    <> "t((x) -> { x })"
  assert printed_ok(program) == "9"
}

pub fn lambda_binder_is_carried_from_the_argument_test() {
  let program =
    "let t = {transformer: (a) -> { match a {\n"
    <> "  Lambda(p) -> { Ok(Apply({func: Lambda({binder: p.binder, body: Var(p.binder.name)}), arg: Int(3)})) }\n"
    <> "  | (other) -> { Error(\"lambda expected\") }\n"
    <> "} }, effects: []}\n"
    <> "t((x) -> { x })"
  assert printed_ok(program) == "3"
}

pub fn match_bodies_pass_through_expansion_test() {
  let program =
    "let id = {transformer: (a) -> { Ok(a) }, effects: []}\n"
    <> "id(match Ok(5) { Ok(n) -> { n } | (other) -> { 0 } })"
  assert printed_ok(program) == "5"
}

pub fn select_extend_and_overwrite_are_constructible_test() {
  let select =
    "let rec = {x: 1, y: 2}\n"
    <> "let t = {transformer: (a) -> { Ok(Apply({func: Select(\"x\"), arg: Var(\"rec\")})) }, effects: []}\nt(0)"
  assert printed_ok(select) == "1"
  let extend =
    "let t = {transformer: (a) -> { Ok(Apply({func: Apply({func: Extend(\"x\"), arg: Int(1)}), arg: Empty({})})) }, effects: []}\nt(0)"
  assert printed_ok(extend) == "{x: 1}"
  let overwrite =
    "let rec = {x: 1, y: 2}\n"
    <> "let t = {transformer: (a) -> { Ok(Apply({func: Apply({func: Overwrite(\"x\"), arg: Int(10)}), arg: Var(\"rec\")})) }, effects: []}\nt(0)"
  assert printed_ok(overwrite) == "{x: 10, y: 2}"
}

pub fn nested_apply_is_constructible_test() {
  let program =
    "let add2 = (x, y) -> { !int_add(x, y) }\n"
    <> "let t = {transformer: (a) -> { Ok(Apply({func: Apply({func: Var(\"add2\"), arg: Int(1)}), arg: Int(2)})) }, effects: []}\n"
    <> "t(0)"
  assert printed_ok(program) == "3"
}

pub fn builtin_is_constructible_test() {
  let program =
    "let t = {transformer: (a) -> { Ok(Apply({func: Apply({func: Builtin(\"int_add\"), arg: Int(1)}), arg: Int(2)})) }, effects: []}\nt(0)"
  assert printed_ok(program) == "3"
}

pub fn perform_and_handle_pass_through_expansion_test() {
  // Returned Perform flows into the normal pipeline.
  let perform =
    "let t = {transformer: (a) -> { Ok(Apply({func: Perform(\"StandardOut\"), arg: Str(\"hi\")})) }, effects: []}\nt(0)"
  let assert #(sandbox.Returned(Ok(0)), run) = run_macros(perform)
  assert string.contains(string.join(run.stdout, "\n"), "hi")
  // A `Handle` survives encode/decode: dispatching on
  // the head of a handle expression reaches Handle(_).
  // (The CLI runtime itself does not install Log handlers
  // — see ffi_test, which only checks handle programs —
  // so this pins the encoding, not a run.)
  let handle =
    "let t = {transformer: (a) -> { match a {\n"
    <> "  Apply(p) -> { match p.func {\n"
    <> "    Apply(q) -> { match q.func {\n"
    <> "      Handle(_) -> { Error(\"handle seen\") }\n"
    <> "      | (other) -> { Error(\"not handle\") }\n"
    <> "    } }\n"
    <> "    | (other) -> { Error(\"not handle\") }\n"
    <> "  } }\n"
    <> "  | (other) -> { Error(\"not apply\") }\n"
    <> "} }, effects: []}\n"
    <> "t(handle Log((line, resume) -> { resume(line) }, perform Log(\"hi\")))"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(handle)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t`: handle seen")
}

pub fn a_transformer_returned_handle_is_executed_test() {
  // The transformer returns a `Handle("Log")` applied to a
  // handler and to its first argument; the expanded tree then
  // runs through the normal interpreter, so `perform Log` is
  // handled by the handler and resumed with its value.
  // Root cause of the earlier `unhandled effect` failure: the
  // body of a handle is called as a function with `unit()`
  // (`state.deep`), so it must be a function — passing a bare
  // `perform` expression makes the interpreter call the
  // performed value, not the handler.
  let program =
    "let t = {transformer: (a, h) -> { Ok(Apply({func: Apply({func: Handle(\"Log\"), arg: h}), arg: a})) }, effects: []}\n"
    <> "t((_) -> { perform Log(\"hi\") }, (v, resume) -> { resume(v) })"
  assert printed_ok(program) == "\"hi\""
}

pub fn true_and_false_expand_around_transformers_test() {
  let program =
    "let id = {transformer: (a) -> { Ok(a) }, effects: []}\nid(True)"
  assert printed_ok(program) == "True"
}

pub fn a_relative_reference_return_is_refused_test() {
  let program =
    "let t = {transformer: (a) -> { Ok(Reference(\"./x.eyg\")) }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "returned reference `./x.eyg`")
}

pub fn dictionary_insertion_by_constructor_test() {
  // The class-dictionary row: dispatch on the constructor
  // picks the dictionary, exactly as in examples/macros.
  let program =
    "let add = {transformer: (a, b) -> { match a {\n"
    <> "  Int(_) -> { Ok(Apply({func: Apply({func: Apply({func: Var(\"add\"), arg: Var(\"add_int\")}), arg: a}), arg: b})) }\n"
    <> "  Str(_) -> { Ok(Apply({func: Apply({func: Apply({func: Var(\"add\"), arg: Var(\"add_string\")}), arg: a}), arg: b})) }\n"
    <> "  | (other) -> { Error(\"literal expected\") }\n"
    <> "} }, effects: []}\n"
    <> "let add_int = {op: (x, y) -> { !int_add(x, y) }}\n"
    <> "let add_string = {op: (x, y) -> { !string_append(x, y) }}\n"
    <> "let add = (d, x, y) -> { d.op(x, y) }\n"
    <> "add(\"a\", \"b\")"
  assert printed_ok(program) == "\"ab\""
}
