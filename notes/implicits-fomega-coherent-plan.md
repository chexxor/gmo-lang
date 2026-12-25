---
name: implicits-fomega-coherent-plan
description: Implementation plan for System F-omega with coherent implicit resolution (arXiv:2503.23904) in EYG, compared with the modular-implicits plan.
date: 2026-12-25
---

# System F-omega with coherent implicit resolution — plan for EYG

Source: Eugène Flesselle, *System F^omega with Coherent Implicit
Resolution*, [arXiv:2503.23904](https://arxiv.org/abs/2503.23904)
(Onward! 2024). A short paper: it presents the declarative
calculus `F^omega_CCI`, mechanised in Coq, and is explicit that
the algorithmic formulation — complete but not necessarily
terminating — is ongoing work, as is adapting it to higher
kinds. This plan takes that status seriously: it plans the
*declarative* core and the *prerequisite* kind system, and it
does not promise a terminating search.

**Status: plan only.** Nothing here is implemented. Syntax in
the examples is proposed, not EYG. The desugaring in §Examples
is the elaboration the paper leaves out ("typically also gives
the elaboration … Although omitted here in the interest of
space") — i.e. the Cochis-style explicit-application elaboration
the paper builds on. Flag it as such wherever it appears.

## What the paper contributes

- **Uniform implicit binders for terms and types.** `λ(x:τ).e`
  vs `λ[x:τ].e` (context function), `Λ(α:κ).e` vs `Λ[α:κ].e`,
  with types `Π⟨τ1⟩.τ2` (explicit) and `τ1 ⇒ τ2` (implicit
  function type), `∀⟨α:κ⟩.τ` and `∀[α:κ].τ`. A context function
  *records its requirements* in its type, so a caller can be
  checked before any resolution happens.
- **Resolution is triggered only at ascriptions.** `e :: τ`
  triggers the judgment `Γ ⊩ τ ↝ τ'` ("Γ entails τ matches τ'").
  This is deliberately non-maximally-inserted (Coq-style): no
  subsumption rule, syntax-directedness and principal types
  survive. `let [x:τ] = e1 in e2` is sugar for applying a context
  function — the Scala `given`.
- **A declarative, focusing judgment.** `m-*` rules strip
  implicit binders from the left type (requiring the right to
  match the body and Γ to derive each requirement); `f-*` rules
  focus on the right type by introducing its binders into Γ;
  `lookup` finds `[x:τ] ∈ Γ`. Type-operator applications
  β-reduce; `m-equiv` closes on type equivalence
  `Γ ⊢ σ1 ≡ σ`.
- **Coherence by least depth.** The judgment is ambiguous
  (`lookup` and `m-all` choose freely); it is made unambiguous
  by taking derivations of *least depth*. Multiple minimal
  derivations = ambiguity error. No syntactic restrictions
  (no canonicity, no orphan rules, no specificity ordering) are
  introduced to make resolution work — that is the paper's
  whole claim against Cochis and the Haskell school.
- **Higher-kinded types throughout.** Kinds `κ ::= * | κ → κ`;
  `∀[α:κ]` binds a type constructor. The paper's §2 is, to
  its knowledge, the first formalisation of coherent implicit
  resolution with higher-kinded types.
- **Instances are first-class, overlapping, locally scoped and
  higher-order.** A given is a value like any other; the
  calculus imposes no scoping or overlap restrictions because
  coherence comes from the judgment, not from the instance
  discipline.

## What EYG lacks, and why this is a bigger lift than modular implicits

| Prerequisite | EYG today | Cost |
|---|---|---|
| Kinds `κ`, kind inference, `Γ ⊢ τ : κ` | One kind; `notes/classes-as-records.md`: "the type language has one kind" | New inference layer in `packages/gleam_analysis` |
| Type lambdas `λα:κ.τ`, type application `τ τ`, type equivalence `Γ ⊢ τ ≡ τ'` | No type-level expressions at all; types are built by unification only | New type syntax + reduction in `type_/unify.gleam` |
| Implicit binders in types (`⇒`, `∀[α:κ]`) | Function types are `(arg <?effect>) -> ret` only; no type variables are ever *written* (except `extern` ascriptions) | Surface syntax for type binders, or implicits stay table-driven |
| Ascription as a resolution trigger | `extern name : ascription` is the only written type, and it is a declaration, not an expression | New expression form `e :: τ` or a table-declared equivalent |
| The `⊩ ↝` judgment | The class pass pins a hole and searches by naming convention (`c_h` / `c_any`) | A proof-search pass; the class pass is not a stepping stone, it is a different algorithm |
| Elaboration | Class pass rewrites holes to existing bindings, re-runs inference | Needs the paper's omitted elaboration: resolved givens must be applied explicitly, threading them through the term |

Two further honest limits. First, resolution *is* type
inhabitation, undecidable in general (Sørensen & Urzyczyn,
cited by the paper); the paper's algorithm is complete but
**not necessarily terminating**. Any EYG implementation
therefore needs a fuel/depth bound, and a bound is a
completeness loss the paper explicitly accepts as an
implementation detail — the declarative spec stays complete,
the checker may say "could not resolve within fuel" for
programs the spec accepts. Second, the paper's higher-kinded
algorithmic adaptation is explicitly unfinished; phase 2 below
is research, not engineering.

## Mapping onto the pipeline

- **Parser / lexer**: implicit binders `λ[x:τ]`, `Λ[α:κ]`,
  ascription `::`, kind annotations. All behind a dialect flag
  like `--classes`; `grammar.md` + `grammar_guide_test.gleam`
  updated in the same commit.
- **Analysis**: a kind-inference pass before term inference
  (`Γ ⊢ τ : κ`), then term inference with `⇒`/`∀[α:κ]` types,
  then the resolution pass at ascription nodes. Resolution is
  a search over Γ's given bindings using the `m-*`/`f-*` rules,
  with least-depth bookkeeping: collect all derivations up to
  the current depth bound, take the minimal set, error on
  ties. The class pass is *not* reused; it can be retired once
  this exists, or kept as the table-driven front end.
- **IR**: the desugared term is ordinary `Apply`/`Lambda`
  (resolved givens are applied explicitly), so the interpreter
  and backends are untouched — *provided* elaboration threads
  givens through applications the way the class pass does. If
  resolution must insert givens at non-call sites, a new IR
  node would be needed; the paper's ascription-only trigger is
  what keeps this avoidable. That is a strong reason to keep
  the ascription trigger rather than maximally-inserted implicits.
- **Diagnostics**: `ambiguous` (multiple minimal derivations,
  naming them), `no derivation`, `fuel exhausted` (distinct
  from "no derivation" — the user must be able to tell a
  resource limit from a type error), `kind mismatch`.
- **CLI**: resolution runs as part of `check`/`run`/`compile`
  elaboration, before execution; failure exits 1 with no
  partial program, as with the class pass.

## Examples: user code and what it desugars to

### Example 1 — `summon`: resolution by ascription only

The paper's own example. `summon := Λ[α].λ[x:α].x` has type
`∀[α]. α ⇒ α`; an ascription asks Γ for a value of type `Int`.

```eyg
// proposed surface syntax
let summon = (implicit alpha, implicit x) -> { x }
let y = let [y: Integer] = 7 in { summon :: Integer }
```

Desugared (explicit application of the resolved given):

```eyg
let summon = (alpha, x) -> { x }
let y = summon(Integer, 7)
```

No other call site is touched: `summon` used without `::` stays
a context function. This is the paper's non-maximal insertion —
compare Scala, where `summon[Int]` would resolve everywhere.

### Example 2 — higher-order given: `Show[A] ⇒ Show[List[A]]`

The paper's opening example, in EYG shapes. The given is a
context function: it *requires* a `Show` for `A` and *provides*
one for `List(A)`.

```eyg
// proposed surface syntax
let show_list = (implicit a) -> (implicit show_a) -> {
  {show: (xs) -> {
    !string_append("[", !string_append(show_a.show(!list_head(xs)), "]"))}}
}
let show_int = {show: (n) -> { !int_to_string(n) }}
let s = show_list :: {show: (List(Integer)) -> String}
```

Resolution: `f-impl` introduces the requirement `show_a`, then
`lookup` finds `show_int` in Γ. Desugared:

```eyg
let s = show_list(Integer, show_int)
```

The residual requirement is discharged by lookup, not by
inference — the paper's `m-impl` + `lookup` pair. If two
`Show` givens for `Integer` were in Γ, both derivations have
the same depth and the checker reports ambiguity naming both —
the least-depth rule, not a specificity order.

### Example 3 — higher-kinded given: `Functor` over `'a t`

```eyg
// proposed surface syntax
let functor_list = {map: (f, xs) -> { !list_map(xs, f) }}
let map {F: functor} (f, c) -> { F.map(f, c) }
let r = map :: (Integer) -> List(Integer) -> List(String)
```

Here `F`'s type is a type *operator* applied to `Integer`:
`'a F.t`. Kinds make `F : * -> *` well-formed; `m-all`
instantiates `∀[α:*]` with `Integer`, `lookup` finds
`functor_list`. Desugared:

```eyg
let r = map(functor_list, (n) -> { !int_to_string(n) })
```

This is exactly the case the modular-implicits plan defers
(its Example 4): the difference is that F-omega *names the
kind*, so the checker can reject `functor_list` at a
`List` where a `* -> *` operator is required before search
even starts.

### Example 4 — local given shadowing (no canonicity needed)

```eyg
// proposed surface syntax
let ord_int = {cmp: (a, b) -> { !int_sub(a, b) }}
let ord_int_rev = {cmp: (a, b) -> { !int_sub(b, a) }}
let sorted = let [ord: ord] = ord_int_rev in {
  sort :: List(Integer) -> List(Integer) }
```

Resolution sees only the innermost given; `ord_int` is not in
Γ for this ascription. Desugared: `sort(ord_int_rev, ...)`.
Because coherence is a property of the judgment, not of a
global instance registry, two `ord` givens for `Integer` in
*different* scopes are fine, and two in the *same* scope are
fine too as long as least-depth resolution picks one — the
Haskell canonicity rule is unnecessary.

## Coherence and termination, honestly

- **Coherence** = every well-typed program has exactly one
  meaning, because the judgment admits a unique least-depth
  derivation (or the checker errors). This is a theorem about
  the *declarative* system, mechanised in Coq by the author.
  It transfers to EYG only if EYG's checker implements the
  same judgment — including focusing and type equivalence —
  and the elaboration preserves it. The class pass's
  determinism theorem (metatheory note §3) is a weaker,
  naming-convention property and does not imply coherence in
  the paper's sense.
- **Termination** is not guaranteed by the paper: search is
  inhabitation. EYG must bound depth/fuel. The bound trades
  completeness for termination; the declarative spec stays the
  reference, and "fuel exhausted" must be a distinct report
  from "no derivation". The modular-implicits plan's
  strictly-smaller rule is a *structural* termination
  argument; F-omega's is a *resource* argument. The former is
  more predictable, the latter more complete.
- **Completeness** of the algorithm is the paper's ongoing
  work. Phase 1 below therefore targets the declarative
  judgment with a bounded search and a test suite pinning
  where the bound bites; a claim of completeness would be
  false today.

## Phases

1. **Kinds and type operators** (`κ`, `Γ ⊢ τ : κ`, `λα:κ.τ`,
   `τ τ`, type equivalence). No implicits yet. This is the
   prerequisite for everything, and the riskiest piece: EYG's
   inference is level-indexed unification, not kind checking.
2. **Context functions and ascription-triggered resolution**
   with the `m-*`/`f-*` judgment and least-depth unambiguity,
   bounded search. Examples 1, 2, 4 above.
3. **Higher-kinded resolution** (Example 3). Research-gated:
   the paper's own algorithmic adaptation is unfinished.
   Do not start until phase 2's search is measured.

## Comparison with the modular-implicits plan

| | Modular implicits (1512.01895) | F-omega CCI (2503.23904) |
|---|---|---|
| Implicit parameter | Record-shaped dictionary, declared `{S: show}` | Context function / `∀[α:κ]`, declared `λ[x:τ]`, `Λ[α:κ]` |
| Resolution trigger | Every call site that omits the argument | Ascriptions only (`e :: τ`) |
| Coherence | Uniqueness of the found candidate (search must enumerate all) | Least-depth derivation of the declarative judgment |
| Termination | Strictly-smaller constraints (structural) | None promised; fuel bound (resource) |
| Higher kinds | Via module types (OCaml); in EYG: not expressible | Native (`κ ::= * \| κ → κ`) |
| EYG fit | Generalises the existing class pass; no IR change | Needs a kind system first; class pass is not a stepping stone |
| Formal status | Informal design + OCaml prototype | Declarative system mechanised in Coq; algorithm ongoing |

## Recommendation

**Pursue modular implicits first; keep F-omega as a research
track.** Modular implicits generalise the class-dictionary pass
EYG already has, elaborates to today's IR, and its
strictly-smaller termination argument is structural and
testable. F-omega is the more principled endpoint — coherence
from the judgment rather than from uniqueness, kinds as
first-class citizens — but it requires a kind system EYG does
not have, and its own author has not finished the algorithm.
The right sequence is: land modular implicits (phase 1 of that
plan), then decide whether the kind system it exposes the
need for is worth building. If it is, F-omega phases 1–2
replace the modular-implicits search wholesale; if it is not,
modular implicits remain the endpoint and this note is the
record of why.

## Second pass (2026-12-25)

Spikes in `spike/implicits/` (17 tests pass:
`gleam test --target javascript --runtime bun`); inventory in
`notes/implicits-open-questions-inventory.md`. Status per open question:

- **Least-depth coherence — spike-backed.** `spike/least_depth.gleam`
  implements the `⊩ ↝` search with depth = 1 + max sub-derivation
  depth: `ShowList` resolves uniquely via `show_list`/`show_int`,
  two `ShowInt` givens at depth 1 are `Ambiguous`, and a deeper
  chain resolves when the bound allows. The judgment is
  implementable as bounded breadth-first search; coherence still
  transfers only if elaboration (omitted by the paper) preserves
  it.
- **Fuel bound — decided, spike-backed.** The bound is user-visible
  and its exhaustion is a distinct diagnostic: `spike/least_depth.gleam`
  reports `FuelExhausted` for a depth-2 derivation under bound 1,
  `NoDerivation` when no derivation exists at any depth. The Lean
  mirror already models this (`stuck`, fuel monotonicity). The
  default bound value is an operator decision.
- **Kinds — spike-backed feasibility.** `spike/kinds.gleam` kinds
  `*` and `κ → κ` over type operators with `Lam` binding:
  `List(Integer) : *`, nested applications, bad application an
  error. The first-order judgment is tractable in Gleam; the hard
  part remains interaction with level-indexed inference, not the
  judgment itself. Source type binders are deferred until modular
  phase 1 lands and constructor classes (`Monad`) are actually
  wanted; kinds stay table-driven in the meantime. Language
  decision — flagged for the operator.
- **Effect rows × context functions — recommendation.** Givens are
  values; handler provision stays `handle`. Effect rows already
  propagate through explicit application (`unify.gleam#rewrite_effect`)
  and the second inference pass, so value-givens need no new
  machinery. A handler-as-given is rejected unless the operator
  explicitly proposes it.
- **Retire the class pass — decided sequencing.** The class pass
  (hole naming, `elaborate.gleam`) and the `⊩ ↝` judgment are
  different algorithms with different triggers (anywhere vs
  ascription-only), so F-omega phase 1–2 keeps the class pass as
  the table-driven front end. Retirement only when the ascription
  trigger covers all class uses; trigger: phase 2 search measured.

## Third pass: kinds without ascriptions, and packets (2026-12-25)

Follow-up analysis of the cost of a kind system and its
interaction with packet imports. Baseline: ascriptions today
are the minimal `name | (ascription)` grammar after `extern`,
parsed from text by `extern_ascription.gleam` against a closed
name set; `levels_j` infers one-kinded `Mono` types by
unification only.

- **The kind system is an inference-layer change, not a
  syntax change.** Kinded types (`*`, `κ → κ`, type operators,
  type application, type lambdas), a `Γ ⊢ τ : κ` pass before
  term inference, β-reduction and `Γ ⊢ τ ≡ τ'` for the
  `m-beta`/`f-beta` rules, and kind-aware unification and
  generalisation. The first-order kinding judgment is
  tractable (`spike/kinds.gleam`); the risk is kinding
  interacting with level-indexed generalisation. IR,
  interpreter and backends are untouched if elaboration
  threads resolved givens through ordinary `Apply`/`Lambda`.
- **Without ascriptions, F-ω collapses to call-site
  resolution.** Ascription `e :: τ` is the only trigger in the
  paper's system; without written types there is no trigger,
  no `∀[α:κ]` binder, and no higher-rank annotation — the
  system becomes modular implicits with a kind layer. Ascriptions
  are therefore not needed for higher-kinded *instances*
  (kinds inferred, constructors table-driven, resolution by
  constraint stripping), only for higher-rank polymorphism,
  user control over kinds, and named diagnostics.
- **Packets: inferred kinds import cleanly; CID-keyed types
  are the trouble spot.** Imports are inlined IR
  (`inline.gleam#resolve`) and inference runs over the whole
  inlined tree, so kinds are re-derived at the import site and
  never serialized. The exception is the CID-keyed
  `binding.Poly` dictionary built by `instance_types` for
  published externals and class instances: `t.Type(var)`
  carries no kind annotations, and only `Content`/`Pinned`
  references are answered. A higher-kinded export through
  that path needs either kinds added to `Poly` or re-inference
  from the fetched source module instead of trusting a stored
  `type_`. Written type binders would additionally need parser
  and ascription-encoding changes in packet IR.

## Decisions (operator, 2026-12-25)

- **Class declarations live in source syntax.** The JSON
  table is an interim/published encoding only; source
  declarations are authoritative and the table is
  derived/generated from them once the syntax lands.
- **Effects in instances: use-case-gated, not blanket
  allowed or rejected.** An effect-performing dictionary
  field is permitted only where a realistic, practical
  use-case a human would want is found and recorded (see
  the use-case hunt task). Until such a case is evidenced,
  treat non-pure instances as not-yet-allowed rather than
  silently carrying their effect rows through.
- **Termination uses fuel, and the bound is user-visible.**
  Resolution carries an explicit fuel bound; when it is
  exhausted the diagnostic names the bound and the
  unresolved constraint instead of reporting a bare
  "could not resolve". Fuel is for now; strictly-smaller
  constraints remain the completeness-preserving
  alternative if fuel proves too lossy in practice.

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

Gate as decided: direct instances may carry effect rows,
checked by the second inference pass; functor-shaped
(higher-kinded) candidates stay pure, per the paper's
§3.3.2 alias-coherence argument. Context functions whose
requirement is an effect *handler* remain rejected —
this verdict covers effect-performing dictionary fields,
not handlers as givens.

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

- Does EYG want type binders written in source at all? If
  kinds stay table-driven (like `--classes`), the surface
  syntax question disappears but so does most of the paper's
  ergonomics.
  *Resolved in part 2026-12-25: class declarations are
  source syntax — see Decisions above. Type binders/kinds
  remain an open phase-2 question.*
- Effect rows interact with context functions how? A context
  function whose requirement is an effect handler is
  expressible in F-omega and meaningless in today's EYG
  `handle` typing. Decide before phase 2.
- Should the class pass be retired in favour of the
  ascription trigger, or kept as the table-driven front end?
  Two resolution mechanisms with different triggers is a
  diagnostics and documentation burden.
- What fuel bound, and is it user-visible? A bound that only
  surfaces as "could not resolve" is a hidden completeness
  loss; the paper's spec stays complete, EYG's checker
  would not.
  *Resolved 2026-12-25: fuel, user-visible — see Decisions above.*
