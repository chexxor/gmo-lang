# Hazel compactness research — grout D/E/F design basis

Observation only. No Hazel code was read or copied (visual/extracted
page only, as in `hazel-survey.md` 2026-12-19, `dev@49c108a`).
Re-extracted 2026-12-24 via Kagi from https://build.hazel.org/dev/
(`dev@28de881`); the retained extract is
`demo/hazel-extract-2026-12-24.txt` and every claim below traces to
it or to the 2026-12-19 survey. Layout/colours/type were not
re-measured on 2026-12-24 (text extract only) — those claims are
the 2026-12-19 computed-style survey's, with screenshots in
`screenshots/hazel/`.

## What Hazel shows (2026-12-24 extract)

- One editor surface per task cell: prose/task text, then the code
  editor, then the evaluated value directly under it (`≡` + value),
  then a full-width status bar at the bottom naming the selection
  (`EXP / <kind> : <type>`). No separate result panel, no panel stack.
- Chrome density: a green top tab + breadcrumb selects + build hash
  at far right; a thin left icon rail (settings/save/…); the rest
  of the chrome is a right reference sidebar, not button rows under
  the editor. Settings (statics, warnings, whitespace, sidebar,
  completion display) live behind toggles, not as permanent buttons.
- Holes are hexagons; a wrong-typed fill keeps a red dashed outline
  and the bottom bar turns red with supplied/expected types.
- Palette/type (measured 2026-12-19): warm cream paper
  `oklch(0.94 0.025 90)`, slate-blue bold editor text, olive
  monospace status bar, IBM Plex Sans UI. Grout already uses
  these values — the gap is layout density, not palette.

## Grout gap

Grout's quiet default already collapses five secondary panels and
folds seven button groups, but still shows the `h1` + intro
paragraph, a layout switcher row, a panel-toggle row, and
status/result as separate stacked panels. Nothing in grout
attaches the result to the canvas or pins the status to the
bottom, and secondary panels are one-at-a-time only if the user
closes the others by hand.

## Variations (host presentation only; every action stays reachable)

- **D embed**: quiet + no `h1`/intro, smaller body/canvas
  margins and canvas font, groups folded, panels on demand via
  toggles. For an iframe on a doc site: the editor + palette row
  is the whole first screen. Reachability: every control is in a
  `<details>` group or behind a panel toggle; layout switcher
  stays visible so D can be left.
- **E Hazel-like**: quiet panels/groups + result row attached to
  the canvas (`margin-top: 0`, dotted rule) and the status bar
  pinned to the bottom (`position: sticky; order: 100` on a
  flex-column body). Reachability: identical to quiet; only
  placement changes.
- **F tabbed**: groups folded (as in quiet) and the five
  secondary panels form a tab strip: at most one visible at a
  time, none by default, clicking the active tab closes it;
  the export/import textarea is in its own `<details>` group,
  folded in F but open in quiet. Shorter than quiet by the
  textarea. Reachability: every panel is one toggle click
  away; groups (including export/import) unfold via summaries.

Default stays `quiet`. No core Gleam change; `applyChrome()` in
`web/app.mjs` only flips display/class/`details` state.
