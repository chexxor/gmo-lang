import eyg/interpreter/break
import eyg/interpreter/builtin
import eyg/interpreter/state
import eyg/interpreter/value as v
import eyg/ir/tree as ir
import gleam/list

/// Resume the interpretation loop with a value from a previous break position.
/// This can be used to resume after any break but is normally used to implement
/// effects and reference lookup
pub fn resume(
  value: state.Value(m),
  env: state.Env(m),
  k: state.Stack(m),
) -> Result(state.Value(m), state.Debug(m)) {
  loop(state.step(state.V(value), env, k))
}

fn loop(next) {
  case next {
    state.Loop(c, e, k) -> loop(state.step(c, e, k))
    state.Break(result) -> result
  }
}

/// Like `loop`, but counts steps against a fuel budget. When the
/// fuel runs out before the machine breaks, the run fails with
/// `break.StepBudgetExhausted(limit)` stamped with the meta of the
/// control (or, for a bare value, the top stack frame) about to be
/// stepped, falling back to the entry point's `fallback` meta.
fn loop_budgeted(next, fuel, limit, fallback) {
  case next {
    state.Break(result) -> result
    state.Loop(c, e, k) ->
      case fuel <= 0 {
        True ->
          Error(#(
            break.StepBudgetExhausted(limit: limit),
            meta_of(c, k, fallback),
            e,
            k,
          ))
        False ->
          loop_budgeted(
            state.step(c, e, k),
            fuel - 1,
            limit,
            meta_of(c, k, fallback),
          )
      }
  }
}

fn meta_of(c, k, fallback) {
  case c {
    state.E(#(_, meta)) -> meta
    state.V(_) ->
      case k {
        state.Stack(_, meta, _) -> meta
        state.Empty -> fallback
      }
  }
}

/// Resume the interpretation loop with a value from a previous break
/// position, bounded by `limit` steps. `meta` stamps a possible
/// `StepBudgetExhausted` report when no control or stack frame carries
/// one. See `resume`.
pub fn resume_with_budget(
  value: state.Value(m),
  env: state.Env(m),
  k: state.Stack(m),
  limit: Int,
  meta: m,
) -> Result(state.Value(m), state.Debug(m)) {
  loop_budgeted(state.Loop(state.V(value), env, k), limit, limit, meta)
}

/// Execute an expression within a scope, bounded by `limit` steps.
/// See `execute`.
pub fn execute_with_budget(
  exp: ir.Node(t),
  scope: state.Scope(t),
  limit: Int,
) -> Result(state.Value(t), state.Debug(t)) {
  loop_budgeted(
    state.Loop(state.E(exp), builtin.default(scope), state.Empty),
    limit,
    limit,
    exp.1,
  )
}

/// Call an evaluated function with a list of args, bounded by `limit`
/// steps. `meta` stamps a possible `StepBudgetExhausted` report.
/// See `call`.
pub fn call_with_budget(
  f: state.Value(t),
  args: List(#(state.Value(t), t)),
  limit: Int,
  meta: t,
) -> Result(state.Value(t), state.Debug(t)) {
  let env = builtin.default([])
  let k =
    list.fold_right(args, state.Empty, fn(k, arg) {
      let #(value, arg_meta) = arg
      state.Stack(state.CallWith(value, env), arg_meta, k)
    })
  loop_budgeted(state.Loop(state.V(f), env, k), limit, limit, meta)
}

/// Execute an expression within a scope
pub fn execute(
  exp: ir.Node(t),
  scope: state.Scope(t),
) -> Result(state.Value(t), state.Debug(t)) {
  loop(state.step(state.E(exp), builtin.default(scope), state.Empty))
}

/// Call an evaluated function with a list of args
pub fn call(
  f: state.Value(t),
  args: List(#(state.Value(t), t)),
) -> Result(state.Value(t), state.Debug(t)) {
  // If f is a function, rather than builtin, it will be a closure with the environment captures
  let env = builtin.default([])

  let k =
    list.fold_right(args, state.Empty, fn(k, arg) {
      let #(value, meta) = arg
      state.Stack(state.CallWith(value, env), meta, k)
    })
  loop(state.step(state.V(f), env, k))
}

pub fn call_field(
  record: state.Value(t),
  field: String,
  meta: t,
  args: List(#(state.Value(t), t)),
) -> Result(state.Value(t), state.Debug(t)) {
  let select = v.Partial(v.Select(field), [])
  call(select, [#(record, meta), ..args])
}
