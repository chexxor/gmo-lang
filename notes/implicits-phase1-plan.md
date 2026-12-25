---
name: implicits-phase1-plan
description: Detailed phase-1 plan for modular implicits in EYG: resolution order, kind variables, fuel default, and sequencing. Builds on notes/implicits-modular-plan.md and the spike/implicits/ spikes.
date: 2026-12-25
---

# Phase 1 detailed plan: modular implicits

Source plans: `notes/implicits-modular-plan.md` (second and third
passes, Decisions 2026-12-25) and
`notes/implicits-fomega-coherent-plan.md`. This document pins the
four open items those passes left: resolution order, kind
variables, the fuel default, and sequencing. It is a plan only;
nothing here is implemented in `packages/`.

Decisions taken as inputs (not re-opened here): class
declarations live in source syntax; effects in instances are
allowed for direct instances (Random generators, Now relative
rendering) and rejected for functor-shaped candidates;
termination is by fuel, user-visible.

## Revised take: dictionary-first (2026-12-25 specialist review)

A type-theory review of the `add` example reframed the
problem. Recorded here so the spikes below test the
right thing; where it conflicts with §1, §1 is flagged
as under review, not silently superseded.

- **Explicit dictionary arguments do the specialising,
  for free.** A dictionary is a record of functions;
  `add(d, x, y)` infers `{op: a -> a -> a} -> a -> a -> a`,
  and applying it to `add_int : {op: Int -> Int -> Int}`
  unifies `a := Int` before argument checking. That is
  ordinary row unification plus `let`-generalisation —
  no resolution mechanism, no new inference machinery.
  The convention is: dictionary first, instances named
  `op_type` (`add_int`, `add_float`).
- **Open-row check — the one inference change worth
  making.** Records are rows (`RowExtend(..., Empty)`),
  but rows are currently closed. Letting a function
  expecting `{op: a -> a -> a}` accept `{op: …, zero: 0}`
  (width polymorphism, not subtyping) buys dictionary
  composition. Whether unification already does this is
  **unverified** — the dictionary-insertion spike must
  test it before any toolchain change.
- **Dictionary algebra is code, not syntax.** No record
  extension/spread exists; deriving a dictionary is an
  ordinary generalised function (`monoid_for_ord`), and
  combinators (`pair`, `wrapped_as_string`, `on_first`)
  are how composite instances are built. Document each
  constructor's expected shape.
- **Boundary policy.** A dictionary is a record of
  functions; a host boundary can only decode schema'd
  data. Do not pass dictionaries into effects as payloads;
  let the host supply the *operation* as an effect whose
  handler is the host builtin, keeping the dictionary in
  EYG. An untyped-side dictionary is shape-validated once,
  at the boundary; later uses are unchecked.
- **Literal-rewrite vs resolution — under review.** The
  specialist's claim: `add(1, 2)` should be a parser
  rewrite keyed on *literal types only* (observable before
  inference) — no search, no overlap, no coherence
  obligation, and anything not syntactically determinable
  stays an error telling the user to write the dictionary
  explicitly. General type-directed resolution is
  explicitly rejected: structural rows overlap everywhere
  (`{a: t}` and `..rest`), making coherence unprovable.
  This conflicts with the §1 resolution-order pin; the
  dictionary-insertion spike must show whether literal
  rewrite + explicit dictionaries cover the cases §1
  was built for, before §1 is retired or kept.
- **Expressibility boundary.** Multi-parameter classes
  (`Convert a b`, `Monoid a`) are record dictionaries;
  quantified methods (`Functor`'s `∀b`, rank-2 fields)
  are not, and mostly need not be: `map(list, f)` is
  plain polymorphism since `List` is built-in. This
  reinforces the third-pass verdict — no ascriptions
  needed for phase 1.

## 1. Resolution order vs inference — pinned rule

**Rule: resolve at the nearest generalisation point; within a
let-body, outer-first, with an arguments-first fallback when
the outer call is ambiguous.**

`levels_j` generalises at `let` (`binding.gen`, `l > level`
test), so resolution must not run before the generalisation
point that would fix the type variables it depends on — the
paper's §5.1 delay. But within one let-body, inference is
outside-in: `sqrt(double x)` resolves outer-first because
`sqrt` has exactly one candidate (float only), and the
spike (`spike/order.gleam#resolve_left_to_right`) accepts it.

The asymmetry is real and documented, not hidden:
`double(sqrt x)` fails outer-first because `double` has two
candidates (int, float) and resolves only when the argument
type is known. The fallback — when the outer call is
ambiguous, resolve arguments first, then retry the outer
call with the type the inner call determined
(`spike/order.gleam#resolve_breadth_first`) — accepts both
forms at the cost of one extra traversal of the argument
list in the ambiguous case only. That cost is bounded (one
level of lookahead per ambiguous call, not a full
breadth-first search), so it is pinned over both pure
left-to-right (incomplete, silent asymmetry) and full
breadth-first search (unbounded candidate explosion on
nested functors).

**Cost verdict (2026-12-25).** Attempt-counting variants
(`order.resolve_left_to_right_counted` /
`resolve_breadth_first_counted`) confirm the bound:
`sqrt(double x)` costs 2 attempts under both strategies;
`double(sqrt x)` costs 1 attempt and fails left-to-right,
but 3 attempts and succeeds with the fallback — one
extra argument traversal plus one outer retry. The
fallback is therefore pinned as the cheap fix, not a
full breadth-first search.

Consequences for implementation:

- Resolution runs after inference has unified the
  call-site arguments, at the `let` generalisation point
  that encloses the hole — never before.
- The arguments-first fallback is attempted at most once
  per hole, on the *direct* arguments only; deeper nesting
  recurses through the same rule.
- Diagnostics name the ambiguous candidate and the
  unresolved type variable (e.g. `double` between int
  and float), not a bare "could not resolve".

## 2. Kind variables — scope

Closed kinds (`*`, `κ → κ`) need no ascriptions: the
kinding × generalisation spike
(`spike/kind_gen.gleam`, 23 tests passing 2026-12-25) shows
`gen`/`instantiate` preserve kinds and the level test never
consults them. Kind variables (a variable *for* a kind,
e.g. `κ` in `α : κ`) are where the risk lives: a kind
variable's kind can depend on a type variable that does
*not* generalise (created at or above the closing level),
so generalising the kind variable would capture a variable
that stays in scope.

**Scope pinned:**

- A generalised type variable's kind must be *closed* —
  mention no type variable that does not itself generalise.
  Generalisation of a kind variable whose kind depends on a
  captured variable is rejected at the generalisation
  point, with a diagnostic naming the captured variable.
- Kind variables are inferred, never written, in phase 1.
  Ascriptions become necessary only if a real program needs
  a kind that mentions a captured variable; that is the
  phase-2 trigger, not a phase-1 requirement.
- The kind-variables spike (next task) models this rule
  against `kind_gen.gleam` before any toolchain change:
  generalise a `∀κ. α : κ` scheme where `α` is captured
  and show the rejection; generalise where `α` generalises
  and show acceptance.

**Spike verdict (2026-12-25).** `spike/kind_vars.gleam`
(5 tests, 28 total passing) confirms the rule: a kind
variable generalises with its type variable; a captured
kind variable inside a kind — directly or under an
`Arrow` — blocks generalisation with
`CapturedKindVar`; instantiation maps each kind variable
to one fresh name consistently. Ascriptions are therefore
not needed for phase 1 inference of kind variables
themselves — only for a program whose kind genuinely
mentions a captured variable, which is exactly the
phase-2 trigger pinned above.

## 3. Fuel — default and visibility

**Default fuel: 32 resolution steps, user-overridable.**

Rationale: real functor chains (`Show_list`, `Show_option`,
…) nest a handful of layers; 32 is generous while still
bounding pathological cases like `Show_it` (the identity
functor that strips nothing, `spike/termination.gleam`)
to a fast, diagnosable exhaustion. The bound is
**user-visible**: exhaustion reports the bound and the
unresolved constraint, e.g. `resolution fuel exhausted
(32): no candidate for Show_it(List Int) after 32 steps` —
never a bare "could not resolve", and never confused with
`Termination` (strictly-smaller rejection) or
`NoCandidate`. The `Show_it` test pins this: with the
default bound it exhausts; with an explicit small bound
the diagnostic names that bound instead.

Fuel is for now (operator decision). Strictly-smaller
constraints remain the completeness-preserving
alternative; revisit only if fuel exhaustion shows up in
real programs, at which point the strictly-smaller spike
(`termination.resolve_strictly_smaller`) is the baseline.

## 4. Sequencing

1. Kind-variables spike (this goal) — de-risks §2.
2. Fuel/Show_it test (this goal) — pins §3's visibility.
3. Resolution-order spike (this goal) — pins §1's fallback
   cost on nested calls.
4. Source-syntax class declarations — parser + elaboration
   only after 1–3; the JSON table stays the interim form
   until then. Out of scope for this goal.
5. Phase 1 implementation in `packages/` — after the
   spikes and a design review against this document.

## Rejected alternatives

- **Pure left-to-right resolution.** Incomplete: rejects
  `double(sqrt x)` for no principled reason (spike M2).
- **Full breadth-first search.** Pays for candidate
  explosion on every hole, not just ambiguous ones; the
  one-level fallback gets the same acceptance.
- **Resolving before the generalisation point.** Breaks
  the paper's §5.1 delay; type variables the resolution
  depends on are still unbound.
- **Strictly-smaller termination in phase 1.** More
  complete, but the fuel spike already models exhaustion
  distinctly from rejection; fuel is the operator's
  decision and the simpler first cut.
- **Written kind ascriptions in phase 1.** Closed kinds
  are inferred; kind variables are rejected when they
  would capture. Ascriptions wait for a phase-2 trigger.
- **Effects in functor-shaped candidates.** Rejected by
  the §3.3.2 alias-coherence argument, even though direct
  instances may carry effect rows.

## Editor / LSP impact (2026-12-25)

Assessment of grout, the LSP, and structured editors
(`~/Git/eyg-structured-editors/`, `feat/structured-editors`
`fb87c4ec`) against dictionary insertion and hygienic
macro expansion: `notes/grout-macro-dictionary-impact.md`.
Headline: both features can land downstream of parsing,
leaving grout's document model, shards, membranes, and
the LSP protocol core unchanged; the hard parts are
span/origin threading through expansion and the LSP's
pure-context `Lookup` boundary.

## Housekeeping (flagged, not decided here)

- `spike/implicits/manifest.toml` is untracked (generated
  by `gleam build`); decide whether generated manifests
  are tracked before the next spike lands.
- `feat/structured-editors` remains unmerged by operator
  decision; do not merge without a decision.
