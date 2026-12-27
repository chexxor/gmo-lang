---
id: record-reflection
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-27
verify: "! grep -Eq '\"name\": \"record_(fields|get|set|to_pairs|fold|merge)\"' spec/builtins.json && ! grep -rq 'record_fields\\|record_get\\|record_set\\|record_to_pairs\\|record_fold\\|record_merge' packages/gleam_analysis/src packages/gleam_interpreter/src packages/gleam_compiler/src && grep -q 'Record(fields: Dict' packages/gleam_interpreter/src/eyg/interpreter/value.gleam && grep -q '\"t\": \"record\"' spec/builtins.json"
confidence: medium
sources: [spec/builtins.json, spec/evaluation/builtins_suite.json, packages/gleam_analysis/src/eyg/analysis/type_/isomorphic.gleam, packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam, packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam, packages/gleam_interpreter/src/eyg/interpreter/value.gleam, packages/gleam_interpreter/src/eyg/interpreter/builtin.gleam, packages/gleam_compiler/src/eyg/compiler/js.gleam, packages/gleam_cli/src/eyg/cli/internal/contract.gleam, guides/learn/syntax.md, guides/use/builtins_reference.md, examples/macros/merge_macros.eyg, notes/classes-as-records.md, docs/world/proposed/record-merge.md]
supersedes: null
superseded_by: null
---

# record-reflection

Proposal: give EYG a record-reflection builtin family — enumerate, read, and rebuild records by label at run time — so
shape-dependent code can be written against records whose field sets are not fixed by a literal. Two critic rounds digested. **Related proposal:** [scoped-labels.md](scoped-labels.md) digests an alternative design (Leijen scoped labels, rows as a kind, a `RowList` witness) that would dissolve several of the costs recorded below; it is filed separately and leaves the Phases 0-5 plan in this page standing until a decision is made; the operator's 2026-12-26 goal of avoiding new builtins conflicts with the builtin family this page proposes, so Phases 1-3 as written are on hold pending that decision. `row-polymorphism.md` digests a tiered alternative (row variables, spread, defaults) that would deliver the structural subset without builtins.

**Decisions recorded (round 1, 2026-12-26):** do not decide between an erased `Dynamic` type and a merge builtin. Do
`record_fields` plus `record_merge`, refuse `Dynamic` for now. Both pay the row-typing cost; only the dynamic one pays the
soundness cost. **Round 2:** Phase 0b is sound but *not sufficient for Phase 2* — start Phase 1; do not start Phase 2 until the
bespoke `record_merge` rule replaces "the row rule from 0a".

## Why

`examples/macros/merge_macros.eyg` demonstrates the gap. Its transformer is generic — it renames `merge` to `merge_records` and
passes both arguments through — but the core it targets is not:

```eyg
let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }
```

`a` is never read; the result is always exactly `{x, y, z}` from `b`. Any other label set fails at run time (`record {p: 10, q: 20,
r: 30} has no field: x`) or silently drops fields. The same shape-dependence recurs wherever records carry configuration: class dictionaries (`notes/classes-as-records.md`), handler sets, test doubles, defaults-plus-override. Workarounds: repeat every field of the base record, a macro inspecting literal arguments, or accept the fixed-shape function.

Corrected goal sentence (round 2): `merge` becomes a **builtin with a closed-row rule** — a real improvement over the macro
(it works through variables and fails at the call site with a named diagnostic instead of at run time) — but it is *not*
ordinary library EYG, and a reusable polymorphic `merge` cannot be written in this design (see Phase 0b). The cost line runs between *structural* operations (labels, merge, get) and *quantity* operations (fold, map, pairs), the latter of which cannot be typed on heterogeneous records without the erased type rejected below.

## Organising principle

Does a field's type have to occupy a single static position in a term?

| Member | Field types in a term position? | Workable without `Dynamic`? |
|---|---|---|
| `record_fields` | No — labels only | Yes, unconditionally |
| `record_merge` | No — result computed from the two rows | Yes, **only when both rows are ground** |
| `record_get` (literal label) | The selected type, structurally determined | Yes, when the label is known |
| `record_to_pairs` | Yes — `List({key: String, value: T})` needs one `T` | Only if the record is homogeneous |
| `record_map` | Yes — `f : a -> b` needs one `a` | Only if homogeneous (and then nearly pointless) |
| `record_fold` | Yes — accumulator is one type | Only if homogeneous, or `Dynamic` |

Quantity operations are a boundary of the design, not a gate that can be deferred past the structural ones.

## What exists today

- **Runtime values are dictionaries, and order is already gone.** `Value.Record(fields: Dict(String, Value(m, context)))`
  (`value.gleam:10`): enumerating, reading, and rebuilding a record is a `dict` operation, but a `Dict` cannot carry row order
  and `!equal` compares the whole `Value` (`builtin.gleam:17`), order-insensitively. Sorted field order for reflection is
  therefore **forced**, not a convention; docs must say "field order is not preserved at run time". Sort by code point, and
  state the result has no duplicates.
- **Row unification is order-insensitive.** `do_unify` handles `RowExtend` via `rewrite_row` (`binding/unify.gleam:72-82`),
  which walks the chain to the label it needs, reorders around it, and — for an unbound tail var — binds it to a fresh
  `RowExtend` (`unify.gleam:157-196`). So `{a: 1, b: 2}` and `{b: 2, a: 1}` unify, and an open row can already be extended at
  check time. Row order is a property of how the chain was built, not a semantic invariant.
- **Rows are open internally, closed in the contract.** The analysis type is `Record(Type(var))` over a
  `RowExtend(label, Type, Type)` chain (`isomorphic.gleam:14-17`); an open row tail is just a `Var`. But
  `spec/builtins.json`'s `type_grammar` defines `record` as a closed list of `rows` — no way to declare "any record" or a free
  tail; every existing builtin returning a record returns a closed shape (e.g. `!string_split` → `{head, tail}`). The open-row
  form is the real deliverable of Phase 0: a contract change consumed by three tables with parity tests.
- **Record update is overwrite-only; the type system is kindless.** `{age: 2, ..person}` works; `{new_field: 1, ..person}`
  fails with `missing record field` (`syntax.md:356-367`); the typing rule is fixed-shape (`overwrite(l)`, `contextual.gleam`)
  and `isomorphic.gleam:1-6` gives one kind for all types. A builtin's declared type is a scheme over quantified variables;
  `merge(r1, r2)` is a type-level function of two rows, which no `tail: var` form creates.
- **No reflection exists; `!capture` is not a precedent.** `contract.gleam` reads `spec/builtins.json`; the analysis and
  interpreter tables must agree, and the JS backend builds plain objects via `Object.entries(value.record)` (`js.gleam:189`).
  No `record_*` name appears in `spec/builtins.json` or any runtime package (the only `record_fields` is an IR-node helper
  in `packages/gleam_cli/src/eyg/cli/internal/macro_expand.gleam:206`). The earlier draft's `!capture` precedent was wrong: no `capture` entry, only a
  commented-out line at `contextual.gleam:1284`.

## Candidate surface

Split by `kind`: `pure` means "takes no EYG function argument"; any member taking a reducer is `reentrant` with `callbacks: "all"`
(the row in scope at the call site), like `fix`, `list_fold` and `binary_fold`. The pure members imply no policy or effect-system change; reentrant ones do.

| Candidate | Kind | Shape | Purpose |
| --- | --- | --- | --- |
| `!record_fields(r)` | pure | `Record(_) -> List(String)` | Labels only; sorted by code point, no duplicates. Needs Phase 0b: its argument is `Record(fresh tail var, rows = [])`, the open-row form's degenerate case. |
| `!record_merge(base, override)` | pure | closed row union of the two rows | Bespoke analysis rule (Phase 0b), not a declared scheme: both rows must be ground at the call site; second wins; result chain built in sorted label order. |
| `!record_get(r, label)` | pure | literal label only | Present in a ground row: `Result(fieldType, Never)`. Open row, label not in known prefix: open-row diagnostic. Ground row, label absent: `Result(Never, String)` — a statically known miss. |
| `!record_to_pairs(r)` | pure | homogeneous only | `Record(_) -> List({key: String, value: _})`, all field types unifying with one `_`; otherwise `RECORD_TO_PAIRS_HETEROGENEOUS`. Quantity operation — gated with fold (Phase 4). |
| `!record_fold(r, init, f)` | reentrant | folds `(label, value)` over the fields of `r` | General primitive — gated on a second and third caller that are not `merge`. |
| `!record_set(r, label, value)` | pure | rebuild `r` with one label replaced or added | Write side; needs the dynamic-value story. Create path rejects non-identifier labels. Gated with the fold. |
| `!record_map(r, f)` | — | **dropped** | `Record(row) -> (a -> b) -> Record(row-with-b)` substitutes a type through a row: computable for a ground row, inexpressible for an open one, and pointless for a ground row you already know every label of. |

## The crux: heterogeneous values

`!record_fields` is easy to type — its result mentions no field type. Structural operations determine field types without a new
type. Everything else hands a value of *unknown static type* to user code: `record_fold`'s `f` receives `(String, <value>, Acc)`;
`record_set`'s result row depends on whether `label` was already present. Candidate answers:

1. **Closed rows only.** Require the argument's row to be fully known at the call site. This is what `record_merge` and
   `record_get` adopt (Phase 0b).
2. **An erased dynamic value.** A new `Dynamic` (or "any") type with casts or `Result`-returning accessors. The only design
   making `record_fold`/`record_get` fully general, and the most invasive: type grammar, unification, printer, error messages,
   JS value representation, every "does this unify" rule. **Rejected for this ADR** — a hole inside the checked region of a language whose pitch is safe embedding.
3. **Homogeneous records only.** Fold/pairs only records whose fields share one type — narrow, not the motivating case.
   `record_to_pairs` adopts this; `record_fold` remains gated.
4. **Do not reflect; merge only.** The `record-merge.md` proposal. **Dominant**, not a fallback: it needs the same row-union rule as (2), so it does not avoid the typing work — it just avoids the soundness cost.
5. **Literal-label typing for `record_get`.** The analysis rule inspects the term, not only its type: the second argument must
   be a string literal term (`{tag: "string", …}`); `let k = "x"` does **not** count. Anything else →
   `RECORD_GET_LABEL_NOT_LITERAL`, naming the expression. Zero new type machinery, at the cost of a non-uniform typing rule
   scoped to `record_get`.

Polymorphic merge, if ever wanted, costs a `Union` type class with a row constraint solver (PureScript's `Record.merge`)
or a deferred `join(r1, r2)` constraint store — in the same "escalation price" box as `Dynamic`.

Union reflection: **no** — a union *value* is a tag with a payload and no sibling fields; the same `Dynamic` question, no caller.

## Revised plan (phased; stop after any phase if the previous one changes the answer)

**Phase 0a — answered.** Unification is order-insensitive (`rewrite_row`); no canonical/sorted-rows rule needed. Remaining: confirm the open-row form maps to a fresh quantified row var (`q(key)`).

**Phase 0b — contract fix plus the merge rule.** Add the open-row form to `type_grammar`: a `record` entry with
`"rows": [...]` plus an optional `"tail": { "t": "var", "key": N }` (omitted = closed). Split `kind`/`callbacks`. Then the bespoke
`record_merge` analysis rule (not a declared scheme, not an open-row result — a duplicate surfacing lines away from the
merge is a diagnostic at the wrong stage):

1. Infer `ta = Record(r1)`, `tb = Record(r2)`.
2. Require `r1`, `r2` ground: walk each `RowExtend` chain; its tail must be `Empty`. Any unbound `Var` tail → diagnostic
   `RECORD_MERGE_OPEN_ROW` naming `a` and `b`: "`!record_merge` needs both records' field sets known at this call site; `a` has an undetermined row (it is still a parameter of the enclosing function)".
3. Result: for each label in `labels r1 ∪ labels r2`, `type(l)` is `type_in_r2(l)` if `l ∈ r2` else `type_in_r1(l)`.
4. Return `Record(r)`, chain built in sorted label order.

Properties: no new unification rule, no new kind, no constraint store, deterministic, closed result. Cost, stated plainly:
`let m = (a, b) -> !record_merge(a, b)` is rejected — both parameters are fresh vars when the body is checked, so there is no
reusable polymorphic `merge`; merges happen at call sites through variables whose rows are pinned by unification.

**Phase 1 — `record_fields` only** (pure, total, arity 1), sorted by code point, no duplicates, documented as "order not
preserved at run time". A contract de-risk, not a typing de-risk: it exercises the wildcard form, the `kind` split, both backends'
parity, and diagnostic plumbing. Suite: empty, unit, one-field, many-field, open-row.

**Phase 2 — `record_merge`** with the bespoke rule from 0b; rewrite the `merge_records` example. Do not start until the rule replaces "the row rule from 0a".

**Phase 3 — `record_get`** with literal-only typing (option 5); variable labels rejected with a named diagnostic. Plus the `record_get((), "x")` unit case (ground row, label absent → `Result(Never, String)`).

**Phase 4 (gated) — `record_fold` (reentrant, `callbacks: "all"`), `record_set`, homogeneous `record_to_pairs`.** Only if a
second and third caller exist that are not `merge`. **Phase 5 (deferred) — surface sugar:** `{..a, ..b}` / `{..base}` reusing the
Phase 2 rule and the record-literal grammar (`parser.gleam`). Never before Phase 2.
## Who is served, who flips the coin

- **Served by Phases 1–3, no `Dynamic` needed — class dictionaries.** A record of operations with different signatures that
  never needs a fold: read with literal labels, merged at concrete call sites (ground rows), enumerated. This removes the most plausible reason to reopen `Dynamic`.
- **Flips the coin: serialization.** `encode`/`decode`, JSON-out, snapshotting, or any generic "print this record" traverses a record whose field types are genuinely unknown and puts each in a term position — the second caller that would justify `Dynamic`. **Also flips it: heterogeneous fold for validation** (walk a record and check every field satisfies a predicate).

## Scope and cost by package

| Package / file | Work | Notes |
| --- | --- | --- |
| `spec/builtins.json` + `spec/evaluation/builtins_suite.json` | Open-row grammar form + entries; cross-runtime cases | The contract; parity tests fail until every table agrees. |
| `packages/gleam_analysis` (`contextual.gleam`, `isomorphic.gleam`, unification) | Typing rules; the bespoke `record_merge` rule | The hard part; everything else is a `dict` walk. Order-insensitivity already holds. |
| `packages/gleam_interpreter` / `gleam_compiler` (`builtin.gleam`, `js.gleam`) | `do_*` implementations; backend mapping | JS: consider `Map` for records; sort at the API boundary in both backends by code point; `!equal` structural-by-sorted-labels. |
| `packages/gleam_parser` / `gleam_cli` | Nothing in Phases 0–4; record-literal grammar in Phase 5 | Builtins are `!name`s, not syntax; contract tests must pass. |
| `guides/` / `eyg_packages/` / `examples/` | Builtin reference + diagnostics docs; library `merge` + example migration | Wired into root `entry.eyg`. |

## Risks and open questions

- **Non-identifier labels, decided asymmetric (round 2).** Create paths reject (`record_set`); read paths accept (`record_get`,
  `record_fields`, `record_merge`) — a host record may legitimately carry `"a-b"`. Print with quoting and escaping in diagnostics regardless.
- **Cross-runtime parity.** Integer-like keys (`"0"`, `"12"`) enumerate first, numerically, in `Object.keys`; Gleam's `Dict`
  order is unspecified too. Sort at the API boundary in both backends by code point; `!equal` structural-by-sorted-labels.
- **`record_merge` row union.** Phase 2 does not start until the bespoke Phase 0b rule is paper-checked.
- **Non-uniform `record_get` typing** (option 5): a literal-only rule that inspects the term is a precedent the checker lacks. Keep it scoped to `record_get`.

## Tradeoffs

The only proposal that works on the current `Dict` runtime and IR
with no representation change — and the only one that adds builtins,
which the 2026-12-26 no-new-builtins goal rules out.

| Alternative | Gain | Lose |
| --- | --- | --- |
| `scoped-labels.md` | No witness layer, no second kind, no order-observability | Bespoke closed-row rule and literal-only `record_get`; no generic `merge` |
| `row-polymorphism.md` | No annotation syntax, no row variables; enumeration comes for free | No rest patterns, spread, or defaults |
| `unordered-records.md` | Step 1 is already largely true; enumeration and `record_get` are extra, not a rewrite | Adds `!name` entries to `spec/builtins.json` and every runtime table |
| `record-merge.md` | Same closed-row cost, plus enumeration and `record_get` | The bespoke rule is still needed — this is `record-merge` plus reflection, not a different typing story |

What it does not buy: a polymorphic `merge`, payload-aware fold, or
defaults. Phases 1–3 are on hold under the no-new-builtins goal.

## Verification performed

Run on 2026-12-26 from the repository root; each claim re-checked locally after both critic rounds:

- `grep -n '"kind": "reentrant"' spec/builtins.json` — `fix`, `binary_fold`, `fixed`, `list_fold`; `how_to_read`: a pure entry has no
  `callbacks`. `sed -n '157,196p' .../type_/binding/unify.gleam` — `rewrite_row` searches the chain and binds unbound tails.
- `grep -n 'capture' spec/builtins.json` — no match; only a commented-out line at `contextual.gleam:1284`.
- `grep -n 'key_value_list' .../type_/isomorphic.gleam` — `List(record([#("key", String), #("value", inner)]))`, line 55;
  `pub const unit` — `Record(Empty)`, line 23.
- `grep -n '"never"' spec/builtins.json` — `never` is a `type_grammar` atom (line 30); `Object.entries` at `js.gleam:189`
  shows records are plain objects today. The two negated greps in the frontmatter `verify` exit 1; the overall verify exits 0.

Motivating failure (newline-separated, EYG has no `;`):

```sh
printf 'let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }\nmerge_records({p: 1, q: 2}, {p: 10, q: 20, r: 30})\n' \
  > /tmp/merge_variant.eyg
./packages/gleam_cli/dist/eyg eval /tmp/merge_variant.eyg
```

Exits 1 with `error: record {p: 10, q: 20, r: 30} has no field: x`.
