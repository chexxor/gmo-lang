---
name: transformer-macros-plan
description: Tier 1 plan — non-binding transformer macros over a syntax representation, expanded before inference. Binder-introducing hygiene is Tier 2 (notes/transformer-macros-tier2-hygiene-plan.md).
date: 2026-12-25
---

# Transformer macros plan — Tier 1 (non-binding)

**Split (2026-12-25).** This plan is now Tier 1 only:
transformers that do not introduce binders (enforced
by the §2.2 binder-introduction check, modulo
coincident labels) — literal
level desugaring, closed-template inlining, head
renaming (`add`, `merge`). Tier 1 needs no hygiene
machinery at all, which is what makes it the safely
correct first feature: the decoder accepts plain
binders only and rejects the binder-introducing
spellings. The binder-introducing design (`bind` /
`mark` / `fresh`, scope stacks, token minting) is
Tier 2, a separate effort in
`notes/transformer-macros-tier2-hygiene-plan.md` that
reuses Tier 1's encoding, decoder, collection, check,
context building, fuel, and reference policy unchanged.
Side-by-side comparison of the two tiers:
`notes/transformer-macros-tier1-vs-tier2.md`.

Status: plan only. No shipped code changes are made by this note.
This plan replaces the definition mechanism of
`notes/userland-macros-plan.md` §2 (implemented 2026-12-25, goal
`my3azlzz-cof3h7`). The declarative `{macro: {pattern, template}}`
form, the `_instance` sentinel, and the hard-coded guards are
removed, not kept as sugar: transformers are the only macro form
once this plan lands. The pipeline, fuel, and CID-pinned import path that
the userland phase proved are kept
where this plan says so, and changed only where a decision below
says so, with a trigger.

Ratified direction (operator, 2026-12-25): transformers are
guest-authored EYG functions over a syntax representation,
checked like ordinary functions, expanded before inference, and
never see an inferred type — the invariants pinned by
`spike/implicits/src/spike/typed_macro.gleam` ("expand first,
then analyse"; "No type-directed macros").

## 1. Audit: what the sentinel design costs

Evidence gathered 2026-12-25 by reading the files named; line
numbers are into the tree at HEAD `cc210159` plus the
uncommitted userland phase.

### 1.1 The sentinel is a variable-namespace smuggle

- `languages/gmo/packages/gleam_analysis/src/eyg/analysis/macro_/expand.gleam:71-89`
  — `Definition` carries hard-coded `integer_instance` /
  `string_instance` fields; `TemplateArg` has a dedicated
  `Instance` variant. Adding a third literal kind means changing
  this type, not adding data.
- `expand.gleam:302-319` (`convert_template_args`) — the sentinel
  fires only when the template variable is spelled `_instance`
  **and** the pattern did not bind that name; a pattern binder
  named `_instance` silently turns the sentinel into an ordinary
  binder. The sentinel lives in the same namespace as user code,
  so it can be shadowed by accident.
- `expand.gleam:581-604` (`guard_instance`) — the only guard,
  `"same-literal-kind"`, maps a literal-kind string to one of the
  two hard-coded fields. A new decision (pick by arity, by head,
  by whether a name is bound) needs a new guard string, new
  fields, and new expander code.
- `expand.gleam:638-641` (`build_template`) — if the guard passes
  but the instance field is absent, expansion emits a literal
  `_instance` variable, which then fails inference as undefined.
  The failure surfaces at the wrong stage with the wrong message.
- `expand.gleam:20-30` — the header documents the sentinel's
  history: `_instance` replaced `$instance` because `$` is not an
  identifier character. The sentinel exists because the template
  language has no other way to spell "a value computed at
  expansion time".

### 1.2 What is sound and is kept

- Pipeline: parse → expand (single phase) → class-dictionary
  pass → `infer.check` (`expand.gleam:6-8`; pinned in
  `notes/implicits-phase1-plan.md` Resolution #9). Expansion is
  pure over `ir.Node(m)`; invocations are ordinary applications,
  so parsing stays context-free.
- Fuel: `expand.gleam:61` (`fuel = 32`), distinct diagnostic
  naming the bound and the macro (`expand.gleam:683-695`).
  Resolution #6.
- Hygiene by internal scope tokens, erased before the tree is
  returned (`expand.gleam:35-46`, `State` at `:90-99`) — audit
  only. The shadowing/target rule itself (value binders shadow
  a macro name, `Lambda` binders are the macro's target,
  `expand.gleam:718-730`) is kept in Tier 1 (§2.4); the token
  mechanism is retired here, since Tier 1 has no scope tokens
  to erase, and token minting returns only in Tier 2.
  Resolution #10.
- Definitions stripped before inference in both flag modes
  (`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam:74-81`):
  a definition left in the tree is type-checked as an ordinary
  term and its pattern/template variables are unbound.
- CID-pinned imports, offline, named failures
  (`opt_in.gleam:116-247`): `macro_imports` collects top-level
  `let x = <Reference>` bindings; `resolve_imported_definitions`
  pins named entries through `pin_named_instances`, opens the
  local store with `offline: True`, and `fetch_macro_definition`
  decodes store blocks with `dag_json.decoder(Nil)`. Non-`Content`/
  `Pinned` shapes are ordinary imports and are skipped, not
  fetched. Resolution #12.
- `effects: []` only, rejected at expansion time
  (`expand.gleam:377-398`, `check_effects`).

### 1.3 What the spikes already pinned

- `spike/implicits/src/spike/typed_macro.gleam` — a macro is a
  `fn(Syntax) -> Syntax` value ("A macro is a function value:
  syntax in, syntax out"); expansion runs first, analysis over
  the fully expanded core; the macro's own type is checked like
  any other function's.
- `spike/implicits/src/spike/hygiene.gleam` — hygiene via scope
  *sets* on syntax objects (Flatt, POPL 2016): a reference binds
  to the first binding whose scope set is a subset of the
  reference's; `canonicalise` erases scope information before
  hashing, so expansion is deterministic with no `gensym`.
  This scope-set design is beyond Tier 2 (§2.4, “Beyond Tier
  2”), not a Tier 1 or Tier 2 prerequisite.

### 1.4 Current surface to be migrated

- `examples/macros/add_macros.gmo:48` — the `_instance` /
  `same-literal-kind` / `integer_instance` / `string_instance`
  definition; `examples/macros/merge_macros.gmo:41` — the
  `{macro: {pattern, template}}` definition.
- `guides/use/macros.md:40` and "Where the macros live" — the
  sentinel described as the definition mechanism.
- `languages/gmo/packages/gleam_analysis/test/eyg/analysis/macro_/expand_test.gleam`
  — 17 definition-driven tests (identity-off, shadowing, fuel,
  imported definitions, `effects` rejection, …), plus
  `languages/gmo/packages/gleam_cli/test/eyg/cli/macros_guide_test.gleam`
  running the guide's first fence with and without the flag.

## 2. Target architecture

### 2.1 Transformer form (decision D1)

A transformer is a top-level `let` whose value is a record with
a `transformer` field holding an ordinary EYG lambda:

```eyg
let add = {transformer: (form) -> { ... }, effects: []}
```

Collection reuses the existing top-level `let` spine walk
(`expand.gleam:144-161`, `collect_definitions`) with a new
`collect_transformers`; collected transformers are stripped
before inference in both flag modes, exactly as §1.2's
definition stripping works today. The let label is the macro
name: an invocation `add(...)` is an application whose head
variable matches a collected transformer. The `effects: []`
field is retained for v1 (§3.1) so the capability declaration
survives the mechanism change.

**Collection decisions.** A transformer record missing its
`transformer` or `effects` field is malformed: with the flag
on, collection fails with a named failure; with the flag off,
it passes through untouched, mirroring today's malformed
definitions. Duplicate transformer labels: the last definition
in source order wins for invocation matching (later bindings
shadow earlier ones, as in §2.3's scope order), and a local
transformer shadows an imported one of the same name.
Invocation matching is by collected label only: `let myadd = add`
does not create a transformer named `myadd` — aliasing is
out of scope for v1.

Rejected: keeping `{macro: {pattern, template}}` as sugar
over transformers — two macro systems to maintain and test,
and the sugar would re-introduce a template language that
needs its own sentinel story. Rejected: host Gleam functions
only — macros leave the language, and CID-pinned guest
distribution (the point of the userland phase) is lost.

### 2.2 Syntax representation (decision D2 — the central one)

**Recommendation: v1 "syntax as data".** A transformer
receives and returns a syntax value encoded only from
existing runtime value shapes — `Record`, `LinkedList`,
`Integer`, `String`, `Tagged` (`languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/value.gleam:5-31`).
No new `Value` variant, no new IR node, no new builtin, no
`spec/builtins.json` change. The encoding is a tagged-record
convention over `ir.Expression` (`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam:16-51`):

| IR node | Encoding (v1, meta-free) |
|---|---|
| `Variable(label)` | `{tag: "var", name: label}` — Tier 1: plain reference only, copied from the input. A `mark` on a `var` is a Tier 2 spelling and is **rejected** by the Tier 1 decoder (§2.4) |
| `Lambda(label, body)` | `{tag: "lambda", binder: {name: label}, body: <enc>}` — Tier 1: plain binder only (§2.4); `{bind}` / `{fresh}` are Tier 2 spellings and are **rejected** by the Tier 1 decoder |
| `Apply(func, arg)` | `{tag: "apply", func: <enc>, arg: <enc>}` |
| `Let(label, def, body)` | `{tag: "let", binder: {name: label}, value: <enc>, body: <enc>}` — Tier 1: plain binder only; `{bind}` / `{fresh}` rejected (§2.4) |
| `Integer` / `String` | `{tag: "int", value: n}` / `{tag: "str", value: s}` |
| `Cons` / `Tail` | `{tag: "cons"}` / `{tag: "tail"}` |
| `Empty` / `Extend` / `Select` / `Overwrite` | `{tag: "empty"}` / `{tag: "extend", label, value: <enc>}` / `{tag: "select", label}` / `{tag: "overwrite", label}` — `Select`/`Overwrite`/`Extend` carry a label, not a payload |
| `Tag`, `Case`, `NoCases`, `Vacant` | `{tag: "tag", label}` / `{tag: "case", label}` / `{tag: "nocases"}` / `{tag: "vacant"}` |
| `Builtin(id)` | `{tag: "builtin", id}` |
| `Reference(ref)` | `{tag: "reference", text: <reference_to_string>}` — decode re-parses via the existing `Reference` constructors; a reference the decoder cannot rebuild is an expansion error, never a guess; a rebuilt reference is then subject to the returned-tree reference policy (§3.2) |
| `Perform` / `Handle` | `{tag: "perform", label}` / `{tag: "handle", label}` — encodable and decodable: a transformer may *inspect* and *return* them; a returned `Perform`/`Handle` flows into the normal pipeline (§3.1). The ban is on transformer *bodies* only |
| `Binary` | `{tag: "binary", value: <BitArray>}` — encodable: `Value` has `Binary(value: BitArray)` (`value.gleam:6`), so encode and decode carry the bytes as-is. Guest-side spelling of a `BitArray` literal is an M1 open question: if EYG has no guest literal for `BitArray`, `Binary` is opaque pass-through in practice, not genuinely constructible, and M1 must record that rather than claim otherwise |

`Tagged` spelling note: `Tagged(label, value)` is a runtime `Value`
(`value.gleam:11`), not an IR node. It is encoded as the IR shape
it already is — `apply(tag(label), inner)` (`tree.gleam: tagged/2`)
— so a transformer sees `{tag: "apply", func: {tag: "tag", label}, …}`,
never a `{tag: "tagged"}` node. A plain `{name: label}` binder
is a *copied or user-level* binder: encode writes it for every
input binder, and decode preserves it as-is — it takes no fresh
token and unmarked references resolve to it (§2.4). In Tier 1
there are no introduced binders: `{bind: label}` and
`{fresh: label}` are Tier 2 spellings, rejected here (§2.4).

Encode/decode are pure functions in `gleam_analysis`
(new module, e.g. `eyg/analysis/macro_/syntax_encoding.gleam`),
unit-tested against every `Expression` constructor with
round-trip property tests.

**Decoder validation.** The decoder compares *exact* field
sets and field types for every encoding: a record with an
extra field, a missing field, or a field of the wrong type
is an expansion `Failure` naming the transformer and the
offending encoding. Record destructuring alone is not
validation — it tolerates extra fields, so a decoder that
merely pattern-matches would silently accept malformed
syntax. Kind-specific rejection comes before generic
field validation: a `{bind: …}` / `{fresh: …}` binder or
a `mark` reference is rejected as a Tier 2 spelling
first, with a `Failure` naming the transformer and the
spelling, before the generic exact-field check runs —
so a Tier 2 spelling is never reported as a generic
malformed record. This check lives in the *decoder*
only: a transformer's own record construction is
ordinary EYG, and extra fields there are the
transformer's business, not an expansion error. M0 Q5 (exact-field validation helpers)
must confirm whether an existing helper does this, the
decoder grows one, or neither is possible (in which case
§2.2's decoder is killed, per §5 M0 Q5).

**Determinism invariant (M1).** Encoding the same tree twice
produces structurally identical output, and decoding a
plain-binder tree returns a structurally identical tree:
Tier 1 has no `gensym`-style state at all, because it
mints no tokens. M1 tests assert this directly.

**Tier 1 binder rule.** The decoder accepts `{name: …}`
binders only and preserves them verbatim — no resolution
in the decoder: binding is decided downstream by
inference over the emitted tree, and a binder's scope
is its `body` only (for `let`, not its `value`). Any
`{bind: …}`, `{fresh: …}`, or `mark` in a returned tree
is an expansion `Failure` naming the transformer.
Plain-binder introduction is checked mechanically, not
by convention: `decode` receives the returned encoding
plus the expanded invocation argument encodings (head
excluded), collects every `Let`/`Lambda` binder label
in those arguments, and rejects a returned binder
label absent from that set with an expansion `Failure`
naming the transformer and the label. This is a sound
over-approximation of the no-introduction invariant —
it catches every new label and misses only a coincident
label that is already a binder somewhere in the
arguments. Tier 1's decoder deliberately has no scope
stack and no token state; the kind-tagged scope stack
and renaming that permit introduction are Tier 2
(`notes/transformer-macros-tier2-hygiene-plan.md`).

Meta is not part of the v1 encoding: the host re-stamps
every node of a returned tree with the invocation's meta
(span and origin), matching today's diagnostic behaviour
(`expand.gleam:569-571`). Meta-carrying encoding is a
phase-2 option (D2 revisit trigger: a transformer that must
preserve per-node spans, e.g. one that rewrites only part
of an argument).

**Alternative rejected for v1: a dedicated `Syntax` type** in
`gleam_analysis` plus a `Syntax` variant in the interpreter's
`Value` and syntax constructors/inspectors registered as
builtins. It is the better long-term ergonomics, but it
touches `spec/builtins.json`, the interpreter value model, and
inference, for a first cut whose examples need only
`apply`/`var`/`int`/`str`/`let`/`lambda` inspection. The
`hygiene.gleam` spike's scope-set `Syntax` type is
beyond Tier 2 (§2.4), not a Tier 1 or Tier 2
prerequisite.

### 2.3 Where evaluation runs (decision D3)

`gleam_analysis` does not depend on `gleam_interpreter`
(`languages/gmo/packages/gleam_analysis/gleam.toml`); `gleam_cli` depends
on both. Therefore:

- `gleam_analysis` stays pure: collect transformers, encode,
  decode, validate returned syntax, fuel accounting, hygiene
  state. No evaluation.
- `gleam_cli` orchestrates: `with_macros` collects inline and
  imported transformers, then walks the tree; on an
  invocation whose head matches a transformer and is not
  shadowed (§2.4), it encodes the invocation, evaluates the
  transformer closure with the encoded argument using the
  interpreter, decodes the result, and re-expands the result
  (§2.5). The interpreter entry point that evaluates a
  `Closure` value with one argument is **Milestone 0's
  first verification task** — read-only inspection found
  the `eval`/`step` loop (`state.gleam:89`, `:step/3`)
  and `Env(scope, builtins)` (`state.gleam:49-52`), but no
  `(Value, Value) -> Value` entry point; do not invent its
  API in the implementation, and if none exists, adding one
  to `gleam_interpreter` is the first code change, before
  any `gleam_cli` work.

**Evaluation context (closure `env` construction).** A
`Closure` captures `env.scope` when its `Lambda` is
evaluated (`value.gleam:16-20`, `state.gleam:89-97`), so
the transformer closure's environment is fixed by *when*
and *in what order* top-level lets are evaluated, not by
the walk. `gleam_cli` therefore builds the evaluation
context lazily, before expansion: compute the transitive
free-variable closure of the collected transformers
(transformer lets plus the top-level lets they mention,
following references to *preceding* lets only, imported
transformers prepended in import order before local lets),
then evaluate exactly that closure in source order from
an `Env` with an empty scope and the host builtins dict,
prepending each evaluated value to the scope for the
next let. Ordinary lets the transformers never mention
are **never evaluated** — they are expanded and inferred
as usual, so an effectful top-level let no transformer
touches stays in the program's effect row and `--macros`
rejects nothing it would not have rejected without the
flag. The empty-effect restriction (§3.1) applies per
evaluated closure let: a closure let that needs an
effect fails the expansion phase with a named failure
naming that let as a context-building limitation, never
runs under the program's effects. M0 Q1 must confirm the
entry point and whether `eval` can be driven to a final
`Value` from such an `Env`; M0 Q6 must measure computing
the free-variable closure.

**Top-level lets that invoke transformers.** A closure
`let` whose definition contains an invocation is not
evaluated raw: its definition is first expanded (using
the already-collected transformers, fuel-charged against
the per-program budget, so the fuel-exhaustion chain is
single and ordered, including context-building
invocations), and the expanded definition is what gets
evaluated and bound. The §2.6 pre-expansion body check
runs before this context-building evaluation, so a
transformer body that fails check is rejected before
any of it is evaluated; §2.6 checks transformer bodies,
not helper bodies in isolation.

**Transformer defined below its invocation.** Collection
walks all top-level lets before anything runs, so an
invocation can match a transformer whose `let` appears
below it — but its closure does not exist yet. This is
a named expansion failure ("transformer `add` is defined
below this invocation; move it above"), not an internal
missing-value error. The plan deliberately does not
use a two-pass collection-then-evaluate-all order,
which would break §2.6's check-env-mirrors-eval-env
invariant.

**No transformer recursion in v1.** A closure captures
the scope as it stands when its `Lambda` is evaluated,
before its own `let` binding exists, so a transformer
calling itself by name, or a transformer defined
below it, is undefined in its own closure env. v1 adds
no fixpoint step: such a body fails the §2.6 check
first (the check env mirrors the eval env, §2.6), and
would fail evaluation if it somehow got there. Recursive
transformers are out of scope; trigger: the first real
transformer that needs one. M0 Q7 confirms whether
ordinary (non-transformer) top-level recursion uses a
mechanism context building must mirror (Q1/Q4 cover the
entry point and check env, not recursion).

Transformer return convention: a tagged record
`{Ok: <syntax>}` or `{Error: "<message>"}`. An `Error`
becomes an expansion `Failure` at the invocation meta,
naming the transformer and the message; a decode failure
becomes an expansion `Failure` naming the transformer and
the offending encoding. A transformer that returns anything
else is an expansion error, never a type error.

### 2.4 Hygiene (decision D4 — none needed in Tier 1)

Tier 1 transformers do not introduce binders: the
binder-introduction check (§2.2) rejects a returned
`Let`/`Lambda` binder label that does not occur as a
binder label in the invocation's arguments, and the
decoder rejects `{bind: …}`, `{fresh: …}`, and `mark`
with an expansion `Failure` naming the transformer.
So every binder in a returned tree is copied from the
input (plain `{name: …}`), preserved verbatim, and
there is no capture problem to solve. A coincident
label — a new binder reusing a label that is already
a binder somewhere in the arguments — slips through
the check and is unhygienic; that over-approximation
is a documented limitation, not a silent gap. The
Tier 2 trigger is therefore *hygienic* binder
introduction (capture-avoidance), not introduction
per se: a library that needs it cannot express it in
Tier 1, by the check or by the marked spellings. The
mark/bind / `fresh` / scope-stack / renaming design
that permits it is Tier 2, in
`notes/transformer-macros-tier2-hygiene-plan.md`;
it extends this decoder, it does not replace it.
Value binders shadowing a transformer name and
`Lambda` binders as the core function it targets keep
today's rule (`expand.gleam:718-730`).

**First CLI test (M2):** a non-binding transformer
(`add` / `merge`, §4.1) plus a rejection test for a
returned `{bind: …}` / `mark` — the case that
proves Tier 1's boundary, not a hygiene test.

**Beyond Tier 2:** adopt the scope-set `Syntax` type from
the `hygiene.gleam` spike (scope-set subset resolution,
`canonicalise` erasure) only if capture bugs appear in
real Tier 2 transformers, or if transformer-introduced
bindings must be visible to the class pass with their own
scope identity. That is beyond Tier 2's `bind`/`mark`
mechanism, not a Tier 1 or Tier 2 prerequisite.

### 2.5 Expansion order and fuel (decision D5)

The pinned pipeline is unchanged: parse → expand (single
phase) → class-dictionary pass → `infer.check`. Unlike
today, where the built form is final
(`expand.gleam:567-571`), a transformer's output is
**re-expanded**: a transformer may produce another
invocation, including of another transformer. Fuel (`32`) is **per program**, not per site: one budget
for the whole expansion, decremented by every transformer
invocation, not just rewrites. Exhaustion keeps a distinct
diagnostic naming the bound and the **invocation chain**
(the sequence of transformer names from the outermost
invocation to the one that exhausted the budget),
`expand.gleam:683-695` pattern. Arguments are expanded
before the transformer sees them (as today,
`expand.gleam:564`), so a transformer sees the already-
expanded invocation. The `--macros` flag is checked **once**
(outside the walk, in `with_macros` — `opt_in.gleam:65`);
the walk never re-reads the flag, which is the rollback
entry point: M5 removal is gated on that single check.

**`local-expand` (decision D6): deferred**, per
`notes/implicits-phase1-plan.md` Resolution #11.
Transformers receive only the invocation encoding — no
expansion context. A `local-expand` primitive would need
the context passed in; the design hook is to make the
transformer parameter a record `{form: <enc>, context: …}`
in a later phase, never by changing the v1 parameter shape
silently. Trigger: the first macro that must inspect
another macro's expansion.

### 2.6 Checking transformer bodies (decision D7)

**Decision: mandatory pre-expansion body checking; step
budget gated by trust.** The check is the termination /
type mechanism for local transformers (running their own
code is the same trust as running their own program).
An interpreter step budget is **required before any
imported transformer ships** (M4 gate, M0 Q9): imported
transformers are untrusted guest code run at compile
time, and fuel alone bounds invocation *chains*, not
steps inside one invocation. If M0 Q9 finds a step budget
infeasible, M4 is deferred — imported execution does not
ship without one — rather than weakening the gate.
There is no evaluation-time-only fallback: if M0 finds the
check cannot be made mandatory, that kills §2.6 and
the plan is revisited, not weakened silently.

Transformers are checked like ordinary functions
(`typed_macro.gleam` invariant), in a dedicated
**pre-expansion check pass** in `gleam_cli`, before main
expansion runs. A check failure is an expansion failure
naming the transformer, and the command exits 1 without
running anything — the same contract `with_macros`
already honours.

**Check environment: module top-level, not closed — and
mirroring evaluation exactly.** Each transformer body is
checked against an environment built from the top-level
`let`s *preceding* the transformer in source order (imported
transformers prepended before locals, as in §2.3) plus the
builtins dict. This is exactly the set the closure will
capture when its `Lambda` is evaluated, so the check can
never pass what evaluation then fails on — a helper defined
below the transformer is out of scope for check and eval
alike. Checking a transformer in isolation would reject
every transformer that calls a helper, which is most of
them. M0 Q4 must confirm how a `Context` env is built from
top-level lets for `infer.check` (`contextual.gleam:114`).

**The parameter type problem.** EYG's writable types have
no recursion and no type abstraction (`Var / Fun /
Integer / String / List / Record / Union / Empty /
RowExtend / EffectExtend / Never / Promise`), but the
syntax-as-data encoding is inherently recursive
(`{tag: "apply", func: <enc>, arg: <enc>}` nests without
bound). No type can therefore name the parameter. Decision:
bind the parameter to a **fresh type variable** (open,
unconstrained) at check time. Field access on it yields
fresh variables under `levels_j` (M0 Q2/Q4 confirm); the
body is checked for internal consistency only — encoding
shape is enforced by the decoder (§2.2), not the checker.
Q2's actual failure mode is record-pattern unification:
case arms inspecting disjoint field sets
(`{tag: "apply", func, arg}` vs `{tag: "let", binder,
value, body}`) unify into one record type, so the arms
only check if case patterns produce *open* rows that can
absorb the union. If M0 Q2 finds closed rows there, the
fresh-variable decision is dead, not merely weak.
Milestone 0 must confirm whether `infer.check` accepts a
bare lambda node; if it requires a program, wrap the
transformer as `let f = <lambda> f` and discard the
result. A transformer returning `{tag: "var", name: "nonexistent"}`
is not checked by the decoder — names are lookup keys,
not resolved after erasure — and surfaces as an
inference error at the re-stamped invocation meta. That
is acceptable, and a named expectation in the M2 tests,
not a latent inconsistency. The main program's invocations are *not* checked
before expansion (today's behaviour: `add(1, 2)` against
the three-argument core is a partial application only
when the flag is off). Transformers never see inferred
types — no type-directed macros in v1
(`typed_macro.gleam` invariant; Resolution #2).

## 3. Capability, effects, and imports

### 3.1 Effects gating (decision D8)

Transformer code is guest code that the host interpreter
evaluates at expansion time. That is a stronger position
than today's data-only definitions, so gating is two-layer:

1. **Static, bodies only:** a transformer *body*
   containing a `Perform` or `Handle` node is rejected at
   collection time, with a named failure (the analogue of
   today's `check_effects`, `expand.gleam:377-398`). The
   `effects: []` field is retained and a non-empty
   declaration is rejected at the same point. The full
   capability-declaration schema is still deferred; trigger:
   the first guest-authored transformer published to the hub
   (Resolution #7). A `Perform`/`Handle` node in a
   *returned* tree is **not** banned: it is decoded and
   flows into the normal pipeline (re-expansion, class pass,
   `infer.check`, program effects), so handler macros that
   introduce `handle` blocks work. The ban is on code the
   host evaluates at expansion time, never on code the
   expanded program runs.
2. **Dynamic backstop:** transformer evaluation (including
   §2.3's context-building evaluation of top-level lets)
   runs in the interpreter with an empty effect set, so a
   `perform` that somehow survives the static check is
   denied by the sandbox and reported as an expansion
   failure, never executed. The static ban in (1) covers
   the transformer body itself only: a `perform` inside a
   helper the transformer calls is covered by this dynamic
   backstop, not statically — v1 accepts that, since
   helpers are ordinary top-level code, not transformer
   bodies. M2 test: a transformer calling a `perform`-ing
   helper is denied dynamically. M0 Q3 must confirm the
   interpreter can enforce an empty effect set at all;
   if it cannot, §3.1 is killed, not weakened.

No new effect is added, and no policy default changes.
Any proposal to let transformers perform effects is an
escalation, not a design choice this plan makes.

### 3.2 CID-pinned imports

The import path is reused unchanged in shape
(`opt_in.gleam:116-247`): `macro_imports` → lockfile
pinning via `pin_named_instances` → local store,
`offline: True` → `dag_json.decoder(Nil)` decode. Only the
decoder changes: `expand.decode_definitions` becomes
`collect_transformers`, and imported transformers are
collected before any expansion, exactly as imported
definitions are today. A store miss, corrupt block, or
non-conforming term is a named failure
("macro import `<name>` is not in the local store; run
`eyg add` first", "…is not a term in the codec grammar", …);
a hub fetch at expansion time is never attempted.
Non-`Content`/`Pinned` top-level reference lets remain
ordinary imports and are skipped; in particular,
transformers defined in a `Relative` module are not
collected in v1 — only the main file's top-level lets
and CID-pinned imports are.

**Imported self-containment.** An imported transformer
captures only earlier imports and builtins (§2.3), so an
imported block must be a single term whose free names are
all builtins or earlier imports: a transformer whose home
module used a helper defined above it cannot be imported
unless that helper is itself an import entry. The M4
store fixture must exercise an imported transformer that
calls a helper (expect a named failure, or the helper
required as its own import entry).

Trust note: an imported transformer is *code the host will
execute*, unlike a published instance whose type is merely
looked up. CID pinning (`eyg add`/`eyg lock`) is therefore
the gate that makes the import safe to expand with; the
plan does not weaken it, and the first live round-trip test
(§5) must prove an unpinned `@package:version` import is
never fetched or executed.

**Returned-tree reference policy.** CID pinning gates the
transformer, not what it returns: the decoder re-parses
reference text, and `Content`/`Version`/`Pinned`/`Package`/
`Relative` are all constructible. Decision (v1): a decoded
`Reference` in a returned tree is accepted only if that
`Reference` value — compared by structural `Reference`
equality, so a `Pinned` form of a reference that appeared
as `Version` in the argument is *not* the same value and is
conservatively refused — occurs in the invocation's
*expanded* argument subtree (arguments are expanded before
the transformer sees them, §2.5; excluding the head
variable) **or** in the transformer's own definition term
(its closure body and the top-level lets it captures).
The second set is already pinning-resolved through the
import path, so every allowed reference is pinned by the
same gate as the transformer itself — which is what lets
a macro introduce a library call instead of returning an
unbound `Variable` that fails at inference. Any other
reference is an expansion `Failure` naming the
transformer and the reference — including an unpinned
`@package` / `@package:version`. A returned
`Relative` resolves as if written at the invocation site
(its meta origin), not against the process cwd. Running
the returned tree through pinning resolution is rejected
for v1 (it would make expansion do network or lockfile
work per invocation); trigger to revisit: a real
transformer that legitimately introduces a new pinned
reference. CLI test: a transformer returning an unpinned
`@pkg` reference is refused (§4.3).

## 4. Migration

### 4.1 Examples (sketches, not runnable until §2.2 lands)

`merge` — match an `apply`/`apply`/`var` shape and rename
the head, preserving both arguments:

```eyg
let merge = {transformer: (form) -> {
  case form of
    {tag: "apply", func: {tag: "apply", func: {tag: "var", name: "merge"}, arg: a},
     arg: b} -> {Ok: {tag: "apply",
                       func: {tag: "apply", func: {tag: "var", name: "merge_records"}, arg: a},
                       arg: b}}
    _ -> {Error: "merge expects two arguments"}
}, effects: []}
```

`add` — the decision that used to need the sentinel becomes
ordinary pattern matching on the encoding: `int`/`int`
inserts `add_int`, `str`/`str` inserts `add_string`, any
other shape is an `Error` telling the user to write the
dictionary explicitly:

```eyg
let add = {transformer: (form) -> {
  case form of
    {tag: "apply", func: {tag: "apply", func: {tag: "var", name: "add"},
     arg: {tag: "int", value: a}}, arg: {tag: "int", value: b}} ->
      {Ok: {tag: "apply", func: {tag: "apply", func: {tag: "var", name: "add_int"},
            arg: {tag: "int", value: a}}, arg: {tag: "int", value: b}}}
    {tag: "apply", func: {tag: "apply", func: {tag: "var", name: "add"},
     arg: {tag: "str", value: a}}, arg: {tag: "str", value: b}} ->
      {Ok: {tag: "apply", func: {tag: "apply", func: {tag: "var", name: "add_string"},
            arg: {tag: "str", value: a}}, arg: {tag: "str", value: b}}}
    _ -> {Error: "add expects two integers or two strings; write the dictionary explicitly"}
}, effects: []}
```

The core `add_int` / `add` / `merge_records` functions
and the invocations are unchanged; both examples keep
their flag-off behaviour (partial application;
`merge` undefined).

### 4.2 Removal

Delete from `expand.gleam`: `Definition`, `TemplateArg`,
`decode_macro_record`, `decode_pattern`, `decode_template`,
`convert_template_args`, `optional_string`, `guard_instance`,
`decode_definitions` (replaced by `collect_transformers`),
`literal_kind` / `literal_kind_of_args`, `build_template`,
`find_definition` (replaced by transformer lookup),
`check_effects` (replaced by §3.1's static check), and the
`_instance` handling throughout. **Pre-M5 binder audit:**
before deleting the declarative form, re-audit
`examples/macros/` and `guides/use/macros.md` (as they
stand at M5, after the M3 rewrite) for a template
with a template variable in binder position. The
2026-12-25 audit of the current tree found none — both
templates are plain calls over pattern binders
(`add(_instance, x, y)`, `merge_records(a, b)`) — but
if one appears, keep that example on the declarative
form until Tier 2, or state the loss explicitly; do
not delete it in M5 silently. `True`/`False` sugar
remains built-in — its migration is a separate follow-up
(its trigger is a guest macro needing boolean sugar, per
`notes/userland-macros-plan.md`).

### 4.3 Tests

- `gleam_analysis`: encode/decode round-trips over every
  `Expression` constructor; `collect_transformers` (inline,
  stripped, malformed); fuel accounting at the analysis
  level; exact-field-set decoder rejection (extra, missing,
  and wrong-typed fields); determinism (same tree encoded
  twice is structurally identical, plain binders preserved).
  The 17
  definition-driven tests in `expand_test.gleam` are retired
  with the form they test.
- `gleam_cli` (sandbox, following `macros_guide_test.gleam`):
  **first CLI test — non-binding transformers** (`add` /
  `merge`, §4.1) plus a rejection test for a returned
  `{bind: …}` / `mark` (Tier 1 boundary, §2.4); transformer
  expansion end-to-end (both examples, both flag modes);
  transformer returning `Error` / invalid syntax; transformer
  body containing `perform` rejected statically;
  transformer calling a `perform`-ing helper denied dynamically (§3.1); returned `Perform`/`Handle` flowing into the
  normal pipeline (handler macro); shadowing (value binder
  wins); a transformer returning an unpinned `@pkg`
  reference refused (§3.2); imported transformer from a
  store fixture — the first live round-trip of §3.2,
  including the unpinned-import refusal.
- Guide: `guides/use/macros.md` rewritten around the
  transformer form; the first fence becomes a transformer
  example and `macros_guide_test.gleam` still runs it with
  and without the flag.

## 5. Milestones

| Milestone | Work | Exit criteria |
|---|---|---|
| M0 — interface discovery | Nine questions, each naming the section it can kill: **Q1** interpreter `(Value, Value) -> Value` entry point and `Env` construction — kills §2.3 if no entry point can be added; **Q2** transformer-parameter type given no recursive types — kills §2.6's fresh-variable decision if case patterns produce closed rows (disjoint field-set arms then unify into one record type), the failure mode §2.6 names; **Q3** empty-effect evaluation restriction — kills §3.1 if the interpreter cannot enforce it; **Q4** `infer.check` on a bare lambda / open type variable and top-level-env `Context` construction — kills §2.6; **Q5** exact-field validation helpers — kills §2.2's decoder if no helper and no room to add one; **Q6** expanding a top-level `let` definition that invokes a transformer before context-building evaluation, computing the transitive free-variable closure that bounds lazy context building, and fuel accounting for those invocations — kills §2.3's context build if no expansion-before-evaluation order works; **Q7** self- and mutual-recursion between transformers, and whether ordinary top-level recursion uses a mechanism context building must mirror — kills §2.3/§2.6's no-recursion decision if recursion is silently required; **Q8** guest-side spelling of a `BitArray` literal — decides whether `Binary` is genuinely encodable or opaque pass-through (§2.2); **Q9** interpreter step budget feasibility — gates M4: if no budget can be added, imported transformers do not ship. | Written findings plus a list of prerequisite patches in the implementation commit message; no feature code yet — a prerequisite patch (entry point, effect enforcement, `Context` construction, step budget) lands as **M0.5** before M1, so M0's read-only discovery is reconciled with §2.3's first-code-change note. |
| M1 — syntax-as-data | `syntax_encoding` in `gleam_analysis`: encode/decode for every `Expression` constructor (plain `{name}` binders only; `bind`/`fresh`/`mark` rejected, `Binary`, `Select`/`Overwrite` labels), exact-field decoder validation, binder-introduction check (§2.2: returned binder label must occur in the invocation arguments), round-trip + determinism tests (identity transformer round-trip included); `collect_transformers` + stripping. No scope stack, no token minting — Tier 2 adds those. | `gleam_analysis` tests pass (including binder-introduction rejection and coincident-label acceptance); no `gleam_cli` changes. |
| M2 — evaluation orchestration | `with_macros` collects transformers (inline + imported via §3.2), checks bodies first (§2.6), builds the §2.3 lazy evaluation context (free-variable closure only; expanding top-level `let` definitions that invoke transformers, fuel-charged), evaluates closures in the interpreter with an empty effect set, decodes results (returned-tree reference policy), re-expands with per-program fuel 32. **First CLI test: non-binding `add`/`merge` plus `bind`/`mark` rejection and binder-introduction rejection (§2.2).** | `add` and `merge` transformers expand correctly in sandbox tests; top-level-`let`-with-invocation, define-below diagnostic, effectful ordinary `let` untouched by context building, returned `Perform`/`Handle`, `perform`-ing-helper dynamic denial, unbound-`var` inference expectation, `bind`/`mark` rejection, and unpinned-`@pkg` refusal tests green; `True`/`False` untouched. |
| M3 — examples and guide | Rewrite both examples and `guides/use/macros.md`; update `macros_guide_test.gleam`. | `eyg --macros eval` gives `3` / `{x: 10, y: 20, z: 30}`; flag-off behaviour unchanged; guide fence passes both modes. |
| M4 — imported transformers | **Gated on M0 Q9's step budget.** Store-fixture test: CID-pinned transformer expands offline under the step budget; unpinned import refused, never fetched; imported transformer calling a helper (expect named failure or helper as its own import entry, §3.2 self-containment). | CLI test green; `offline: True` path exercised; step budget enforced. |
| M5 — removal | Pre-M5 binder audit (§4.2), then delete the declarative form and its tests; update `notes/userland-macros-plan.md` status. | Pre-M5 audit recorded (no binder-introducing template kept on the declarative form, or its loss stated explicitly); `grep` shows no `Definition` / `TemplateArg` / `guard_instance` / `_instance` in `expand.gleam`; `bin/agent/gate.sh gleam_analysis gleam_cli` PASS; `eyg script entry.eyg` passes; `bin/agent/audit.sh` exit 0. |

**Rollback:** implement M1–M4 alongside the declarative
path, then remove the declarative form in one commit at
M5. Rollback is reverting that commit; the declarative
code is present until M5, so a failed M5 never leaves
the tree without a working `--macros`. Dispatch during
M1–M4 is by collected top-level `let` record shape, not
by milestone: a record with a `transformer` field is a
transformer, a record with a `macro` field is an old-form
definition, and both may coexist in one module under
`--macros` (each expanded by its own path); flag-off
strips both. M2's CLI tests therefore run the new form
under `--macros` from M2 on, with no contradiction to
the M5 removal.

## 6. Risks and open questions

- **Nested evaluation cost.** Every invocation evaluates a
  guest closure. Fuel bounds the count, not the work; a
  pathological transformer can be slow but bounded. Trigger
  to revisit: a real program whose expansion time is
  dominated by transformer evaluation.
- **Single-invocation termination.** Fuel bounds invocation
  *chains*, not steps inside one invocation. Local
  transformers accept that risk explicitly (running their
  own code is the same trust as running their own program);
  imported transformers do not — a step budget is a hard
  gate for M4 (M0 Q9), and if no budget can be added,
  imported execution does not ship. Trigger for local
  transformers: a real diverging transformer — then
  re-open §2.6.
- **Encoding ergonomics.** Record-encoded syntax is verbose
  to match on. This is the accepted v1 trade for avoiding
  interpreter/`spec` changes; the D2 revisit trigger (a
  transformer that needs per-node meta, or ergonomics that
  block a real macro) moves the dedicated `Syntax` type
  forward.
- **Imported-code trust.** §3.2 makes CID pinning the
  security boundary for executed code. If the hub ever
  accepts republishing, the pinning story must be
  re-audited before transformers are published.
- **Checking order.** §2.6's pre-expansion body check is
  the least-proven part; M0 (Q2/Q4) exists to kill it early
  if `infer.check` cannot support a bare lambda, an open
  parameter variable, or a top-level-env `Context`. If it
  cannot, §2.6 is revisited — there is no fallback to
  evaluation-time-only checking (that would drop the
  `typed_macro` invariant and the §2.6 decision).
- **Open, escalated, not decided here:** any new effect,
  any policy-default change, any `spec/builtins.json` or
  `spec/ir_suite.json` change, and a capability schema
  beyond `effects: []`. All require an operator decision
  before implementation, per the goal's blocker rule.

## 7. Verification of this plan

Re-check, against the written document: §1 cites
file:line evidence for the sentinel, `Definition` /
`guard_instance`, definition stripping, the CID import
path, and the spike invariants; §2 gives a recommendation
for syntax representation, pipeline order, hygiene
(Tier 1: plain binders only, `bind`/`mark`/`fresh`
rejected), fuel (per program, invocation-chain
diagnostic), and `local-expand`; §3 specifies capability
gating (bodies only) and CID-pinned offline imports
plus the returned-tree reference policy; §4 migrates
both examples and replaces the definition-driven tests
(first CLI test: non-binding `add`/`merge` plus
`bind`/`mark` rejection); §5 sequences implementation
with rollback and M0's nine discovery questions; and
`bin/agent/audit.sh` exits 0 on re-check after this
revision.

> **Superseded history.** The three digests below
> record the pre-split unified design and are history
> only: no statement in them is normative where it
> conflicts with §§2.2/2.4/3.2/5. In particular they
> are superseded where they describe `bind`/`mark`/`fresh`
> in M1/M2, a Tier 1 decoder scope stack,
> `mark`-to-`bind` resolution or a `fresh` definition in
> Tier 1, a binder-introducing first CLI test, or a
> returned-tree reference policy limited to the
> argument subtree (widened to the transformer's own
> definition term, §3.2). The normative Tier 1 text is
> §§2.2/2.4/5: plain binders only, `bind`/`fresh`/`mark`
> rejected.

**Review digest (2026-12-25).** Preserved as reviewed:
single expansion phase before inference, decode failures
as expansion errors, CID-pinned offline imports, sentinel
removal as removal (not sugar), deferred dedicated
`Syntax` type and `local-expand`, meta re-stamping,
implement-alongside-then-delete-in-one-commit rollback.
Fixed: (1) mark/bind + `{fresh}` in M1/M2, binder-introducing
first CLI test; (2) no recursive parameter type — fresh
type variable, module top-level check environment, mandatory
pre-expansion check, step budget rejected; (3) §2.3 closure
`env` construction specified, M0 Q1; (4) `perform`/`handle`
ban narrowed to bodies, returned nodes flow through;
(5) returned-tree reference policy (argument-subtree only)
with unpinned-`@pkg` refusal test. Smaller corrections:
`Select`/`Overwrite` labels, `Binary` encodable, `Tagged`
spelling note, exact-field decoder validation, determinism
invariant, per-program fuel with invocation-chain
diagnostic, flag check once outside the walk.

**Gap pass (2026-12-25, post-review).** Ten open questions
found by re-reading §2.3/§2.6/§3.1 against each other and
folded in here, not left open: (1) top-level `let`s invoking
transformers are expanded (fuel-charged) before context-
building evaluation, body check first; (2) check env mirrors
eval env — preceding lets only; (3) no transformer
recursion in v1; (4) `perform` in a called helper is covered
dynamically only; (5) decoder uses a scope stack — innermost
active bind, dangling `mark` refused, pre-order minting;
(6) `Binary` guest spelling is M0 Q8; (7) reference policy
compares structurally against the *expanded* argument
subtree, returned `Relative` resolves at the invocation
site; (8) malformed transformers pass through flag-off,
last duplicate wins, local shadows imported, no aliasing;
(9) `Relative`-module transformers not collected in v1;
(10) M0 grows Q6–Q8.

**Second review digest (2026-12-25).** Accepted as
sound; five defects fixed, all local to §2.2–§3.2:
(1) encode writes plain `{name: …}` binders — `bind`/`fresh`
only on decode — so identity round-trips of copied binders
no longer mint tokens; unmarked `var`s resolve to plain
binders only, `mark`s to `bind`s with matching `name`;
(2) `{fresh: …}` is now defined: a token nothing can
reference, a `mark` naming it is a dangling-mark failure;
(3) context building is lazy — only the transitive
free-variable closure of the collected transformers is
evaluated, so effectful ordinary lets stay in the
program's effect row; (4) a transformer defined below
its invocation is a named expansion failure, preserving
the check-env-mirrors-eval-env invariant; (5) the
returned-tree reference policy also allows references in
the transformer's own definition term (already
pinning-resolved). Smaller: imported self-containment
(§3.2, M4 fixture), dispatch by record shape during
M1–M4, M0.5 prerequisite patches, exact-field validation
in the decoder only, Q2's closed-row failure mode, and
the unbound-`var` inference expectation.

**Split digest (2026-12-25).** The plan is split into
Tier 1 (this document: non-binding transformers, plain
binders only, lazy closure, step budget gating imported
transformers) and Tier 2
(`notes/transformer-macros-tier2-hygiene-plan.md`:
binder-introducing hygiene via `bind`/`mark`/`fresh`
over a kind-tagged scope stack, reusing Tier 1's
encoding, decoder, collection, check, context, fuel,
and reference policy). Tier 2 starts only on a concrete
pinned-library demand for a *hygienic*
binder-introducing transformer; the Tier 1 decoder rejects the Tier 2
spellings until then.
