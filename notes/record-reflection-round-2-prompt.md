---
name: record-reflection-round-2-prompt
description: Second-round prompt for the professional critic reviewer on the record-reflection proposal, with the revised plan and open questions after digesting round 1.
date: 2026-12-26
---

# Round 2 prompt — record reflection

You previously reviewed `docs/world/proposed/record-reflection.md` and
recommended: do not decide between an erased `Dynamic` type and a merge
builtin; do `record_fields` + `record_merge` and explicitly refuse
`Dynamic` for now. We digested that review (commit `5f9a0fb3` on the
`chexxor` branch). Please review the revised proposal and answer the
open questions below. The current text is at
`docs/world/proposed/record-reflection.md` (commit `5f9a0fb3`); the
companion proposal is `docs/world/proposed/record-merge.md`.

## What changed after round 1

- **Framing:** decision recorded at the top of the proposal — do
  `record_fields` + `record_merge`, `Dynamic` explicitly rejected for
  this ADR (reopening requires a second and third concrete caller,
  not `merge`). Option (4) is now labelled dominant, not a fallback:
  both options pay the row-typing cost, only `Dynamic` pays the
  soundness cost.
- **Kind split:** candidate table split by `kind`. `record_fold` and
  `record_map` are `reentrant` with `callbacks: "all"` (the row in
  scope at the call site, like `fix`/`list_fold`/`binary_fold`);
  the "all pure" claim and the conditional "if its reducer can
  perform effects" hedge were removed.
- **Row order settled, not just proposed:** we read the unification
  code you flagged. `rewrite_row` (`languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam:72-82, 157-196`)
  walks the chain and binds unbound tails, so unification is
  order-insensitive. Sorted reflection order is therefore *forced*
  by the `Dict` runtime, not a convention, and `record_set`/rebuild
  typing is not blocked by order. Phase 0a is marked answered.
- **New option (5):** literal-label typing for `record_get`
  (destructure the row at check time for string literals; reject
  variable labels with a named diagnostic).
- **`record_map`** added as homogeneous, nearly free once the
  open-row form lands; **`record_to_pairs`** un-hedged (cites
  `isomorphic.gleam:55` `key_value_list`).
- **Gating:** `record_fold`/`record_set` gated behind a second and
  third caller that are not `merge`; union reflection answered
  **no**; `record_get((), "x") = Error` unit case noted but not yet
  written into Phase 3 (known small leftover).
- **Hygiene:** the `!capture` precedent was wrong (no entry in
  `spec/builtins.json`; only a commented-out line at
  `contextual.gleam:1284`) and was removed, with
  `notes/classes-as-records.md` corrected. The frontmatter `verify`
  grep was aligned with the candidate table (`keys` dropped,
  `fold`/`merge` added) and exits 0; `world_lint` is clean.

## Revised plan (for reference)

- **Phase 0a** — row order: answered (above). Remaining: confirm the
  open-row form maps to a fresh quantified row var (`q(key)`).
- **Phase 0b** — contract fix: open-row form in `type_grammar`
  (`"rows": [...]` plus optional `"tail": {"t": "var", "key": N}`;
  omitted = closed), `kind`/`callbacks` split. Exit criterion: a
  paper type-check of `record_fields` and `record_merge`.
- **Phase 1** — `record_fields` only (pure, total, arity 1), sorted;
  suite: empty, unit, one-field, many-field, open-row argument.
- **Phase 2** — `record_merge` typed by the row rule from 0a.
- **Phase 3** — `record_get` with literal-label typing; plus
  `record_to_pairs` and homogeneous `record_map`.
- **Phase 4 (gated)** — `record_fold` (`callbacks: "all"`),
  `record_set`. **Phase 5 (deferred)** — surface sugar `{..a, ..b}`.

## Open questions — please answer each

1. **The row-union rule (Phase 0b, the core).** Paper-check
   `record_fields` and `record_merge` against the proposed open-row
   form. Propose the unification rule that makes
   `record_merge(r1, r2) -> Record(merge(r1, r2))` typeable in this
   kindless system, or refute the form and propose another.
2. **Is `record_fields` alone worth shipping first?** De-risking
   step, or a half-reflection that tempts misuse?
3. **Literal-label typing for `record_get`.** Acceptable precedent
   for a term-inspecting, non-uniform rule? Should variable labels
   always be a named diagnostic, or is there a middle ground
   (statically-known labels via constants, etc.)?
4. **Non-identifier labels.** Reject or emit a run-time label that is
   not a valid identifier (a record no surface syntax can write)?
   How should error messages print it?
5. **Cross-runtime JS safety.** We require own-property checks
   (`__proto__`, `constructor`, `toString`) and explicit sorting in
   both backends. Sufficient, or is there a subtler parity trap?
6. **`record_map` / `record_to_pairs` in Phase 3.** Nearly free once
   the open-row form lands — ship with `record_get`, or gate them too?
7. **The gating bar.** Fold/`record_set` gated behind a second and
   third caller that are not `merge`; `Dynamic` rejected outright.
   Any caller we've missed that would justify moving either earlier?

## What we do not need re-litigated

Row order (order-insensitive unification, sorted is forced), fold/map
being `reentrant` with `callbacks: "all"`, the `!capture` precedent,
and union reflection = no — unless you have a counter-example we
missed.

## Requested output

For each question: a verdict (accept / amend / reject) and, where
you amend, the concrete text or rule you would put in the proposal.
If Phase 0b is sound, say so explicitly so we can start Phase 1.
