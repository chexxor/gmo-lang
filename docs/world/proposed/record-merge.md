---
id: record-merge
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "eyg eval -c 'let p = {name: \"a\", age: 1} {age: 2, ..p}' | grep -q 'age: 2' && eyg eval -c 'let p = {name: \"a\"} {age: 2, ..p}' | grep -q 'age: 2' && ! grep -rq 'record_merge' languages/gmo/packages/gleam_analysis/src spec/evaluation/builtins_suite.json"
confidence: high
sources: [guides/learn/syntax.md, guides/use/builtins_reference.md, guides/internals/class_dictionaries.md, languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/isomorphic.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam, languages/gmo/packages/gleam_parser/src/eyg/parser/parser.gleam, languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/builtin.gleam, languages/gmo/packages/gleam_compiler/src/eyg/compiler/js.gleam, spec/evaluation/builtins_suite.json, notes/classes-as-records.md]
supersedes: null
superseded_by: null
---

# record-merge

Proposal: build one record from two, the second record's fields winning. Nothing here is
decided. This page records the gap, what exists today, and what the change would cost.

## Why

A record of functions is how EYG spells a dictionary - `guides/internals/class_dictionaries.md` and
`notes/classes-as-records.md` both pass one by hand. The recurring edit is "take the
default dictionary, change two fields": a handler set, a test double, a config with
defaults. Tier 1 (2026-12-27) made a single spread add as well as overwrite, so one
record's fields can be extended without listing the base; what is still missing is
merging *two* records (`{..a, ..b}`), because no builtin or effect enumerates a
record's fields, so a two-record merge cannot be written as library EYG either.
**Delivered for literals, 2026-12-27**: `eyg_packages/pantry/records_macros.gmo`
ships `merge`, `apply_patch`, `pick` and `omit` as transformers that walk
`Apply(Extend(label), value)` chains — closed shapes only, non-literals error.
The open-row problem this page poses is unchanged.

`notes/classes-as-records.md:201-215` already settles on the explicit-field pattern for
dictionary extension and names `..` as the trap. This proposal asks whether that pattern
should become a language operation instead of a per-call-site chore.

## What is proposed

`!record_merge(base, override)` - the result carries override's fields with override's
types, plus base's fields that override does not mention. Rightmost wins on a duplicate
label. Total, so no `Result` wrapper.

The same operation could instead be literal syntax: `{..base, ..override}`, which would
also make `{..base}` legal as the identity.

## What exists today

- Record update is an extension spread since Tier 1: `{age: 2, ..person}` overwrites
  and `{new_field: 1, ..person}` adds. At least one field is required, so
  `{..person}` is still invalid syntax, and two spreads in one literal are not parsed.
- Reading is already width-subtyped: rows are open, so a consumer of `{log}` accepts
  `{alert, log}`. `rewrite_row` (`languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam:157`)
  walks to the label it needs and leaves the rest.
- The typing rule for update is `extend(l)` at
  `languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam:1108`:
  `(a, Record(r)) -> Record(RowExtend(l, a, r))` — the label need not already be
  present. A two-spread merge would need a row-union rule over two tails.
- **Patch composition (2026-12-27 digest).** Merging is not
  only a value-level operation: patches built from `insert`
  (label sugar, `record-update-elaboration.md`) compose as
  functions, `b(a(r))`, covering defaults and overrides for any
  shape without a row-union rule. It does not merge two record
  *values* already held; `{..a, ..b}` still needs the
  row-union typing rule, so this page's problem survives patch
  composition.
- There is no record builtin at all (`guides/use/builtins_reference.md`) and no reflection
  effect, so field enumeration does not exist at the value level.

## Cost

The hard part is typing, not evaluation. `isomorphic.Type`
(`languages/gmo/packages/gleam_compiler/src/eyg/analysis/type_/isomorphic.gleam:7-21`) is kindless - "all
types have the same kind" - and a row tail is an ordinary type variable. A merge signature
`Record(r1) * Record(r2) -> Record(merge(r1, r2))` is a computation *on* rows, and
unification has no such rule; `rewrite_row` only walks a row it already knows.

- Cheapest version: require both argument rows to be closed at the call site, then the
  result row is computable by synthesis. That covers the motivating case.
- General version: a row-union constraint in `do_unify`, or the kinded type layer sketched
  in `notes/classes-as-records.md` under "Associated types". Both are wide changes.

A builtin also touches every runtime and the cross-runtime suite: the typing rule in
`contextual.gleam`, `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/builtin.gleam`,
`languages/gmo/packages/gleam_compiler/src/eyg/compiler/js.gleam`, and cases in
`spec/evaluation/builtins_suite.json`.

## Options

- **A - builtin, closed rows only.** Smallest change, covers defaults-plus-override.
- **B - literal syntax `{..a, ..b}`.** Same typing rule, nicer surface, and it edits the
  record-literal grammar (`languages/gmo/packages/gleam_parser/src/eyg/parser/parser.gleam:911-921`
  builds the overwrite chain) plus the structural editor's node set.
- **C - no change.** Keep the explicit-field pattern; it is documented, it type-checks the
  override, and the class-dictionary work does not need merge yet.

Recommendation: A if dictionaries turn out to be composed often in `eyg_packages/`,
otherwise C. Do not do B before A - the typing rule is the expensive part and the syntax
can follow it.

## Open questions

- Field order in the result. Printing sorts labels and the index name sorts them too, so
  order may not matter; confirm before promising anything.
- Whether the result row stays open when the base row is open.
- Whether merge is allowed on union rows (tagged values) as well as record rows.

## Tradeoffs

Narrowest of the five: one operation (merge), no enumeration, no
new type machinery beyond a closed-row typing rule.

| Alternative | Gain | Lose |
| --- | --- | --- |
| `record-reflection.md` | No bespoke rule to invent — this is its Phase 2 | No `record_fields`/`record_get`; no enumeration at all |
| `row-polymorphism.md` | No annotation syntax, no row variables; works today | No rest patterns, spread, or defaults; merge is a builtin, not syntax |
| `scoped-labels.md` | No representation change, no second kind, no witness | Merge stays closed-row; no generic `merge`, no duplicates |
| `unordered-records.md` | Cheaper than step 3's `Map`; step 2 is exactly this | Adds a `!name` — under the 2026-12-26 no-new-builtins goal, option B (syntax) is the surviving form |

What it does not buy: a reusable polymorphic `merge`, field
enumeration, or defaults. Option A (builtin) is out under the
no-new-builtins goal; option B (syntax) is the surviving form.

## Verification performed

Run on 2026-11-23 from the repository root, `eyg v0.1.0`.

```sh
eyg eval -c 'let p = {name: "a", age: 1}
{age: 2, ..p}'
```

prints `{age: 2, name: "a"}`, exit 0.

```sh
eyg eval -c 'let p = {name: "a"}
{age: 2, ..p}'
```

prints `{age: 2, name: "a"}`, exit 0 — the field is added (Tier 1, 2026-12-27).

```sh
grep -rq 'record_merge' languages/gmo/packages/gleam_parser/src spec/evaluation/builtins_suite.json
```

exits 1 - no such builtin in analysis or in the cross-runtime suite.

Width subtyping at the read side:

```sh
eyg eval -c 'let f = (r) -> { r.name }
f({name: "a", age: 3})'
```

prints `"a"`, exit 0. The override workaround, which is what a merge would replace:

```sh
eyg eval -c 'let d = {alert: (_m) -> {"alert"}, log: (_m) -> {"file"}}
let m = (d, c) -> { let merged = { log: c.log, ..d } merged }
let h = m(d, {log: (_m) -> {"console"}})
[h.alert({}), h.log({})]'
```

prints `["alert", "console"]`, exit 0.
