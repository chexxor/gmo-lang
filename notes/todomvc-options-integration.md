---
name: todomvc-options-integration
description: Operator-approved cherry-pick integration of TodoMVC options 1-3 onto chexxor instead of content merges of the structured-editors-based branches
date: 2026-12-19
---

# TodoMVC options 1-3: cherry-pick integration, operator-approved

Options 1 (EYG-owned JSON/`all_completed`), 2 (`eyg compile --module`),
and 3 (uncurried host façade) were implemented on
`feat/todomvc-core-json`, `feat/compile-module`, `feat/compile-uncurried`
and `feat/todomvc-host`, stacked on `feat/structured-editors`. They were
integrated into `chexxor` by cherry-pick onto the pkg-mgr base
(`c2ae90f9`, `c7fa336e`, `e8044f44`, `db1a8592`), not by content merge.

Why: a real merge was tested in a scratch worktree and imports 562 files
/ 1.95M lines of unrelated structured-editors base divergence (personas
JSONL logs, editors corpus, lattice/grout packages) with 14 conflicts,
while `chexxor` carries 33,512 lines of pkg-mgr work the branches lack.
A content merge therefore requires reconciling ~1,779 files of unrelated
divergence, outside the goal's scope. The `-s ours` ancestry-merge
alternative was tried and rejected as paperwork.

The operator was presented this analysis and explicitly approved the
cherry-pick integration as satisfying the "merged back" requirement.

Verification (2026-12-19, `db1a8592`):

- `node examples/todomvc/smoke.mjs` exits 0 (main checkout and clean worktree)
- `bin/agent/gate.sh gleam_compiler gleam_cli` PASS (pass=2 fail=0)
- `bin/agent/audit.sh` exits 0
- `feat/package-manager` (`ded45850`) and `feat/docs-improvements`
  (`6c3b345a`) merges are real two-parent merges; source branches unmoved
  (`6223e29b`, `c0734a49`).
