---
name: Class dictionaries
description: How to use class dictionaries — writing a class name where a dictionary belongs, the --classes table, and what happens with imported packages. Experimental and opt-in.
languages: GMO
group: Language
order: 270
---

# Class dictionaries

A class dictionary lets one call site serve several kinds of value without
naming the dictionary at every use: write the class name, and the type at
the call site picks the dictionary. This is the user-facing half of the
feature; the internals — the pass, the naming convention, the failure modes
— are in
[`guides/internals/class_dictionaries.md`](/guides/class-dictionaries).

> **GMO** — Status: experimental, opt-in, and gmo only. Nothing changes
> unless you pass a class table with `--classes <table>` (or `--table <table>`
> to `eyg elaborate`); the flag exists only in the gmo binary — upstream EYG
> has no `--classes`. Without the flag, a class name is an ordinary undefined
> variable, exactly as it was before the feature existed. The `--classes` flag
> itself is a candidate for deprecation in favour of a userland version; see
> `../../docs/world/proposed/classes-flag-deprecation.md`.

## The idea in one program

A class is a record type; an instance is a value of that record. The class
`add(a)` is the record type `{add: (a, a) -> a}`. The dictionary is chosen
by the *head* of the type at the hole — for integers, `add_int`:

```sh
$ eyg run --classes add.json entry_hole.eyg
7
```

where `entry_hole.eyg` is

```eyg
let add_int = {add: (a, b) -> { !int_add(a, b) }}
let total = (d, x, y) -> { d.add(x, y) }
perform StandardOut(!int_to_string(total(add, 3, 4)))
```

`add` is not bound anywhere; the pass rewrites it to `add_int` because the
values at the call site are integers. Without the flag the same program
fails:

```sh
$ eyg run entry_hole.eyg
error: variable undefined: add
hint: check the variable name or add a `let` binding before it is used
```

Add an instance named `add_string` to the scope and `total(add, "a", "b")`
selects it instead — no edit to `total`. The candidate name is always
`<class>_<head>`: `int`, `string`, `binary`, `list`, `fun`, `promise`,
`record_<labels>`, `union_<labels>`, or `any` as a fall-through for types
with no other head. The full convention is in the internals guide.

## The class table

A class has no surface syntax, so a class is declared as data — a JSON
table naming the class, its parameter, and its fields:

```json
[{
  "label": "add",
  "parameter": 1,
  "tail": 2,
  "fields": [
    ["add", ["fun", ["var", 1], "empty", ["fun", ["var", 1], "empty", ["var", 1]]]]
  ]
}]
```

Pass it with `--classes <table>` (`-` reads it from stdin). The same pass
runs in `run`, `eval`, `check`, `compile`, `parse` and `script` when the
flag is given, and never without it (the `pack` and `upgrade` modules exist
in the source tree but are not exposed as CLI commands). `eyg elaborate`
always runs it and prints one selection line per hole before the rewritten
program as IR JSON:

```sh
$ eyg elaborate entry_hole.eyg --table add.json
add int -> add_int
{ ... IR JSON ... }
```

If a hole cannot be filled, the command prints `error:`/`hint:` pairs and
exits 1 without running anything — a half-rewritten program is not a
program.

## Imported packages: only the entry program is rewritten

This is the part most likely to surprise. **The class-dictionary pass runs
on the file you named — the entry program — and only on that file.**

- A class hole in an imported module — relative (`import "./helper.eyg"`)
  or published (`@name`, `@name:version`, `#cid`) — is **not** rewritten.
  Published modules arrive as IR JSON from the hub or store, with no source
  to rewrite; relative imports are parsed and checked/evaluated after the
  entry program has already been rewritten, and the pass never runs on
  them.
- Measured: with `--classes`, an entry that imports a helper using
  `total(add, 3, 4)` fails with `error: missing reference ./helper.eyg`;
  without the flag it fails with `variable undefined: add` pointing into
  the helper. Either way, the hole in the helper is not filled. The same
  helper run as the entry program itself, with `--classes`, selects
  `add_int` and prints `7`.
- What *does* cross the boundary is a published **instance named in the
  table**: the pass fetches that module's type from the hub to check the
  selection, and the hole becomes a reference to the published module.
  `@package` names are not accepted in the table — content ids only.

So: put the class holes in the program you run, and keep imported modules
free of bare class names — or name the dictionary at the call site in the
imported module, as ordinary EYG always has.

## What is not yet possible

- No surface syntax for declaring a class: the table is JSON data.
- `eyg elaborate` does not run `eyg check`'s import lookup loop, so a
  program that imports a module is inferred with only the instances the
  table names.
- The flag may move to userland; treat `--classes` as experimental until
  the deprecation proposal is decided.
