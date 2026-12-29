# Hazel parity diff (2026-12-19)

Side-by-side: Hazel `screenshots/hazel/` vs grout `screenshots/grout-after/`
(before: `screenshots/grout-before/`). Re-capture both with
`demo/hazel-survey.cjs` and `demo/grout-screenshots.cjs`.

| State | Hazel | Grout (after) | Verdict |
|---|---|---|---|
| Empty hole | `01-tutorial-holes` / `04-scratch-empty`: cream surface, one hexagon hole | `01-empty-hole`: cream, hexagon hole badge, `holes: [ ]: Unknown` | Match in spirit; grout names the hole `todo` in the canvas text (the projected text) and shows the expectation in the holes panel instead of a `? : T` decoration |
| Typing / selection | `02-selection-and-hole`: pale selection, red editor edge, bottom `EXP / … : <type>` bar | `02-typed-selection`: pale selection, red edge only when a membrane exists, olive status bar with `sel`/`holes`/`membranes` | Close. Grout's status bar is informational, not type-annotated per selection; the holes panel carries expectations |
| Membrane | `03-membrane-type-error`: red dashed outline on the token, red bottom bar naming supplied vs expected type | `03-membrane`: red canvas edge, membranes panel `supplied String, hole requires Integer`, hole kept | Match on information; grout outlines the editor, not the token (the fill stays inside the hole, so there is no token to outline) |
| Complete | `01-tutorial-holes`: result row `≡ <value>` under the code | `04-complete-record`: result panel `result: {age: 31, name: "A"}` | Match in role; Hazel's row is tighter and part of the cell |
| Corpus loaded | Tutorial cells with prose + code + tests | `05-corpus-loaded`: corpus program in the canvas, result panel evaluates it | Different purpose (teaching cells vs a shell); the editor state matches |
| Toolbar | Left icon rail + breadcrumb selects | `toolbar`/`inserts` rows of pill buttons | Deliberate difference: grout's gesture vocabulary is explicit buttons (the ui-driver clicks them); Hazel's is keyboard-first with a rail |
| In-progress / invalid token (2026-12-19) | `02-selection-and-hole`: partial `42 +` red-dashed, rest editable | `07-invalid-token`: typed `!` red-dashed on the hole, status shows `token: "!"`, document still a hole | Match on information: grout's token is the core §6b buffer, rendered live; the red preview is display-only, Enter still decides |
| Pending keyboard gesture (2026-12-19) | Hazel's command palette (keyboard-first, no visible pending state) | `08-pending-member`: status prompts `member record: type label, Enter commits, Escape cancels` | Grout makes the pending state explicit in the status bar; bindings dispatch existing `Key` constructors only |

## Deliberately not copied

Hazel's tutorial/task chrome, right docs sidebar, and language. No Hazel
code was read. The parity target is feel: paper, hexagons, pale selection,
red error edges, type information always visible, evaluation always live.

## Implemented by the Hazel-parity plan (2026-12-20, `feat/structured-editors`)

- T1: `? : T` decorations as DOM siblings beside hole shards, and the
  selection-kind status (`EXP / <kind> : <type>`, from one checker run).
- T3: type-hole suggestions proved by `membrane.classify` (`Fits` only),
  cycled with Ctrl+Alt+;, filled with Enter via the existing fill.
- T2: exercise mode — lessons decoded from a generated snapshot,
  graded by `__answer__` substitution, per-test pass/fail + hints used.
- T4: scoped probes as editor state (`Probes` map, `Ctrl+Alt+p` cycles
  ShowAll → ShowOne → detached), values from the opt-in traced entry
  keyed by node path; cells beside probed shards. Rich-probe machinery
  (sample-focus bar, pinning, closure cursor, environment explorer)
  is deferred per plan §6.

## Round 4, Milestones 1–4 (2026-12-20, `feat/structured-editors`)

- M1 caret/name editing: typing on a `Variable` shard edits live at the
  grapheme caret (click offset via `KeySetCaret`), Enter commits through
  `rename_variable` (identifier-validated), Escape abandons, Backspace
  deletes the grapheme before the caret. Binder rename excluded (it must
  rename uses too) — recorded open question, not smuggled in.
- M2 syntactic-element selection: first `expand` from `=`, `let` or the
  binder selects the whole `let`; a click on `=` does it immediately.
- M3 evaluation stepper/filter: host cursor over the materialized
  `execute_traced` trace (spike §3a — batch, so no interpreter change);
  step forward/back, restart, filter by node path. Broken run = empty stepper.
- M4 command palette: Ctrl+K / button, filtered list dispatching only
  existing `Key` consts — no core change.

Gates: `bin/agent/gate.sh grout` pass=2 for every milestone;
`gate.sh gleam_interpreter` pass=2 for M3; `ui_smoke` PASS throughout.
`gleam test` JS target has 17 pre-existing stack-overflow failures on a
clean tree (unchanged by these milestones).

## Remaining gaps (named, with triggers)

- Narrow-viewport polish beyond "holds": `06-narrow-400.png` shows the
  controls wrap and the canvas renders; the teaching iframe on
  `eyg.run/grout` is the first real narrow consumer.
