---
id: scoped-labels
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "! grep -rqi 'RowList\\|scoped label\\|eq-swap' languages/gmo/packages/gleam_analysis/src languages/gmo/packages/gleam_interpreter/src languages/gmo/packages/gleam_compiler/src && grep -q 'fn rewrite_row' languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam && grep -q 'Record(fields: Dict' languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/value.gleam"
confidence: medium
sources: [languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/isomorphic.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam, languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/value.gleam, languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/builtin.gleam, languages/gmo/packages/gleam_compiler/src/eyg/compiler/js.gleam, spec/builtins.json, docs/world/proposed/record-reflection.md, docs/world/proposed/record-merge.md]
supersedes: null
superseded_by: null
---

# scoped-labels

Proposal: re-found EYG records on **scoped labels** (Leijen,
*Extensible records with scoped labels*, TFP 2005) instead of a
`Dict` of distinct labels, with a row witness and one eliminator
for the quantity-directed operations. Nothing is implemented;
this page digests an expert's design sketch and records what it
would dissolve, what it would cost, and how it relates to
`record-reflection.md`. The current plan in that page (Phases 0–5,
closed-row `record_merge`) stands until this one is decided. `row-polymorphism.md` digests a tiered alternative that keeps distinct labels and buys absence with a negative constraint instead of duplicates. `unordered-records.md` argues against a second record kind altogether: canonicalise type identity and add a merge operator instead.

## Why

The `record-reflection.md` plan pays for each operation separately:
a bespoke closed-row rule for `record_merge`, a term-inspecting rule
for literal-label `record_get`, a homogeneous-only restriction for
`record_to_pairs`, and a gate for everything payload-aware. The
expert's sketch argues those are symptoms of one wrong object — a
record treated as a set of distinct labels — and that a different
object makes the family fall out of one small algebra. Whether that
trade (value representation, a second kind, a witness layer) is worth
it is the decision this page exists to record.

## Constraint — no new builtins (operator, 2026-12-26)

The design goal is to avoid new builtins: no new `!name` entries in `spec/builtins.json`
(29 today, none `record_*`). Merge, get, set and fields must be *structural* (selection,
extension, concat, restriction), not `!record_*` calls — the `record-reflection.md` builtin
family is the fallback this design would replace. Two consequences the sketch does not yet satisfy:
- **The witness eliminator.** `row_fold` (Ingredient 3) reads like a
  primitive; it must be library code over a first-class witness or
  an elaborator-generated IR recursion, not a `!name`. Whether that
  is possible gates increment 2 with the second/third-caller bar.
- **Payload-aware traversal stays out.** `record_fold`, `record_map`, `record_to_pairs` need `Dynamic`, a dictionary, or dependency.

## The object being designed

The ad hoc builtins in `record-reflection.md` are partial views of
one structure: a **label-indexed finite map**, with a small algebra
— `empty`, `extend`, `concat`, `select`, `restrict` — and a
type-level companion (a row) that says what the map holds. A
principled solution makes (a) the operations derivable from that
algebra rather than enumerated as casts, and (b) the row-level
theory a **decidable equational theory**, so the analysis never needs
a solver to look at terms.

## Ingredient 1 — legalise duplicate labels

Stop treating a record as a set of labels → values. A record is a
**sequence of (label, type) bindings where duplicates are legal and shadow from left to right**: selection and restriction "work on the
first matching label", so `{x = 2, x = True}.x` selects the first `x`,
and `({x = 2, x = True} − x).x` selects the second. Extension is
therefore always well-typed and never needs a "label absent"
constraint; retaining both separates extension from update. On this
branch the `Dict` runtime discards the shadowed value instead —
verified 2026-12-27: `rest.a` type-checks after a duplicate
`Extend` + rest pattern but fails at runtime — so `Remove` needs
`Lacks` or retained shadowed values.

Types are rows equal up to permutation of *distinct* labels only:

```
(eq-swap)   l ≠ l′
            (| l :: τ, l′ :: τ′ | r |)  ≅  (| l′ :: τ′, l :: τ | r |)
```

So `{x = 2, x = True}` and `{x = True, x = 2}` are *different*
types, while `origin.y` works because `eq-swap` puts any distinct label first. `get` is ordinary selection.

## Ingredient 2 — rows as a kind, operations as constructors

Give rows their own kind and make the algebra's constructors part of the type language:

```
Row ::= · | l : τ | r          -- empty, extend, tail variable
Row ::= r1 ⧺ r2                 -- concat (definitionally an extend chain)
Type ::= { r } | ...            -- Record(r); Eff is the same kind
```

The theory is Ingredient 1's: rows equal up to permutation of distinct labels; `concat` is associative and definitionally prepends; `extend` with an existing label is a distinct position, not a clash.
The unifier needs only the `eq-swap` extension to `rewrite_row`'s
search: skip past labels that differ, stop at a label that matches:

```
(row-head)  (| l :: τ | r |)  ≃  (| l :: τ | r |) : []
(row-swap)  l ≠ l′   r ≃ (| l :: τ | r′ |) : θ
            (| l′ :: τ′ | r |)  ≃  (| l :: τ | l′ :: τ′ | r′ |) : θ
(row-var)   α  ↦  (| l :: γ | β |)     -- label genuinely absent
```

One new obligation is **termination**: `row-var` may fire, and
unifying `(|x :: Int | α|)` with `(|y :: Int | α|)` loops by symmetry
(the paper's counterexample is `\r -> if true then {x = 2, ..r} else
{y = 2, ..r}`). The fix is a side condition on `uni-row` — the tail of
the left row must not already have been substituted in this
unification step (`tail(r) ∉ dom(θ₁)`); after which the unifier is
proved sound, complete and terminating. Koka uses this machinery for effect rows.

## Ingredient 3 — a row witness and one eliminator

Scoped labels handle the *label-directed* operations. The
*quantity-directed* ones (`fold`, `map`, `to_pairs`) need a type
variable ranging over an entry's type. The principled answer is not
`Dynamic` but a **witness**: a value-level representation of a closed
row (`RowList`, a sorted list of (label, type) entries), plus an
eliminator that recurses on the witness:

```
row_fold : ∀ rl a. RowList rl → a → (a → String → a) → a
row_fold Nil        acc k = acc
row_fold (Cons l t rest) acc k =
  row_fold rest (k acc l) k
```

The callback sees the **label only** (`a → String → a`, `a` fixed
by the caller) — the witness gives the traversal, not the payload's
type at a term position. That restriction makes it total and
typable for heterogeneous rows: `record_fields`, `record_has`,
counting and shape-checking all fall out. Payload-aware traversal
still needs `Dynamic`, a per-entry dictionary, or dependency — the
same residual as in `record-reflection.md`, now with a sharp
boundary. On an open row the witness is partial (a `Var` tail
cannot be enumerated), which is where the "row is not closed here"
diagnostic belongs.

## Ingredient 4 — constraints, if wanted: wired-in, not user-defined

The fully general statement of row operations is a predicate theory:
`Lacks l r`, `Cons l t r1 r2`, `Union r1 r2 r3`. PureScript is the
production demonstration, with these as built-in, compiler-solved
constraints in `Prim.Row`, not user-extensible instances — keeping
them out of the coherence problem. The residual cost is honest:
constraint satisfaction complete, entailment only mildly
incomplete; optimal field-selection inference is a research
result, and the intersection with set-theoretic types is still
being rebuilt. Gate this layer and keep it wired-in.

## What the ADR's candidates become

| Builtin | Under scoped labels |
|---|---|
| `record_merge` | Not a builtin: `extend`/`concat` of rows; type is concatenation, no closed rows, no union rule. Merge-from-a-known-override is extension; merge of two unknowns still needs Pottier's constrained types or the closed-row restriction. |
| `record_fields` | Derived: labels of the row, deduplicated (or with a "number of scopes per label" notion). |
| `record_get` (literal label) | The `select` rule, not a special case; `eq-swap` puts any distinct label first. |
| `record_set` | `restrict + extend`; update is "push a shadowing binding", always well-typed, `α` vs `β` unrelated. |
| `record_map`, `record_fold`, `record_to_pairs` | Witness-indexed eliminators (Ingredient 3); payload-aware ones still gated as in `record-reflection.md`. |
| `record_union`/`Lacks`-style general constraints | The only part needing a solver; gate it and keep it wired-in. |

## What it still costs

- **Order becomes observable.** The `Dict` representation is gone
  (ordered association list, or an ordered map keyed by `(label,
  occurrence)`); `!equal` needs an order-aware rule; CID
  canonicalisation sorts *distinct* labels, preserving duplicate order; the printer prints duplicates; duplicates in a fixed-typed record should warn, not error.
- **`get` on an unannotated row** may still want a `Has`/`Lacks`
  constraint — the only place a solver survives.
- **The witness layer is real type-level programming** — total,
  but a second language fragment, more work than an erased `Dynamic`.

## For GMO specifically

Two increments, only the first cheap:

1. **Scoped labels** in the row calculus, the `eq-swap` rule in `rewrite_row`,
   rows with their own kind, `concat` as a constructor. This deletes the
   `record_merge` rule problem outright and makes `get`/`set`/`fields`
   structural — a change to unification and the value representation, *not* a new type.
2. **A row witness + one eliminator** for the fold/map family —
   total, typed, no `Dynamic`, gated on the same "second and
   third caller" bar as in `record-reflection.md`. `Dynamic`
   stays the fallback for traversing an unknown row *without* a
   witness.

## Tradeoffs

The only proposal that makes merge a *constructor* (concatenation)
and deletes the absence problem, rather than managing it.

| Alternative | Gain | Lose |
| --- | --- | --- |
| `row-polymorphism.md` | No negative constraints, no annotation syntax; `get`/`set`/`fields` are structural | Order becomes observable: `Dict` → ordered association list, `!equal` and CID canonicalisation change |
| `record-reflection.md` | No witness layer, no second kind, no order-observability | Needs a bespoke closed-row rule and literal-only `record_get`; no generic `merge` |
| `unordered-records.md` | Duplicate labels legal, so extension is always well-typed; no `Map` needed for runtime keys | `unordered-records` keeps the runtime and IR untouched; scoped labels touch both |
| `record-merge.md` | Merge needs no typing rule at all | Closed-row-only merge and no enumeration are the price of staying small |

What it does not buy: payload-aware traversal (still needs
`Dynamic`, a dictionary, or dependency), and an eliminator without
a builtin — see the Constraint section.

## Verification performed

Run on 2026-12-26 from the repository root. The frontmatter `verify`
asserts the design is not yet implemented: no `RowList`, scoped-label
or `eq-swap` machinery in the analysis, interpreter or compiler
sources, while `rewrite_row` and the `Dict`-based `Record` it would
replace are present. References: Leijen, *Extensible records with
scoped labels* (TFP 2005); PureScript `Prim.RowList` / `Prim.Row`;
Koka's row-polymorphic effect types.
