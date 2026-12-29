---
name: implicits-modular-plan
description: Implementation plan for modular implicits (arXiv:1512.01895) in EYG, built on the existing class-dictionary pass.
date: 2026-12-25
---

# Modular implicits for EYG — implementation plan

Source: White, Bour & Yallop, *Modular implicits*,
[arXiv:1512.01895](https://arxiv.org/abs/1512.01895) (ML/OCaml 2014,
EPTCS 198). The paper designs an extension to OCaml: type-directed
implicit **module** parameters, elaborated into first-class functors.
This plan does not port OCaml. It asks what survives the translation
to EYG, which has no modules, no functors, no type members, one kind,
and an inference-based checker with an existing class-dictionary
elaborator (`languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam`,
driven from `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam`).

**Status: plan only.** Nothing in this note is implemented. Syntax in
the examples below is *proposed* surface syntax, marked as such; the
desugaring targets are ordinary EYG IR (`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam`)
that exists today.

## What the paper contributes, in one paragraph each

- **Explicit implicit parameters, no inference of constraints**
  (§1.2, §2.1). A function that needs an implicit argument declares
  it, e.g. `let show {S:Show} x = S.show x`. Because the requirement
  is written down, resolution happens only at call sites, and
  Haskell's coherence problem from inferring constraints (§4.1)
  does not arise. EYG's class pass already has this shape: a hole is
  a use site, not an inferred constraint.
- **Constraint generation, then search** (§2.2). Replace the
  implicit parameter's type members with fresh variables, unify the
  remaining function type with the call-site arguments, then search
  the *implicit search space* (lexically bound implicit modules,
  `open implicit` paths, and implicit parameters in scope) for a
  candidate whose signature matches and whose constraints hold.
  Functors are tried recursively: `Show_list(S)` is a candidate
  when `S` satisfies the residual constraint.
- **Uniqueness, not canonicity** (§2.2.2, §4). Resolution must
  return *the* unique candidate; ambiguity is an error. This buys
  local instances and overlapping instances (§3.7, §3.8) at the
  price of a search that must be shown to terminate.
- **Termination by strictly-smaller constraints** (§2.2.2). When
  the same functor is applied twice in one resolution, the inner
  application must meet a strictly smaller constraint set
  (pointwise ≤, at least one strictly <) than the outer. `Show_it`,
  which re-asks for `Show` at the same type, is rejected; `Show_list`
  applied twice to `int list list` is accepted because
  `S.t = int list list` reduces to `R.t = int list`.
- **Elaboration to first-class functors** (§2.3). `{M:S} -> t`
  becomes `(module functor (M:S) -> sig val value : t end)`, an
  application `f{M}` unpacks and projects, and `open implicit`
  disappears. §2.4 argues functors (not module-valued functions)
  are needed for higher-rank and higher-kinded polymorphism.
- **Order dependence is managed, not solved** (§5.1). Resolution
  is delayed until the nearest enclosing generalisation point, with
  left-to-right guarantees within one expression. `sqrt(double x)`
  resolves; `double(sqrt x)` is ambiguous unless annotated or
  lifted into a `let`.
- **Features that fall out of modules**: inheritance via module
  aliases (§3.3), constructor classes (§3.4), multi-parameter
  classes (§3.5), associated types (§3.6), backtracking (§3.7),
  structural (not nominal) matching (§3.9).

## Where EYG differs, and what that forces

| Paper mechanism | EYG reality | Consequence for the plan |
|---|---|---|
| Module types as signatures | A class is a **record row** in a JSON table (`--classes`), no source syntax (`guides/use/class_dictionaries.md`) | Phase 1 keeps the table as the source of truth; source-level class declarations are a separate decision (see Open questions). |
| Modules / functors as instances | Instances are ordinary values in scope; a "functor" `Show_list{S}` is a value of shape `{t: ..., show: ...}` built from another dictionary | No pack/unpack IR node is needed for first-order implicits: desugar to explicit dictionary application. This is EYG's advantage over the paper's §2.3 target. |
| Type members `S.t`, abstract types | EYG types have one kind; no `Type -> Type` constructors | Constructor classes (`Monad` over `'a t`) and associated types are **not expressible** until a kind system exists. They are phase 2, gated on the F-omega plan. |
| Implicit parameters in the type | EYG has no type annotations except `extern` ascriptions | Implicit parameters must be a new surface form (below) or a table annotation on the function. |
| First-class functor elaboration | Interpreter is a CEK machine over `ir.Node`; adding pack/unpack is a language change | Deferred. Record-dictionary desugaring keeps the interpreter untouched. |
| `open implicit M` | EYG has `import`, but the class pass rewrites only the entry program today | Scope = enclosing `let`s + table entries, innermost-first (the existing precedence rule). Package-wide scope is an open question, not a phase-1 promise. |

## Proposed surface syntax (phase 1)

Only three additions, mirroring §2.1's three needs:

1. **Implicit parameter on a lambda**: `{name: class}` before the
   ordinary parameter list. `let show {S: show} (v) -> { S.show(v) }`
2. **Explicit implicit application**: `show{dict} v` — bypasses
   resolution, as in the paper.
3. **Local implicit binding**: `let implicit name = expr in body`
   — puts `name` in the search space for `body` only (§3.8).

Everything else — call sites, instance values — is today's EYG.
The implicit parameter is a *record-shaped dictionary parameter*:
the body uses it as an ordinary record (`S.show(v)`), exactly as
the class pass already treats a filled hole.

## How it maps onto the existing machinery

- **Parser / lexer** (`languages/gmo/packages/`): `{name: class}` as a
  lambda prefix and `let implicit` as a declaration form. Both are
  opt-in under the existing dialect switch (`--classes`); without
  the flag, `{` at lambda position and `let implicit` are parse
  errors, preserving today's behaviour. `grammar.md` and
  `languages/gmo/packages/gleam_parser/test/eyg/grammar_guide_test.gleam` must be
  updated in the same commit (the test reads the page).
- **Analysis** (`languages/gmo/packages/`): a new elaboration pass
  alongside `class_/elaborate.gleam`, or a generalisation of it.
  Steps: (1) infer with implicit parameters as ordinary record
  parameters, collecting call sites that omit the argument;
  (2) constraint generation — replace the class parameter with a
  fresh variable and unify the explicit arguments, as in §2.2.1;
  (3) search the scope (local bindings, then table), trying
  functor-shaped values recursively with the strictly-smaller
  termination check; (4) rewrite the call to an explicit
  application and **re-run inference**, accepting only a
  zero-error result — the invariant `accepted_programs_still_type_check`
  already pins for the class pass.
- **IR**: none new. The desugared program is `Apply`s over
  `Lambda`/`Variable`/`Select` nodes. This is the single biggest
  simplification relative to the paper, and the reason phase 1 is
  cheap: `languages/gmo/packages/` and both backends see an
  ordinary program.
- **Diagnostics**: extend `class_/elaborate.gleam#Failure` and
  `type_/binding/debug.gleam` rendering with `ambiguous`,
  `termination` (non-strictly-smaller functor application) and
  `undetermined` (call site inside a generic function, as today).
  Every report names the candidates found, per the existing
  "honest reports" tests.
- **CLI**: the pass runs where `elaborate.elaborate` runs today
  (`run`, `eval`, `check`, `compile`, `parse`, `script`,
  `eyg elaborate`), before anything executes; a half-rewritten
  program is not a program.

## Examples: user code and what it desugars to

### Example 1 — `show` over `int` and `int list` (implicit functor)

```eyg
// proposed surface syntax
let show_int = {show: (n) -> { !int_to_string(n) }}
let show_list = (inner) -> {
  {show: (xs) -> {
    !string_append("[", !string_append(inner.show(!list_head(xs)), "]"))}}
}
let show {S: show} (v) -> { S.show(v) }

show(5)
show([1, 2])
```

Resolution of `show(5)`: constraint `S` fits `int`, candidate
`show_int`. Resolution of `show([1, 2])`: no direct candidate for
`List`; try the functor `show_list`, generating the residual
constraint for its argument, satisfied by `show_int`. Desugared:

```eyg
// ordinary EYG, no implicit syntax left
let show_int = {show: (n) -> { !int_to_string(n) }}
let show_list = (inner) -> {
  {show: (xs) -> {
    !string_append("[", !string_append(inner.show(!list_head(xs)), "]"))}}
}
let show = (S, v) -> { S.show(v) }
show(show_int, 5)
show(show_list(show_int), [1, 2])
```

In IR terms the only change is one extra `Apply` level: the
call becomes `Apply(Apply(Variable("show"), Variable("show_int")), Integer(5))`,
and `Select("show")` on the dictionary replaces the hole. The
`let implicit` form is what puts `show_list` in the search space
for the second call; the paper's `Show_it` termination case is the
diagnostic the pass must produce when a functor re-asks at the
same constraint.

### Example 2 — local override: ascending vs descending sort

The paper's §3.8 example, in EYG shapes. `Ord` is the record
`{cmp: (a, a) -> Integer}`; `sort` takes an implicit `Ord`.

```eyg
// proposed surface syntax
let ord_int = {cmp: (a, b) -> { !int_sub(a, b) }}
let ord_int_rev = {cmp: (a, b) -> { !int_sub(b, a) }}
let sort {O: ord} (xs) -> { !list_sort(xs, O.cmp) }

let asc = sort([3, 1, 2])
let desc = let implicit ord = ord_int_rev in { sort([3, 1, 2]) }
```

Desugared: `sort(ord_int, [3, 1, 2])` and
`sort(ord_int_rev, [3, 1, 2])` — the `let implicit` binding is
removed by elaboration, its value inlined at the call site.
Explicit application `sort{ord_int_rev} [3, 1, 2]` desugars
identically, bypassing the search. This is the behaviour Haskell
cannot express without a second `sortBy`; in EYG it costs one
binding form.

### Example 3 — multi-parameter class: widening `option int` to `option float`

The paper's §3.5 `Widen` example. The class has two members,
`slim` and `wide`, and a `widen` field; the instance for `option`
is a functor taking a base `Widen` instance.

```eyg
// proposed surface syntax
let widen_int_float = {widen: (n) -> { !int_to_float(n) }}
let widen_opt = (base) -> {
  {widen: (v) -> {
    match v { Some(x) -> Some(base.widen(x)) | None -> None }}}
}
let widen {C: widen} (v) -> { C.widen(v) }

widen(Some(3))
```

Constraint generation yields `C` at `slim = List(option int)` /
`wide = option float` after unification; the functor `widen_opt`
reduces this to the base constraint, satisfied by
`widen_int_float`. Desugared:

```eyg
widen(widen_opt(widen_int_float), Some(3))
```

Note the EYG-specific limit: unlike the paper, the two members
are not *types* in the instance but fields of a record, so the
constraint is on the *value types of the arguments*, which the
existing inference already computes. That is why multi-parameter
classes are phase 1 while constructor classes are phase 2.

### Example 4 (deferred, phase 2) — `Monad` over `'a t`

```eyg
// NOT expressible until kinds exist
let map {M: monad} (m, f) -> { M.bind(m, (x) -> { M.return(f(x)) }) }
```

`M.t` is a type *constructor* applied to `'a` — EYG's type
language has one kind and no type application. This is the
paper's §3.4 constructor class. It needs the kind system from
the F-omega plan (`notes/implicits-fomega-coherent-plan.md`)
before it can be written down honestly, so it is listed here
only to mark the boundary.

## Phases and sequencing

1. **Phase 1 (this plan's core).** Implicit parameters as
   record-dictionary parameters, call-site resolution with
   strictly-smaller termination and uniqueness, `let implicit` and
   explicit application. No IR, interpreter, or backend change.
   Tests: corpus fixtures next to the class-pass tests in
   `languages/gmo/packages/`, CLI tests next to
   `class_holes_test.gleam`, and a fence-gated guide page.
   Sequencing vs class dictionaries: this generalises the hole
   mechanism (unbound class name) into declared parameters; the
   table-only path stays until source-level class declarations
   exist. The metatheory note's coherence rule (at most one
   dictionary per (class, head) in a scope) is *weakened* to the
   paper's uniqueness check — that is the point, and the Lean
   mirror's `Select`/`Fits` rules must be revisited when phase 1
   lands, not before.
2. **Phase 2.** Kinded type constructors and associated types
   (constructor classes, `Monad`). Gated on the F-omega plan;
   do not start from this note alone.
3. **Phase 3 (only if wanted).** Source-level class declarations
   replacing the JSON table; package-wide implicit scope
   (imported instances). Both are language decisions, not
   implementation details — escalate before starting.

## Second pass (2026-12-25)

Spikes in `spike/implicits/` (17 tests pass:
`gleam test --target javascript --runtime bun`); inventory in
`notes/implicits-open-questions-inventory.md`. Status per open question:

- **Termination — decided, spike-backed.** Strictly-smaller is
  the primary rule (paper §2.2.2, same-functor comparison only):
  `spike/termination.gleam` accepts `Show_list(Show_list(Show_int))`
  and rejects `Show_it` as `Termination`. A fuel bound is kept
  only as a backstop, and its exhaustion is a *distinct* diagnostic
  (`OutOfFuel`), never silently treated as a termination rejection
  or a no-candidate report. This matches the Lean mirror, where
  fuel exhaustion is the `stuck` constructor and fuel monotonicity
  is proved (`formal/lean/Theorems.lean`).
- **Resolution order — decided, spike-backed.** Pin the paper's
  rule: resolve at the nearest enclosing generalisation point
  (`let` in `levels_j`), left-to-right within one expression.
  `spike/order.gleam` shows left-to-right resolves `sqrt(double x)`
  and rejects `double(sqrt x)` as `Ambiguous`, while a breadth-first
  variant accepts both — the asymmetry is an ordering choice, not
  a type fact. Breadth-first is deferred; trigger: user reports of
  `double(sqrt x)`-style rejections in practice. Note the class pass
  today resolves only after a whole-program first pass
  (`elaborate.gleam`); phase 1 must resolve before generalisation,
  which is a real change to that two-pass shape.
- **Compositionality / scope — decided for phase 1, spike-backed.**
  Scope is lexical `let implicit` + class table + published
  `External`s (the existing `references` mechanism). `spike/scope.gleam`
  pins precedence local > table > published and `Ambiguous` for
  two published entries under one name (already `Failure.Ambiguous`).
  `open implicit` is deferred; trigger: modules/packages with an
  exported implicit set (phase 3).
- **Where class declarations live — recommendation, operator call.**
  Phase 1 stays table-driven: the table is already the published
  form (`opt_in.elaborate_tree` pins it by CID/lockfile). Source-level
  class declarations are deferred; trigger: phase 1 lands and a class
  needs inheritance or associated types the table row cannot express.
  This is a language decision — flagged for the operator, not decided
  here.
- **Effects in instances — recommendation, operator call.** Analysis:
  `elaborate`'s second inference pass re-checks the rewritten program
  and effect rows come from `unify.gleam#rewrite_effect`, so a direct
  dictionary field that `perform`s is checkable today. Recommendation:
  allow impure *direct* instances; require pure *functor-shaped*
  candidates (the paper's §3.3.2 alias-coherence argument). Language/
  security decision — flagged for the operator, deferred until the
  phase 1 design review.

## Third pass: kinds without ascriptions (2026-12-25)

Follow-up analysis of how much syntax and type inference a kind
system needs, and how far the effort gets with no user-written
type ascriptions (EYG's ascriptions today are the minimal
`name | (ascription)` grammar after `extern`, parsed from text
by `extern_ascription.gleam` against a closed name set).

- **Kinds are mostly an inference-layer change.** A kinded type
  representation (`*`, `κ → κ`, type operators, type
  application, type lambdas), a `Γ ⊢ τ : κ` pass before term
  inference, and kind-aware unification/generalisation in
  `levels_j`. The kinding judgment itself is tractable
  (`spike/kinds.gleam`); the risk is its interaction with
  level-indexed generalisation, which is where a future spike
  should measure. IR, interpreter and backends are untouched
  if elaboration threads givens through ordinary
  `Apply`/`Lambda`.
- **Without ascriptions, phase 1 is unaffected.** Kinds of
  constructors (`List : * → *`) live in the `--classes` table
  and are inferred during unification, the way effect rows
  already are. Higher-kinded instances are functor-shaped
  dictionary values; resolution is by record shape and
  constraint stripping, not by matching written `∀[α:κ]`.
  Multi-parameter and associated types stay record-encoded.
  Call-site omission is the resolution trigger; no `::` needed.
- **What ascriptions uniquely buy** (deferred, operator call):
  type variables and higher-rank annotations, the F-ω
  ascription trigger, and named kind-mismatch diagnostics.
  Without them, some first-class polymorphic programs need
  `let`-lifting workarounds and ambiguous resolutions surface
  as unification failures.
- **Packets import cleanly for inferred kinds.** Imports are
  inlined IR (`inline.gleam#resolve`); inference runs over the
  whole inlined tree, so kinds are re-derived at the import
  site, never serialized. The trouble is confined to the
  CID-keyed `binding.Poly` dictionary for published externals
  and class instances: `t.Type(var)` carries no kind
  annotations, and `instance_types` only answers `Content`/
  `Pinned` references. Either enrich `Poly` with kinds or
  re-infer from the fetched source module instead of trusting
  a stored `type_`. Written type binders would additionally
  need parser and ascription-encoding changes.

## Decisions (operator, 2026-12-25)

- **Class declarations live in source syntax.** The JSON table
  is an interim/published encoding only; source declarations
  are authoritative and the table is derived/generated from
  them once the syntax lands. Supersedes the "table as the
  published form" recommendation above.
- **Effects in instances: use-case-gated, not blanket
  allowed or rejected.** An effect-performing dictionary field
  is permitted only where a realistic, practical use-case a
  human would want is found and recorded (see the use-case
  hunt task). Until such a case is evidenced, treat
  non-pure instances as not-yet-allowed rather than
  silently carrying their effect rows through.
- **Termination uses fuel, and the bound is user-visible.**
  Resolution carries an explicit fuel bound; when it is
  exhausted the diagnostic names the bound and the
  unresolved constraint instead of reporting a bare
  "could not resolve". Fuel is for now; strictly-smaller
  constraints remain the completeness-preserving alternative
  if fuel proves too lossy in practice.

## Effects-in-instances: use-case verdict (2026-12-25)

**Found — effects in instances are allowed for direct
instances, gated on the cases below.** Two realistic,
practical use-cases a human would want, both unworkable
without threading state through every call site:

- **Random generators.** A `gen(a)` class whose field
  `gen: () -> a` performs `Random` to produce sample
  values (property-test data, dice, ids). Making it pure
  would force every use site to thread a seed or a
  generator state — exactly what the class exists to hide.
- **Relative rendering.** A `show`/`render(a)` instance
  for timestamps that performs `Now` to render "3 days
  ago" instead of a raw epoch. Threading "now" through
  every call site is the same defect in milder form.

A third, weaker candidate (`default` instances reading a
config file via `ReadFile`) is plausible but not needed
for the gate. Gate as decided: direct instances may carry
effect rows, checked by the second inference pass; 
functor-shaped (higher-kinded) candidates stay pure,
per the paper's §3.3.2 alias-coherence argument.

## Kinding × generalisation spike verdict (2026-12-25)

`spike/implicits/src/spike/kind_gen.gleam` (6 new tests,
23 total passing) models `binding.gen`/`instantiate`
with each type variable carrying both a level and a
kind. Result: **kinds can stay table-driven and
inferred — no ascriptions needed for this layer.**
`gen` preserves kinds for both generalised and captured
variables; `instantiate` gives fresh variables the same
kinds; `kind_of` then accepts operator applications
and rejects `*`-kinded variables used as operators and
wrong-kind arguments. The level test (`l > level`) never
consults the kind, so the two mechanisms compose
without interference — *for closed kinds* (`*` and
`κ → κ` only). The flagged risk only materialises
with kind variables, whose kinds can depend on
variables that do not generalise. Ascriptions remain
necessary only for kind variables, higher-rank
annotations, and user control over kinds — not for
phase 1.

## Open questions (original, 2026-12-25 first pass)

- Where do class declarations live: JSON table (today), source
  syntax, or both with the table as the published form? The
  paper's module types are in-language; EYG's table is not.
  *Resolved 2026-12-25: source syntax — see Decisions above.*
- Resolution order vs inference (§5.1): the paper delays
  resolution to the nearest generalisation point. EYG's
  `levels_j` inference generalises at `let`; pin the rule and
  document the `double(sqrt x)`-style asymmetry, or pay for a
  breadth-first search.
- Termination: strictly-smaller constraints (paper) vs a fuel
  bound (the Lean mirror's `stuck` constructor already models
  fuel). Fuel is easier to implement and honest; strictly-smaller
  is more complete. Pick one and test the `Show_it` case.
  *Resolved 2026-12-25: fuel, user-visible — see Decisions above.*
- Compositionality across packages: the class pass rewrites only
  the entry program. Implicit instances from imported modules
  need a rule for which module's candidate wins; until then,
  scope is lexical + table, as today.
- Effects in instances: a dictionary field may `perform`. The
  paper assumes pure functors (value restriction, §3.3.2).
  EYG effect rows make this checkable at elaboration time —
  decide whether non-pure instances are rejected or allowed
  with the row carried through.
  *Resolved 2026-12-25: use-case-gated, gate passed for
direct instances — see Decisions and use-case verdict above.*
- Is `let implicit` enough, or is `open implicit` needed once
  modules exist? EYG has no modules; revisit only with phase 3.

## Rejected alternatives

- **Porting the paper's functor elaboration.** Needs pack/unpack
  IR nodes and a second elaboration target; EYG's record
  dictionaries already express the first-order cases, and the
  functor target only pays off for higher-rank/kinded cases
  (phase 2).
- **Inferring implicit parameters from use** (Haskell style).
  Breaks coherence without canonicity (§4.1) and would change
  the meaning of existing programs; the paper's whole point is
  to require them explicitly.
- **Scala-style specificity ordering** for overlapping
  candidates. The paper rejects it for predictability; EYG's
  existing rule is ambiguity-is-an-error, and keeping it makes
  the diagnostics honest.
