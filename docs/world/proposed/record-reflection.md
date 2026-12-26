---
id: record-reflection
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-26
verify: "! grep -Eq '\"name\": \"record_(fields|get|set|to_pairs|fold|keys)\"' spec/builtins.json && ! grep -rq 'record_fields\\|record_get\\|record_set\\|record_to_pairs' packages/gleam_analysis/src packages/gleam_interpreter/src packages/gleam_compiler/src && grep -q 'Record(fields: Dict' packages/gleam_interpreter/src/eyg/interpreter/value.gleam && grep -q '\"t\": \"record\"' spec/builtins.json"
confidence: medium
sources: [spec/builtins.json, spec/evaluation/builtins_suite.json, packages/gleam_analysis/src/eyg/analysis/type_/isomorphic.gleam, packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam, packages/gleam_interpreter/src/eyg/interpreter/value.gleam, packages/gleam_interpreter/src/eyg/interpreter/builtin.gleam, packages/gleam_compiler/src/eyg/compiler/js.gleam, packages/gleam_cli/src/eyg/cli/internal/contract.gleam, guides/learn/syntax.md, guides/use/builtins_reference.md, examples/macros/merge_macros.eyg, notes/classes-as-records.md, docs/world/proposed/record-merge.md]
supersedes: null
superseded_by: null
---

# record-reflection

Proposal: give EYG a record-reflection builtin family — enumerate,
read, and rebuild records by label at run time — so a merge (and other
shape-dependent code) can be written as ordinary library EYG instead
of a macro or a hand-written fixed-shape function. Nothing is decided;
the open questions need answers before code starts.

## Why

`examples/macros/merge_macros.eyg` demonstrates the gap. Its
transformer is generic — it renames `merge` to `merge_records` and
passes both arguments through — but the core it targets is not:

```eyg
let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }
```

`a` is never read; the result is always exactly `{x, y, z}` from `b`. Any
other label set fails at run time (`record {p: 10, q: 20, r: 30} has no
field: x`) or silently drops fields. A merge that only works for one
fixed shape is not a merge.

The same shape-dependence recurs wherever records carry configuration:
class dictionaries (`notes/classes-as-records.md`), handler sets, test
doubles, defaults-plus-override. Workarounds: (a) repeat every field of
the base record, (b) a macro inspecting literal record arguments at
expansion time — literals only, not variables — or (c) accept the
fixed-shape function. Reflection makes (b) unnecessary at run time
and (a) unnecessary in general: `merge` becomes a library function
folding over two records' labels, second wins.

This is deliberately broader than `record-merge.md` (a single
`!record_merge(base, override)` builtin). Reflection subsumes merge,
but costs more and introduces a new kind of value (a heterogeneous
field value whose type is only known at run time). Expert question:
is that generality worth it, or is the single builtin enough?

## What is proposed (candidate surface, not decided)

| Candidate | Shape | Purpose |
| --- | --- | --- |
| `!record_fields(r)` | `Record(_) -> List(String)` | Label enumeration; cheapest member — result type does not depend on field types. |
| `!record_fold(r, init, f)` | folds `(label, value)` over the fields of `r` | General primitive: merge, `record_to_pairs`, field-wise transforms reduce to it. |
| `!record_get(r, label)` | `Record(_) * String -> Result(_, _)` | Point lookup by run-time label; `Error` when absent. |
| `!record_set(r, label, value)` | rebuild `r` with one label replaced or added | Write side; needs the same dynamic-value story as `get`. |
| `!record_to_pairs(r)` | `Record(_) -> List({key: String, value: _})` | Sugar over `record_fold`; only if the fold is awkward to use. |

All would be `kind: pure`, `total: true`, no callbacks, no effects —
builtins are not effects, so no policy or effect-system change is
implied. Field order is unspecified; the initial plan recommends
sorted-by-label order, since record printing already sorts labels
and a `Dict` has no iteration order to promise.

## What exists today

- **Runtime values are already dictionaries.** `Value.Record(fields:
  Dict(String, Value(m, context)))` (`value.gleam:10`). Enumerating,
  reading, and rebuilding a record is a `dict` operation; no IR node
  or parser change is needed for a `!`-named builtin.
- **Record update is overwrite-only.** `{age: 2, ..person}` works;
  `{new_field: 1, ..person}` fails with `missing record field`
  (`syntax.md:356-367`); the typing rule is fixed-shape
  (`overwrite(l)`, `contextual.gleam:1110`).
- **Rows are open internally, closed in the contract.** The analysis
  type is `Record(Type(var))` over a `RowExtend(label, Type, Type)`
  chain (`isomorphic.gleam:14-17`); an open row tail is just a `Var`.
  But `spec/builtins.json`'s `type_grammar` defines `record` as a
  closed list of `rows` — no way to declare "any record" or a free
  tail; every existing builtin returning a record returns a closed
  shape (e.g. `!string_split` → `{head, tail}`).
- **The contract is enforced by tests; no reflection exists.**
  `contract.gleam` reads `spec/builtins.json`; the analysis
  (`contextual.gleam`) and interpreter (`builtin.gleam:404`) tables
  must agree with it, and the JS backend (`js.gleam`) already
  converts `value.record` entries field by field. No
  `record_fields`/`record_get`/`record_set`/`record_to_pairs` name
  appears in `spec/builtins.json` or any runtime package (the only
  `record_fields` is an IR-node helper in `macro_expand.gleam:206`).
- **The type system is kindless.** `isomorphic.gleam:1-6`: all types
  have the same kind, a row tail is an ordinary type variable, and a
  row-union computation on rows is not expressible without a new
  unification rule or a kinded layer (`record-merge.md`).

## The crux: heterogeneous values

`!record_fields` is easy to type — its result mentions no field type.
Everything else hands a value of *unknown static type* to user code:
`record_fold`'s `f` receives `(String, <value>, Acc)`;
`record_get`'s return type depends on a run-time string;
`record_set`'s result row depends on whether `label` was already
present and on `value`'s type. Candidate answers, by blast radius:

1. **Closed rows only.** Require the argument's row to be fully known
   at the call site. Works for `record_fields` and a literal-label
   `record_get`, but `record_fold` still needs a value type for a
   heterogeneous accumulator step.
2. **An erased dynamic value.** A new `Dynamic` (or "any") type,
   with casts or `Result`-returning accessors back into concrete
   types. The only design making `record_fold`/`record_get` fully
   general, and the most invasive: type grammar, unification,
   printer, error messages, JS value representation.
3. **Homogeneous records only.** Fold only records whose fields share
   one type — narrow, and not the motivating case.
4. **Do not reflect; merge only.** The `record-merge.md` proposal:
   one builtin, row-union typing on closed rows, no dynamic value.
   Cheapest, but `merge` cannot be written in library EYG, and every
   future shape-dependent operation re-opens the typing problem.

Recommendation: decide between (2) and (4) first; (1) and (3) are fallbacks.

## Initial plan (phased; stop after any phase if the previous one changes the answer)

**Phase 0 — decision spike, no shipped code.** Pin the dynamic-value
story: representation in `Type(var)` (new constructor vs. a
distinguished `Var`), unification behaviour, JS handling, and the
failed down-cast error. Extend `spec/builtins.json`'s `type_grammar`
with an open-row form (a `record` entry carrying a `tail` var) and
prove it by type-checking `!record_fields` on paper. Exit criterion:
a written answer to "what type does `f`'s value parameter have in
`!record_fold`?" — if there is none, stop and fall back to
`record-merge.md`.

**Phase 1 — contract + `!record_fields`.** `spec/builtins.json`:
open-row grammar form plus the `record_fields` entry (`pure`,
`total`, arity 1). `contextual.gleam`: table entry + typing rule.
`builtin.gleam`: `do_record_fields` over the `Dict` keys, sorted.
`js.gleam`: mapping over `value.record` keys, sorted.
`builtins_suite.json`: empty / one-field / many-field cases. Docs:
`builtins_reference.md` row, sorted-order guarantee.

**Phase 2 — fold / get / set, then library merge.** The same five
files for `record_fold` → `record_get` → `record_set`, then a `merge`
in EYG (candidate home: new `eyg_packages/record/`) using
`record_fold` with second-wins semantics, tests wired into the root
`entry.eyg`. Migrate `examples/macros/merge_macros.eyg`: keep it as a
macro demo with the library merge, or retire it if the transformer
becomes pointless — decide explicitly.

**Phase 3 — optional surface sugar (only after Phase 2 types).**
`{..a, ..b}` / `{..base}` reusing the Phase 2 typing rule and editing
the record-literal grammar (`parser.gleam`). Never before Phase 2.

## Scope and cost by package

| Package / file | Work | Notes |
| --- | --- | --- |
| `spec/builtins.json` + `spec/evaluation/builtins_suite.json` | Open-row grammar form + entries; cross-runtime cases | The contract; parity tests fail until every table agrees. |
| `packages/gleam_analysis` (`contextual.gleam`, `isomorphic.gleam`, unification) | Typing rules; possibly a new `Type` constructor | The hard part; everything else is a `dict` walk. |
| `packages/gleam_interpreter` / `gleam_compiler` (`builtin.gleam`, `js.gleam`) | `do_*` implementations; backend mapping | Small unless a dynamic value needs a JS representation. |
| `packages/gleam_parser` / `gleam_cli` | Nothing in Phases 0–2; record-literal grammar in Phase 3 | Builtins are `!name`s, not syntax; contract tests must pass. |
| `guides/` / `eyg_packages/` / `examples/` | Builtin reference + diagnostics docs; library `merge` + example migration | Wired into root `entry.eyg`. |

## Risks and open questions

- **Dynamic values and soundness.** An erased value type is a hole in
  the checker. How are down-casts expressed — `Result`, a trap, or a
  coercion builtin? Does it interact with effect rows or the
  reentrancy check? Unanswered until Phase 0.
- **Field order / fold callbacks.** Sorted order is proposed (printing
  already sorts), but fold visit order is observable through
  side-effecting reducers — `record_fold` would be `reentrant`, not
  `pure`, if its reducer can perform effects; the `callbacks` field
  must be decided.
- **Label validity / union rows.** Does a run-time `String` label that
  is not a valid identifier create a record the surface syntax cannot
  write? Should reflection cover tagged union values (same `RowExtend`
  representation) or records only?
- **Precedent.** `!capture` (value → AST) exists in the spec's type
  but is commented out in analysis (`notes/classes-as-records.md:68`).
  Ship enabled from Phase 1, or "declared but disabled" until typing
  is settled? Recommend the latter.

## Verification performed

Run on 2026-12-26 from the repository root. Both greps exit 1:

```sh
grep -Eq '"name": "record_(fields|get|set|to_pairs|fold|keys)"' spec/builtins.json
grep -rq 'record_fields\|record_get\|record_set\|record_to_pairs' \
  packages/gleam_analysis/src packages/gleam_interpreter/src packages/gleam_compiler/src
```

`grep -n 'Record(fields: Dict' .../value.gleam` prints line 10
(runtime records are `Dict(String, Value)`); `grep -n '"t": "record"'
spec/builtins.json` shows the closed-rows form only.

Motivating failure (newline-separated, EYG has no `;`):

```sh
printf 'let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }\nmerge_records({p: 1, q: 2}, {p: 10, q: 20, r: 30})\n' \
  > /tmp/merge_variant.eyg
./packages/gleam_cli/dist/eyg eval /tmp/merge_variant.eyg
```

Exits 1 with `error: record {p: 10, q: 20, r: 30} has no field: x`.
