---
id: classes-flag-deprecation
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "grep -q 'pub fn take_classes' languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam && grep -q 'pub fn with_classes' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam && grep -q 'pub fn blocks' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam && grep -q 'A class table written as JSON' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/class_table.gleam"
confidence: high
sources: [languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/internal/class_table.gleam, guides/internals/class_dictionaries.md, guides/learn/syntax.md]
supersedes: null
superseded_by: null
---

# classes-flag-deprecation

Proposal: consider deprecating the `--classes <table>` CLI flag and moving
class dictionaries to userland. Nothing here is decided. This page records
what the flag does today, what "userland" would mean for it, and what moving
it costs, so the decision can be made on evidence rather than on the flag
being convenient to keep.

## Why

`--classes` is the only way to turn the class-dictionary pass on
(`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam:src/eyg/cli/internal/opt_in.gleam-10`). One flag
gates two experiments at once: the elaboration pass that rewrites a class
name into the dictionary chosen for it, and the `"""` string blocks the lexer
reads only while the pass is on (`opt_in.gleam:38-41`). A program that does
not name the flag is lexed, parsed, checked and run exactly as it was before
the flag existed.

A language-level experiment behind a CLI flag is a strange place for a
feature to live permanently: the flag is global to the invocation, the class
table is a JSON document supplied out of band (`class_table.gleam:68`), and
the same table must be supplied identically to `run`, `eval`, `check`,
`compile`, `parse` and `script` for a program to mean the same thing in each
(`args.gleam:289-294`). If class dictionaries become part of the language,
they should be declared in the program, not in the argv that happened to
launch it.

## What userland would mean

- The class table becomes data the program itself carries: classes and
  instances declared in source (or in a module the program imports), not a
  JSON file named on the command line.
- `"""` string blocks become ordinary syntax, lexed unconditionally, instead
  of gated by `opt_in.blocks`.
- `eyg elaborate` keeps printing the rewrite for inspection, but the pass
  runs as part of the ordinary pipeline, not behind `with_classes`.
- The flag remains for one release as a no-op alias that warns, then is
  removed; `--classes` on `elaborate` (currently a synonym of `--table`,
  `args.gleam:152-163`) is decided separately, since `elaborate` names its
  table by design.

## What it costs

- The pass already exists and is shared: `with_classes` calls the same
  `elaborate_tree` that `eyg elaborate` runs (`opt_in.gleam:66,110`), so the
  move is a re-plumbing of *where the table comes from*, not a new pass.
- The risk is the table's home: a table in source must still be readable
  before the program is elaborated, and a table in an imported package must
  not silently change what the importing program means (see the end-user
  class-dictionaries guide for how imported packages behave today).
- Every documented `--classes` example in `guides/learn/syntax.md` and
  `guides/internals/class_dictionaries.md` needs a rewrite, and the command
  reference must drop the flag in the same change.

## Verification performed

`grep -q 'pub fn take_classes' languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam && grep -q 'pub fn with_classes' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam && grep -q 'pub fn blocks' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam && grep -q 'A class table written as JSON' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/class_table.gleam` — exit 0, 2026-12-23. The flag, the opt-in switch and the JSON table all exist exactly where this page says they do.

## Trigger to decide

Decide this before class dictionaries leave experimental status: the first
release that documents them for end users, or the first program that needs
`--classes` on more than one command line. Until then the flag stays, and
this page stays a proposal.
