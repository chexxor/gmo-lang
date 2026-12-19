# grout closure report — O-G2 depth complete at V7

date: 2026-12-19
branch: feat/structured-editors (worktree /home/chexxor/Git/eyg-structured-editors)
HEAD at writing: faba8bd4 (V7 prep); V6 code at f2f0ed5d
status: delegate closure delivered — operator sign-off is the operator's act

This report is the hand-off for the operator-ruled depth O-G2 (grout.md §11,
ruled 2026-12-18): V0.0 factoring through V6, closing at V7. Every milestone
below carries its signal, its kill-rule evaluation, and its Review entry in
`grout.md` (PLAN.md §4 rule: each milestone closes before the next starts).
The closure contract for task v7-closure: agent E2E re-run green; all Review
entries recorded; operator UAT scripts + clean-install state prepared and
queued; closure report delivered.

## 1. Milestone ledger

| milestone | commit | signal | kill rule | gate | Review entry (grout.md) |
| --- | --- | --- | --- | --- | --- |
| pre-V0 gates | 24726aba | package skeleton per O-G1/O-G4-A | n/a | skeleton builds | "Pre-V0 gates (2026-12-18)" |
| V0.0 factoring | c667b43d | green | does not fire | gate pass | "V0.0 — factoring (2026-12-18) — CLOSED, signal green" |
| V0 projection | 3b5c85bf | corpus signal green | does not fire | gate pass | "V0 — document, projection… — CLOSED, signal green" |
| V1 cursor+selection | e75f1029 | corpus signal green | does not fire | gate pass | "V1 — cursor + linear selection — CLOSED, signal green" |
| V2 create | 1470d0d1 | acceptance green: `small/06_let_block.eyg` from the empty root hole, keystrokes only, text parses to corpus IR; refusals classified, missing-action class empty | does not fire | gate pass | "V2 — create from nothing — CLOSED, signal green" |
| V3 delete/grout/repair | 04276bf2 | P5+P2 fuzz green | does not fire | gate pass | "V3 — delete, grout & repair — CLOSED, signal green" |
| V3.5 backpack | 67276a30 | signal green | neither clause | gate pass | "V3.5 — backpack — CLOSED, signal green" |
| V4 types at holes | 0aa76bd3 | signal green | does not fire | gate pass | "V4 — types at holes — CLOSED, signal green" |
| V5 evaluation | 7969f008 | signal green (option A, O-G3) | does not fire | gate pass | "V5 — evaluation around holes — CLOSED, signal green" |
| V6 persistence/history/measurement | f2f0ed5d | signal green | does not fire — medium interaction 22.70/14.20 ms js (1.0 ms beam) vs the 32 ms line | gate pass=2 fail=0 in 211 s: grout 114/114 js+bun, beam cross-check 114/114 (64 s), EYG suite 158/0 | "V6 — persistence, history, measurement — CLOSED, signal green" |

V6 kill-rule detail: the datum is derived from the main interaction loop
(`grout-v6-perf.md`, wall time, warm + slowest-of-10); the large tier
(153–381 ms) is the recorded boundary, not the kill signal. The keystroke
metric is 47 keys for the V2 acceptance program.

The suite grew across milestones: 100 tests at V2-era, 114 at V6. Every
milestone's gate was `bin/agent/gate.sh grout`; the full per-milestone numbers
are in the Review entries above and in `.ai-work/structured-editors/STATE.md`.

## 2. E2E: fresh subprocess agent, hello-world, unaided

Harness: `personas/e2e/run-e2e.mjs` — spawns a fresh pi subprocess with a
minimal persona (pure-functional programming knowledge only, no grout
implementation context beyond usage docs; agent-personas.md §4.4), task: build
a hello-world program (top-level string term, per corpus precedent) from the
empty root hole through the headless command surface. Every persona claim is
verified externally by the graders (solution_and_rebuild, no_denied_reads,
parses, checks, evaluates, ran_cleanly), plus independent eyg-toolchain
checks (parse/check/eval of the built program).

| run | against | wall time | result | evidence |
| --- | --- | --- | --- | --- |
| E2E-01 #1 (2026-12-18) | pre-V6 | — | PASS, all graders | evidence-E2E-01-2026-12-18T09:09/09:10 (commit c09d45b1) |
| re-run #1 (2026-12-19) | f2f0ed5d (V6 code) | 98.5 s | PASS, all 6 graders | evidence/events-E2E-01-2026-12-19T02:21:19.909Z (commit faba8bd4) |
| re-run #2 (2026-12-19) | faba8bd4 (V6 code + extended driver) | 76.5 s | PASS, all 6 graders; stopReason stop, exit 0 | evidence/events-E2E-01-2026-12-19T02:47:49.262Z (this report's commit) |

In each run the persona completed unaided: one keystroke command
(`string "hello world"`), status complete, holes 0, text `"hello world"`;
parse PASS (`{"0":"s","v":"hello world"}`), check PASS (String), eval PASS
(`"hello world"`). The closure contract's "test re-runs green at closure" is
satisfied by re-run #2 against the committed HEAD.

## 3. Boundary evidence (verification contract items)

- **No unruled hazel code.** `grep -rn -i hazel` over the tracked tree hits
  exactly one line: the provenance comment `packages/grout/src/grout/membrane.gleam:2`
  ("Hazelnut's membrane rule, the draft's M5"). No ported code; the V0.1
  license ruling remains deferred-with-trigger (the trigger being any actual
  port, which requires an explicit operator ruling first). The scratch seed
  `.ai-work/structured-editors/v0.1-tiles-seed.gleam` cites hazel in comments
  only and is not tracked.
- **No new external dependency.** `packages/grout/gleam.toml` dependencies are
  `gleam_stdlib` plus six in-repo path packages (eyg_ir, eyg_parser,
  eyg_analysis, eyg_interpreter, holes, tiles); dev-dependency gleeunit only.
- **Nothing pushed.** All commits are local on `feat/structured-editors`;
  push/publish/merge remain operator acts.
- **One commit per milestone** on the branch, each with its grout.md Review
  entry (git log above; entries listed in §1).

## 4. Operator hand-off — queued acts and findings

Prepared for the operator (delegate does not perform any of these):

1. **Sign-off** on this closure (the report is delivered; approval is the
   operator's act).
2. **V0.1 license ruling** — deferred, trigger = any actual hazel port. The
   tree today contains only the provenance citation (§3).
3. **Real-host UAT pass** — queued, prepared:
   - scripts: `v7-scripts.md` G1–G7, re-cut with concrete keys and
     pre-validated green against the driver (commit faba8bd4); the pass table
     in that file is left empty — it is the operator's record;
   - clean-install state: `clean-install-checklist.md` (6 steps + install
     record table), current at this HEAD.
4. **Deferred visual surfaces decision** — trigger is this UAT pass.
5. **Findings awaiting triage** (recorded in the v7-scripts.md re-cut section;
   surfaces were not silently fixed — a delegate does not re-scope):
   - **F-G1**: inserting a second record member leaves no focusable spine path
     (shard paths of `{name: todo}` are `[0,0]`×3, `[0,1]`, `[0,0]`; the spine's
     `[]`/`[0]` are unreachable) — the panel's member row has no action.
   - **F-G2**: the match wrap leaves no branch hole; `else` refuses.

## 5. What exists now that did not before

- A grout editor (packages/grout) from empty root hole to typed holes,
  backpack, evaluation panel, persistence + undo/redo, measured.
- A committed E2E harness proving unaided agent usability (three green runs,
  transcripts + evidence in `personas/e2e/results/`).
- UAT scripts G1–G7 with concrete keys + clean-install checklist, queued for
  the operator's real-host pass.
- This closure report.

## 6. Done / blocked / unverified

- **Done** (evidence cited above): all V0.0–V6 milestones closed with Review
  entries; V7 prep committed; E2E re-run #2 green at HEAD; boundary evidence
  re-verified this session (2026-12-19); closure report delivered.
- **Blocked**: nothing.
- **Unverified**: the operator's real-host UAT pass (queued — delegate cannot
  perform it); V0.1 license ruling (deferred with trigger).