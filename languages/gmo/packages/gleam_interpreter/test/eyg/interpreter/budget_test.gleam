import eyg/interpreter/break
import eyg/interpreter/expression as r
import eyg/interpreter/simple_debug
import eyg/interpreter/value as v
import eyg/ir/tree as ir
import gleam/option.{None}
import gleeunit/should

// `let loop = !fix((self) -> (x) -> !self(x))` applied to 0: diverges.
// Bounded entry points must stop it with StepBudgetExhausted instead.
fn divergent() {
  let loop =
    ir.apply(
      ir.builtin("fix"),
      ir.lambda(
        "self",
        ir.lambda("x", ir.apply(ir.variable("self"), ir.variable("x"))),
      ),
    )
  ir.apply(loop, ir.integer(0))
}

pub fn finite_program_within_budget_test() {
  let source =
    ir.apply(ir.apply(ir.builtin("int_add"), ir.integer(2)), ir.integer(3))
  r.execute_with_budget(source, [], 100) |> should.equal(Ok(v.Integer(5)))
}

pub fn zero_budget_exhausts_test() {
  let assert Error(#(reason, _, _, _)) =
    r.execute_with_budget(ir.integer(42), [], 0)
  reason |> should.equal(break.StepBudgetExhausted(limit: 0))
}

pub fn divergent_program_exhausts_test() {
  let assert Error(#(reason, _, _, _)) =
    r.execute_with_budget(divergent(), [], 100)
  reason |> should.equal(break.StepBudgetExhausted(limit: 100))
}

pub fn call_with_budget_test() {
  let assert Ok(f) = r.execute(ir.lambda("x", ir.variable("x")), [])
  r.call_with_budget(f, [#(v.Integer(7), Nil)], 100, Nil)
  |> should.equal(Ok(v.Integer(7)))
}

pub fn call_with_zero_budget_exhausts_test() {
  let assert Ok(f) = r.execute(ir.lambda("x", ir.variable("x")), [])
  let assert Error(#(reason, _, _, _)) =
    r.call_with_budget(f, [#(v.Integer(7), Nil)], 0, Nil)
  reason |> should.equal(break.StepBudgetExhausted(limit: 0))
}

pub fn step_budget_exhausted_report_test() {
  let reason = break.StepBudgetExhausted(limit: 32)
  simple_debug.describe(reason)
  |> should.equal("step budget exhausted: limit 32")
  simple_debug.hint(reason)
  |> should.equal("run with a larger step budget, or simplify the program")
  simple_debug.cause(reason) |> should.equal(None)
}
