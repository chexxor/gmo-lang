---
name: grout-vscode-port-plan
description: Plan to port the full grout editor engine, vscode-seq, and surface_test from feat/structured-editors to chexxor, then delete the branch.
date: 2026-12-29
---

# Port plan: grout (latest) + vscode-seq + surface_test → chexxor

Decisions taken by the operator (2026-12-29):
1. Upstream `main` stays SEQ-free; SEQ lives on `chexxor` only.
2. Port the latest grout, the full vscode-seq extension, and
   `test/seq/surface_test.gleam` from `feat/structured-editors`
   (HEAD `65ed88c2`) to `chexxor` in ~/Git/eyg-lang.
3. Delete `feat/structured-editors` only after every ported piece
   passes its gate on chexxor.

Not ported (decided): `editors/` corpus fixtures and `personas/`
trial results — research artifacts, not product code. The two
deliverable commits (`fc95e7a3`, `65ed88c2`) are already on chexxor
via `d10926ea`.

## Evidence (@measured 2026-12-29)

- Branch grout vs chexxor grout: 89 files changed, ~24.7k lines —
  the branch grout is the full structured editor (`commands`,
  `highlight`, `projection`, `cursor`, `create`, `repair`,
  `web/app.mjs`, demo, lessons); chexxor's grout is only the
  SEQ-surface shim (7 files).
- Branch grout imports from seq_compiler: only `seq/ast` and
  `seq/surface` (3 import sites) — both byte-identical to chexxor's
  copies, so no API-drift risk from the qualified-constructor fix
  or the `--bindings` work.
- `holes` and `tiles` do not exist on chexxor. Their deps are all
  present under `languages/gmo/packages/` (`gleam_ir`,
  `gleam_parser`, `gleam_analysis`) and their `gleam.toml` paths
  (`../gleam_ir`, …) are already correct for the flat
  `languages/gmo/packages/` layout. Only grout's `gleam.toml`
  needs a path fix: `../seq_compiler` →
  `../../../seq/packages/seq_compiler`.
- `surface_test.gleam` imports only `gleam/*`, `gleeunit`,
  `seq/ast`, `seq/surface` — a drop-in file.
- vscode-seq on chexxor has 9 files (syntaxes, package.json,
  README, examples); the branch adds `extension.js`, `src/*.js`,
  `test/*.test.js`, and newer `package.json` (152+/6-) / `README.md`
  (53+/32-). The known tokenize-test fix landed (line 115 uses
  `token.text === "hi"`). Gate: `npm test` → `node --test "test/*.test.js"`.
- The ~/Git/eyg-lang checkout is dirty with operator WIP
  (`bindings.gleam` currently has a syntax error; gate fails on the
  dirty tree). Work in a fresh worktree off `refs/heads/chexxor`
  HEAD, or stash the WIP first — never port into the dirty tree.

## Phases (in this order)

### 0. Baseline (30 min)
- Record branch HEAD + chexxor HEAD SHAs; `git worktree add`
  a clean porting worktree off chexxor.
- Run branch gates once to know what green looks like there:
  `bin/agent/gate.sh grout` and `cd packages/vscode-seq && npm test`
  in ~/Git/eyg-structured-editors. Record pass counts.
  (If branch gates are already red, fix nothing here — port as-is
  and let phase gates surface the difference.)

### 1. surface_test.gleam (15 min)
- Copy `packages/seq_compiler/test/seq/surface_test.gleam` →
  `languages/seq/packages/seq_compiler/test/seq/`.
- Verify: `gleam test` and `gleam test --target javascript` in
  seq_compiler. Commit locally.

### 2. vscode-seq (1 h)
- Copy `extension.js`, `src/*.js`, `test/*.test.js`; take the
  branch's `package.json` and `README.md` wholesale (they are
  strictly newer); keep chexxor's `.vscodeignore`.
- Verify: `npm install && npm test` in
  `languages/seq/packages/vscode-seq` (expect the 36+ tests).
  Do not run `npm run package` / publish (out of scope).
- Commit locally.

### 3. holes + tiles (1 h)
- Copy `packages/{holes,tiles}/` → `languages/gmo/packages/`.
  No `gleam.toml` changes needed (paths already fit).
- Verify each: `gleam build --warnings-as-errors && gleam test`
  (JS target only, both declare `target = "javascript"`).
- Commit locally (one commit for both).

### 4. grout — replace the shim with the full engine (2–3 h)
- Copy `packages/grout/` → `languages/gmo/packages/grout/`
  **replacing** the shim, but first `diff` the two
  `grout/seq_surface.gleam` + `seq_surface_test.gleam` copies;
  they were byte-identical at port time, so the branch's win.
- Fix `gleam.toml`: `seq_compiler = { path = "../../../seq/packages/seq_compiler" }`.
- Keep the chexxor `.gitignore` (`/build/`); take the branch's
  `manifest.toml` and regenerate with `gleam build` if it complains.
- Verify: `gleam build --warnings-as-errors && gleam test`
  (JS target). If failures trace to chexxor's `seq/*` state, stop
  and report — do not edit seq_compiler internals to accommodate
  the port without sign-off (the import surface is only ast+surface,
  so drift should be nil).
- Commit locally.

### 5. Whole-tree verification (30 min)
- `bin/agent/gate.sh holes tiles grout seq_compiler` — PASS each,
  extra checks firing for seq_compiler.
- `bin/agent/audit.sh` — exit 0. `world_lint.mjs` if docs touched.
- No snapshot diffs unexplained; no `spec/` changes; no new effects.

### 6. Delete the branch (5 min)
- Confirm in ~/Git/eyg-structured-editors: HEAD `65ed88c2`,
  working tree clean, all ported SHAs recorded in this note's
  commit message.
- `git branch -D feat/structured-editors` (local only, no push).
  Reflog retains reachability for a while; the port commits on
  chexxor are the durable record.

## Risks

- **Dirty main checkout** — porting into ~/Git/eyg-lang directly
  risks mixing operator WIP with port commits. Mitigation: phase 0
  worktree.
- **manifest.toml / lockfile churn** — branch manifests were
  generated against branch paths; expect `gleam build` to rewrite
  them. Read any diff before committing.
- **Branch grout test suite is large** (32 test files). If it is
  red on the branch (phase 0), porting red tests into chexxor is
  worse than porting green code — surface that before phase 4.
- **vscode-seq `package.json` baseContentUrl** points at
  `github.com/CrowdHailer/eyg-lang/blob/main/...` — cosmetic only;
  publishing stays out of scope.
