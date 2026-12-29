---
name: structured-editors-landing-plan
description: Merge/rebase plan for feat/structured-editors vs origin/main — options, evidence, risks, recommendation; no branch surgery performed.
date: 2026-12-29
---

# Landing plan: feat/structured-editors vs origin/main

Status: plan only. No commits made on feat/structured-editors for this
note. The seq-lsp work itself has already landed on the operator's
working branch (`chexxor` in ~/Git/eyg-lang, commit d10926ea).

## Evidence (@measured 2026-12-29, ~/Git/eyg-structured-editors)

- Divergence: 471 commits ahead / 87 behind `origin/main`
  (main tip `8da8eb6e`); merge base `619ecd59` (2026-12-13).
- Diff vs main: **1150 files changed, 2,012,173 insertions** — the
  branch is a restructured tree lineage, not a feature branch. It
  carries `packages/`, `bin/`, `docs/`, `editors/`, `personas/`,
  `pi-eyg-codemode/`, `pi-simple-world-model/`; main has none of
  those (it has `internal/`, `spaces/`, top-level `packages/` with
  Gleam only).
- **Upstream main contains no SEQ compiler at all** — zero files
  under any seq path (one substring hit: a parser birdie snapshot).
  The whole `languages/seq/` tree exists only on chexxor.
- The branch's two deliverable commits: `fc95e7a3` (seq lsp server,
  grout SEQ surface, vscode-seq) and `65ed88c2` (JS LSP shell +
  gate hook) — both already ported to chexxor and verified there
  (gate.sh grout seq_compiler PASS, both LSP probes 18/18).

## Options

1. **Retire the branch as a whole.** The only deliverables that
   matter (seq lsp, JS shell, grout SEQ surface) are on chexxor.
   Risk: the other ~469 commits (grout perf, notes, world-model
   work) are silently abandoned — needs an explicit operator call
   on each area, not a default.
2. **Cherry-pick `fc95e7a3` + `65ed88c2` onto main.** Not viable as
   written: main has no `packages/seq_compiler` target, so this
   means landing an entire new SEQ subsystem on main — a language
   decision, not a merge.
3. **Rebase the branch onto main.** Not viable: 471 commits across a
   restructured layout, ~2M inserted lines, no shared package
   structure to conflict-resolve against. Effectively a re-port.
4. **Rebase onto chexxor.** Rejected 2026-12-29 (prior goal): ~640
   behind, restructured layout; the port-to-chexxor was the
   workaround instead.

## Recommendation

Do not attempt to merge or rebase this branch into upstream main.
Treat `chexxor` (~/Git/eyg-lang) as the SEQ home and the branch as
an archive of the exploration that produced it. Before deleting it,
the operator should decide the fate of the non-SEQ work on the
branch (grout perf series, notes, world-model copies); if any of
it is wanted, port it area by area the way the seq-lsp work was,
not as a branch merge.

Trigger to revisit: upstream main grows a SEQ tree (then option 2
becomes a real port), or the operator names a specific non-SEQ
area on the branch worth porting.
