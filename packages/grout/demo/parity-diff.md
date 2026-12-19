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

## Remaining gaps (named, with triggers)

- `? : T` decorations on hole shards (V4 deferred visual surface) —
  trigger: first real-host UAT pass, or the website's teaching use.
- Selection-kind status line (`EXP / Let expression : Bool` style) —
  trigger: same UAT pass; the data (`expect_all`, `projection` shards)
  already exists.
- Narrow-viewport polish beyond "holds": `06-narrow-400.png` shows the
  controls wrap and the canvas renders; the teaching iframe on
  `eyg.run/grout` is the first real narrow consumer.
