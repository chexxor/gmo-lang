# Apps effort — implementation plan (first set)

Milestone-level plan, per `PLAN.md` §4: written before the work starts.
Worktree `/home/chexxor/Git/eyg-structured-editors`, branch
`feat/structured-editors`, local commits only. Work items are tracked in
the goal task list; commit messages name their item id.

## 1. Purpose

Give the docs a set of *finished, runnable* applications, not just
reference pages. Every app is a complete program a reader can copy,
run, and finish — with the effects it uses kept explicit. Apps live
in a new `Apps` group on `/guides` (the index derives groups from
frontmatter, so a new `group:` value appears automatically and the
`index_covers_every_guide_test` gate guards it).

## 2. The browser pattern (apps 0, 7, 8)

There is no EYG DOM framework and no browser-storage effect, and the
Gleam/Lustre browser apps are not EYG programs. Browser apps therefore
use the hybrid pattern proven by the Higher-or-Lower example in
`eyg-literate` (`guides/embedding_in_browser.{md,eyg}`,
`examples/embedding_in_browser/`, commit `c68a0f43`):

- **Native JavaScript host** owns the page, DOM rendering, event
  wiring, and browser APIs (`localStorage`/`IndexedDB` — precedent:
  `packages/grout/web/app.mjs:188`, `packages/website/src/website_ffi.mjs`).
- **EYG rules core** owns the state machine: pure functions over
  records/lists, compiled with `eyg compile <file>.eyg > <name>.js`
  into a self-contained JS file the host calls. No effects in the
  core; persistence crosses the boundary as JSON strings.
- **Host↔EYG edge adaptation** (documented in the embedding guide):
  EYG curries every function, lists are cons-pairs, booleans cross as
  `{$T: …}`. The host adapts once, at the call site.

An app guide that does not follow this split (or, for CLIs, the
script shape in `guides/writing_scripts.md`) is not done.

## 3. First set — build order

### A0. TodoMVC-style to-do SPA (first)

The canonical first browser app, ahead of the CLI set. It is the best
first demonstration because every TodoMVC behaviour is a pure state
transition, it is instantly recognisable, and it needs no network or
filesystem.

- **EYG core** (`examples/todomvc/todos.eyg`): `Todo {id, title,
  completed}`, `State {todos, filter, editing_id}`; transitions:
  `add`, `toggle`, `toggle_all`, `edit`, `remove`, `clear_completed`,
  `set_filter`; derived views: `visible`, `active_count`,
  `completed_count`. Pure, no effects.
- **Host** (`examples/todomvc/index.html` + host JS): renders the
  state, wires events, persists the state JSON to `localStorage`
  through the host only.
- **Guide** (`guides/todomvc.md`, `group: Apps`, order 35): the
  hybrid split, the core, the host, the edge adaptation, and a
  "where next" pointer to Higher-or-Lower.
- **Tests**: `examples/todomvc/smoke.mjs` (headless node, drives the
  compiled core directly, mirroring `embedding_in_browser/smoke.mjs`)
  covering add/toggle/filter/edit/clear; plus the existing website
  tests (`gleam test` in `packages/website`).

### A1. File organizer (CLI)

Collapses `guides/explore_the_file_system.md`,
`guides/modifying_text_files.md` and `guides/file_resolution.md` into
one app guide; those three shrink to pointers. Scan with `@fs`
(`list_files`/`list`), classify by extension/size, **dry-run by
default**, move/copy only on explicit confirmation, write a JSON
manifest with `Hash` content hashes for dedupe. Tests via `@aok`
against fixture trees under `eyg_packages/`.

### A2. JSON config validator (CLI)

Typed decode with `@json` (`decode.object`/`decode.field`); report
every missing/wrong-typed field in human language instead of a raw
decode error. Tests via `@aok` against good and bad config fixtures.

### A3. GitHub repo inspector (CLI)

`Fetch` + `Env` token + `@json` decode of a repo payload; print
stars/topics/language, save a snapshot file. Live network is needed
only to *run* it; decode/render logic is `@aok`-tested against a
recorded fixture. Note the existing `guides/github.md` is the
web-workspace `GitHub` effect — this app is the CLI `Fetch` form.

## 4. Gates (per `PLAN.md` §3)

- `bin/agent/gate.sh website` PASS for every touched Gleam package.
- `eyg script entry.eyg` from the repository root, 0 failed, when
  `eyg_packages/` changes.
- `bin/agent/audit.sh` exit 0.
- New app code is exercised by its smoke/`@aok` tests; a guide whose
  fences are not run is not done.

## 5. Sequencing after the first set

Higher-or-Lower web game (7) → Tic-tac-toe vs. minimax (8) →
Farkel/Yahtzee dice explorer (9) → boat logbook browser app (10) →
signed release manifest (6) → gift/budget TUI (11, verify the TUI
harness first). Database integration is a roadmap item only
(`packages/website/src/website/routes/roadmap.gleam`,
`database-integration`); the supported path until then is the
app-layer `extern` hook, which becomes its own Embedding guide.
