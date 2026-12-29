---
name: transformer-macros-m0-findings
description: Tier 1 M0 discovery findings — Q1–Q9 plus the Handle encoding check, each with file:line evidence and a kill/confirm verdict, and the M0.5 prerequisites they require.
date: 2026-12-25
---

# Tier 1 M0 findings

Discovery for `notes/transformer-macros-plan.md` §5 M0,
read-only inspection of the tree at HEAD `cc210159`
plus the uncommitted userland phase. Every line below
was read this session; line numbers are into the files
named. No plan section was killed: all nine questions
and the Handle check confirm the section they can kill,
except Q5/Q9, which confirm feasibility with a named
prerequisite patch (Q5's is M1 decoder work, Q9's is
M0.5). The M0.5 patches required are listed at the end.

## Q1 — interpreter entry point and `Env` construction (kills §2.3)

**Confirmed — no patch needed.** `expression.call(f, args)`
exists at `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/expression.gleam:33`
and `execute(exp, scope)` at `:22`; both funnel through
the private `loop` at `:18`. `call` builds its stack from
`state.CallWith` frames with `builtin.default([])` as the
caller env, but a `Closure` value carries its own captured
environment (see `state.gleam` `call`, Closure branch), so
evaluating a collected transformer closure with an encoded
argument works through `call` alone. §2.3's "no entry point
found" note is superseded by this reading.

## Q2 — transformer-parameter type (kills §2.6 fresh-variable decision)

**Confirmed — open rows.** A `Lambda` parameter is a
fresh mono: `languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam:791`
(`binding.mono(level, bindings)`). Record selection
produces an open row: `contextual.gleam:1118-1120`
(`select` returns `t.Record(t.RowExtend(l, q(0), q(1)))`
with fresh tail variables), and `rewrite_row` extends an
unbound row variable by binding it to a `RowExtend` with
fresh tail: `languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam:172-191`.
Case arms inspecting disjoint field sets therefore unify
into one open record type rather than failing on closed
rows. The §2.6 fresh-type-variable decision stands.

## Q3 — empty-effect evaluation restriction (kills §3.1)

**Confirmed — enforced by construction, no patch needed.**
A `perform` with no `Delimit` frame on the stack breaks
`UnhandledEffect`:
`languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/state.gleam:263`
(`Empty -> Error(break.UnhandledEffect(label, arg))`).
`ffi.invoke` (`languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/ffi.gleam:219-224`)
builds a `state.Arity1/Arity2` closure and never re-enters
the `expression` loop, so a builtin cannot smuggle a
`perform` past the stack. Driving a closure through
`expression.call`/`execute` with no `Delimit` frames is
therefore the §3.1 dynamic backstop.

## Q4 — `infer.check` on a bare lambda / `Context` construction (kills §2.6)

**Confirmed — no helper needed.**
`infer.check(context, source)` takes any `ir.Node`
(`contextual.gleam:114`), including a bare `Lambda`, so
no program wrap is required. `do_infer`'s `Let` case
generalizes the definition and prepends `#(label, sch_value)`
to `env` before inferring the body
(`contextual.gleam:941-962`): checking a preceding-lets
spine ending in the transformer lambda builds the §2.6
check environment in source order, mirroring §2.3's
evaluation order, with no new `Context` construction
helper.

## Q5 — exact-field validation helpers (kills §2.2's decoder)

**Confirmed feasible; the decoder must grow one.**
`decode_record` returns a plain field list
(`languages/gmo/packages/gleam_analysis/src/eyg/analysis/macro_/expand.gleam:407-421`)
and `lookup` is first-match only (`expand.gleam:424-436`):
no exact-field-set or field-type check exists anywhere
in the expander. Nothing blocks adding one — the field
list is already materialized — so §2.2's decoder grows
an exact-field check in M1. No M0.5 patch; this is
decoder code, not a prerequisite.

## Q6 — expansion before context-building evaluation (kills §2.3's context build)

**Confirmed — the order works.** `expand_node`'s `Let`
case expands the definition before the body
(`expand.gleam:478-487`), so a top-level `let` whose
definition invokes a transformer can be expanded (and
fuel-charged) before its expanded definition is evaluated.
`ir.free_variables` exists
(`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam:297-299`) for
the transitive free-variable closure bounding lazy
context building. No patch needed.

## Q7 — recursion (kills §2.3/§2.6's no-recursion decision)

**Confirmed — no-recursion stands.** Recursion in ordinary
code is via the `!fix` builtin only
(`languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/builtin.gleam:25-39`,
registered at `:410-411`); there is no fixpoint step in
`Let` evaluation. A transformer calling itself by name is
therefore undefined in its own closure env (the closure
captures the scope before its own `let` binding exists),
and the §2.6 check — whose env mirrors eval env, Q4 —
rejects it first. No mechanism to mirror; no patch.

## Q8 — guest-side `BitArray` spelling (decides §2.2's `Binary`)

**Opaque pass-through.** The parser produces no `ir.Binary`
(grep of `languages/gmo/packages/gleam_parser/src`: no `Binary`
constructor), and `Binary` values arise only through the
`string_to_binary` / `binary_from_integers` builtins
(`builtin.gleam:259-261`, `:323-325`). A guest transformer
cannot write a `BitArray` literal, so the `{tag: "binary"}`
encoding is encodable host-side and pass-through in
practice, not genuinely constructible from guest code.
§2.2 records this rather than claiming constructibility.
No patch.

## Q9 — interpreter step budget feasibility (gates M4)

**Feasible — one M0.5 patch required.** No step budget or
fuel exists anywhere in `languages/gmo/packages/gleam_interpreter/src/`
(grep: only an unrelated "width budget" comment in
`simple_debug.gleam:224`). All entry points funnel through
the single private `loop` in `expression.gleam:18-24`,
which recurses on `state.Loop` and returns on
`state.Break` — a fuel count threaded through `loop` bounds
every entry point at once. Adding a
`break.StepBudgetExhausted` variant requires `describe` /
`hint` arms in `simple_debug.gleam` (both match
`Reason` exhaustively; `cause` at `:170` uses a `_`
wildcard and needs no arm). The M0.5 patch adds budgeted
variants (`execute_with_budget`, `call_with_budget`,
`resume_with_budget`) threading fuel through a budgeted
loop, plus the new `break` variant and its
`simple_debug` arms. Unbudgeted entry points are unchanged
and keep no bound.

## Handle encoding check (§2.2 `Handle` row)

**Complete, label-only.** `Handle` is `Handle(label: String)`
only (`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam:40`), the
dag-json codec carries only its label
(`languages/gmo/packages/gleam_ir/src/eyg/ir/dag_json.gleam:123`, `:211`),
and the interpreter applies it to a handler value
(`state.gleam:194`). The `{tag: "handle", label}` encoding
loses nothing: there is no payload to encode. Confirmed.

## M0.5 prerequisite patches

- **Step budget (Q9) only.** Landed in
  `languages/gmo/packages/` (`expression.gleam`,
  `break.gleam`, `simple_debug.gleam` plus tests):
  `execute_with_budget` / `call_with_budget` /
  `resume_with_budget`, `break.StepBudgetExhausted(limit)`,
  and `simple_debug` describe/hint arms.
- **No patch:** entry point (Q1), empty-effect
  enforcement (Q3), `Context` construction (Q4),
  expansion-before-evaluation order (Q6), recursion
  (Q7), `Binary` (Q8).
- **Deferred to M1, not M0.5:** the exact-field decoder
  check (Q5) — it lives in the new `syntax_encoding`
  module, not in existing code.
