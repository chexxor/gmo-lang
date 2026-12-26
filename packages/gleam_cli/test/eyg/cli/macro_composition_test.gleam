//// Macro composition: macros calling macros, and
//// self-recursive macros. Expansion re-walks returned
//// trees, so a transformer may return a call to another
//// transformer — or to itself. One per-program fuel
//// budget of 32 bounds the total number of expansions;
//// a separate 10,000-step budget bounds each transformer
//// body's evaluation. The two bounds fail with different
//// messages, and the fuel message names the invocation
//// chain.

import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/report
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

fn printed_ok(program: String) -> String {
  let assert #(sandbox.Returned(Ok(0)), run) = eval_macros(program)
  let assert [printed] = run.stdout
  printed
}

pub fn a_transformer_may_return_a_call_to_another_transformer_test() {
  let program =
    "let inner = {transformer: (a) -> { Ok(Int(42)) }, effects: []}\n"
    <> "let outer = {transformer: (a) -> { Ok(Apply({func: Var(\"inner\"), arg: a})) }, effects: []}\n"
    <> "outer(1)"
  assert printed_ok(program) == "42"
}

pub fn direct_self_recursion_terminates_by_decreasing_an_argument_test() {
  let program =
    "let down = {transformer: (a) -> { match a {\n"
    <> "  Int(n) -> { match !int_compare(n, 0) {\n"
    <> "    Eq(_) -> { Ok(Int(0)) }\n"
    <> "    | (_) -> { Ok(Apply({func: Var(\"down\"), arg: Int(!int_subtract(n, 1))})) }\n"
    <> "  } }\n"
    <> "  | (other) -> { Error(\"integer expected\") }\n"
    <> "} }, effects: []}\n"
    <> "down(3)"
  assert printed_ok(program) == "0"
}

pub fn mutual_recursion_terminates_by_decreasing_an_argument_test() {
  let program =
    "let pong = {transformer: (a) -> { match a {\n"
    <> "  Int(n) -> { match !int_compare(n, 0) {\n"
    <> "    Eq(_) -> { Ok(Int(0)) }\n"
    <> "    | (_) -> { Ok(Apply({func: Var(\"ping\"), arg: Int(!int_subtract(n, 1))})) }\n"
    <> "  } }\n"
    <> "  | (other) -> { Error(\"integer expected\") }\n"
    <> "} }, effects: []}\n"
    <> "let ping = {transformer: (a) -> { Ok(Apply({func: Var(\"pong\"), arg: a})) }, effects: []}\n"
    <> "ping(2)"
  assert printed_ok(program) == "0"
}

pub fn non_terminating_mutual_recursion_exhausts_fuel_naming_the_chain_test() {
  let program =
    "let ping = {transformer: (a) -> { Ok(Apply({func: Var(\"pong\"), arg: a})) }, effects: []}\n"
    <> "let pong = {transformer: (a) -> { Ok(Apply({func: Var(\"ping\"), arg: a})) }, effects: []}\n"
    <> "ping(1)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "macro expansion fuel exhausted (32)")
  assert string.contains(report, "ping -> pong -> ping")
}

pub fn a_transformer_body_over_the_step_budget_fails_with_the_budget_message_test() {
  // One invocation, one expensive body evaluation: the
  // 10,000-step budget, not fuel, is what fires.
  let chain =
    string.repeat("!int_add(1, ", 3000) <> "1" <> string.repeat(")", 3000)
  let program =
    "let chainy = {transformer: (a) -> { let n = "
    <> chain
    <> "\nOk(Int(n)) }, effects: []}\nchainy(0)"
  let assert #(sandbox.Returned(Error("")), run) = eval_macros(program)
  let assert [report] = run.stdout
  assert string.contains(report, "transformer `chainy`")
  assert string.contains(report, "budget")
}
