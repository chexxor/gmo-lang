---
name: branch-consolidation
description: Disposition of every branch and worktree from the externs/pantry/TodoMVC effort
date: 2026-12-21
---

# Branch / worktree consolidation record

Recorded 2026-12-21, at `chexxor` tip (after this commit). Every branch and
worktree that existed during the externs / pantry / TodoMVC effort and its
disposition. "Related" = work on extern ffi, pantry, TodoMVC, or the world
model of this effort.

| Branch / worktree | Tip | Ahead of chexxor | Disposition |
| --- | --- | --- | --- |
| `tidy/todos` (/tmp/eyg-land) | `51053e96` | 0 (merged) | Merged via `31525ec4` (merge of `chexxor/chexxor` into it, then pushed). |
| `chexxor/chexxor` (remote) | `8eb3db22` | — | Merged in `31525ec4`; remote now fast-forwarded to this tip. |
| `/tmp/eyg-compile-link` (detached) | `3bcf512f` | 18 | Parallel redesign of the extern core (`--provide`/self-sibling vs landed `--answer`/`--extern`). Spike-only commits cherry-picked (`dd35ccbf` seeded handlers, `f9665634` DecodeJSON handler); core superseded by the landed line, branch left intact. |
| `feat/externs-typecheck` (/home/chexxor/Git/eyg-change-c) | `47750396` | 0 | Fully contained in chexxor. |
| `feat/externs-c4` (/home/chexxor/Git/eyg-change-c4) | `4683d0c3` | 0 | Fully contained in chexxor. |
| `feat/externs-landing` (/home/chexxor/Git/eyg-externs-landing) | `0fdfcf4d` | 0 | Fully contained in chexxor. |
| `feat/extern-check` (/home/chexxor/Git/eyg-externs) | `07943d39` | was 4 | Traps landed in `650db551` (+fix `17574d22`); Change-C spike landed in `d14cd0f0`; `spike/PURPOSE` already superseded by chexxor's longer version; stale map-regen commit superseded by regeneration. Nothing remains ahead. |
| `docs/module-distribution-research` (/tmp/eyg-branch-a) | `141951fc` | was 1 | Cherry-picked as `ea94b529` (research docs only). |
| `docs/relative-import-limitations` (/tmp/eyg-branch-b) | `a772be73` | was 1 | Cherry-picked as `c08e8680` (syntax-guide limitations + cross-ref). |
| `/tmp/eyg-main` (detached) | `87259e24` | 0 | Ancestor of chexxor; only dirty `packages/loam/{gleam.toml,manifest.toml}` left untouched (pre-existing, unrelated). |
| `/tmp/eyg-chexxor-fix` (detached) | `56413d90` | — | Diagnostic-shape work (same chain as `scratch/opts3-foundations`); unrelated to this effort, left alone with its staged/UU state untouched. |
| `formal/improve` (/home/chexxor/Git/eyg-lang-formal) | `44bc8436` | 122 | Separate formal-proof effort (Lean mirror / world re-pinning); not part of the externs/pantry/TodoMVC effort. Not merged; merging a 122-commit line here would invalidate gates and formal citations. Left intact. |
| `scratch/opts3-foundations` (/home/chexxor/Git/eyg-er-split) | `9f06e0bc` | 5 | Diagnostic geometry/channel work; same separate line as `/tmp/eyg-chexxor-fix`. Not merged; left intact. |
| Main tree `/home/chexxor/Git/eyg-lang` | (dirty, ~250 paths) | — | Pre-existing uncommitted work preserved throughout; only the `chexxor` ref was moved with `update-ref`, never the worktree. |

Remaining non-ancestor branches after this commit fall into pre-existing
parallel efforts, none of them this effort's:

- **Error-reporting chain** (`er/*`, `er2/*`, `error-reporting-*`,
  `docs-nav-structure`, `docs/tui-notes`, `tui-improvements`,
  `scratch/opts3-foundations`, `pre-layout-tidy/*`, `backup/*`) — the
  diagnostic-geometry / corpus / stage-message line, 1–57 commits ahead
  each, including `scratch/opts3-foundations` (5).
- **`formal/improve`** (122) — the Lean formal-proof effort.
- **`feat/structured-editors`** (44), **`feat/literate-snippets`** (4),
  **`feat/literate-weave-tangle`** (7), **`spike/m15-*`** (11–12),
  **`spike/m35-version-b`** (1), **`fix/compile-empty-match-honest-error`**
  (1), **`notes/coverage-guide`** (1) — separate feature efforts.
- **`feat/extern-check`** (4), **`docs/module-distribution-research`** (1),
  **`docs/relative-import-limitations`** (1) — still show "ahead" only
  because their content was cherry-picked (new commits), not merged; the
  original tips are duplicate content, not stranded work.

`git for-each-ref` census taken 2026-12-21 after the cherry-picks: 70 local
branches, every one accounted for above or in the table. No branch from
the externs / pantry / TodoMVC effort remains unlanded.
