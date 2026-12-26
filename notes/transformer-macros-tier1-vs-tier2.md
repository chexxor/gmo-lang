---
name: transformer-macros-tier1-vs-tier2
description: Compare and contrast for future reference — Tier 1 non-binding transformer macros vs Tier 2 binder-introducing hygiene, with worked examples and the history that led to the split.
date: 2026-12-25
---

# Transformer macros — Tier 1 vs Tier 2

Why there are two plans: the transformer-macro design
started as one feature. Two technical reviews and a
strategic review showed the binder-introducing half
(hygiene) is the expensive, mismatched part — a nominal
mechanism bolted onto a structural language, with a
compile-time untrusted-code trust problem — while the
non-binding half (inspect and rebuild `apply`/`var`/
literal nodes) is safely correct and already covers the
examples that motivated the work (`add`, `merge`). The
split keeps the safe half shippable now and defers the
mismatched half to a separate effort that reuses it.

- Tier 1 (to be shipped first): `notes/transformer-macros-plan.md`
- Tier 2 (deferred): `notes/transformer-macros-tier2-hygiene-plan.md`

## Shared ground

Both tiers use the same outer form, invocation syntax,
input encoding, and pipeline. A transformer is a
top-level `let` whose value is a record with a
`transformer` lambda and `effects: []`; an invocation is
an ordinary application; expansion runs in one phase
before inference; decode failures are expansion
errors; imports are CID-pinned and offline; `perform` /
`handle` are banned in transformer bodies but not in
returned trees; fuel is per-program with an invocation-
chain diagnostic. Tier 2 changes none of this — it
extends the decoder's binder handling and threads a
`hygiene_enabled` flag (`--macros-tier2`, default off)
from `with_macros` into `decode`.

## Tier 1 example: `merge` (non-binding)

From `notes/transformer-macros-plan.md` §4.1:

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

Semantics: match the shape `merge a b` and rename the
head to `merge_records`, preserving both argument
subtrees untouched.

`add` is the same pattern, dispatching on literal kinds:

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

`int`/`int` inserts `add_int`, `str`/`str` inserts
`add_string`, otherwise `{Error: …}`. No binder is
ever synthesized; every `let`/`lambda` in a returned
tree is a pass-through of an input binder.

## Tier 2 example: `introduce_tmp` (binder-introducing)

Tier 2's first test, in Tier 2's extended encoding:

```eyg
let introduce_tmp = {transformer: (form) -> {
  case form of
    {tag: "apply", func: {tag: "var", name: "introduce_tmp"}, arg: a} ->
      {Ok: {tag: "let", binder: {bind: "tmp"}, value: a,
            body: {tag: "var", mark: "tmp", name: "tmp"}}}
    _ -> {Error: "introduce_tmp expects one argument"}
}, effects: []}
```

Semantics: wrap the argument in `let tmp = a in tmp`
where `tmp` is *introduced by this invocation*. The
decoder mints a token for `{bind: "tmp"}` and binds the
`{mark: "tmp"}` reference to that token, then renames
both to a deterministic `tmp_n` not occurring in the
returned tree or the arguments, so the introduced `tmp`
neither captures nor is captured by a user `tmp` in
the enclosing scope. The naive name-only
version of this return — `{tag: "let", binder: {name: "tmp"}, …,
body: {tag: "var", name: "tmp"}}` — is exactly what
Tier 1 sidesteps by never introducing binders and what
Tier 2 makes explicit.

## Syntax and semantics

| | Tier 1 | Tier 2 |
|---|---|---|
| Definition / invocation | `let add = {transformer: …, effects: []}`, `add(1, 2)` | identical |
| Input binder encoding | `{binder: {name: label}}` | identical |
| Returned binder | plain `{name}` only (copied) | `{name}` (copied), `{bind}` (introduced, referenced by `mark`), `{fresh}` (never referenced) |
| Reference | preserved verbatim — no decoder resolution; binding is decided downstream by inference over the emitted tree | unmarked `var` → innermost active plain binder; `mark` `var` → innermost active `bind` with matching `name` |
| Capture guarantee | by decoder check: a returned binder label must occur as a binder label in the invocation's arguments (§2.2) — modulo coincident labels | by decoder: kind-tagged scope stack, token minting, renaming on output (never erasure) |
| Decoder state | none — no scope stack, no tokens | scope stack, pre-order token minting, reset per invocation |
| Rejected | `{bind}`, `{fresh}`, any `mark`; a returned binder label not occurring in the invocation's arguments | dangling/mismatched `mark`; `mark` naming a `fresh` binder |
| Expresses | head/literal rewriting, closed-template inlining (`merge`, `add`) | wrapping in `let`/`lambda`, temp bindings, binder-introducing forms |
| Trust gate | step budget required before imported transformers ship (M0 Q9) | same gates, unchanged |

The Tier 1 boundary is enforced by the decoder, with
one documented over-approximation: the marked
`{bind}`/`{fresh}`/`mark` spellings are rejected, and
a returned plain binder label must occur as a binder
label in the invocation's arguments (§2.2) — so a
new plain binder is rejected, while a coincident label
(an already-present binder label reused for a new
binder) slips through unhygienically. Tier 2 removes
that limitation by making introduction explicit and
renaming it on output.

## History that led to the split

1. Sentinel design (`notes/userland-macros-plan.md` §2)
   audited: `_instance` smuggled through the variable
   namespace, hard-coded literal kinds and guards.
2. Transformer plan drafted: single phase, expansion
   before inference, syntax-as-data, CID-pinned
   offline imports.
3. First technical review: five blocking issues — hygiene
   over a name-only encoding, no recursive type for the
   parameter, undefined closure evaluation context,
   `perform`/`handle` ban too broad, returned-tree
   references ungated. All fixed in the plan.
4. Gap pass: lazy free-variable-closure context building,
   check-env-mirrors-eval-env, no transformer recursion,
   scope-stack (now Tier 2 only, not Tier 1), define-
   below diagnostic, expanded-argument-subtree reference
   policy.
5. Second review: input-binder spelling, `fresh`
   semantics, lazy context building, widened reference
   policy, M0.5, closed-row failure mode. Fixed.
6. Strategic review: the architecture is right for the
   goal as stated, but the goal's priority is wrong —
   macros are a payoff for boundary work, not a step
   toward it; binder-introducing hygiene is the
   mismatched part. The split answers it: Tier 1 is the
   safely-correct, generic feature; Tier 2 is the
   mismatched design, deferred behind a concrete
   pinned-library demand and built on Tier 1.

## What to read next

- Implementing Tier 1: `notes/transformer-macros-plan.md`
  (M0–M5).
- Implementing Tier 2: `notes/transformer-macros-tier2-hygiene-plan.md`
  (T2-M1–T2-M2), only after a pinned library demands a
  binder-introducing transformer.
