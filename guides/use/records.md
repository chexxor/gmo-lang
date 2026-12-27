---
name: Records
description: The operations a user commonly needs on records — which are covered, which have examples, and which do not yet exist.
group: Language
order: 130
---

# Records

This page inventories the operations on records that a real user reaches
for, and says plainly which of them EYG can do today, which have a worked
example, and which are gaps. The surface syntax itself — literals, field
access, the `..` overwrite, shorthand, destructuring — is in
[Syntax: Records](/guides/eyg-syntax-guide#records); this page is the map of
what exists beyond that, and of what does not.

A record is a collection of named fields written with `{}`. Field order is
part of the surface syntax (and the IR/type chain), but it is not
semantically significant: unification and `!equal` are order-insensitive
and the runtime does not preserve field order, so `{a: 1, b: 2}` and
`{b: 2, a: 1}` are the same record. The short check for that is
`!equal({a: 1, b: 2}, {b: 2, a: 1})`, which evaluates to `True({})`.

## Operations

| Operation | Status | Example |
| --- | --- | --- |
| Literal, including the empty record `{}` | Covered | [Syntax: Records](/guides/eyg-syntax-guide#records) |
| Field access (`person.name`) | Covered | [Syntax: Field Access](/guides/eyg-syntax-guide#field-access) |
| Destructuring with `let` / parameters | Covered | [Syntax: Destructuring Records](/guides/eyg-syntax-guide#destructuring-records) |
| Overwrite an existing field (`{age: 31, ..person}`) | Covered | [Syntax: Record Update (Overwrite)](/guides/eyg-syntax-guide#record-update-overwrite) |
| Shorthand (`{name}` for `{name: name}`) | Covered | [Syntax: Record Shorthand](/guides/eyg-syntax-guide#record-shorthand) |
| Class dictionaries (a class name standing for its dictionary record) | Covered, experimental and opt-in | [Class dictionaries](/guides/class-dictionaries) |
| Merging two records of a fixed, known shape | Workaround only — a macro example, limited to `{x, y, z}` taken from the second record | [`examples/macros/merge_macros.eyg`](https://github.com/CrowdHailer/eyg-lang/blob/main/examples/macros/merge_macros.eyg) |
| Adding a field | Not covered — build a new record listing every field | — |
| Merging two records of arbitrary shape | Not covered — no builtin; see the `record-merge` proposal | — |
| Rest patterns (bind the fields not named) | Not covered | — |
| Enumerating fields (labels, or label/value pairs) | Not covered | — |
| Dynamic-label get (field name as a value) | Not covered | — |
| Delete, rename, or omit a field | Not covered | — |
| Fold or map over fields | Not covered | — |
| Defaults / patches (fill missing fields, keep the rest) | Not covered | — |
| Decoding a record shape from JSON | Covered via the `@json` package, not by a record operation | [json](/guides/json) |
| Passing an accessor (a field as a value) | Not covered as `_.name` — `_` is a discard placeholder, not a hole; use `(r) -> { r.name }`, which works for any record with that field | — |
| Deep update (nested field inside a field) | Not covered — overwrite the whole nested record | — |
| Equality / order-insensitivity | Covered — `!equal` ignores field order | The check above |

## In pantry today

The `records` sub-record of the pantry standard library provides the two
record operations that are expressible as general (shape-agnostic)
functions in pure EYG: `records.equal`, which is order-insensitive, and
`records.identity`, which returns its argument unchanged. Everything
else in the table above was attempted and ruled out: a function body
must name every field it produces, `..` is overwrite-only, there is no
rest pattern, `match` deconstructs tagged values only, and there is no
`record_*` builtin or `Dynamic` type to enumerate or index by label.
Those operations need row variables in inference (Tier 1 of the
row-polymorphism proposal) or new builtins; see
[`docs/world/proposed/row-polymorphism.md`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed/row-polymorphism.md).

## What "not covered" means

"Not covered" does not mean "impossible to write": anything that can be
written as a new literal, an overwrite of existing fields, or a
destructuring can be written today. What is missing is the general
operation — one that works for any shape without first listing every
field. The proposals that would add them are tracked separately:

- [`docs/world/proposed/record-reflection.md`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed/record-reflection.md) — enumerate, read and rebuild records by label at run time.
- [`docs/world/proposed/record-merge.md`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed/record-merge.md) — build one record from two.
- [`docs/world/proposed/row-polymorphism.md`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed/row-polymorphism.md) and [`docs/world/proposed/scoped-labels.md`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed/scoped-labels.md) — type-level directions that would make some of these operations expressible without new builtins.

Until one of those lands, the honest advice is: write the literal, use
`..` to overwrite what already exists, and destructure to pull fields
apart.
