---
id: record-reflection
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-26
verify: "! grep -Eq '\"name\": \"record_(fields|get|set|to_pairs|fold|merge)\"' spec/builtins.json && ! grep -rq 'record_fields\\|record_get\\|record_set\\|record_to_pairs\\|record_fold\\|record_merge' packages/gleam_analysis/src packages/gleam_interpreter/src packages/gleam_compiler/src && grep -q 'Record(fields: Dict' packages/gleam_interpreter/src/eyg/interpreter/value.gleam && grep -q '\"t\": \"record\"' spec/builtins.json"
confidence: medium
sources: [spec/builtins.json, spec/evaluation/builtins_suite.json, packages/gleam_analysis/src/eyg/analysis/type_/isomorphic.gleam, packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam, packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam, packages/gleam_interpreter/src/eyg/interpreter/value.gleam, packages/gleam_interpreter/src/eyg/interpreter/builtin.gleam, packages/gleam_compiler/src/eyg/compiler/js.gleam, packages/gleam_cli/src/eyg/cli/internal/contract.gleam, guides/learn/syntax.md, guides/use/builtins_reference.md, examples/macros/merge_macros.eyg, notes/classes-as-records.md, docs/world/proposed/record-merge.md]
supersedes: null
superseded_by: null
---

# record-reflection

Proposal: give EYG a record-reflection builtin family — enumerate, read, and rebuild records by label at run time — so a merge
(and other shape-dependent code) can be written as ordinary library EYG instead of a macro or a hand-written fixed-shape function.

**Decision recorded 2026-12-26 (critic review, digested below):** do not decide between an erased `Dynamic` type and a merge
builtin. Do `record_fields` plus `record_merge`, and explicitly refuse `Dynamic` for now. Both options pay the row-typing cost;
only the dynamic one also pays the soundness cost. `Dynamic` is rejected for this ADR, not deferred indefinitely — reopening it
means paying for a second and third concrete caller, not for `merge`.

## Why

`examples/macros/merge_macros.eyg` demonstrates the gap. Its transformer is generic — it renames `merge` to `merge_records` and
passes both arguments through — but the core it targets is not:

```eyg
let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }
```

`a` is never read; the result is always exactly `{x, y, z}` from `b`. Any other label set fails at run time (`record {p: 10, q: 20,
r: 30} has no field: x`) or silently drops fields. The same shape-dependence recurs wherever records carry configuration: class
dictionaries (`notes/classes-as-records.md`), handler sets, test doubles, defaults-plus-override. Workarounds: (a) repeat every
field of the base record, (b) a macro inspecting literal record arguments at expansion time — literals only, not variables — or
(c) accept the fixed-shape function. This is deliberately broader than `record-merge.md` (a single `!record_merge` builtin):
reflection subsumes merge, but costs more and introduces a new kind of value (a heterogeneous field value whose type is only
known at run time).

## What exists today

- **Runtime values are dictionaries, and order is already gone.** `Value.Record(fields: Dict(String, Value(m, context)))`
  (`value.gleam:10`): enumerating, reading, and rebuilding a record is a `dict` operation, but a `Dict` cannot carry row order
  and `!equal` compares the whole `Value` (`builtin.gleam:17`), order-insensitively. Sorted field order for reflection is
  therefore **forced**, not a convention; docs must say "field order is not preserved at run time".
- **Row unification is order-insensitive.** `do_unify` handles `RowExtend` via `rewrite_row` (`binding/unify.gleam:72-82`),
  which walks the chain to the label it needs, reorders around it, and — for an unbound tail var — binds it to a fresh
  `RowExtend` (`unify.gleam:157-196`). So `{a: 1, b: 2}` and `{b: 2, a: 1}` unify, and an open row can already be extended at
  check time. Row order is a property of how the chain was built, not a semantic invariant — a rebuilt record's arbitrary
  runtime order still unifies with an annotated result row.
- **Rows are open internally, closed in the contract.** The analysis type is `Record(Type(var))` over a
  `RowExtend(label, Type, Type)` chain (`isomorphic.gleam:14-17`); an open row tail is just a `Var`. But
  `spec/builtins.json`'s `type_grammar` defines `record` as a closed list of `rows` — no way to declare "any record" or a free
  tail; every existing builtin returning a record returns a closed shape (e.g. `!string_split` → `{head, tail}`). The open-row
  form is the real deliverable of Phase 0: a contract change consumed by three tables with parity tests, not a one-line edit.
- **Record update is overwrite-only; the type system is kindless.** `{age: 2, ..person}` works; `{new_field: 1, ..person}` fails
  with `missing record field` (`syntax.md:356-367`), the typing rule is fixed-shape (`overwrite(l)`, `contextual.gleam`), and
  `isomorphic.gleam:1-6` gives one kind for all types, so a row-union computation on rows needs a new unification rule or a
  kinded layer (`record-merge.md`).
- **No reflection exists; `!capture` is not a precedent.** `contract.gleam` reads `spec/builtins.json`; the analysis
  (`contextual.gleam`) and interpreter (`builtin.gleam:404`) tables must agree with it, and the JS backend (`js.gleam`) already
  converts `value.record` entries field by field. No `record_*` name appears in `spec/builtins.json` or any runtime package (the
  only `record_fields` is an IR-node helper in `macro_expand.gleam:206`). The earlier draft's `!capture` precedent was wrong:
  no `capture` entry in the contract, only a commented-out line at `contextual.gleam:1284`.

## Candidate surface

Split by `kind`: the contract defines `pure` as "takes no EYG function argument", so any member taking a reducer is `reentrant`
with `callbacks: "all"` (the row in scope at the call site), like `fix`, `list_fold` and `binary_fold`. "All pure" was wrong for
the fold; its callback arrow also needs an effect-row variable (see `fix`).

| Candidate | Kind | Shape | Purpose |
| --- | --- | --- | --- |
| `!record_fields(r)` | pure | `Record(_) -> List(String)` | Label enumeration; result type does not depend on field types. Sorted, since the `Dict` has no order. |
| `!record_merge(base, override)` | pure | row union of the two rows | The motivating operation; second wins. See `record-merge.md`. |
| `!record_to_pairs(r)` | pure | `Record(_) -> List({key: String, value: _})` | Yes, not "only if the fold is awkward": this is the shape the type layer already uses (`isomorphic.gleam` `key_value_list`, line 55). |
| `!record_get(r, label)` | pure | `Record(_) * String -> Result(_, _)` | Point lookup; `Error` when absent. Literal-label typing (option 5). |
| `!record_map(r, f)` | reentrant | `Record(row) -> (a -> b) -> Record(row-with-b)` | Homogeneous only; needs the open-row form but no dynamic value. Nearly free once Phase 0 lands, and does most of what `fold` would. |
| `!record_fold(r, init, f)` | reentrant | folds `(label, value)` over the fields of `r` | General primitive — gated on a second and third caller that are not `merge`. |
| `!record_set(r, label, value)` | pure | rebuild `r` with one label replaced or added | Write side; needs the dynamic-value story. Gated with the fold. |

The pure members imply no policy or effect-system change. `record_fold`/`record_map` do: `callbacks: "all"` is exactly the
mechanism that checks what a reducer may resume into.

## The crux: heterogeneous values

`!record_fields` is easy to type — its result mentions no field type. Everything else hands a value of *unknown static type*
to user code: `record_fold`'s `f` receives `(String, <value>, Acc)`; `record_get`'s return type depends on a run-time string;
`record_set`'s result row depends on whether `label` was already present and on `value`'s type. Candidate answers:

1. **Closed rows only.** Require the argument's row to be fully known at the call site. Works for `record_fields` and a
   literal-label `record_get`; `record_fold` still needs a value type for a heterogeneous accumulator step.
2. **An erased dynamic value.** A new `Dynamic` (or "any") type with casts or `Result`-returning accessors. The only design
   making `record_fold`/`record_get` fully general, and the most invasive: type grammar, unification, printer, error messages,
   JS value representation, every "does this unify" rule. **Rejected for this ADR** — a hole inside the checked region of a
   language whose pitch is safe embedding; the price of the next escalation, paid only with a second and third concrete caller.
3. **Homogeneous records only.** Fold/map only records whose fields share one type — narrow, not the motivating case.
   Covered by `record_map` above.
4. **Do not reflect; merge only.** The `record-merge.md` proposal. **Dominant**, not a fallback: it needs the same row-union
   rule as (2) (a `record_merge` result type *is* a row union), so it does not avoid the typing work — it just avoids the
   soundness cost. Do this, plus `record_fields`.
5. **Literal-label typing for `record_get`.** The analysis rule can inspect the term, not only its type: for a call whose
   second argument is a string literal, destructure the row at check time (no new type, no `Dynamic`), and reject variable
   labels with a named diagnostic. Row-polymorphic field access with zero new type machinery, at the cost of a non-uniform
   typing rule.

Union reflection: **no**. `Union` is a row type too (`isomorphic.gleam:15`), but a union *value* is a tag with a payload and
no sibling fields; reflecting over it means exposing a heterogeneous payload — the same `Dynamic` question, with no motivating
caller.

## Revised plan (phased; stop after any phase if the previous one changes the answer)

**Phase 0a — row-order question, answered.** Unification is order-insensitive (`rewrite_row`), so no canonical/sorted-rows
type rule is needed. Remaining: confirm the open-row form maps to a fresh quantified row var (`q(key)`) in each table.

**Phase 0b — contract fix.** Add the open-row form to `type_grammar`: a `record` entry with `"rows": [...]` plus an optional
`"tail": { "t": "var", "key": N }` (omitted = closed, as today). State how the analysis reconstructs a fresh quantified row
variable from `tail`, and split `kind`/`callbacks`: pure members vs. reentrant fold/map. Exit criterion: a paper type-check of
`record_fields` and `record_merge` against the new grammar.

**Phase 1 — `record_fields` only** (pure, total, arity 1), sorted, documented as "order not preserved at run time". Suite:
empty, unit (`record_fields(())` is `[]`, since `unit` is `Record(Empty)`), one-field, many-field, open-row argument.

**Phase 2 — `record_merge`** typed by the row rule from 0a; rewrite the `merge_records` example against it.

**Phase 3 — `record_get` with literal-label typing (option 5)**; variable labels rejected with a named diagnostic. Plus
`record_to_pairs` and homogeneous `record_map`.

**Phase 4 (gated) — `record_fold` (reentrant, `callbacks: "all"`), `record_set`.** Only if a second and third caller exist
that are not `merge`. **Phase 5 (deferred) — optional surface sugar:** `{..a, ..b}` / `{..base}` reusing the Phase 2 rule and
the record-literal grammar (`parser.gleam`). Never before Phase 2.

## Scope and cost by package

| Package / file | Work | Notes |
| --- | --- | --- |
| `spec/builtins.json` + `spec/evaluation/builtins_suite.json` | Open-row grammar form + entries; cross-runtime cases | The contract; parity tests fail until every table agrees. |
| `packages/gleam_analysis` (`contextual.gleam`, `isomorphic.gleam`, unification) | Typing rules; the row-union rule for merge | The hard part; everything else is a `dict` walk. Order-insensitivity already holds. |
| `packages/gleam_interpreter` / `gleam_compiler` (`builtin.gleam`, `js.gleam`) | `do_*` implementations; backend mapping | JS: own-property checks for `__proto__`/`constructor`/`toString` on run-time labels, and explicit sorting (`Object.keys` is not sorted). |
| `packages/gleam_parser` / `gleam_cli` | Nothing in Phases 0–4; record-literal grammar in Phase 5 | Builtins are `!name`s, not syntax; contract tests must pass. |
| `guides/` / `eyg_packages/` / `examples/` | Builtin reference + diagnostics docs; library `merge` + example migration | Wired into root `entry.eyg`. |

## Risks and open questions

- **Non-identifier labels.** Does a run-time label that is not a valid identifier create a record the surface syntax cannot
  write? Decide: reject or emit; error messages must print it either way.
- **Cross-runtime parity.** JS `Object.keys` order and prototype pollution on `record_get`/`record_set` with run-time labels;
  the cross-runtime suite fails unless sorting and own-property checks are explicit in both backends.
- **`record_merge` row union.** The kindless type system cannot express `merge(r1, r2)` without a new unification rule
  (`record-merge.md`). Phase 0b must state the rule.
- **Non-uniform `record_get` typing** (option 5): a literal-label rule that inspects the term is a precedent the checker lacks.
  Keep it scoped to `record_get`. **`Dynamic` is rejected** — see option 2.

## Verification performed

Run on 2026-12-26 from the repository root; each claim re-checked locally after the critic review:

- `grep -n '"kind": "reentrant"' spec/builtins.json` — `fix`, `list_fold`, `binary_fold`; `how_to_read`: a pure entry has no
  `callbacks` and can take no function argument.
- `sed -n '157,196p' .../type_/binding/unify.gleam` — `rewrite_row` searches the chain and binds unbound tails; unification is
  order-insensitive.
- `grep -n 'capture' spec/builtins.json` — no match; only a commented-out line at `contextual.gleam:1284`.
- `grep -n 'key_value_list' .../type_/isomorphic.gleam` — `List(record([#("key", String), #("value", inner)]))`, line 55;
  `pub const unit` — `Record(Empty)`, line 23.
- Both greps in the frontmatter `verify` exit 1 (no `record_*` builtin in the contract or runtime tables).

Motivating failure (newline-separated, EYG has no `;`):

```sh
printf 'let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }\nmerge_records({p: 1, q: 2}, {p: 10, q: 20, r: 30})\n' \
  > /tmp/merge_variant.eyg
./packages/gleam_cli/dist/eyg eval /tmp/merge_variant.eyg
```

Exits 1 with `error: record {p: 10, q: 20, r: 30} has no field: x`.
