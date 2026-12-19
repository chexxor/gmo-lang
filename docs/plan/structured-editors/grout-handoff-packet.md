# grout operator hand-off packet — (B)

date: 2026-12-19
branch: feat/structured-editors (worktree /home/chexxor/Git/eyg-structured-editors)
HEAD at writing: 4b3fe32a (F-G1/F-G2 fix); V7 closure: a13be8f6; V6: f2f0ed5d
status: delegate work delivered — every act below is the operator's

This packet collects everything that is queued for the operator after the
grout O-G2 depth (V0.0–V6, closing at V7) and the follow-up (A) findings
fix. The delegate performs none of these acts: no push, no publish, no
license ruling, no real-host pass. Each item names its trigger so nothing
is lost.

## 1. Sign-off on the V7 closure + (A) findings fix

- **Ask:** sign off `grout-closure-report.md` (a13be8f6) and the
  F-G1/F-G2 fix (4b3fe32a, Review entry in grout.md).
- **Evidence:** milestone ledger V0.0–V6 with commits/signals/kills/gates;
  E2E re-runs green at V6 closure (76.5 s, all 6 graders); F-G1/F-G2 driver
  builds complete with regression tests; `bin/agent/gate.sh grout` pass=2
  fail=0 (grout 117/117 js+bun, EYG 158/0).
- **Open caveat:** the post-fix headless E2E re-run is blocked on provider
  auth (see §6) — the last green E2E is at faba8bd4. Sign-off on the fix
  does not require it; the re-run is re-queued as §6.

## 2. V0.1 license ruling (hazel tile-data-model port)

- **Ask:** rule whether V0.1 (porting hazel's tile data model) proceeds,
  with MIT notices, or stays deferred.
- **Trigger:** any actual hazel port. Until ruled, the tree contains no
  ported hazel code — `grep -rn -i hazel` over tracked files hits only the
  provenance comment at `packages/grout/src/grout/membrane.gleam:2`.
- **Default if unruled:** deferred-with-trigger (current state).

## 3. Real-host UAT pass

- **Ask:** run the V7 UAT pass on a real host (browser/Codium per
  `clean-install-checklist.md`, 6 steps + install record table).
- **Delegate half done 2026-12-19** (goal mxukws3r-ttzia2, HEAD `7dfdea81`):
  pre-pass `eyg script entry.eyg` 158/0 (21.2 s); G1–G7 re-run green via
  the headless driver; browser `demo/ui_smoke.cjs` **UI SMOKE PASS**. Results
  recorded in the `v7-scripts.md` pass table.
- **Done 2026-12-19 (rework after audit rejection):** clean-install
  steps 1–4 run on HEAD `18c7e19f` — `./bin/compile`, install over
  `~/.local/bin/eyg` with `eyg.pre-uat.20261219.bak`, skew check `dev`,
  browser reload via fresh `ui_smoke` PASS; G1–G7 re-run green on the
  clean install. Evidence: `clean-install-checklist.md` install record.
- **Still the operator's:** final sign-off against the pass table only.
- **Trigger:** the operator's availability; the delegate pre-validation is
  green on every script.

## 4. Deferred visual surfaces — host decision (gates (C))

- **Ask:** rule the host for grout's visual surfaces (tiles/shards view,
  cursor info strip, kind picker, result panel home). The follow-up goal
  (C) defaults to a **browser** shell over the pure grout core
  (commands/projection/result), following lattice/lever's pure-core pattern;
  a Codium or TUI host contradicts that default and stops (C) for re-scoping.
- **Trigger:** this ruling + sign-off on (A)+(B). (C) does not start before
  both.
- **What (C) then builds:** browser shell rendering the core's projection,
  no editor logic in the host; a fresh-agent E2E driving the UI with clicks
  and keystrokes as a human would, graded externally (parse/check/eval).

## 5. Findings triage — F-G1 / F-G2: FIXED

- **F-G1 (second record member):** fixed 2026-12-19 (4b3fe32a). Chain edits
  climb to the spine root; the two-member target builds holes 0.
- **F-G2 (match wrap branch hole):** fixed 2026-12-19 (4b3fe32a).
  `member match` grows the bare `App(NoCases, subject)` the wrap produces;
  `else` applies and leaves a fillable hole. The kind picker itself remains
  part of (C)'s visual surface, not a finding.
- No findings remain open from the V7 pre-validation.

## 6. Re-run the headless E2E once a provider key works

- **Ask:** restore a working model provider key (strata returned
  `401 Invalid API Key` twice, deepinfra `402` on 2026-12-19; three
  attempts, all dead in <1 s before the agent acted).
- **Then:** `node personas/e2e/run-e2e.mjs --trials 1` from the worktree
  root; evidence lands in `personas/e2e/results/`. This closes the one open
  item of task (A)'s gate/review.
- **Delegate side:** no code change is needed; the harness is unchanged and
  the reference build pre-validates.

## 7. Boundary state (re-verified 2026-12-19)

- Nothing pushed: local commits only on `feat/structured-editors`.
- `packages/grout/gleam.toml`: `gleam_stdlib` + six in-repo path packages;
  dev-dependency `gleeunit` only — no new external dependency.
- `bin/agent/gate.sh grout`: pass=2 fail=0 unverified=0 uncovered=0
  (218 s, 2026-12-19).
