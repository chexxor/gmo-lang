---
name: tier1-scope
description: Where Tier 1 row polymorphism (rest patterns, extension spread, removal) touches the toolchain, and the design decisions that fall out of reading the code.
date: 2026-12-27
---

# Tier 1 scope (row-polymorphism MVP steps 1–3)

Read 2026-12-27 against `packages/{gleam_parser,gleam_ir,gleam_analysis,gleam_interpreter,gleam_compiler}`. No code changed yet.

## Extension spread — parser only

- `languages/gmo/packages/gleam_parser/src/eyg/parser/parser.gleam`: `do_record`'s
  `..` branch (~L911–921) calls `build_overwrite`, which emits
  `ir.Overwrite` for every assignment before `..`; `build_record`
  emits `ir.Extend`. `do_record` is the only surface producer of
  `Overwrite`.
- `languages/gmo/packages/gleam_analysis/.../levels_j/contextual.gleam`: `extend(l)`
  (L1106) already types `Record(q(1)) -> Record(RowExtend(l, q(0), q(1)))`;
  `overwrite(l)` (L1110) requires the label in the input row. `prim`
  dispatch at L983–997.
- `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/state.gleam` L162–176:
  `Extend` is unconditional `dict.insert`; `Overwrite` checks presence
  first. Runtime behaviour of the two is otherwise identical.
- Decision: emit `Extend` from the `..` branch (i.e. reuse
  `build_record`). `{age: 31, ..person}` still overwrites via
  `dict.insert`; `{new_field: 1, ..person}` now type-checks because
  the `extend` schema does not require presence. `Overwrite` stays in
  the IR for already-published documents and keeps its strict prim;
  nothing new is needed in the interpreter or JS backend
  (`js.gleam` L256 already handles `Extend` chains).
- Risk to test: `extend` on a row already containing the label
  produces a duplicate label in the output `RowExtend` chain.
  `rewrite_row` finds the first match, so later `Select`s see the new
  value; pin this with an analysis test.

## Rest patterns — one new IR node, no Lacks constraint

- `parser.gleam`: `Pattern` (L113) is `Assign | Destructure(List(Match))`;
  `do_destructure` (L121) accepts only `Name` fields; `destructured`
  (L173) folds each named field into a `Select` `let` over
  `ir.Variable("$")`. Parameter patterns go through `do_patterns` /
  `one_pattern` and the same fold (L394).
- `destructured` must gain a `..rest` case: bind `rest` to the subject
  with one `Remove(label)` applied per named field.
- New IR node `Remove(label)`, per `docs/world/runbooks/adding-an-ir-node.md`:
  `gleam_ir/tree.gleam` constructor + traversal, `dag_json.gleam`
  codec (free code: `r` — verify against the full decoder switch),
  `spec/README.md`, `spec/ir_suite.json` entry (CID via `eyg parse`),
  `spec/evaluation/core_suite.json` case, interpreter `state.gleam`
  (`dict.delete`, or fold over `dict.to_list` if the stdlib lacks it),
  analysis prim, JS backend (`js.gleam` L288 `Select` pattern, plus
  `compiler/ir.gleam` if it matches on constructors), and the
  runbook's other consumers (`class_/elaborate.gleam`,
  `morph/editable.gleam`, `website/.../tree.gleam`).
- Analysis: `remove(l) = pure1(Record(RowExtend(l, q(0), q(1))), Record(q(1)))`.
  This works because `binding/unify.gleam`'s `rewrite_row` (L157)
  walks the chain to the label and returns the chain *minus* it, and
  binds an unbound tail var to `RowExtend(label, field, rest)` —
  requiring presence. No `Lacks` constructor is needed for removing a
  known field. (Absence constraints for "must not have field" remain
  future work; nothing in steps 1–3 needs them.)
- Formal Lean mirror is not affected: `Remove` does not participate
  in the class-dictionary pass.

## Removal as a library function

`hide_password` style is just `let {password, ..rest} = record` plus a
literal rebuild, or a `Remove`-based helper once the node exists.
Removal of a *named* field is Tier 1; removal of a *list* of labels
(`omit(rec, [password, token])`) is Tier 2 sugar over the same node.

Implemented 2026-12-27 (commits `a0ae3830` rest patterns, `95f443fc`
extension spread). Removal is satisfied by rest patterns + the `Remove`
node (codec code `"r"`, not the `"d"` floated in the 2026-12-27
report): no `\ field` syntax and no `Lacks` constraint were added,
because the `remove` prim's `rewrite_row` walk already subtracts a
required label and errors with `MissingRow` when it is absent. The
pantry `records` library (library task) exposes the named-field
form as a function; a list-of-labels `omit` stays Tier 2.

Addendum 2026-12-27: the report digest
(`docs/world/proposed/record-update-elaboration.md`) makes the
`..` syntax itself removable by 2b elaboration plus `` `label ``
sugar over the existing partials — no new IR node, no builtin.
Open hardening: a `Lacks` constraint for `Extend`-then-`Remove`
over duplicate-label rows, where the runtime holds one value
but the type may still promise the hidden earlier entry. Verified
2026-12-27: `let extended = {a: "x", ..r}` then
`let {a, ..rest} = extended; rest.a` type-checks but fails at
runtime with "record {} has no field: a" — `rewrite_row`
subtracts the newest occurrence, `dict.delete` removes the only
value. The marker alternative `{age: Removed({}), ..person}`
was also verified: it changes the field type statically but
leaves the label at runtime, so it is type-level hiding only;
see `docs/world/proposed/record-update-elaboration.md`
"Alternatives considered".

## Spec-touching note

Rest patterns add an IR constructor, so `spec/ir_suite.json` and
`spec/evaluation/` change. The runbook prescribes both; the change
is mechanical (new code, new entry, new case), not a language-contract
decision, and follows from the user-approved Tier 1 goal.

**Removed 2026-12-27.** The `Remove` node and rest patterns were
reverted: the IR is upstream and stable, so no new node may be added
locally. No composition of `Extend`/`Select`/`Overwrite` materialises
"all other fields"; a builtin with a runtime label would lose the
row-minus type guarantee. What remains is named-field destructuring
plus extension spread (carry unlisted fields by spreading the whole
record). Gates: gleam_ir, gleam_parser, gleam_analysis,
gleam_interpreter, gleam_compiler, touch_grass, morph, website,
gleam_cli PASS; loam 366 passed (gate-uncovered, run manually);
`eyg script entry.eyg` 253 passed; `examples/row_polymorphism`
runs.
