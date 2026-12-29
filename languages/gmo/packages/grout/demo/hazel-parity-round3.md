# Hazel parity — round 3 discovery (2026-12-19)

Follow-up to `parity-diff.md`, `hazel-survey.md` and
`hazel-parity-round2.md`. Method: live check that both
`https://build.hazel.org/dev/` and the grout dev server answer 200;
public metadata only from `hazelgrove/hazel` @ `dev` (GitHub contents
API listings, `dune-project`, `package.json`, `vite.config.mts`, plus
`kagi_search` snippets from `hazel.org` papers). No Hazel source file
was read and no Hazel code was copied. Evidence marks: **[observed]**
live page/papers; **[structure]** inferred from a module/doc name;
**[prior]** already in round 2; **[new]** first named in this round.

Round 2's 14-row table still stands. This round deepens the rows that
were only named there (projectors, exercises, derivation) and adds
capabilities round 2 missed entirely.

## New functional differences

| # | Hazel capability | Evidence | Grout today | Gap |
|---|---|---|---|---|
| 1 | **AI agent chat / workbench** — in-editor agent with slash commands, tool calls/results, workbench view, agent context core and tool-JSON definitions | **[new]** `src/web/view/agentView/` (AgentMainMenuView, ChatView, SlashCommandOutputView, ToolCallSummary, WorkbenchView); `src/haz3lcore/CompositionCore/AgentContextCore`, `AgentToolResult.re`, `AgentWorkbenchCore`, `ToolJsonDefinitions/`, `prompt_factory/` | No agent surface at all; `eyg` CLI is separate | Very large: an agent runtime + tool bridge over the core. Out of editor scope unless EYG's overlay agent is the intended counterpart |
| 2 | **Proof stepper** — step-by-step derivation editing (single-step, induction, forall, axiom/assumption boxes, rewrite checker), distinct from program evaluation | **[new]** `src/web/app/editors/stepper/` (12 modules); `docs/stepper-and-filter.md`; `StepperView.re`; `src/language/proof/` | No stepper, no proof language | Very large: a proof language + stepper UI. Hazel Deriver is a separate product surface |
| 3 | **Explain-this** — cursor-following explanation of why a type was inferred, with colour-stepped derivation display | **[new]** `src/web/app/explainthis/` (ExplainThis, ExplainThisModel/Update, ColorSteps, DrvDoc, data/); `src/web/derivation/DrvExplainThis.re` | `expect.gleam` gives hole expectations only; no "why" | Medium: a view over checker data, but needs derivation provenance the core does not yet record |
| 4 | **Cursor inspector** — pop-up following the cursor showing expected vs actual type of the expression/pattern under it | **[new]** `src/web/app/inspector/CursorInspector.re`; Hazel Tutor paper (Cursor Inspector figure) | Holes/membranes panels; status line shows `sel`/`holes`/`membranes`, not expected-vs-actual at cursor | Small–medium: presentation over `expect_at` + `membrane.classify` — close to takeaway 1 |
| 5 | **Type-hole suggestions / error-site suggestions** — when a hole is a type error, Hazel offers suggested fillings that shift the error downstream | **[new]** `haz3lcore/TyDi/TyDiSuggestion.re`, `ErrorSites.re`, `derived/CanonicalCompletion.re`, `CompletionQuery.re`; `marking-popl24` paper (type hole inference) | Membranes record supplied/expected; no suggestions, no completion | Medium–large: needs a suggestion engine over `expect`/`membrane` data |
| 6 | **Named projector catalogue** (see breakdown below) — CSV, table, rich-probe, slider, colour, checkbox, fold, card, text-area, type, keybinding, livelit | **[new]** `src/haz3lcore/projectors/implementations/` (23 modules) | Single text projection (`projection.gleam`, 1181 lines) | Large: a projector registry + per-kind host views. CSV/table are the only ones with obvious EYG data (records/lists) |
| 7 | **Evaluation stepper / filter** — step a running program, filter which subexpressions run | **[new]** `docs/stepper-and-filter.md`; `src/web/app/editors/result/EvalResult.re` | `result.gleam` evaluates the whole document once | Large: needs an instrumented evaluator, not just a panel |
| 8 | **Four exercise kinds with grading** — code, theorem, derivation, tutorial exercises, each with its own grader | **[new]** `src/web/exercises/{Code,Theorem,Derivation,Tutorial}*Grading.re`, `GradeExercise.re`; `view/{Code,Theorem,Derivation}ExerciseMode.re` | Corpus loader only | Large: content + four graders. Code exercises are the only kind grout's IR can express today |
| 9 | **Multi-editor modes** — scratch, tutorial, code-exercise, configuration, derivation, theorem modes in one shell | **[new]** `view/{Scratch,Configuration,CodeExerciseMode,DerivationExerciseMode,TheoremExerciseMode,Tutorial}Mode.re`, `EditorModeView.re` | One shell: canvas + result/holes/membranes panels | Medium: mode switch in `web/app.mjs` (host-only) once content exists |
| 10 | **Debug / evaluation sidebar** — statics, evaluation, worker-messaging and perf sections, plus a debug console and benchmark view | **[new]** `src/web/app/sidebar/{Statics,Evaluation,WorkerMessaging,Perf}Section.re`, `DebugConsole.re`, `view/DebugMode.re`, `debug/Benchmark.re` | No sidebar; panels are fixed | Small–medium: host-only panels over data grout already computes |
| 11 | **Contextual action / shortcut actions** — context-sensitive commands surfaced from the selection, not only fixed chords | **[new]** `src/web/app/input/ContextualAction.re`, `ShortcutAction.re` | Fixed `Ctrl+Alt+*` chords dispatching `Key` constructors (`commands.gleam:872`) | Small–medium: a palette/action list over existing `Key`s |
| 12 | **Livelits as interactive inputs** — GUI widgets (sliders, checkboxes, text areas) embedded as program values | **[new]** `src/language/Livelit.re`; `SliderProj/FProj`, `CheckboxProj`, `TextAreaProj`; `docs/livelits.md` | No interactive input values; typing only at holes | Large: a value kind + host widgets. Sliders/checkboxes are the cheap subset |
| 13 | **Crash handling, migration, build metadata** — crash recovery view, exercise migration on format change, build-hash display | **[new]** `src/web/app/CrashHandling.re`, `Migrate_exercises.re`, `BuildMeta.re`, `Updated.re` | `localStorage` save/load only (`storage.gleam`); no crash path | Small: host resilience only |
| 14 | **Font specimen / configuration mode** — typography preview and user settings editing | **[new]** `view/FontSpecimen.re`, `ConfigurationMode.re`, `editors/SettingsModal.re` | No settings (fixed shell) | Small: host-only |

## Round-2 rows, deepened

- **Probes.** Round 2 knew `Probe*.re` and `AutoProbe.re`. The catalogue
  shows probes are a *projector* (`ProbeProj`, `RichProbe`,
  `RichProbeRegistry`, `ProbeText`) fed by per-closure dynamics
  (`MultiProbe.re`, `DynamicTypInfer.re`), with sample-focus controls
  (`ProbeSidebar`, `SampleFocusBar`, `ProbeControls`). A grout probe is
  therefore not "evaluate the subterm" — it is "evaluate it per call
  site and show the sample set". Grout's `result.run` evaluates the
  whole document once, so probes need an instrumented evaluator first.
- **Exercises / tutorial.** 28 numbered lessons (`01-holes` …
  `28-gradebook-tidy-term`) plus ~20 named ones (probes, auto-probe,
  pinning calls, environment explorer, stepping into calls, task-*).
  Content is `.hzt` with `@title`/`@prompt`/`@code`/`@solution`/`@test`/
  `@hints` markers (round 2). Grout has a corpus loader but no lesson
  format, no hints, no scoring, no hidden tests.
- **Derivation.** `src/web/derivation/` is the *exercise* surface
  (DerivationExercise, DrvGrading, HoverRuleSpec, examples); the
  explanation surface lives separately under `app/explainthis/`.
  Round 2 conflated the two; they are different gaps (#3 above vs
  #2's proof stepper).
- **Projectors.** `ProjectorCore/Init/Perform/Info/Base` is the
  registry machinery; `FocusEffect` and `DynamicTypInfer` gate
  dynamics into projectors. Round 2's "alternative views" understates
  it: projectors are first-class edit actions, not renderers.

## Hazel web dev environment — module breakdown (deepened)

Build is unchanged from round 2: OCaml ≥ 5.2 + Dune 3.16 (menhir 2.0
parser generator), Reason ≥ 3.12 + Bonsai, then Node ≥ 22 + Vite 8
serving `src/web/www` on port 8000 and copying `worker.js`,
`bundled.js`, `hazel.js` from `_build`. OCaml deps (`dune-project`):
`yojson`, `ppx_yojson_conv`, `ppx_blob`, `bisect_ppx`, `omd`,
`ezjs_idb` (IndexedDB), `bonsai`, `ppx_deriving`, `ptmap`, `uuidm`
(pinned 0.9.8), `unionFind`, `ocamlformat`, `bignum`, `csv`, `core`;
test-only: `junit_alcotest`, `ocaml-lsp-server`, `ocaml-index`,
`qcheck` + `ppx_deriving_qcheck`. JS runtime deps: `algebrite`
(math), `hotkeys-js`, `ninja-keys` (command palette); dev:
`esbuild`, `vite`, `vite-plugin-static-copy`, `@types/node`.

### `src/haz3lcore/` — core engine (Reason)

| Area | Role (from names/listing) |
|---|---|
| `language/` (sibling, `src/language/`) | Grammar, term, statics, dynamics, proof, derivation, builtins, `Livelit.re`, `ProjectorKind.re` |
| `lang/` | `Token`, `Precedence`, `Sort`, `Form`, `MakeTerm` — surface forms only |
| `tiles/` | Editor tiles: `Tile`, `Piece`, `Nib`/`Nibs`, `Mold`, `Segment`, `Secondary`, `Label`, `Grout.re` — the tile/zipper editor model |
| `zipper/` | Persistent zipper + caret: `Zipper`, `PersistentZipper`, `Printer`, `Refractors`, `Relatives`, `Selection`, `action/` |
| `projectors/` | Registry + 23 implementations (CSV, table, rich-probe, slider, colour, checkbox, fold, card, text-area, type, keybinding, livelit) |
| `TyDi/` | Type diagnostics: `TyDi`, `TyDiCtx`, `TyDiForms`, `TyDiSuggestion` |
| `derived/` | `CachedStatics`, `CanonicalCompletion`, `CompletionQuery`, `ErrorSites`, `MultiProbe`, `ImpliedHole`, `EditIdentity` |
| top level | `Editor.re`, `FastParse.re`, `Probe{Perform,Focus,Targets}.re`, `AutoProbe{,Perform}.re`, `ProblemCollection.re`, `HazelJson.re`, `Id.re`, `pretty/` |
| `CompositionCore/` | Agent + composition: `AgentContextCore`, `AgentWorkbenchCore`, `ToolJsonDefinitions/`, `prompt_factory/`, `CompositionActions/Go/View` |

### `src/web/` — browser app (Reason/Bonsai)

| Area | Role |
|---|---|
| top level | `Main`, `Keyboard`, `NinjaKeys`, `HazelDB` (IndexedDB), `PersistentData`, `Store`, `Worker`, `Settings`, `Pointer`, `EdgeScroll`, `RefractorShift`, `ScrollWidth`, `Animation`, `Export`, `CrashHandling`, `BuildMeta`, `Updated`, `Migrate_exercises` |
| `app/` | `Cursor`, `History`, `Page`, `Log*`; `editors/` (cell, code, result, stepper, lines, decoration, mode); `inspector/` (CursorInspector); `explainthis/`; `probesystem/`; `input/` (ContextualAction, ShortcutAction); `sidebar/` (Debug, Editor, Evaluation, Frame, Perf, Problem, Settings, Statics, TaskReferenceSplit, TutorialReference, WorkerMessaging) |
| `view/` | Mode views (Scratch, Tutorial, Code/Theorem/DerivationExercise, Configuration), `StepperView`, `TestView`, `NutMenu`, `Kind`, `agentView/` (chat + workbench) |
| `derivation/` | Derivation exercise surface + grading |
| `exercises/` | Exercise model + 4 graders + settings + examples |
| `debug/`, `init/`, `util/`, `www/` | Benchmark/console; boot; helpers; `index.html`, `style.css`, `prebundle.js`, `img/` |

### Other `src/` and content

- `src/menhirParser/` — Menhir-generated parsers (text → AST).
- `src/CLI/` — `hazel` executable: `Run`, `Grade`, `Print`, `Diagnostic`, `TutorialDecode`.
- `src/b2t2/` — datasheet/slides tool; `src/docslides/`,
  `src/tutorialslides/` — slide tools.
- `hazel-programs/tutorial/` — 28 numbered + ~20 named `.hzt` lessons;
  `hazel-programs/docs/` — `b2t2/`, `reference/`.
- `docs/` — `overview`, `ui-architecture`, `architecture` images,
  `segments`, `rich-probes`, `deriver`, `stepper-and-filter`,
  `livelits`, `modules`, `performance`, `scroll-behavior`,
  `browser-coverage`, `bigint-webworker-fix`, `deployment`.

## Grout's corresponding map (re-audited, 2026-12-19)

Core (Gleam, `packages/grout/src/grout/`, 6,177 lines total):
`commands.gleam` (State/Command/Key/`apply`, `run_script`),
`create.gleam` (wrap/member/inserts, `token_commit`),
`cursor.gleam` (Sel, coverage, `classify`), `expect.gleam`
(`expect_all`/`expect_at`), `membrane.gleam` (supplied/expected
classification), `projection.gleam` + `shards.gleam` (single text
projection), `result.gleam` (`run` → Panel, whole document),
`repair.gleam`, `backpack.gleam`, `history.gleam`, `storage.gleam`
(localStorage). Host: `web/app.mjs` (281 lines) + `index.html` — renders
shards, routes clicks/keys to `commands.apply`, panels for
result/holes/membranes, `Ctrl+Alt+*` chords, pending-gesture status.
Tooling: `demo/{ui_smoke,hazel-survey,grout-screenshots}.cjs`,
`personas/e2e/` driver + graders.

Grout's structural analogues: tiles/zipper ≈ shards + cursor;
TyDi ≈ `membrane.gleam` + `expect.gleam`; `result.run` ≈ Hazel's
whole-program evaluation only. Grout has no analogue for: projectors,
probes, stepper, derivation, exercises/grading, agent, inspector,
sidebar, modes, settings, worker, IndexedDB.

## Prioritised takeaways (round 3, not decided here)

1. **Cursor inspector + `? : T` + selection-kind status** (round-2
   takeaway 1, now backed by #4 above) — presentation over
   `expect_at` + `membrane.classify`; still the cheapest, highest-feel
   win, and it is what Hazel's Tutor paper calls the core teaching aid.
2. **Code-exercise cell** (round-2 takeaway 2, narrowed to the one
   kind EYG's IR can express) — lesson format + `@test` runner over
   `result.run`; defer theorem/derivation graders.
3. **Type-hole suggestions** (#5) — the only gap that makes membranes
   *actionable* rather than merely visible; needs a suggestion engine
   over existing `expect`/`membrane` data.
4. **Probes, properly scoped** — first an instrumented per-call-site
   evaluation, then the projector. Deferring the full rich-probe
   sample-focus machinery.
5. **Defer:** agent/workbench (needs an EYG-side decision on whether
   the overlay agent is the counterpart), proof stepper, derivation
   exercises, livelits, worker offloading, modules, IndexedDB swap.

## Sources

- Live survey: `demo/hazel-survey.cjs`, `screenshots/hazel/` (round 1)
- Public metadata: github.com/hazelgrove/hazel @ `dev` (contents API
  listings of `src/`, `src/web/`, `src/haz3lcore/`, `hazel-programs/`,
  `docs/`; `dune-project`, `package.json`, `vite.config.mts`) —
  metadata only, no source file read.
- Papers via `hazel.org`: Hazel Tutor (Cursor Inspector), marking
  (type-hole inference), ExplainThis (Onward 2022), Hazel Deriver
  (VL/HCC 2025), Hazel Lab (OOPSLA 2026), Live Projectors PR #1420.
