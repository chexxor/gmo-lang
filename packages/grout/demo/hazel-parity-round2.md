# Hazel parity — round 2 discovery (2026-12-19)

Follow-up to `parity-diff.md` and `hazel-survey.md`. Method: rendered
`https://build.hazel.org/dev/` (prior screenshots `screenshots/hazel/`),
plus public metadata only from `hazelgrove/hazel` @ `dev`: directory
listings via the GitHub contents API, `dune-project`, `hazel.opam`,
`package.json`, `vite.config.mts`, README and doc *titles*. No Hazel
source file was read and no Hazel code was copied. Feature claims below
are marked: **[observed]** = seen in the rendered page or prior
screenshots; **[structure]** = inferred from a module/doc name in the
listing; **[prior]** = already in `parity-diff.md`.

## What Hazel has that grout does not (functional)

| # | Hazel capability | Evidence | Grout today | Gap |
|---|---|---|---|---|
| 1 | **Probes** — inline `^^probe(...)` annotations that display an expression's value at the cursor, with focus/auto-probe behaviour | **[structure]** `haz3lcore/ProbePerform.re`, `AutoProbe.re`, `ProbeFocus.re`, `ProbeTargets.re`; `docs/rich-probes.md`; tutorial README search hit | Result panel only, whole-document | Large: needs a probe model + rendering |
| 2 | **Projectors** — alternative views of a term (e.g. table/segmented views) | **[structure]** `haz3lcore/projectors/`; `docs/segments.md` | Single text projection (`projection.gleam`) | Large: needs projector registry |
| 3 | **Explain-this / derivation** — "why" explanations for inferred types | **[structure]** `src/web/derivation/`, `docs/deriver.md` | `expect_all` gives hole expectations only | Medium: explanations are a view over existing checker data |
| 4 | **Exercises + tutorial lessons with hints, tests and scoring** | **[observed]** HIDDEN TESTS panel, points in screenshots; **[structure]** `src/web/exercises/`, `hazel-programs/tutorial/`, `hazel-programs/docs/`, `INSTRUCTORS.md` | Corpus loader only (`corpus_snapshot`); no tasks, hints, tests, scoring | Large: content + runner + scoring |
| 5 | **Command palette + hotkey library** | **[structure]** `package.json` deps `ninja-keys`, `hotkeys-js`; `src/web/NinjaKeys.re`, `Keyboard.re` | `Ctrl+Alt+*` chords in `web/app.mjs`, no palette | Medium: palette UI over existing bindings |
| 6 | **Web-worker evaluation** | **[structure]** `vite.config.mts` copies `worker.js`; `src/web/Worker.re`; `docs/bigint-webworker-fix.md` | `result.gleam` runs synchronously on the main thread | Medium: async/off-thread eval |
| 7 | **IndexedDB persistence** | **[structure]** `src/web/HazelDB.re`, `PersistentData.re`, `Store.re`; dune dep `ezjs_idb` | `localStorage` only (`storage.gleam` + `app.mjs`) | Small–medium: swap the store |
| 8 | **Settings + instructor mode** | **[structure]** `src/web/Settings.re`; `INSTRUCTORS.md` | None (fixed shell) | Medium |
| 9 | **Pointer/edge-scroll/animation polish** | **[structure]** `src/web/Pointer.re`, `EdgeScroll.re`, `Animation.re`, `RefractorShift.re`, `ScrollWidth.re` | Click-to-move via core motions only | Small: host polish |
| 10 | **Free-text typing anywhere, repaired into holes** | **[prior]** `hazel-invalid-state.md` | Typing only at a hole (core §6b rule) | Large, deliberate: needs a repair layer |
| 11 | **Inline `? : T` hole decorations; selection-kind status bar** | **[prior]** `parity-diff.md` remaining gaps | Holes panel + informational status line | Small–medium: presentation over existing data |
| 12 | **Modules system** | **[structure]** `docs/modules.md`; PR/discussion search hits | No modules in grout's IR surface | Language-level; out of editor-parity scope |
| 13 | **Livelits / doc slides / tutorial slides** | **[structure]** `docs/livelits.md`, `src/docslides/`, `src/tutorialslides/` | None | Content/presentational; low priority |
| 14 | **CLI (`hazel` executable)** | **[structure]** `src/CLI/` | `eyg` CLI is separate | Different product surface |

## Hazel web dev environment — module breakdown

Build: OCaml 5.2 + Dune 3.16 (build) and Node ≥ 22 + Vite 8 (serve
`src/web/www` on port 8000, copying `worker.js`, `bundled.js`,
`hazel.js` from the Dune build output). OCaml → JS via Reason/Bonsai
(Elm-like framework). Hosted per branch at `build.hazel.org/<branch>`
(Cloudflare Pages/R2, `docs/deployment.md`).

OCaml dependencies (`dune-project` / generated `hazel.opam`): `menhir`
(parser generator), `reason` ≥ 3.12, `bonsai`, `omd`, `ezjs_idb`
(IndexedDB), `ppx_yojson_conv`, `ppx_blob`, `bisect_ppx`,
`ppx_deriving`, `ptmap`, `uuidm`, `unionFind`, `bignum`, `csv`,
`core`, `yojson`, `ocamlformat`; test-only: `junit_alcotest`,
`qcheck`, `ocaml-lsp-server`, `ocaml-index`.

JS dependencies (`package.json`): runtime `algebrite`, `hotkeys-js`,
`ninja-keys`; dev `esbuild`, `vite`, `vite-plugin-static-copy`.

Top-level `src/` (contents-API listing):

| Area | Role (from names/listing) |
|---|---|
| `src/haz3lcore/` | Core engine: `lang/` (terms, statics/dynamics), `tiles/` (editor tiles), `projectors/`, `zipper/`, `TyDi/` (type diagnostics), `pretty/`, `CompositionCore/`, `derived/`, `FastParse.re`, `Probe*.re`, `ProblemCollection.re`, `Editor.re`, `CachedSyntax.re` |
| `src/web/` | Browser app (Reason/Bonsai): `Main.re`, `Keyboard.re`, `NinjaKeys.re`, `HazelDB.re`, `Settings.re`, `Store.re`, `Worker.re`, `Pointer.re`, `Export.re`, `Animation.re`, `EdgeScroll.re`; subdirs `app/`, `view/`, `util/`, `debug/`, `derivation/`, `exercises/`, `init/`, `www/` |
| `src/language/` | Language definitions shared with the core |
| `src/menhirParser/` | Menhir-generated parsers (text → AST) |
| `src/CLI/` | `hazel` terminal executable |
| `src/util/` | Shared helpers |
| `src/b2t2/`, `src/docslides/`, `src/tutorialslides/` | Secondary tools/slides |

Content: `hazel-programs/` (`tutorial/`, `docs/`, `config/`) holds the
lessons in `.hzt` text format with markers `@title`/`@prompt`/`@code`/
`@solution`/`@test`/`@hints` (search-observed, not read in full).

## Grout's corresponding map

- Core (Gleam, `packages/grout/src/grout/`): `commands.gleam`
  (State, Command, Key, `apply`), `create.gleam` (wrap/member/inserts,
  `token_commit`), `cursor.gleam` (Sel, coverage), `expect.gleam`
  (hole expectations), `membrane.gleam`, `projection.gleam` +
  `shards.gleam`, `result.gleam`, `repair.gleam`, `backpack.gleam`,
  `history.gleam`, `storage.gleam`.
- Host: `packages/grout/web/app.mjs` + `index.html` — renders shards,
  routes clicks/keystrokes to `commands.apply`, renders derived
  result/holes/membranes panels. No editor logic in the host (D4).
- Tooling: `demo/ui_smoke.cjs`, `demo/hazel-survey.cjs`,
  `demo/grout-screenshots.cjs`, `personas/e2e/ui-driver.mjs`,
  `run-ui-e2e.mjs` (6 graders, pass^k).

## Prioritised takeaways (for the next milestone, not decided here)

1. **Cheap, high feel:** inline `? : T` decorations + selection-kind
   status bar (presentation over existing `expect_all`/projection).
2. **Teaching value:** tutorial/exercise cell with `@prompt`/`@test`
   style content and a pass/fail row — grout's corpus loader is the seed.
3. **Debugging value:** probes (value-at-cursor) — the closest Hazel
   feature to "explain this".
4. **Defer:** free-text repair (needs a new core layer), modules,
   livelits, worker offloading (grout eval is small today).

## Sources

- Live survey: `demo/hazel-survey.cjs`, `screenshots/hazel/`
- Public metadata: github.com/hazelgrove/hazel @ `dev` (contents API
  listings; `dune-project`, `hazel.opam`, `package.json`,
  `vite.config.mts`, README) — metadata only.
