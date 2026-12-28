---
id: macros-replace-dictionaries
type: adr
owner: delegate
status: suspect
verified_at: 2026-12-28
verify: "grep -q 'add(add_int, 1, 2)' examples/macros/add_macros.eyg && grep -q 'pub fn with_classes' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam && grep -q 'rewrites the IR using only nodes that already exist' languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam && grep -q 'literal-rewrite wins' notes/implicits-phase1-plan.md && test -f formal/lean/Theorems.lean"
confidence: medium
sources: [examples/macros/add_macros.eyg, examples/macros/helper_macros.eyg, notes/implicits-phase1-plan.md, notes/macros-and-limits.md, notes/macros-flag-design.md, docs/world/proposed/hygienic-macro-layer.md, docs/world/proposed/typed-expansion-track.md, docs/world/proposed/classes-flag-deprecation.md, languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/canonical.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/internal/class_table.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/internal/resolve.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/internal/tenant.gleam, guides/use/class_dictionaries.md, guides/internals/class_dictionaries.md, formal/README.md]
supersedes: null
superseded_by: null
---

# macros-replace-dictionaries

Proposal: remove class-dictionary support (the `--classes`
elaboration pass) and replace its motivating use cases with
literal-keyed dictionary macros plus explicit dictionaries
passed as ordinary values. Nothing is removed by this page;
it records what the pass does that macros cannot, the
efficient path, the removal inventory, and the sequencing.

## Why

The pass is experimental, opt-in, and lives behind a global
argv flag with an out-of-band JSON table
(`classes-flag-deprecation.md`): the same table must be
supplied identically to every command for a program to mean
the same thing in each. The operator does not want dictionary
support going forward. The question is what macros must grow
to absorb the use cases, and what is simply lost.

## What the pass does that macros cannot

`class_/elaborate.gleam` (763 lines) is a type-directed
selection pass: infer the program tolerating an unbound class
name (a hole), unify the class row against the type at the
hole, look up `<class>_<head>` (or `<class>_any`) in scope or
an `External` reference from another module, rewrite the hole
to that binding, infer again. Transformers run after parsing
and before type checking on syntax encodings only — they see
`Var("add")`, never the type at the hole. So:

| Use case | Replacement | Status |
| --- | --- | --- |
| `add(1, 2)` over literals | Literal-keyed macro inserts `add_int` | **Exists** (`examples/macros/add_macros.eyg`) |
| `total(add, x, y)` with variable values | Explicit dictionary as first argument — already ordinary EYG, no pass needed | Exists; style change only |
| Generic function, caller picks the type | Caller supplies the dictionary; the pass reports `Undetermined` today anyway | No loss |
| Imported instance tables (`External`, `resolve.reference_table`, descriptor "classes" attachments) | Dictionaries are imported values by name, like any other | Machinery deleted, not replaced |
| Derive / law checking | Never built; stays out of scope | No loss |

Resolution #2 in `notes/implicits-phase1-plan.md` already
decided this shape: literal-rewrite wins for `--macros`, the
class pass handles the rest, trigger to retire = literal
insertion demonstrably covers the motivating cases.

## The efficient macro improvements

Do **not** build the hygienic-macro-layer build order
(scope sets, pattern/template language, procedural macros,
`local-expand`). None of it is needed for dictionary
replacement. The work is:

1. **Generalise literal-keyed insertion.** Helpers in
   `eyg_packages/syntax` to dispatch on literal encodings
   (`Int`, `Str`, `Binary`, list/record of literals) and
   rebuild the call with the dictionary as first argument —
   the `add_macros` pattern, factored once. No IR change,
   no hygiene.
2. **Ship the motivating cases as tested examples**: `add`
   over int/string/binary/list literals; a monoid-style
   `empty`/`append` over literal lists. This is the coverage
   spike that fires the retirement trigger.
3. **Migration guide**: hole form → explicit dictionary or
   literal macro; rewrite the `guides/internals` and
   `guides/use` class-dictionary fences.

## Removal inventory (after the spike)

- `languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/`
  (`elaborate.gleam`, `canonical.gleam`), its tests and the
  corpus harness; `error.gleam`'s class error variants if unused.
- `opt_in.gleam` (`with_classes`, `elaborate_tree`, `blocks`),
  `class_table.gleam`, `args.gleam` (`--classes`/`--table`),
  the `eyg elaborate` command, and the `elaborate.External`
  plumbing in `resolve.gleam`, `tenant.gleam` (incl.
  `elaborator_version`), `trust.gleam`, `lock.gleam`,
  bundle-descriptor "classes" attachments.
- `guides/internals/class_dictionaries.md`,
  `guides/use/class_dictionaries.md`, `syntax.md` fences;
  `classes-flag-deprecation.md` superseded by this page.
- **`formal/` is a separate decision.** `formal/lean/Theorems.lean`
  is the machine-checked mirror of this exact pass and
  `notes/metatheory-class-dictionaries.md` is a load-bearing
  note cited by line in four places. Deleting the feature
  orphans the proof: keep `formal/` as a historical record
  (drop it from the gate) or delete it wholesale — operator
  decision, not to be smuggled into a cleanup commit.

## Sequencing

1. Coverage spike (macro helpers + examples) — evidence first.
2. Migration guide + fence rewrites.
3. Delete pass, flag, command, plumbing in one commit per
   package; gates: `gleam test` (analysis, cli),
   `eyg script entry.eyg`, world lint/verify, `bin/agent/audit.sh`.
4. Decide `formal/` fate separately.

## Tradeoffs

Gains: one less experiment, one less global flag, no second
analysis pass, dictionaries are values again. Loses:
type-directed selection for non-literal use sites (the pass's
whole point) and imported instance tables — both recovered
only by passing dictionaries explicitly or by a future
elaborator that owns checking, not by macros.

| Alternative | Gain | Lose |
| --- | --- | --- |
| Keep pass, deprecate flag (`classes-flag-deprecation.md`) | Pass already exists | Flag and JSON-table awkwardness remain |
| Hygienic macro layer first (`hygienic-macro-layer.md`) | General macro system | Scope sets, phase discipline — far more than dictionaries need |
| Type-directed macros | Full replacement | Second analysis pass; forks the language unless the elaborator owns checking. Now a host-first track with its own milestones: `typed-expansion-track.md` (T0 decision + helper-gap test, T1 hardcoded host `merge`, T2 labels/`RecordLit` to guests) |

What it does not buy: implicit parameters, derive, law
checking, or selection over variables and generics.

## Verification performed

2026-12-27 on `chexxor` @ `11accb72`: the front-matter
`verify` exits 0 (literal-keyed `add` macro exists; pass and
`with_classes` present; Resolutions #2 recorded; `formal/lean/Theorems.lean`
present). Line counts and call sites re-checked by `wc -l` and
`grep -rn 'class_/elaborate'` / `'with_classes'` as recorded above.
No code was removed or changed for this proposal.
