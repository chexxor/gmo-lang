---
name: macros-flag-design
description: Design for the --macros flag mirroring --classes plumbing — flag shape, commands it applies to, default-off behaviour, expansion order vs the class-dictionary pass.
date: 2026-12-25
---

# `--macros` flag design

## Flag shape

`--macros` is a **bare boolean flag** (no argument), unlike
`--classes <table>`. It is taken anywhere on the command
line, exactly where `take_classes` (args.gleam) takes
`--classes`, and threaded as `macros: Bool` through every
`Args` variant that reads a program and through
`OptIn.macros: Bool` in `config.gleam` (default `False` in
`OptIn`'s `off` constant). A `with_macros` constructor
mirrors `with_classes`/`with_dialect`.

Why boolean, not a table: expansion needs no external
input in phase 1. Macro definitions are either built in
(the dictionary-insertion prelude) or pinned by CID and
resolved through the store/lock path already used for
instances; there is no user-supplied macro table to
read. If a macro table is ever needed, it becomes a
second argument, not a redesign.

## Commands it applies to

All commands that parse a program: `run`, `eval`,
`script`, `check`, `compile`, `parse`, `bundle`.
`elaborate` is excluded: it *is* the class-dictionary
pass; expansion composes inside the commands that call
the pass, upstream of it (below). `share`, `add`,
`fetch`, `publish` and the record commands parse no
program and take no flag.

## Default-off behaviour

With `opt_in.macros == False`, `with_macros` is the
identity: the parsed tree flows on untouched, byte-for-
byte the behaviour before the flag existed — the same
contract `with_classes` honours for `None`
(`opt_in.gleam`). No lexer change is needed (unlike
`"""` blocks under `--classes`): macro invocations are
ordinary application-shaped forms.

## Expansion order vs the class-dictionary pass

Pinned pipeline (see
`notes/implicits-phase1-plan.md` Resolutions #9):

    parse → expand (single phase) → class-dictionary pass → infer.check

`with_macros` runs first, `with_classes` second, and
both take an already-parsed tree — so the composition
is `with_macros(tree, fn -> with_classes(tree, then))`.
Expansion failure exits 1 with `error:`/`hint:` pairs
and runs nothing, mirroring a failed class pass: a
half-expanded program is not a program. Macro fuel is
32 steps, with a diagnostic naming the bound and the
macro being expanded; exhaustion is never a type error.

## Where the code lives

- `languages/gmo/packages/gleam_analysis/src/eyg/analysis/macro_/expand.gleam`
  — pure expansion over `ir.Node(source.Location)`:
  scope sets (internal uniquifiers), spans/origin
  carried on every introduced node, canonicalisation or
  erasure of scope information before the expanded tree
  is returned, fuel accounting. No IO, no effects.
- `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam`
  — `with_macros`, the thin wrapper mirroring
  `with_classes`.
- Dictionary insertion is the first consumer, inside the
  same module: literal-keyed rewriting only
  (`add(1, 2)` → `add(add_int, 1, 2)`), keyed on literal
  types observable before inference. The instance table
  is the built-in prelude (`Integer` → `add_int`,
  `String` → `add_string` — the IR has no float literal);
  a literal with no instance is an explicit error naming
  the shape that was expected and telling the user to
  write the dictionary explicitly. Variable arguments
  are never rewritten.

## Rejected alternatives

- **`--macros <file>` table.** No input to read in
  phase 1; inventing a table format now would freeze a
  guess. Boolean first.
- **Expansion inside the class pass.** Couples two
  independent opt-ins; a program with only `--macros`
  (record merge, `True`/`False`) would need a class
  table it has no use for.
- **Expansion in the parser.** Breaks the grout/LSP
  boundary: parsing must stay context-free so the
  editor's document model stays raw IR
  (`notes/grout-macro-dictionary-impact.md`).
- **Type-directed insertion.** Needs a second analysis
  pass and makes coherence unprovable over structural
  rows; literal-keyed only (Resolutions #2).
