---
name: userland-macros-plan
description: Plan to move both --macros examples and the expansion pass from hard-coded built-ins to userland (guest-authored, CID-pinned) macros, in one phase.
date: 2026-12-25
---

# Userland macros plan

Status: implemented 2026-12-25 (goal my3azlzz-cof3h7), superseded
2026-12-26 by the Tier 1 transformer form
(`notes/transformer-macros-plan.md`): the declarative form
(`{macro: {pattern, template, guard, _instance}}`) was removed in
M5, and `expand.gleam` now only collects `{transformer: ..., effects: []}`
definitions. See `notes/m5-binder-audit.md` for the pre-removal audit. Two deviations
from §2 as written, both forced by the parser: the definition field is
`pattern`, not `match` (`match` is a reserved keyword), and the
instance sentinel is `_instance`, not `$instance` (`$` is not an
identifier character). Definitions are stripped before inference in
both flag modes — a definition left in the tree is type-checked as an
ordinary term, and its pattern/template variables are unbound.
Imported definitions resolve via `pin_named_instances` + local-store
`dag_json` decode (the `inline.gleam` precedent), not
`elaborate_tree`/`instance_types`, which type instances rather than
decoding definition terms. Non-`Content`/`Pinned` top-level reference
lets are ordinary imports and are skipped, not fetched.
Both macros — `merge` and dictionary-inserting `add` — move in one
phase. `True`/`False` sugar stays built-in until a follow-up phase
(trigger: a guest macro that needs boolean sugar, or an operator
decision to bundle it here).

## 1. What is built-in today (audit, 2026-12-25)

Expansion is one host pass over parsed IR:

- `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam:57`
  (`with_macros`) calls `expand.expand(tree, True)` when
  `OptIn.macros` is on (`config.gleam:34`: default `False`), and
  composes upstream of `with_classes`. Expansion failure prints
  `error:` lines and the command exits 1 without running.
- `languages/gmo/packages/gleam_analysis/src/eyg/analysis/macro_/expand.gleam:48`
  (`expand/2`) takes only a tree and a boolean — no definitions,
  imports, or tables are passed in.
- `expand.gleam:122` (`expand_apply`) hard-codes the two names:
  a two-argument head `merge` becomes `merge_records`
  (`expand_merge`, `expand.gleam:236`), and a two-argument head
  `add` is dictionary-inserted (`expand_add`,
  `expand.gleam:165`).
- The instance mapping is hard-coded in `instance_for`
  (`expand.gleam:218`): `Integer -> add_int`, `String ->
  add_string`. Non-literal or mixed-kind arguments are an
  explicit expansion error naming the explicit form.
- Shadowing is hard-coded in `bound` (`expand.gleam:280`):
  a user binder named `merge`/`True`/`False` shadows the macro;
  a user binding named `add` does **not** shadow insertion.
- Fuel is `expand.gleam:36` (`fuel = 32`), with a distinct
  exhaustion diagnostic, never a type error.
- The examples define only cores: `add_int`/`add` at
  `examples/macros/add_macros.gmo:40-41`, `merge_records` at
  `examples/macros/merge_macros.gmo:43`. The parser has no
  macro form (`grep -i macro languages/gmo/packages/gleam_parser/src`:
  no matches, 2026-12-25).

What userland replaces: the hard-coded names, `instance_for`,
the shadowing special cases, and the `expand/2` signature. What
userland keeps: the pipeline, fuel, scope handling, and the
core functions.

## 2. Definition mechanism (recommended; operator decision flagged)

First form: `syntax-rules`-shaped pattern/template definitions,
as modelled in `spike/implicits/src/spike/hygiene.gleam:103`
(`expand_add`) and `spike/implicits/src/spike/typed_macro.gleam:37`
(a macro is a `syntax -> syntax` function). Procedural macros
and `local-expand` wait until a macro must inspect another
macro's expansion (proposal build order 3; Resolution #11).

A definition is an ordinary `let` binding in IR — no parser
change, no new IR node, no enforestation:

```
let merge = {macro: {match: (merge a b), template: (merge_records a b)}}
```

The expander runs a definition-collection pre-pass over
top-level `let`s before rewriting calls, removes collected
definitions from the tree before `infer.check`, and treats a
definition's template head as macro-scoped (shadowing rules
move into the definition, not the expander). The exact record
shape above is the recommendation to ratify, not a frozen
format: alternatives (a `macro` constructor in IR, or a
definition as a typed `Syntax -> Syntax` function value) are
rejected for this phase because they need a parser or IR
change the macro proposal deliberately avoids.

Per macro:

- `merge`: pattern `(merge a b)`, template
  `(merge_records a b)`, arguments keep their scopes.
- `add`: pattern `(add x y)` with a **syntactic** literal-kind
  guard on both arguments (`Integer`/`String`, same kind),
  template `(add <instance> x y)` where `<instance>` comes
  from the definition (e.g. `add_int`/`add_string`), not from
  a built-in table. Guard failure keeps the current explicit
  error naming the explicit form. The guard must inspect the
  literal node only — never an inferred type (Resolution #2,
  literal-rewrite over general resolution).

## 3. Imported definitions: CID-pinned, same path as instances

Inline definitions cover the single-file examples. Imported
definitions resolve exactly as published instances do
(Resolution #12): named entries (`@package:version`) are
pinned by the lockfile beside the entry, the pass runs
offline against the local store, and only `Content`/`Pinned`
references are typed. The code to reuse is
`opt_in.elaborate_tree` (`opt_in.gleam:164`) with
`pin_named_instances` (`:213`) and `instance_types` (`:243`).
A macro-bearing import inherits the LSP `Lookup` boundary
until the pure context resolves it
(`notes/grout-macro-dictionary-impact.md:167-171`). A miss
is a named failure, never a hub fetch at expansion time.

## 4. Capability gating

`--macros` remains the capability gate for expansion
(Resolution #7): default off, no new effect — expansion is a
host pass over parsed IR, not a guest-visible effect.
Guest definitions carry an `effects: []` declaration in the
first cut; a definition whose template would introduce a
`perform` is rejected at expansion time. The full
capability-declaration schema is an operator decision,
triggered by the first guest-authored macro published to the
hub (Resolution #7) — this plan does not freeze it.

## 5. Invariants preserved

- Pipeline: parse → expand (single phase) → class-dictionary
  pass → `infer.check` (header, `expand.gleam:1-8`).
- Parsing stays context-free; expansion never runs inside
  grout's projection pipeline, and grout never expands.
- Hygiene by scope sets with internal binder tokens, erased
  before the tree is returned or hashed (`expand.gleam:16-20`);
  introduced nodes keep the invocation's meta.
- Fuel 32, distinct exhaustion diagnostic (`expand.gleam:36`).
- No new operators; invocations stay ordinary applications.

## 6. Future edits (one phase, both examples)

1. `expand.gleam`: replace `expand/2` with definition
   collection + pattern/template matching; delete
   `expand_apply`'s hard-coded names, `expand_add`'s
   `instance_for` table, and the `add` shadowing exception.
2. `opt_in.gleam:57`: pass collected definitions (inline and
   CID-pinned imports, via `elaborate_tree`'s instance path)
   into expansion; keep `with_classes` composition unchanged.
3. `examples/macros/add_macros.gmo:40-42` and
   `examples/macros/merge_macros.gmo:43-44`: add the two
   definitions, keep the cores and invocations.
4. `guides/use/macros.md`: rewrite "Where the macros live"
   from built-in to userland; keep the first `eyg` fence
   byte-identical (the fence suite extracts it).
5. Tests: port `languages/gmo/packages/gleam_analysis/test/eyg/analysis/macro_/expand_test.gleam`
   cases (identity when off, shadowing, fuel, non-literal
   errors) to definition-driven expansion; built-ins are
   removed only after both examples pass with definitions
   and fail identically without the flag.

## 7. Ordering and triggers

Inside the phase: Syntax/pattern matcher → definition
collection → inline examples → CID import path → capability
schema decision (gate before any publish). Trigger to start
implementation: operator ratifies the definition shape in §2.
Trigger to revisit: a real program whose dictionary choice is
not syntactically determinable, or a macro that must inspect
another macro's expansion (Resolution #11).
