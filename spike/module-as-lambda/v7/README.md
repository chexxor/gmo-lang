# v7: checking real `extern` modules — the fill-then-check path

Date: 2026-12-14 · Status: runnable spike (no toolchain changes).
Companion to [`../PROPOSAL.md`](../PROPOSAL.md) §4 and
[`../CHANGE-C-PLAN.md`](../CHANGE-C-PLAN.md) — the plan this spike
informs. v6 demonstrated use-site inference on mirrored consumers; v7
demonstrates it on source shaped by the real `extern` syntax (Change A)
and filled the way Change B's loader fills it.

Run the tests: `eyg run spike/module-as-lambda/v7/test.eyg` (prints `ok`).

| command | expected | what it shows |
|---|---|---|
| `eyg check service.eyg` | exit 1, `code incomplete` | **the gap**: the checker treats the Vacant binding as unfinished code, so a module that declares externs cannot be checked at all today |
| `eyg run service.eyg` | exit 1, `tried to run a todo` | unfilled externs cannot run (Change A behavior, unchanged) |
| `eyg check filled_production.eyg` | exit 0 | **the approach**: with the answers substituted (the fill step), every use site is satisfied and the real type system accepts the module |
| `eyg check filled_bad_result.eyg` | exit 1, `type mismatch: Integer required, String supplied` | a wrong-shaped answer is rejected by the checker, no runtime probe (v6's finding, on real extern-shaped source) |
| `eyg check filled_bad_arity.eyg` | exit 1, `type mismatch: Integer required, (? <?>) -> Integer supplied` | a wrong-arity answer is rejected — with the message-quality caveat below |
| `eyg run test.eyg` | exit 0, `ok` | the filled module behaves, not just checks |

## What the spike establishes

1. **Fill-then-check works end to end.** Substitute the answers for the
   Vacant bindings (at source level here; Change B does it at IR level) and
   the existing type checker verifies every answer through the module's own
   use sites. No new IR nodes, no new checker concepts — this is the cheapest
   path to link-time answer checking, and it is what `filled_*.eyg` show.
2. **The verdict on an unfilled module is the blocker.** `eyg check` answers
   `code incomplete` (`error.Todo` in
   `packages/gleam_analysis/src/eyg/analysis/type_/binding/debug.gleam`) for
   every Vacant binding. A tool that wants to check a module *before* it has
   answers — a test harness checking coverage, an editor, a CI gate — gets
   nothing usable today. Change C's first milestone is a checker that reads
   the declaration table and treats a declared extern as a hole with its
   ascribed type, not as unfinished code.
3. **Checking is use-site-bound.** An extern with no use site in the checked
   source is not constrained at all: delete `stamp` from `filled_bad_arity`
   and the same wrong-arity answer checks clean (exit 0). The declaration
   table — names and ascriptions — is invisible to the checker; it is runtime
   data. This is v6 ASSESSMENT gap 1, reproduced on real extern syntax.
4. **Error messages still leak internals.** The arity rejection prints
   `(? <?>) -> Integer` for the expected type — source offsets, not the
   extern's name and ascription. v6 ASSESSMENT gap 3, unchanged.

## What Change C must decide

The plan in [`../CHANGE-C-PLAN.md`](../CHANGE-C-PLAN.md) weighs the two
routes this spike separates: fill-then-check (works today, use-site-bound)
versus checker-native extern awareness (closes gaps 2 and 3 above, still
IR-preserving). The spike's verdicts are the acceptance evidence for both.