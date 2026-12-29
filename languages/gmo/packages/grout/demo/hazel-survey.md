# Hazel UI survey — observation record (2026-12-19)

Source: `https://build.hazel.org/dev/` (`dev@49c108a`), rendered page only.
Screenshots: `screenshots/hazel/` (re-capture: `node demo/hazel-survey.cjs`).
No Hazel code was read or copied; this is a visual/UX observation for the
(D)/(E) parity work. Hazel is the reference, not a dependency.

## Palette and type (computed styles, measured)

- Page background: warm cream/paper, `oklch(0.94 0.025 90)` for panels.
- Editor text: muted slate-blue `oklch(0.52 0.03 220)`, 16 px, bold tokens.
- Status bar: olive-brown `oklch(0.5 0.07 90)`, `Source Code Pro` monospace.
- UI font: IBM Plex Sans.
- Syntax: keywords dark green, identifiers blue, numbers grey-brown,
  operators grey, type names purple (bottom bar).

## Layout

- Top bar: green `hazel` tab, breadcrumb selects (`/ tutorial / basics /
  holes`), build hash at far right.
- Left rail: dark green vertical icon strip (settings, save, …).
- Main column: prose/task cells, then the code editor, then a result row
  (`≡` + evaluated value, dotted top border) directly under the code.
- Right sidebar: contextual reference/docs panel.
- Bottom status bar (full width): `EXP / <kind> : <type>` for the
  selection, e.g. `EXP / Let expression : Bool`, `EXP / Expression hole —
  Fillable by any expression`.

## Editor states

- **Hole** (`01`): rendered as a small open hexagon, not the word `todo`.
- **Selection** (`02`): pale highlight on the selected token(s) plus a
  thin red left border on the editor; status bar names the expression
  kind and type.
- **Membrane** (`03`): a wrong-typed fill keeps a red dashed outline on
  the offending token; the editor shows the fill inside the hole, and the
  bottom bar turns red: `EXP / String literal : String inconsistent with
  expected type Int`.
- **Empty** (`04`): bare cream surface with a single hole hexagon; the
  result row shows `≡` only.
- **Complete** (`01`): result row shows the evaluated value of the whole
  program; tests panel below reports pass state.

## What grout should take (and what it must not)

Take: cream paper palette, hexagon-style hole rendering, pale selection
with red editor edge, result row attached under the canvas, bottom
status bar naming selection kind + expected type, membrane outline in
red with supplied/expected types in the status line.
Do not take: tutorial/task chrome, right docs sidebar, Hazel's language
or its code. Grout's shell stays a thin host over the Gleam core; the
redesign changes presentation only.
