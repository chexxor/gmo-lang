---
id: cli-help-per-command
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-24
verify: "grep -q 'pub const help_text' packages/gleam_cli/src/eyg/cli/args.gleam && grep -q 'args.Help -> help()' packages/gleam_cli/src/eyg_cli.gleam && grep -q 'function linkedCommands' scripts/gen-commands.mjs"
confidence: high
sources: [packages/gleam_cli/src/eyg/cli/args.gleam, packages/gleam_cli/src/eyg_cli.gleam, scripts/gen-commands.mjs, guides/use/commands.md]
supersedes: null
superseded_by: null
---

# cli-help-per-command

Proposal: give every command a `--help` of its own, generated from the same
definition that generates the website's command reference, so terminal help
and the guides cannot drift from each other. Nothing here is decided.
This page records what exists today and the shape a per-command help would
take, so the work can be picked up without re-measuring it.

## Why

A user who finds a flag only in the flat `--help` block has nowhere to
learn what it refuses, what it defaults to, or what page explains it.
Per-command help in the terminal and per-command prose on the website,
from one definition, closes that gap without two hand-maintained copies.

## What exists today (measured, 2026-12-23)

- One help text. `pub const help_text` in
  `packages/gleam_cli/src/eyg/cli/args.gleam` is the exact string `eyg --help`
  prints (`args.Help -> help()` in `packages/gleam_cli/src/eyg_cli.gleam`).
  It lists every command and flag in one flat block; there is no
  per-command help.
- Per-command `--help` mostly falls through to a usage error. Tests pin
  this: `command(["overlay", "--help"])` and `command(["elaborate", "--help"])`
  are `InvalidArguments` (`packages/gleam_cli/test/eyg/cli/args_test.gleam`),
  carrying only a one-line usage string (`elaborate_usage` in args.gleam).
- The website side is already generated from that one text:
  `scripts/gen-commands.mjs` renders `help_text`'s `commands:` section as a
  linked list in `guides/use/commands.md` and fails `bin/agent/audit.sh`
  when the committed page differs. The binary and the docs share a source;
  they do not share a structure.

## The plan

1. **Structured command definitions.** Replace the flat `help_text` string
   with one record per command: name, forms (input forms and flags as they
   appear today), a one-line summary, and the prose page it links to.
   `help_text` becomes a rendering of the records, not a hand-written
   block; `args_test.gleam`'s `string.contains(args.help_text, ...)`
   assertions become assertions on the records and their rendering.
2. **Per-command `--help`.** `eyg <command> --help` (and `-h`) renders that
   record: usage forms, flags with defaults, exit/status notes, and a
   pointer to the prose page. Unknown flags stay `InvalidArguments` with
   the usage line, as today. Subcommands (`cultivar`, `signatory`) get
   their own records, not a single block.
3. **One generator, two outputs.** `scripts/gen-commands.mjs` consumes the
   same records (exported from the CLI, e.g. as a JSON dump the generator
   reads, or generated from the Gleam source as today) and emits the
   linked list in `commands.md` plus, per command, a `guides/use/commands/`
   page or a section in the existing prose pages. The `--check` gate in
   `audit.sh` covers both outputs.
4. **Quality bar for the prose pages.** Each command page states why the
   command exists in its first screen, shows one runnable example (run
   through `command_guide_test.gleam` like `cli.md`'s blocks), and marks
   experimental surfaces (`--classes`, `--answer`, `overlay`) as such.

## Open questions

- Should `--help` output be byte-stable for scripts that scrape it (the
  flat text today is scrapeable; a structured rendering changes that)?
- Which commands get dedicated pages first? `shell`, `tui` and `overlay`
  currently have no prose page at all; per-command help alone does not
  fix that.
- Does the JSON form (`--format json`) need a help equivalent, or is help
  always text?

## Verification performed

`grep -q 'pub const help_text' packages/gleam_cli/src/eyg/cli/args.gleam && grep -q 'args.Help -> help()' packages/gleam_cli/src/eyg_cli.gleam && grep -q 'function linkedCommands' scripts/gen-commands.mjs` — exit 0, 2026-12-23. The single-help-text and fall-through behaviour are as stated above.

## Trigger to decide

The first command that needs help a terminal user cannot get from the
flat block (a flag with a default, a subcommand tree, a refusal case), or
the first dedicated page for `shell`/`tui`/`overlay`. Until then the
linked list in `guides/use/commands.md` is the per-command surface, and
this page stays a proposal.
