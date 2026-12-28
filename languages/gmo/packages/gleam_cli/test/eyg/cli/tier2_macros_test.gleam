//// Tier 2 binder-introducing transformers behind
//// `--macros --macros-tier2`: `{bind}` / `{fresh}` / `mark`
//// spellings, scope-stack hygiene, and deterministic
//// renaming. The same programs must fail expansion when
//// `--macros-tier2` is off.

import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/report
import loam/sandbox
import touch_grass/source

fn eval_tier2(program: String) {
  eval.execute(
    source.Code(program),
    config.with_macros_tier2(config.with_macros(helpers.config, True), True),
    report.Text,
  )
  |> sandbox.run(sandbox.sandbox())
}

fn eval_macros_only(program: String) {
  eval.execute(
    source.Code(program),
    config.with_macros(helpers.config, True),
    report.Text,
  )
  |> sandbox.run(sandbox.sandbox())
}

const introduce_tmp =
  "
let introduce_tmp = {transformer: (_) -> { Ok(Let({binder: {bind: \"tmp\"}, value: Int(1), body: Var({mark: \"tmp\", name: \"tmp\"})})) }, effects: []}
let tmp = 99
introduce_tmp(0)
"

pub fn introduced_binder_does_not_capture_user_tmp_test() {
  // The introduced `tmp` is renamed `tmp_1`, so the mark
  // resolves to it and the user's `tmp` (99) is untouched.
  let assert #(sandbox.Returned(Ok(0)), run) = eval_tier2(introduce_tmp)
  let assert [printed] = run.stdout
  assert printed == "1"
}

pub fn plain_reference_inside_bind_scope_keeps_user_binding_test() {
  // An unmarked `Var(\"tmp\")` under an introduced binder still
  // resolves to the user's binding, not the introduced one.
  let program =
    "
let introduce_tmp = {transformer: (_) -> { Ok(Let({binder: {bind: \"tmp\"}, value: Int(1), body: Var(\"tmp\")})) }, effects: []}
let tmp = 99
introduce_tmp(0)
"
  let assert #(sandbox.Returned(Ok(0)), run) = eval_tier2(program)
  let assert [printed] = run.stdout
  assert printed == "99"
}

pub fn tier2_spellings_fail_without_the_flag_test() {
  let assert #(sandbox.Returned(Error(_)), _run) =
    eval_macros_only(introduce_tmp)
}

pub fn dangling_mark_is_an_expansion_error_test() {
  let program =
    "
let bad = {transformer: (_) -> {
  Ok(Var({mark: \"tmp\", name: \"tmp\"}))
}, effects: []}
bad(0)
"
  let assert #(sandbox.Returned(Error(_)), _run) = eval_tier2(program)
}
