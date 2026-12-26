//// Transformer macros, end to end (Tier 1,
//// `notes/transformer-macros-plan.md` §2, §3, §5 M2).
////
//// A transformer is a top-level `let` whose value is a
//// `{transformer: ..., effects: []}` record holding a
//// lambda over syntax-as-data encodings — one encoding
//// per invocation argument. These tests run programs
//// through `eval.execute` / `run.execute` with `--macros`
//// and pin the M2 exit criteria: non-binding `add` /
//// `merge`, `bind` / `mark` and binder-introduction
//// rejections, body checking, lazy context building,
//// effects gating, returned-tree reference policy, and
//// fuel. The guide's first fence is covered separately
//// by `macros_guide_test.gleam`.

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

/// The `add` transformer: integer arguments insert
/// `add_int`, string arguments insert `add_string`,
/// anything else is an `Error` telling the user to write
/// the dictionary explicitly.
const add_transformer: String =
  "let add = {transformer: (a, b) -> {\n"
  <> "  match !equal(a.tag, \"int\") {\n"
  <> "    True(_) -> {\n"
  <> "      match !equal(b.tag, \"int\") {\n"
  <> "        True(_) -> { Ok({tag: \"apply\", func: {tag: \"apply\", func: {tag: \"apply\", func: {tag: \"var\", name: \"add\"}, arg: {tag: \"var\", name: \"add_int\"}}, arg: a}, arg: b}) }\n"
  <> "        | (other) -> { Error(\"add expects two integers or two strings\") }\n"
  <> "      }\n"
  <> "    }\n"
  <> "    | (other) -> {\n"
  <> "      match !equal(a.tag, \"str\") {\n"
  <> "        True(_) -> {\n"
  <> "          match !equal(b.tag, \"str\") {\n"
  <> "            True(_) -> { Ok({tag: \"apply\", func: {tag: \"apply\", func: {tag: \"apply\", func: {tag: \"var\", name: \"add\"}, arg: {tag: \"var\", name: \"add_string\"}}, arg: a}, arg: b}) }\n"
  <> "            | (other) -> { Error(\"add expects two integers or two strings\") }\n"
  <> "          }\n"
  <> "        }\n"
  <> "        | (other) -> { Error(\"add expects two integers or two strings\") }\n"
  <> "      }\n"
  <> "    }\n"
  <> "  }\n"
  <> "}, effects: []}\n"

const add_core: String =
  "let add_int = {op: (x, y) -> { !int_add(x, y) }}\n"
  <> "let add_string = {op: (x, y) -> { !string_append(x, y) }}\n"
  <> "let add = (d, x, y) -> { d.op(x, y) }\n"

pub fn add_integers_expand_to_the_dictionary_test() {
  let assert #(sandbox.Returned(Ok(0)), run) =
    eval_macros(add_transformer <> add_core <> "add(1, 2)")
  let assert [printed] = run.stdout
  assert printed == "3"
}

pub fn add_strings_expand_to_the_dictionary_test() {
  let assert #(sandbox.Returned(Ok(0)), run) =
    eval_macros(add_transformer <> add_core <> "add(\"a\", \"b\")")
  let assert [printed] = run.stdout
  assert printed == "\"ab\""
}

pub fn add_non_literal_arguments_are_an_expansion_error_test() {
  let assert #(sandbox.Returned(Error("")), run) =
    eval_macros(add_transformer <> add_core <> "let x = 1\nadd(x, 2)")
  let assert [report] = run.stdout
  assert string.contains(
    report,
    "transformer `add`: add expects two integers or two strings",
  )
}

pub fn merge_renames_the_head_test() {
  let program =
    "let merge = {transformer: (a, b) -> { Ok({tag: \"apply\", func: {tag: \"apply\", func: {tag: \"var\", name: \"merge_records\"}, arg: a}, arg: b}) }, effects: []}\n"
    <> "let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }\n"
    <> "merge({x: 1, y: 2, z: 3}, {x: 10, y: 20, z: 30})"
  let assert #(sandbox.Returned(Ok(0)), run) = eval_macros(program)
  let assert [printed] = run.stdout
  assert printed == "{x: 10, y: 20, z: 30}"
}

pub fn a_transformer_after_an_ordinary_let_is_collected_test() {
  // Regression: collection must walk past non-transformer
  // lets, or a transformer defined after any ordinary
  // binding is never seen.
  let program =
    "let one = 1\n"
    <> "let merge = {transformer: (a, b) -> { Ok({tag: \"apply\", func: {tag: \"apply\", func: {tag: \"var\", name: \"merge_records\"}, arg: a}, arg: b}) }, effects: []}\n"
    <> "let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }\n"
    <> "merge({x: 1, y: 2, z: 3}, {x: 10, y: 20, z: 30})"
  let assert #(sandbox.Returned(Ok(0)), run) = eval_macros(program)
  let assert [printed] = run.stdout
  assert printed == "{x: 10, y: 20, z: 30}"
}

pub fn a_bind_binder_is_rejected_test() {
  let program =
    "let t = {transformer: (a) -> { Ok({tag: \"lambda\", binder: {bind: \"x\"}, body: a}) }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t`")
  assert string.contains(report, "`{bind: …}` binder is a Tier 2 spelling")
}

pub fn a_mark_reference_is_rejected_test() {
  let program =
    "let t = {transformer: (a) -> { Ok({tag: \"var\", name: \"x\", mark: \"s1\"}) }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t`")
  assert string.contains(report, "a `mark` reference is a Tier 2 spelling")
}

pub fn an_introduced_binder_is_rejected_test() {
  let program =
    "let t = {transformer: (a) -> { Ok({tag: \"lambda\", binder: {name: \"fresh_x\"}, body: {tag: \"var\", name: \"fresh_x\"}}) }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t`")
  assert string.contains(report, "returned binder `fresh_x` is introduced")
}

pub fn an_error_return_is_an_expansion_failure_test() {
  let program =
    "let t = {transformer: (a) -> { Error(\"nope\") }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t`: nope")
}

pub fn an_invalid_syntax_return_is_an_expansion_failure_test() {
  let program =
    "let t = {transformer: (a) -> { Ok({tag: \"wat\"}) }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t`")
}

pub fn a_helper_defined_below_the_transformer_does_not_check_test() {
  let program =
    "let t = {transformer: (a) -> { helper(a) }, effects: []}\nlet helper = (x) -> { x }\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t` does not check")
}

pub fn a_top_level_let_with_an_invocation_is_expanded_before_evaluation_test() {
  let program =
    add_transformer
    <> "let add_int = {op: (x, y) -> { !int_add(x, y) }}\n"
    <> "let add = (d, x, y) -> { d.op(x, y) }\n"
    <> "let helper = add(1, 2)\n"
    <> "let main_t = {transformer: (a) -> { Ok({tag: \"int\", value: helper}) }, effects: []}\n"
    <> "main_t(0)"
  let assert #(sandbox.Returned(Ok(0)), run) = eval_macros(program)
  let assert [printed] = run.stdout
  assert printed == "3"
}

pub fn a_transformer_defined_below_an_invocation_is_a_named_failure_test() {
  let program =
    "let helper = other(1)\n"
    <> "let other = {transformer: (a) -> { Ok(a) }, effects: []}\n"
    <> "let main_t = {transformer: (a) -> { Ok({tag: \"int\", value: helper}) }, effects: []}\n"
    <> "main_t(0)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(
    report,
    "transformer `other` is defined below this invocation",
  )
}

pub fn an_effectful_ordinary_let_is_untouched_by_context_building_test() {
  let program =
    "let unused = perform StandardOut(\"unused\")\n"
    <> add_transformer
    <> add_core
    <> "add(1, 2)"
  let assert #(sandbox.Returned(Ok(0)), run) = run_macros(program)
  // `run` prints effects only, not the final value: the
  // effect reached the sandbox at program time, not during
  // context building (which would have failed expansion).
  assert run.stdout == ["unused"]
}

pub fn a_perform_in_a_transformer_body_is_rejected_statically_test() {
  let program =
    "let t = {transformer: (a) -> { perform StandardOut(\"boom\") }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t` body performs an effect")
}

pub fn a_perform_in_a_called_helper_is_denied_dynamically_test() {
  let program =
    "let helper = (x) -> { perform StandardOut(\"boom\") }\n"
    <> "let t = {transformer: (a) -> { helper(a) }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t` failed")
  assert string.contains(report, "unhandled effect StandardOut")
}

pub fn a_returned_perform_flows_into_the_normal_pipeline_test() {
  let program =
    "let t = {transformer: (a) -> { Ok({tag: \"apply\", func: {tag: \"perform\", label: \"StandardOut\"}, arg: {tag: \"str\", value: \"hi\"}}) }, effects: []}\nt(0)"
  let assert #(sandbox.Returned(Ok(0)), run) = run_macros(program)
  assert string.contains(string.join(run.stdout, "\n"), "hi")
}

pub fn a_returned_unpinned_reference_is_refused_test() {
  let program =
    "let t = {transformer: (a) -> { Ok({tag: \"reference\", text: \"@somepkg\"}) }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t`")
  assert string.contains(report, "returned reference `@somepkg`")
}

pub fn a_returned_unbound_var_is_an_inference_error_test() {
  let program =
    "let t = {transformer: (a) -> { Ok({tag: \"var\", name: \"nonexistent\"}) }, effects: []}\nt(1)"
  let assert #(sandbox.Returned(Ok(1)), run) = eval_macros(program)
  assert string.contains(
    string.join(run.stderr, "\n"),
    "variable undefined: nonexistent",
  )
}

pub fn a_value_binder_shadows_the_transformer_test() {
  let program =
    add_transformer
    <> "let apply = (add) -> { add(1, 2) }\napply((x, y) -> { !int_add(x, y) })"
  let assert #(sandbox.Returned(Ok(0)), run) = eval_macros(program)
  let assert [printed] = run.stdout
  assert printed == "3"
}

pub fn flag_off_strips_transformers_test() {
  let assert #(sandbox.Returned(Ok(0)), run) =
    eval.execute(
      source.Code(add_transformer <> add_core <> "add(1, 2)"),
      helpers.config,
      report.Text,
    )
    |> sandbox.run(sandbox.sandbox())
  let assert [printed] = run.stdout
  assert printed != "3"
  assert string.contains(printed, "fn")
}

pub fn fuel_exhaustion_names_the_invocation_chain_test() {
  let program =
    "let loop = {transformer: (a) -> { Ok({tag: \"apply\", func: {tag: \"var\", name: \"loop\"}, arg: a}) }, effects: []}\nloop(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "macro expansion fuel exhausted (32)")
  assert string.contains(report, "loop -> loop")
}

pub fn a_non_empty_effects_declaration_is_rejected_test() {
  let program = "let t = {transformer: (a) -> { Ok(a) }, effects: [1]}\nt(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `t` declares effects")
}
