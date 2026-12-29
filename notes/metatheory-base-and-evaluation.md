---
name: metatheory-base-and-evaluation
description: Sequent-form rules, progress, preservation and semantics preservation for base inference (contextual.gleam) and IR interpreter evaluation, read off the Gleam sources, as the normative rule source for the Lean development extending formal/lean/Theorems.lean.
date: 2026-12-22
---

# Scope

This note is the second metatheory note, next to
[`metatheory-class-dictionaries.md`](./metatheory-class-dictionaries.md).
That note proves the class pass conditional on base inference supplied as
data (`FirstPass` / `Check` in the Lean mirror). This note states the two
layers that conditionality rests on, read off their implementations:

- base inference: `languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam`
  (blob `4965dbfe344d3f86ef819d15b8d7bb40730c938e`), `do_infer` at line 714;
- IR interpreter evaluation: `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/`
  — `state.gleam` (blob `3188c9a4ac1e66eaf1317b11c0223e36b4163267`),
  `value.gleam` (blob `7e743e1214119e253add990c689b9ed825220bce`),
  `expression.gleam` (blob `4c575228829139e4f08a50ab84c3f1db11d5aa90`),
  `evaluation.gleam` (blob `2f4f3c2be4d2fc489caf4abec4b3553abe7986cc`);
- the IR itself: `languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam` (blob
  `1fb9a7ad351101cd613d82cf5b2af9ebdf5b3dc5`), `Expression(m)` at line 16,
  21 constructors at lines 17–43.

As with the class note, the rules are read off the code, not written from a
separate specification: each rule names the Gleam function it abbreviates.
Where the code and this note disagree, the code is right and the note is
the bug. Rule lines are cited by `Rules notes/metatheory-base-and-evaluation.md:NNN
(RuleName)` from Lean, exactly as the class note is cited; re-flowing a
rule line is an interface change and must re-derive every citation in the
same commit. This note is load-bearing once Lean cites it, for the same
reason the class note is.

The parser bridge (last milestone) is stated at the end as a rule schema
only; `parser.gleam` (blob `740fc672fd07f1e962877569b6283879bbc521ac`)
is not mirrored until that milestone, and no theorem in the IR milestones
may depend on it.

# Judgements

Inference, as `do_infer` computes it (one judgement, one result, threaded
store — the same single-conclusion style as the class note):

```
Γ ; θ ; lvl ⊢ e ⇓ τ ; θ' ; eff ; ε      (Infer)
```

`Γ : List (label × Poly)` innermost first (prepending, as in `contextual`);
`θ : Dict Int Binding` the unification store; `lvl : Int` the generalisation
level; `eff : Mono` the effect row the enclosing `Apply`/`Lambda` is allowed
to raise; `ε ∈ {Ok, Error(reason)}` recorded per node in `ir.Node` metadata
together with the type and `Γ`. `Step(a)` is the computation type: `Done`,
`bind`, or a `Lookup(reference, resume)` that suspends for a reference
table (contextual.gleam:622, :1009). The rules below are stated for the
`Done` outcomes; a `Lookup` is a suspension, not a stuck state, and the
reference-table loop (`check_with_ref_table`, :187) resolves it.

Generalisation (`gen`, `close`, `close_eff`, :583, :593) and instantiation
(`binding.instantiate`, `open`, :544, :555) are the only places `lvl`
moves: `Lambda` and `Apply` raise `lvl` by one around the recursive call
and lower it again (do_infer :729, :750, :802); `Let` generalises the
definition's type at the lowered level before binding it (:831–:835).
`close` quantifies exactly the free variables whose binding level exceeds
the current level; `open` re-instantiates them as fresh metas.

```
  (Var)      x : σ ∈ Γ, first such
             (τ, θ') = open(instantiate(σ, lvl))
             -----------------------------------------------
             Γ ; θ ; lvl ⊢ Variable x ⇓ τ ; θ' ; eff ; Ok
  (Hole)     x ∉ dom Γ, (τ, θ') = fresh mono at lvl
             -----------------------------------------------
             Γ ; θ ; lvl ⊢ Variable x ⇓ τ ; θ' ; eff ; Error(MissingVariable)
```

`(Hole)` is what the class pass keys on; see the class note. `(Var)` and
`(Hole)` together say: every variable is answered, never stuck.

```
  (Lambda)   (τₓ, θ₁) = fresh mono; lvl' = lvl + 1
             Γ, x : Var(τₓ) ; θ₁ ; lvl' ⊢ body ⇓ τᵣ ; θ₂ ; _ ; _
             --------------------------------------------------------------
             Γ ; θ ; lvl ⊢ Lambda x body ⇓ Fun(τₓ, τ_eff, τᵣ) ; θ₂ ; eff ; Ok
  (Let)       Γ ; θ ; lvl+1 ⊢ value ⇓ τᵥ ; θ₁ ; _ ; _
             σᵥ = gen(close(τᵥ, lvl, θ₁), lvl, θ₁)
             Γ, x : σᵥ ; θ₁ ; lvl ⊢ body ⇓ τᵣ ; θ₂ ; _ ; _
             --------------------------------------------------------------
             Γ ; θ ; lvl ⊢ Let x value body ⇓ τᵣ ; θ₂ ; eff ; Ok
```

`(Let)` has a second arm, read off :817–:830: when `value` is `Vacant` and
`label` has a declared type in the declarations table, the declared type
is generalised and bound instead of inferring the value; the `Vacant`
node itself is left untouched (evaluation still refuses it). This is the
extern-hole rule, not a general `Vacant` rule.

```
  (Apply)    Γ ; θ ; lvl+1 ⊢ fun ⇓ τ_f ; θ₁ ; _ ; _
             Γ ; θ₁ ; lvl+1 ⊢ arg ⇓ τ_a ; θ₂ ; _ ; _
             (τᵣ, τ_e) = fresh monos at lvl+1
             θ₃, mismatch = unify(Fun(τ_a, τ_e, τᵣ), τ_f, lvl+1)
             θ₄, effect_mismatch = unify(τ_e, eff, lvl)  (MissingRow ↦ MissingEffect)
             --------------------------------------------------------------
             Γ ; θ ; lvl ⊢ Apply fun arg ⇓ τᵣ ; θ₄ ; eff ; ε
```

`ε` is `mismatch` if the function unification failed (blamed on the child
that the reader must fix, via `blame`, :685), else `effect_mismatch`, with
`callback_is_within_declaration` (:1187) able to add a reason only when no
earlier reason exists (first error wins, :872–:882). The `raised` effect
recorded in the metadata is `eff_tail` of the resolved `τ_e`, generalised
one level up (:857–:870); it is recorded even on error.

Primitive constructors are one rule, read off `prim` (:1036) and the
scheme functions `pure1..pure3`, `cons`, `extend`, `overwrite`, `select`,
`tag`, `case_`, `fix`, `nocases`, `perform`, `handle`, `callback_row`
(:1043–:1161):

```
  (Prim)      s = scheme(e)   (a Poly: Fun/Record/List scheme per constructor)
              (τ, θ') = open(instantiate(s, lvl))
              -----------------------------------------------
              Γ ; θ ; lvl ⊢ e ⇓ τ ; θ' ; eff ; Ok
```

`Builtin(id)` is `(Prim)` with `s = callback_row(grant)` when the grant
table has `id`, else a fresh mono with `Error(MissingBuiltin)`.
`Reference(r)` is `(Prim)` on the looked-up poly, suspended as a `Lookup`;
an unresolved reference yields a fresh mono with
`Error(MissingReference)`. `Vacant` alone yields a fresh mono with
`Error(Todo)`. Every constructor of `Expression` is covered by exactly
one of `(Var)`, `(Lambda)`, `(Apply)`, `(Let)`, `(Prim)`, the `Vacant`
arm, or `Reference`; that exhaustiveness is the inference-progress
argument below.

# Inference theorems

## 1. Inference progress (totality)

For every IR `e`, context `Γ`, store `θ` and level `lvl`, `do_infer`
returns `Done` or a `Lookup` suspension; it never panics and never returns
silence. Proof sketch, by case analysis on `do_infer`: the `case exp`
covers all 21 constructors; every branch ends in `Done` or in
`Lookup` with a resume that itself ends in `Done`; `unify_with_bindings`
returns `Ok` or `Error(reason, bindings)` in both cases (the binding
store is threaded on failure, not dropped). The `let assert` in
`(Lambda)` (`t.Var(i) = type_x`, :730) is the one place the code assumes
`mono` returns a variable — a property of `binding.mono`, to be proved
for the mirror, not assumed.

## 2. Inference preservation (the annotation is honest)

If `Γ ; θ ; lvl ⊢ e ⇓ τ ; θ' ; eff ; Ok` then `τ` is the type of `e` in
the sense of the evaluation semantics below: every subterm's annotation
agrees with its own inference, and `θ'` only binds variables that were
unbound in `θ`. This is the statement the class note's `(Elab)` needs:
the second pass over a rewritten tree re-derives every annotation, and
this theorem is what makes "all_errors = ∅" mean well-typed rather
than merely "no error was recorded". It is proved by induction on the
derivation, using the unifier's subject-reduction property (unification
only adds bindings consistent with both sides).

# Evaluation

The interpreter is a CEK-style machine, not a small-step relation on
terms: `state.step : Control × Env × Stack → Next` (:110) where
`Control = E(node) | V(value)`, `Env = Env(scope, builtins)`, and
`Stack` is a list of `Kontinue` frames. `expression.execute` runs it to
`Break` (:36–:43); `expression.call` enters a value through a synthetic
`CallWith` stack (:47–:58). The Lean semantics is a relation on
configurations, stated as a step relation and then as a big-step
consequence:

```
C = (control, env, stack)        (Config)
C ⟶ C'                            (Step)
C ⟶* C'                           (Steps)
⟦ e ⟧_σ,τ  ⇓  v, trace            (Eval: big-step, effect trace)
```

`v : Value` is `value.gleam`'s eight constructors (:7–:23): `Binary`,
`Integer`, `String`, `LinkedList`, `Record`, `Tagged`, `Closure`,
`Partial(switch, args)`; `Switch` (:25–:41) is the partial-application
state for `Cons`, `Extend`, `Overwrite`, `Select`, `Tag`, `Match`,
`NoCases`, `Perform`, `Handle`, `Resume`, `Builtin`. `trace` is a list
of performed effects `(label, arg)` in the order they occur, recorded at
the moment a `Perform` step is taken — see "Effects" below. Builtins are
parameters: `builtin.default(scope)` supplies a `Dict String Builtin`,
and the semantics quantifies over that dictionary (arity 1–4, :45–:60);
no host function is executed inside the proof.

```
  (Eval-Lambda)    ⟦ Lambda x body ⟧_σ,τ ⇓ Closure(x, body, σ), []
  (Eval-Var)      x ↦ v ∈ σ, first such
                   ⟦ Variable x ⟧_σ,τ ⇓ v, []
  (Eval-Let)       ⟦ value ⟧_σ,τ ⇓ v, t₁
                   ⟦ body ⟧_[x↦v]σ,τ ⇓ w, t₂
                   -----------------------------------------------
                   ⟦ Let x value body ⟧_σ,τ ⇓ w, t₁ ++ t₂
  (Eval-Apply)     ⟦ f ⟧_σ,τ ⇓ f', t₁     ⟦ arg ⟧_σ,τ ⇓ a, t₂
                   f' a ⟶* v, t₃
                   -----------------------------------------------
                   ⟦ Apply f arg ⟧_σ,τ ⇓ v, t₁ ++ t₂ ++ t₃
  (Eval-Prim)      literal / partial constructors as in state.eval (:131–:178)
                   ⟦ Integer n ⟧ ⇓ Integer n, []   etc.
  (Eval-Builtin)   Builtin id with id ∈ builtins ⟹ Partial(Builtin id, []), []
                   otherwise a stuck Debug, not a value
```

`f' a ⟶*` is the `call` relation of `state.call` (:189–:255), stated as
a step relation on configurations rather than a function: closure
application prepends `(param, arg)` to the captured scope and pushes a
`Trace` frame; partial `Switch`es consume one argument at a time and
become a value only at the arity the switch needs (`Cons` 1, `Extend`
1, `Overwrite` 1, `Select` 0, `Tag` 0, `Match` 2, `NoCases` 0,
`Builtin` per the dictionary entry); a non-function applied is
`Break(Error(NotAFunction))`. `Vacant` and unresolved `Reference` are
`Break(Error(...))` in `state.eval` (:149, :177), never values.

## Effects

`Perform(label)` evaluates to `Partial(Perform label, [])`; applying it
to one argument calls `state.perform` (:311), which walks the stack
(`do_perform`, :297) for the nearest `Delimit(label, h, e, shallow)`
frame. On a hit, the captured continuation is packed as a
`Partial(Resume(#(delimited, i_env)), [])`, the handler `h` is called
with the argument, and (for deep handlers, `shallow = False`) the
`Delimit` frame is re-pushed so the effect is handled again on resume.
On no hit the machine breaks with `UnhandledEffect(label, arg)`.
`Handle(label)` pushes a `Delimit` frame and calls its handler with
`unit()` (:318–:322); only the deep form exists in the code (the shallow
`handle` is commented out).

For the semantics, an effect is therefore **not** a host call: it is a
step to a handler invocation whose continuation is a first-class
`Resume` value, and the trace records the `(label, arg)` pair at the
`Perform` step. Progress for effects is stated relative to the
delimiters present on the stack: a `Perform` with a matching `Delimit`
steps; without one it breaks with `UnhandledEffect`, which is a
*reported* failure, not a stuck configuration. Whether the handler's
own effects are handled is the handler's business, exactly as in the
code.

# Evaluation theorems

## 3. Evaluation progress

If `Γ ⊢ e : τ` (from `(Infer)` with `ε = Ok` throughout) and `e` is
closed under `Γ`'s bindings, then either `⟦ e ⟧ ⇓ v, trace` for some
`v, trace`, or evaluation breaks with a `Debug` whose reason is one of
`UndefinedVariable`, `UndefinedBuiltin`, `UndefinedReference`,
`Vacant`, `UnhandledEffect`, `MissingField`, `NoMatch`, `NotAFunction`,
or a cast failure (`cast.gleam`). In particular a well-typed term
never reaches a configuration with no applicable step and no break:
every `Control` case in `state.step` is covered, every `Kontinue` case
in `state.apply` is covered, and every `Switch` case in `state.call`
is covered. This is the interpreter analogue of theorem 1, and it
needs the typing discipline: e.g. `Select` on a non-record is excluded
by `(Prim)`'s `select` scheme, `Cons` on a non-list by `cons()`.

## 4. Evaluation preservation

If `Γ ⊢ e : τ` and `⟦ e ⟧_σ,τ ⟶ ⟦ e' ⟧` (one configuration step), then
`Γ' ⊢ e' : τ'` with `τ'` a subtype-compatible refinement, and the
effect trace is unchanged by the step except for appending the
`(label, arg)` pair at a `Perform` step. Stated on configurations: a
step preserves the invariant that the control's type is the type the
stack expects of it. This is proved by case analysis on `state.step` /
`state.eval` / `state.call`, the same exhaustiveness as theorem 3.

## 5. Termination boundary

No termination claim is made. `spec/README.md` says a program
without `fix` is total and `fix` carries no memory guarantee; that
conditional is unproved here and is recorded as such. `fix` is a
`(Prim)` scheme (`fix()`, :1100) whose evaluation is ordinary
application of a self-referential closure; nothing in theorems 3–4
bounds the number of steps.

# Semantics preservation

## 6. Elaboration preserves evaluation

If `C ⊢ e ⇒ e'` (the class note's `(Elab)`) and `⟦ e ⟧_σ,τ ⇓ v, trace`,
then `⟦ e' ⟧_σ,τ ⇓ v, trace` with the same `v` and the same trace; and
if `e` breaks, `e'` breaks with the same reason. The rewrite changes
only holed `Variable c` nodes to `Variable i` (in scope) or
`Reference r` (published); by the class note's hygiene theorem the
shape, binders and annotations are unchanged, so the proof is by
induction on the tree: at a hole, `(Var)` gives the same value `i` was
bound to, or the reference resolves to the same published value; every
other node evaluates identically. Effect traces are preserved because
`rewrite` introduces no `Perform` node and reorders none.

This is the theorem that closes the loop the class note left open:
elaboration is a whole-program rewrite, so "preservation" for the
class pass means *evaluation* preservation, not just type
preservation. The class note's theorem 2 (type preservation) is the
type half; theorem 6 here is the meaning half.

## 7. Parser bridge (schema, last milestone)

`Parse` : `String → Result(Node, Diagnostic)`. The bridge theorem is:
for every surface program `s` with `Parse s = Ok e`, `⟦ e ⟧` denotes
the same program as `s` under a surface semantics stated in the
milestone's own note section. Until that section is written, this
rule is a placeholder and no IR theorem may cite it. The parser
emits 20 of the 21 `Expression` constructors (all but `Binary`);
`Binary` has no surface spelling.

# Not proved, and why not

- **Termination of the unifier.** `unify_with_bindings` is a worklist
  loop; the Lean mirror must bound it with fuel and prove the bound
  harmless, or prove termination directly. Inherited from the Gleam
  code until then — the same status as in the class note.
- **`fix` termination and memory.** See theorem 5. Trigger to revisit:
  a totality claim for `fix`-free programs is wanted for a consumer.
- **Loam / compiled backend.** Evaluation here is the IR interpreter
  only. `languages/gmo/packages/` and `languages/gmo/packages/` are separate
  backends; their semantics preservation is a different goal.
- **Class laws, cross-module coherence, deferred constraints.** As in
  the class note; unchanged by this note.
- **The `fields`/`tail` JSON sugar** before elaboration. As in the
  class note.
- **Builtin bodies.** The semantics quantifies over the builtin
  dictionary; proving each builtin's body against `spec/evaluation/`
  suites is a corpus obligation, not a theorem here.
- **Parser bridge.** Rule schema only (rule 7). Trigger to start:
  all IR milestones (inference, interpreter, unconditional
  elaboration, theorem 6) are gate-clean.

# Evidence

The claim "these rules are the implementation" is the modules named
above, at the blob shas in the header. The claim "the implementation
behaves as the rules say" is, in order: the Lean theorems citing this
note by line (once written), `formal/lean/check_corpus.sh`
differential fixtures against the Gleam analysis and interpreter, and
`bin/agent/gate.sh` for the touched Gleam packages. Gate:
`export ELAN_HOME=$HOME/.local/share/elan && sh formal/lean/check.sh`.
