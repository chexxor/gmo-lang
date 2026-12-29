---
id: record-update-elaboration
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "git show pre-remove-ir-node:packages/gleam_ir/src/eyg/ir/tree.gleam | grep -q 'Remove(label: String)' && git show pre-remove-ir-node:packages/gleam_ir/src/eyg/ir/dag_json.gleam | grep -q '\"r\" -> label_decoder(ir.Remove' && ! grep -q 'Remove(label: String)' languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam && grep -q 'ir.Overwrite(label) -> value(v.Partial' languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/state.gleam && grep -q 'Record Update (Extension Spread)' guides/learn/syntax.md && ! grep -q 'ir.Label' languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam && eyg eval -c 'let p = {name: \"a\"} {age: 2, ..p}' | grep -q 'age: 2'"
confidence: medium
sources: [languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam, languages/gmo/packages/gleam_ir/src/eyg/ir/dag_json.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam, languages/gmo/packages/gleam_parser/src/eyg/parser/parser.gleam, languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/state.gleam, languages/gmo/packages/gleam_compiler/src/eyg/compiler/js.gleam, guides/learn/syntax.md, docs/world/proposed/row-polymorphism.md, docs/world/proposed/record-merge.md, docs/world/proposed/record-reflection.md, docs/world/proposed/typed-expansion-track.md, notes/tier1-scope.md]
supersedes: null
superseded_by: null
---

# record-update-elaboration

Proposal: remove the special `{age: 31, ..person}` syntax by
elaboration (method 2b of the 2026-12-27 digest of
`Removing EYG Record Update Syntax.md`), keeping `Overwrite` in the
IR and adding no builtin. Nothing is implemented by this page;
Tier 1 (`Remove`, extension spread, rest patterns) already is.

## Why

Special syntax is less composable than library functions: a
`{age: 31, ..person}` cannot be passed, stored, or composed,
whereas a field accessor can. The digest of the 2026-12-27
report asks whether that syntax can go without losing the
compile-time guarantees, and whether the minimal IR set
(`remove`, `field`/`k`, `Label` `L`+`O`) opens more. This page
records the answer: the syntax can go, `Remove` already exists,
and the remaining additions buy values, not polymorphism.

## What the code does today (verified 2026-12-27; `Remove` facts on `pre-remove-ir-node`, the rest on `chexxor` @ `11accb72`)

- Spread already lowers to `Extend`, not `Overwrite`
  (`parser.gleam` `do_record` `..` branch → `build_record`).
  `extend(l)` (`contextual.gleam:1108`) adds or overwrites and
  requires no presence; `overwrite(l)` (`:1112`) requires the label
  in the input row and **may change the field type** — the report's
  open questions 2 and its overwrite-only premise are stale here.
- Bare `ir.Select`/`Extend`/`Overwrite`/`Remove` evaluate to
  `Partial` function values (`state.gleam:113-119`), so
  `g`/`o`/`e`/`d` are usable as values today. Bare `.name`
  accessor syntax does not exist.
- `Remove(label)` exists **only on the `pre-remove-ir-node`
  branch** (codec code `"r"`, not the report's proposed
  `"d"`, JS backend included; its prim requires presence
  via `rewrite_row`; no `Lacks` constraint exists). Commit
  `2699f6fe` removed it from `chexxor`, so the table below
  describes it as an upstream-stable node that must stay
  decodable if it returns, not as a chexxor fact.

## The design

**1. Label sugar (parser only, no IR node).** `` `age `` desugars
to a record of partials over existing nodes:

| field | node | purpose |
| --- | --- | --- |
| `name` | `s` | serialisation, messages |
| `get` | `g age` | read |
| `set` | `o age` | overwrite: presence required, type may change |
| `insert` | `e age` | add or overwrite |
| `remove` | `d`/`r` | delete, presence required |
| `wrap` / `branch` | `t age` / `m age` | variant construct/match |

`{age: 31, ..person}` becomes `` `age.set(31, person) `` for a
strict overwrite, `` `age.insert(31, person) `` for the current
spread semantics. Sugar is the only part that gives
`let f = record.set` a value: the label is fixed at the sugar site.

**Delivered differently, 2026-12-27 (goal my6i9jc4-lvdcfw).**
No parser change: the same five operations ship as macro
transformers in `eyg_packages/pantry/records_macros.gmo`, expanding
to the bare `Select`/`Overwrite`/`Extend`/`Tag`/`Case`
encodings. `remove` is absent (`Remove` is not on this
branch); the sugar itself is deferred, 2b (§2) unaffected.

**2. Elaboration, 2b.** A literal call `` `age.set(31, r) `` (and
`insert`) is specialisable at elaboration to the existing
`Overwrite("age")` / `Extend("age")` node. 2b is a front-end
pass only: stored IR, hashes and every runtime are unchanged, and
`Overwrite` stays decodable forever for published CIDs. Its limit
is structural: it specialises *applications*, not values, so it is a
migration and differential-checking step, not the endpoint. The
sugar (§1) is the endpoint; 2b keeps literal sites fast and
identical while syntax is removed.

**3. No builtins, no effects.** Record operations are pure; the
operator's no-new-builtins constraint (2026-12-26) holds. The
author's "inspection as an effect" precedent is not followed
here: nothing in §1–2 inspects a term. Enumeration (below)
would be inspection and is deferred, not smuggled in as an effect
or a builtin by default.

## Staging

1. Sugar + library (`update`, `rename`, one codec) alongside the
   existing syntax, tests wired into root `entry.eyg`. **Delivered
   in macro form, 2026-12-27**: `eyg_packages/pantry/records_macros.gmo` plus
   `pantry.records.compose`/`when`. Parser sugar deferred.
2. Differential: desugar `{..}` through §2 and compare against
   the current `Extend` lowering on the existing suite.
3. Delete `..` syntax; keep `Overwrite`/`Remove` decodable;
   update `guides/learn/syntax.md`.

## What the IR additions unlock

| Addition | Status | Unlocks | Does not unlock |
| --- | --- | --- | --- |
| `Remove(label)` `"r"` | **done** | omit, rename (`to.insert(from.get(r), from.remove(r))`), rest patterns, `hide_password` | removal of a label *list* (sugar over `r`); soundness after a duplicate-label `Extend` chain (needs a `Lacks` constraint — open) |
| `field(label)` `"k"` | proposed, deferred | a label bundle as one value without sugar expansion; editor-visible form | label-parameter polymorphism: function parameters are not polymorphic, so one parameter cannot be used on differently typed records |
| `Label` `L` + label-consuming `O` (and `E`/`D`/`G` mirrors) | proposed, deferred | one label parameter usable across record shapes (`same_key`) | runtime choice between labels (singletons only); enumeration/fold. Costs 5 nodes plus Leijen row-equality predicates |
| `Keys`/`Has` | not proposed | — | enumeration, `fold`, `map` stay blocked: they need a primitive/effect decision and polymorphic parameters or a `Dynamic` type, respectively |

Patch composition needs no IR addition: patches are
functions built from `insert`, merged by composition
(`b(a(r))`). It does **not** merge two arbitrary record
*values* (`{..a, ..b}` still needs a row-union rule).
Dynamic-label get from a runtime string stays out; a list
of `{key, value}` pairs is the dynamic shape. Deep update is
composition of `get`/`set` on nested records.

## Future avenues opened

- **Field-first libraries**: codecs, redaction, rename as
  ordinary EYG over sugar partials — the motivating use.
- **A `Label` kind, if evidence accrues**: only when libraries
  keep passing the same field twice or storing labels for
  many shapes; predicates and the five-node family arrive
  together, never the node alone.
- **Homogeneous-only quantity operations**: fold/map over a
  record whose fields share one type is typeable once sugar
  exists; heterogeneous fold still needs the type system.
- **`Lacks` hardening**: a negative constraint makes
  `Extend`-then-`Remove` sound and enables a strict `insert`
  that rejects existing labels.

## Alternatives considered (2026-12-27 digest)

A second expert report proposed four routes to removal without a
`remove` node. On this branch `Remove` exists, so the question is
what each route still buys. All four were checked with `eyg eval`
2026-12-27.

1. **Rebuild** — `{name: r.name, height: r.height}` for known
   labels. Subsumed: rest patterns + `Remove` rebuild via a
   `Select` chain, and unknown extra fields survive through the
   row tail. The caller-passed remover pattern is exactly the
   library-function form §1 provides. Default route.
2. **Marker** — `{age: Removed({}), ..person}`. Verified: `Extend`
   changes the field type, so `!int_add(marked.age, 1)` is a type
   error while other fields work. Cheapest route for "code can't
   use it", but the label stays at runtime, visible in equality
   and printing — a fallback for type-level hiding only, not a
   substitute for `Remove` (serialization, exact equality).
3. **Records as `match` functions.** Access verified, including
   reading both a string and an int field from a parameter —
   each invocation is separately typed, so the report's typing
   concern is overstated. Removal still needs an aborting branch
   or a runtime effect for a pure operation. Rejected.
4. **Key/value list.** Runs, but mixed values need one shared
   type, order reverses, lookups fail at runtime, and nested
   recursive shapes are rejected by the unifier. The dynamic-
   shape route only; static records stay the default (see
   `notes/record-label-reflection-deferral.md`).

5. **Transformer macro** — `hide_password` as a
   `{transformer: ...}` let. Verified 2026-12-27: it
   specializes on record *literals* (walks the `Apply`/`Extend`
   encoding, drops `password`) but fails on `hide_password(bob)`
   with "not a record literal": expansion runs after parsing
   and before type checking (`guides/use/macros.md`), so the
   transformer receives syntax encodings only — no inferred
   record type, no unification. Type-directed macros are a
   separate host-first track, not Tier 2
   (`docs/world/proposed/typed-expansion-track.md`). Same
   known-label limit as rebuild (macros are always on in gmo).

Answers to the report's questions on this branch: (1) hiding
for serialization and exact equality needs real removal;
renaming and dropping a dependency are `Remove` + `insert`.
(2) Gone at runtime when observed whole; marker only when only
the type must change. (3) Labels known at compile time for
sugar/`Remove`; dynamic labels go to the key/value list.
(4) Yes — row tails carry unknown extra fields. (5) EYG's own
checker suffices; no user type checker is needed.

## Relation to other proposals

`row-polymorphism.md` Tier 1 is the substrate; Tier 2's
`omit`/`rename` become sugar functions, not syntax.
`record-merge.md` survives as the row-union problem patch
composition does not solve. `record-reflection.md` Phases 1–4
stay on hold: enumeration/fold remain deferred by this page's
§3, and `k`/`L`+`O` are the no-builtin alternative to its
builtin family.

## Verification performed

2026-12-27 on `pre-remove-ir-node` @ `cd42a296`: the
front-matter `verify` (IR/codec/prim/Partial/guide greps,
no `ir.Label`, and `eyg eval` adding a field through spread)
exited 0. Re-run on `chexxor` @ `11accb72` the `Remove` greps
failed — commit `2699f6fe` removed the node from this branch —
so `verify` was rewritten to assert `Remove` on
`pre-remove-ir-node` via `git show` and its absence here;
that rewritten verify passes. `eyg eval` of
`{age: 2, ..p}` on `{name: "a"}` prints `{age: 2, name: "a"}`.
No implementation change was made for this digest; sugar and 2b
elaboration are unimplemented and untested.
