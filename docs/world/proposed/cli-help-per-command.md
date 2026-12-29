---
id: cli-help-per-command
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "grep -q 'pub fn help_text' languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam && grep -q 'HelpCommand' languages/gmo/packages/gleam_cli/src/gmo_cli.gleam && grep -q 'help_commands' scripts/gen-commands.mjs"
confidence: high
sources: [languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam, languages/gmo/packages/gleam_cli/src/gmo_cli.gleam, scripts/gen-commands.mjs, guides/use/commands.md, guides/use/cli.md, languages/gmo/packages/gleam_cli/test/eyg/cli/args_test.gleam]
supersedes: null
superseded_by: null
---

# cli-help-per-command

Proposal: give every command a `--help` of its own, generated from the same
definition that generates the website's command reference, so terminal help
and the guides cannot drift. Phases 0–2 committed 2026-12-24 (`4cee75c8`);
Phases 3, 4 and 4a implemented 2026-12-24 (uncommitted at close-out).

## Why

A user who finds a flag only in the flat `--help` block has nowhere to
learn what it refuses, what it defaults to, or what page explains it.
Per-command help in the terminal and per-command prose on the website,
from one definition, closes that gap without two hand-maintained copies.
Research backing this (CHI 2021 CLI accessibility; Seemann 2013; Norman
1985/1991; clig.dev; Cargo/Go/.NET/npm/argparse surveys) was gathered
2026-12-23/24 and is recorded in the prior revision of this page.

## Operator decisions (recorded 2026-12-24)

- **D1 — Shape: A.** Gleam `Command` records in `args.gleam`, `help_text`
  rendered from them; `gen-commands.mjs` parses the records from source
  (no binary needed). JSON-dump B rejected.
- **D2 — Byte-stability scoped to JSON only.** Required **only for
  `--format json`**; plain-text `--help` may be re-rendered in Phases 1–2.
- **D3 — Approved:** Phase 3 first wave = no-page commands (`shell`, `tui`,
  `overlay`, `help`, `version`), then `cultivar`/`signatory`.
- **D4 — Approved:** `--format json` added to the roadmap for all CLI
  commands (Phase 4a), not just help.
- **D5 — Approved:** lean `eyg completions script [SHELL]` (Phase 4);
  ideas: static grammar from the records, dynamic candidates via a hidden
  `eyg __complete` fallback, infer shell from `$SHELL` when omitted.
- **D6 — Approved:** ungeneratable prose → prose field or `generated: false`;
  never hand-edit generated output.
- **D7 — Non-goal:** `eyg help <flag>` (e.g. `--policy`).

## Phases

- **Phase 0 — Freeze the baseline.** Done: freshly built
  `languages/gmo/packages/gleam_cli/dist/eyg`, transcript in
  `.ai-work/cli-help-per-command/baseline-2026-12-24.txt` (HEAD `38af5d72`).
- **Phase 1 — Structured definitions.** Done: 18 `help_commands` + 8
  `help_subcommands` records cover every prior `help_text` form
  (including `(no args)`, `diagnostics:`, `environment:`);
  `help_text()` renders them; `gen-commands.mjs --check` passes.
  Plain-text diff vs HEAD is one line only: the `--classes` line now
  renders `\"\"\"` instead of `"""` (D2 permits this).
- **Phase 2 — Per-command `--help`/`-h`/`help <command>`.** Done:
  intercepted before source-form matching for every command and
  subcommand; exit 0/stdout for help, non-zero/stderr for bad usage.
  Verified 2026-12-24: all 26 topics × (`--help`, `-h`, `help`) exit 0,
  and every runnable help example executes against the fresh binary
  (two examples were fixed: `run` now uses `perform StandardOut("hello")`,
  `script` uses `{ script: (_) -> { 0 } }`).
- **Phase 3 — Per-command prose pages** (`guides/use/commands/<command>.md`
  generated from the same records). Done: 26 `Command` records gained
  `why`/`generated` fields; `gen-commands.mjs` parses full records and emits
  `guides/use/commands.md` plus 13 pages (first wave `shell`, `tui`,
  `overlay`, `help`, `version`, then `cultivar`/`signatory` subcommands);
  every generated page carries one runnable example executed by
  `command_guide_test` — success where the command succeeds in the
  sandbox (`help`, `version`, `signatory list`), otherwise the command's
  deterministic refusal (`shell`/`tui`/`overlay` bad code, `cultivar`
  with no local record or signatory, `signatory initial`/`show` with no
  hub). No generated page is skipped.
- **Phase 4a — `--format json` for all CLI commands** (roadmap, D4). Done:
  `args_test.format_json_for_every_command_test` pins parse acceptance
  for all 19 forms; `machine_form_test` pins the decoded JSON encoding
  per command — stage, message and sites for `check`, `eval`, `run`,
  `compile`, `parse`, `script` and `overlay`, and the wrapper-encoded
  one-`host`-diagnostic form for `elaborate`, `share`, `fetch`, the
  `cultivar` commands and `signatory show`. `elaborate.execute` takes
  `report.Format` and Json failures go through `report.write` on stderr
  (pinned by `an_unfilled_hole_in_json_is_one_stderr_report_test`);
  diagnostics encoding unchanged. `--format json` output was verified
  byte-identical to HEAD (stdout and stderr, 3 diagnostic probes) after
  Phases 1–2.
- **Phase 4 — Shell completion** (`eyg completions script [SHELL]`, D5).
  Done: `eyg/cli/completions.gleam` derives candidates at runtime from
  `help_commands`/`help_subcommands` flags via hidden `__complete`; scripts
  for bash, zsh, fish and PowerShell; an unnamed shell is inferred from
  `$SHELL` by basename (`shell_from_env`, unset/unrecognised falls back to
  bash, a named shell always wins); no hand-written completion tables.
  8 tests in `completions_test.gleam`.

## Verification performed

2026-12-24: `bin/agent/gate.sh gleam_cli` PASS (562 tests);
`node scripts/gen-commands.mjs --check` exit 0; `bin/agent/audit.sh`
exit 0; world lint/map clean, `world_verify.mjs --all` 87 claims, 0 failed.
