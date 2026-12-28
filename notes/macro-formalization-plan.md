---
name: macro-formalization-plan
description: Normative property source for the EYG macro system — Tier 1 transformers as shipped and Tier 2 binder-introducing hygiene — and for its Lean mirror in formal/lean/Theorems.lean, following the class-dictionary precedent (notes/metatheory-class-dictionaries.md).
date: 2026-12-28
---

# Macro formalization plan

The macro system is two tiers. Tier 1 (transformer macros over a
syntax-as-data encoding, expanded before inference, no binder
introduction) is shipped. Tier 2 (binder-introducing hygiene via
`bind` / `mark` / `fresh` over a scope-stack decoder) is built under
this plan. This note is the normative rule source for the Lean
mirror in `formal/lean/Theorems.lean`, the way
`notes/metatheory-class-dictionaries.md` is for the class-dictionary
pass: the Lean file cites this note by line, and
`formal/lean/check.sh` re-reads the cited lines on every gate run.
Treat it as an interface: re-derive the citations in the same commit
when a rule line moves.

Design history: `notes/transformer-macros-plan.md` (Tier 1),
`notes/transformer-macros-tier2-hygiene-plan.md` (Tier 2),
`notes/transformer-macros-m0-findings.md`. Where a plan note and the
code disagree, the code is right and the note is fixed here.

## Pipeline (both tiers)

parse → expand (single phase) → class-dictionary pass →
`infer.check`. Expansion runs upstream of the class pass:
`packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam:60` (`with_macros`
checks the flag once, outside the walk) and
`packages/gleam_cli/src/eyg/cli/internal/macro_expand.gleam:85`
(`expand_transformers`). A failed expansion exits 1 without running
anything. Transformers never see inferred types: bodies are checked
like ordinary functions before expansion
(`macro_expand.gleam:222`, `check_all`), then evaluated at expansion
time over the syntax encoding.

## The properties

### P1 — Hygiene / capture-avoidance

Tier 1: no binder is introduced. Every `Let`/`Lambda` binder label in
a returned tree must occur as a binder label in the invocation's
argument encodings (head excluded); the check is a sound
over-approximation that misses only a coincident label already a
binder in the arguments
(`packages/gleam_analysis/src/eyg/analysis/macro_/syntax_encoding.gleam:688`,
`decode_checked`). Tier 2: binders marked `{bind: …}` / `{fresh: …}`
are minted tokens, renamed on output to `label_n` for the smallest
`n ≥ 1` such that `label_n` occurs nowhere in the returned tree or
the invocation's argument encodings; `mark` references resolve to
the innermost active `{bind: …}` binder with matching label, and
unmarked references resolve downstream by inference, never to an
introduced binder. Renaming, not erasure, is what makes the emitted
tree hygienic.

### P2 — Determinism

Encoding the same tree twice produces structurally identical
output, and decoding a plain-binder tree returns a structurally
identical tree: Tier 1 mints no tokens at all
(`syntax_encoding.gleam:99`, `encode`; `:138`, `decode`). Tier 2
minting is pre-order depth-first and the rename choice is a pure
function of the tree and the argument encodings, so decoding the same
returned tree twice produces a structurally identical tree.
Expansion is a function of the tree alone — no counters, no
gensym — so expanded programs hash identically for the same source.

### P3 — Termination

Fuel is per program, not per site: one budget of 32 for the whole
expansion, decremented by every transformer invocation
(`packages/gleam_analysis/src/eyg/analysis/macro_/expand.gleam:35`,
`fuel`; `macro_expand.gleam:860`, `invoke_transformer`
`invoke_transformer`), with an exhaustion diagnostic naming the
bound and the invocation chain. Single-invocation work is bounded by
the interpreter step budget
(`macro_expand.gleam:38`, `step_budget`;
`packages/gleam_interpreter/src/eyg/interpreter/expression.gleam:97`,
`call_with_budget`). Fuel bounds invocation chains, not steps inside
one invocation; local transformers accept that risk, imported ones do
not ship without the budget.

### P4 — Soundness: no invented names or references

A returned `Reference` is accepted only if that exact reference value
occurs in the invocation's expanded argument subtree or in the
transformer's own definition term
(`macro_expand.gleam:952`, `check_returned_references`). Unbound
variable names surface as inference errors at the re-stamped
invocation meta, never as silent holes. Decode failures are expansion
errors naming the transformer and the offending encoding
(`syntax_encoding.gleam:51`, `fail`).

### P5 — Effect gating

Transformer bodies contain no `Perform` or `Handle` node and declare
`effects: []`; both are rejected at collection
(`expand.gleam:128`, the effects check; `:157`, `body_has_effects`).
Evaluation runs with an empty effect set through the budgeted entry
points, so a `perform` that survives the static check is denied by
the sandbox (`macro_expand.gleam:12`, header; `expression.gleam:97`).
`Perform`/`Handle` in a *returned* tree is not banned: it flows into
the normal pipeline. No new effect is added by either tier.

### P6 — Check environment mirrors evaluation environment

Each transformer body is checked against the top-level lets preceding
it in source order (imported transformers prepended in import
order), exactly the set its closure captures when evaluated
(`macro_expand.gleam:222`, `check_all_from`; `:333`, `build_context`).
A helper defined below its transformer is out of scope for check and
evaluation alike; a transformer defined below its invocation is a
named expansion failure.

### P7 — Reference pinning and offline imports

Imported transformers resolve through the CID-pinned local store,
offline, exactly like instances
(`packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam:135`,
`resolve_imported_transformers`). A store miss, corrupt block, or
unpinned `@package:version` import is a named failure; expansion never
fetches from a hub. Pinning gates the transformer itself, and P4
gates what it returns.

### P8 — Shadowing

Value binders shadow a transformer name; a `Lambda` binder is the
macro's target. Collection takes the last duplicate label in source
order, and a local transformer shadows an imported one
(`expand.gleam:58`, `collect_transformers`).

## Tier 2 encoding additions (as shipped)

The shipped Tier 1 encoding is `Tagged` constructors with record
payloads (`syntax_encoding.gleam:99`, `encode`), not the
`{tag: …}` spelling of the original Tier 1 plan. Tier 2 spellings
follow the shipped shape:

- binder record `{bind: label}` / `{fresh: label}` — a single-field
  record in place of `{name: label}`
  (`syntax_encoding.gleam:426`, `decode_binder`);
- `mark` reference — a `Var` payload that is a record with exactly
  the fields `mark` and `name` (`syntax_encoding.gleam:252`,
  `decode_var`).

With `--macros-tier2` off (default), both spellings are rejected by
kind-specific checks before generic exact-field validation. With it
on, `decode` threads a kind-tagged scope stack: a binder scopes over
its `body` only (for `let`, not its `value`; for `lambda`, its
body). A `mark` naming an active `fresh` binder fails as naming a
`fresh` binder; a `mark` with no active binder fails as dangling;
an unused `bind` is allowed. Plain `{name: …}` binders remain subject
to the P1 introduction check; introduced binders are exempt.

## Lean mirror

`formal/lean/Theorems.lean` gains a macro section mirroring
`syntax_encoding.gleam` (encode/decode, binder-introduction check)
and the Tier 2 scope-stack decoder, plus the fuel and step-budget
shapes. Theses, one per property:

- `macro_decode_encode`, `macro_decode_deterministic` — P2 for plain
  binders (decode after encode is the identity; decoding is a function
  of the tree alone).
- `macro_no_introduction` — P1: a returned binder label absent from
  the argument binders is rejected by the check.
- `macro_rename_fresh` — P1 Tier 2: the chosen `label_n` occurs
  nowhere in the forbidden set.
- `macro_rename_deterministic` — P2 Tier 2: the rename choice is a
  pure function of label and forbidden set.
- `macro_mark_resolves`, `macro_mark_never_fresh` — P1 Tier 2: a
  `mark` resolves to the innermost active `bind` with matching
  label, never to a `fresh` or a plain binder.
- `macro_no_invented_reference`, `macro_returned_refs_sound` — P4:
  every returned reference occurs in an expanded argument or in the
  transformer's own definition.
- `checkExpanded_sound`, `checkExpanded_complete` — P4: the fragment
  well-formedness checker accepts exactly the well-formed trees.
- `macro_expanded_fails_with_named_error`, `macro_refs_failure_named`,
  `macro_decode_failure_named` — P4: rejected trees fail with a named
  error, never silently.
- `macro_expandF_zero`, `macro_expandF_succ`,
  `macro_normal_form_stable`, `macro_budget_fuel_same_stepper` — P3:
  fuel is per program and spent only on a redex; the per-invocation
  step budget drives the same stepper.
- `macro_beta_preserves_vars` — P3's stepper never invents a name.
- `macro_expand_deterministic`, `macro_pipeline_deterministic` — P2:
  expansion is a pure function of the tree and the fuel.
- `macro_effects_banned` — P5: a body containing a `Perform` or
  `Handle` is rejected at collection.
- `macro_empty_effect_backstop`,
  `macro_backstop_never_admits_effect` — P5: evaluation with an empty
  effect set denies any `Perform`/`Handle` that survives the static
  gate.
- `macro_env_traversals_agree`, `macro_check_env_mirrors_eval_env`,
  `macro_env_only_from_above` — P6: check and evaluation environments
  are two traversals of the same source-ordered spine; a helper
  defined below its transformer is out of scope.
- `macro_unpinned_import_rejected`,
  `macro_imported_transformer_accepted_imp_pinned_and_stored` — P7:
  acceptance implies a CID-pinned reference present in the local store;
  no hub fetch is part of the decision.
- `macro_last_definition_wins`, `macro_binder_shadows_transformer`,
  `macro_transformer_only_when_unshadowed`,
  `macro_local_shadows_imported` — P8: last duplicate label wins;
  value binders shadow transformer names; local transformers shadow
  imported ones.

The mirror models the binder/var fragment of the IR (the part hygiene
is about) with an `other` catch-all, as the class mirror does for
`Expr`; it does not model inference itself, the interpreter loop's
internals, or the CID store's I/O. Those halves are obligations, not
theorems, and are listed in the file header.

## Milestones

| Milestone | Work | Exit criteria |
|---|---|---|
| F1 | This note | `bin/agent/audit.sh` exits 0; every property cites a file:line that exists |
| F2 | Lean mirror of Tier 1 (P1–P5) | `formal/lean/check.sh` passes; no `sorry` |
| F3 | Tier 2 decoder + flag + Gleam tests | `bin/agent/gate.sh gleam_analysis gleam_cli` PASS; Tier 1 rejection tests green with flag off |
| F4 | Lean mirror of Tier 2 (P1 hygiene, P2 determinism) | `formal/lean/check.sh` passes; no `sorry` |
| F5 | Full gate | `eyg script entry.eyg` passes; `bin/agent/audit.sh` exits 0 |
