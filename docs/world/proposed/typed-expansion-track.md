---
id: typed-expansion-track
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "grep -q 'closed-rows-only' docs/world/proposed/typed-expansion-track.md && grep -q 'typed_transformer' docs/world/proposed/typed-expansion-track.md && grep -q 'RecordLit' docs/world/proposed/typed-expansion-track.md && grep -q 'Undetermined' languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam && grep -q 'merge_records' examples/macros/merge_macros.gmo && grep -q 'first_lambda_error' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/macro_expand.gleam && grep -q 'infer again' languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam && grep -q 'transformer_helpers_are_not_checked_test' languages/gmo/packages/gleam_cli/test/eyg/cli/macros_guide_test.gleam && grep -q 'let merge = {transformer' eyg_packages/pantry/records_macros.gmo && grep -q 'let field_get = {transformer' eyg_packages/pantry/records_macros.gmo"
confidence: medium
sources: [docs/world/proposed/hygienic-macro-layer.md, docs/world/proposed/macros-replace-dictionaries.md, docs/world/proposed/record-update-elaboration.md, notes/macros-and-limits.md, notes/transformer-macros-plan.md, languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/internal/macro_expand.gleam, examples/macros/merge_macros.gmo]
supersedes: null
superseded_by: null
---

# Typed expansion track

Proposal: a separate track for type-aware macro
expansion — expansion that runs after a first analysis
pass, asks the checker what an argument's shape is,
and only expands when that shape is closed. Nothing
is implemented by this page; it records the split,
the one rule that makes the track safe, and its
milestones T0–T3. It is **not** Tier 2.

## The split

Tier 1 (syntax-only transformers, always on in gmo) and
Tier 2 (hygiene) are orthogonal to seeing types.
The two axes give four cells:

| | Doesn't introduce binders | Introduces binders |
| --- | --- | --- |
| **Sees syntax only** | Tier 1 (exists) | Tier 2 (hygiene, deferred) |
| **Sees types** | **This track** | Later, if ever |

Type-aware expansion is a separate track, not Tier 2.
The existing `merge` example shows why the axes are
independent: its transformer only renames the call
head to `merge_records`, which hardcodes fields
`x`, `y`, `z`. No amount of hygiene fixes that; only
seeing the argument's row does.

## Why

Verified 2026-12-27 on `chexxor` @ `11accb72`:

- Transformers run after parsing and before type
  checking, so they receive syntax encodings only —
  `Var("merge")`, never the inferred row at the call.
- `first_lambda_error` in `macro_expand.gleam` checks
  only the final lambda of a preceding-lets spine;
  helper bodies inside a transformer are unchecked.
  Moving the call fold inside the `merge` transformer
  fails with `transformer 'merge' does not check:
  Recursive` (`unify.gleam:117`, `error.Recursive`).
  The example works partly *because* helpers are
  unchecked — that gap is T0's test.
- The recorded reasons for stopping still hold:
  a phase after types exist forks the language unless
  that phase is the elaborator itself; type-directed
  resolution before analysis would duplicate the type
  system's search; transformers never see inferred
  types is a ratified invariant this page supersedes
  explicitly for this track only.

## The limit and the rule

```eyg
let a = {p: 1, q: 2}
let b = {q: 10, r: 30}
merge(a, b)                        // shapes known: can expand
let f = (x) -> { merge(x, b) }     // x's shape is open: cannot expand
```

Callers of `f` don't close the row inside its
generalised body; handling that needs per-call-site
copies or row constraints in the type system. The
class-dictionary pass stops the same way: a generic
function whose caller chooses the type is reported
`Undetermined` rather than guessed.

So the rule is **closed-rows-only**: expand only when
the row is closed, and never guess. If it stays open,
report an error. This matches Klister, an ML-like
research language, whose macros wait until type
information is known and error if nothing can make
progress. Unrolling every field (as `merge` does) is
predictable; "do something else if there's an `id`
field" is where coherence surprises come from, so
guest-visible selection by field set is out of scope
until coherence over structural rows is addressed.

## The architecture already exists

The class pass (`class_/elaborate.gleam`) is the
model: infer tolerating an unbound hole, unify the
class row against the type at the hole, look up
`<class>_<head>` (or `<class>_any`) in scope or via
`External`, rewrite the hole, then infer again. A
typed expansion pass reuses that shape: infer once,
hand closed rows to typed transformers, rewrite, infer
again. The extra pass is a cost to pay, not a design
problem. In GMO-lang (the operator's fork) this belongs
in the elaborator, not bolted onto upstream
`infer.check`.

## Design

1. **New kind, `typed_transformer`.** Distinct from
   `transformer`: a typed transformer declares which
   argument positions are record-typed and receives
   their rows. Untyped transformers are untouched.
2. **Labels only, not full type encoding.** A guest
   gets the list of labels (and, at T3, field types)
   for each closed argument row. No type encodings
   leak into guest code.
3. **Host binds each argument once, left-to-right.**
   The host evaluates each argument encoding exactly
   once before invoking the transformer, so generated
   code cannot duplicate effects.
4. **Flat `RecordLit` syntax node.** Expansion returns
   one flat record-literal node per argument row, not
   nested `Apply`/`Extend` encodings to walk by hand.
5. **Error, never guess.** Open rows, undetermined
   positions, or non-record arguments are errors at
   the call site.

## Milestones

| | Scope | Exit |
| --- | --- | --- |
| **T0** | Decision + helper-gap test: pin the `first_lambda_error` gap with a failing test; no runtime change | **Done 2026-12-27**: `transformer_helpers_are_not_checked_test` in `macros_guide_test.gleam` |
| **T1** | Hardcoded host `merge` pass: closed rows in, unrolled `Extend` chain out; no guest involvement | **Delivered differently**: literal-walking Tier 1 transformers (`eyg_packages/pantry/records_macros.gmo`) unroll `Extend` chains from record-literal syntax encodings — same differential evidence vs `merge_records` on known shapes, no host pass, no second analysis pass |
| **T2** | Labels + `RecordLit` to guests via `typed_transformer`: `merge`, `pick`, `omit` | **Delivered as macros**: `merge`, `apply_patch`, `pick`, `omit` walk `Apply(Extend(label), value)` chains and `Cons` label lists; non-literals error, never guess. Per-field accessors (`field_get`/`field_set`/`field_insert`/`field_wrap`/`field_branch`) in the same `records_macros.gmo`; patch composition in `pantry.records.compose`/`when` |
| **T3** | Field types and generics, only if a use case needs them | Deferred: no use case has needed it |

The shipped shape is weaker than T1/T2 as written —
shapes must be record *literals* at the call site, not
any closed row — but it costs no new pass, no new
kind, and no new syntax. A `typed_transformer` host
pass remains the route to variables and open rows,
and is still open work, not done.

Stop after T0 if the main use turns out to be
shape-generic functions — those are exactly the
open-row cases this track cannot serve.

## What it replaces

- `macros-replace-dictionaries.md`'s "Type-directed
  macros" alternative: that row now points here; the
  host-first T1 exists so the class pass can be removed
  without waiting for full guest access to types.
- `record-update-elaboration.md` alternative 5
  (`hide_password`): literal-only today; `pick`/`omit`
  at T2 are its typed form. The literal limit goes away
  for closed shapes (there is no `--macros` flag any more).

## Tradeoffs

Gains: shape-specialised calls (`merge`, `pick`,
`omit`) without new builtins or user type signatures;
the class pass's second-analysis shape is already
understood. Loses: a second analysis pass for every
program using typed transformers; open-row call sites
inside generic functions are errors, not expansions.
Rejected: encoding full types into guest syntax
(hygiene and coherence surface grows with no current
need); per-call-site function copies (code size, no
precedent in the checker).

## Verification performed

2026-12-27 on `chexxor` @ `11accb72`: the front-matter
`verify` exits 0 (this page's pinned terms present;
`Undetermined` and `infer again` in the class pass;
`merge_records` example; `first_lambda_error` in the
expander). The helper-check gap and the
`Recursive` failure on folding inside `merge` were
reproduced by `eyg` evaluation as recorded in
`notes/transformer-macros-plan.md` follow-ups.

2026-12-27, same branch, delivery: T0 test added
(`gleam test` in `gleam_cli`: 696 passed); the two example
files have since been relocated into the pantry as
`eyg_packages/pantry/records_macros.gmo`, whose `gmo script`
run asserts the same `merge`/`pick`/`omit` and field results
and errors `merge: not a record literal` on a variable;
`pantry.records.compose`/`when` covered
by `eyg script entry.eyg` (255 passed, 0 failed). The host
pass, `typed_transformer` kind and `RecordLit` node remain
unimplemented.
