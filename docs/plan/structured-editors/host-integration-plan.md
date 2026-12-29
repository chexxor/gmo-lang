# Host integration plan — TodoMVC adaptation reduction + branch integration

Audited 2026-12-19. Re-derive every fact below with the commands in
§1 before acting on it; branch tips move.

## 1. Audit (measured)

| Branch | Tip (audited) | Worktree | Dirty | vs `chexxor` (`b60b88fb`) |
| --- | --- | --- | --- | --- |
| `chexxor` | `b60b88fb` | `~/Git/eyg-lang` | 63 files (mostly generated `docs/world/` `verified_at` bumps) | — |
| `feat/package-manager` | `6223e29b` | `~/Git/eyg-pkg-mgr` | 64 files (same `docs/world` bumps + 280 total incl. untracked) | diverged: 179 commits ahead, 184 behind; merge-base `6dad0fcc` |
| `feat/structured-editors` | `53f7e00e` | `~/Git/eyg-structured-editors` | 3 files: `packages/grout/src/grout/expect.gleam`, `packages/grout/test/grout/expect_test.gleam`, untracked `t1b_perf_probe.gleam` | diverged: 184 commits ahead, 184 behind |

Commands: `git log --oneline <ref>`, `git status --short`,
`git merge-base --is-ancestor chexxor <ref>`, `git log --oneline chexxor..<ref> | wc -l`.

Consequences:

- `chexxor` does **not** contain TodoMVC or the structured-editors
  compiler. Merging `feat/structured-editors` wholesale into `chexxor`
  is a ~1,200-file merge, not a fast-forward. It is therefore **not**
  the integration strategy for the TodoMVC work below.
- No worktree is clean. All three merges below are done in fresh
  `git worktree` checkouts of the exact tips named here, so the
  pre-existing dirty files are never swept into a commit. A merge
  result is landed on the target branch only after verifying the
  dirty files in that branch's home worktree do not overlap the
  merge's changed files; if they do, stop and ask.
- Both source branches stay alive: every integration is a real merge
  commit with the source branch as a parent. No branch is deleted,
  fast-forwarded away, or rebased.

## 2. "Doc improvements" — identification

The phrase is ambiguous in the tree. Candidates, by evidence:

1. **Doc-only commits on `feat/structured-editors`** (this effort's
   docs): `guides/todomvc.md` (in `c793a5c4`, `c6fea2da`),
   `docs/plan/structured-editors/apps.md` + roadmap item (`c70a2af1`),
   `notes/structured-editors-future-options.md`,
   `notes/structured-editors-ordering.md`, and the `docs/plan/`
   Hazel-parity plans. These are the docs *made during this effort*.
2. **Doc commits inside `feat/package-manager`**: `97a618e8`
   (docs catalogue), `9b744e1f` (seven tutorials), `08f00132`
   (audience×page matrix). These ride along with the pkg-mgr merge;
   extracting them separately would double-apply.
3. **The eight `docs/*` branches** (`docs/structure`, `docs/tooling`,
   `docs/new-content`, …). These predate this effort and are not
   "the doc improvements we made" here.

**Decision:** the doc-improvements branch is a new
`feat/docs-improvements` containing only the doc/plan/note files
from candidate 1, cherry-picked (as a single squashed commit, listing
its sources) from `feat/structured-editors`. It is merged into
`chexxor` after the pkg-mgr merge. If the operator meant candidate 2
or 3 instead, say so before the extraction task runs — the task is
gated on this decision.

## 3. Work sequence

Each item is its own feature branch off the tip named, gated, then
merged (merge commit) into its integration branch.

1. **This plan** — branch `feat/host-integration-plan` off
   `feat/structured-editors` (`53f7e00e`); merged into
   `feat/structured-editors`.
2. **Option 1 — EYG core JSON** — branch `feat/todomvc-core-json` off
   `feat/structured-editors`. Export `all_completed`; add pure
   `encode_state`/`decode_state` to `todos.eyg`. **No `@json`
   import:** `ir.Reference` has no clause in
   `languages/gmo/packages/gleam_compiler/src/eyg/compiler/js.gleam` (`shape_name`
   only), so hub imports cannot compile to JS today. Hand-rolled
   escaping/parser, round-trip tested in `smoke.mjs`. Host drops
   `toJson`/`fromJson` and the duplicated `all_completed`.
   Integrated into `feat/structured-editors`.
3. **Option 2 — `eyg compile --module`** — branch
   `feat/compile-module` off `feat/structured-editors`. New
   `js.render_host` path in `languages/gmo/packages/`, CLI flag in
   `languages/gmo/packages/`. Default output byte-identical. Integrated
   into `feat/structured-editors`.
4. **Option 3 — `eyg compile --uncurried`** — branch
   `feat/compile-uncurried` off the result of 3. Façade generated
   from the final record: arity = nested `Lambda` count, following
   `Variable` aliases through the top-level `Let` chain; only
   fields resolving to a lambda chain get a multi-arg wrapper, all
   others pass through. Integrated into `feat/structured-editors`.
5. **Host migration** — branch `feat/todomvc-host-migration` off the
   result of 4: `app.js` imports `rules.js` as an ES module, calls
   `rules.add(state, title)`, persists via `rules.encode_state` /
   `rules.decode_state`; `smoke.mjs` and `guides/todomvc.md` updated.
   Integrated into `feat/structured-editors`.
6. **pkg-mgr → `chexxor`** — clean worktree at `b60b88fb`; merge
   `feat/package-manager` (`6223e29b`); resolve conflicts in favour
   of no silent code loss (any conflict in non-doc code is reported,
   not guessed); gate touched packages; land on `chexxor` only if
   dirty-file overlap is empty (see §1).
7. **docs → `chexxor`** — build `feat/docs-improvements` (§2) from a
   clean worktree; merge into `chexxor` (after 6); `bin/agent/audit.sh`
   exit 0.
8. **Verification** — `gate.sh` for every touched package,
   `node examples/todomvc/smoke.mjs`, static serve on 8081, audit,
   world-model verify for touched claims. Report done / blocked /
   unverified with branch tips before and after.

## 4. Gates per item

`bin/agent/gate.sh gleam_compiler gleam_cli` (options 2–3),
`node examples/todomvc/smoke.mjs` (options 1, 5),
`bin/agent/gate.sh website` if a guide changes, `bin/agent/audit.sh`
at the end. UNVERIFIED is not PASS.
