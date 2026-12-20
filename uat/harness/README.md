# The persona-e2e harness

A blind-developer persona runs as a pi subprocess: docs and bash only,
the mission from a brief, and the results asserted afterwards - by the
harness, not by the persona grading itself.

## What runs

Three missions live here: **persona-1** (the guide-only first-time user,
numeric assertions), **persona-3** (the Trust Architect adversarial
refusal tester, refusal-shaped assertions) and **persona-5** (the Wielder:
publisher ceremony + reference lookup, numeric + artifact + workflow-works).
All share `audit_transcript.py`.

`run-persona-1.sh` is one run of the persona-1 mission (the currency
package from zero; two computed amounts):

1. wipe the fresh run dir `/tmp/eyg-uat-persona-1` (a fresh run means a
   fresh HOME - the CLI keeps its state there, and the mission's "fresh
   project" is the point);
2. spawn `pi` with `--model <provider-qualified model> -ne -ns -np
   --no-mcp --tools read,bash --mode json --print
   "$(cat persona-1-brief.md)"`, cwd = the run dir, so no project
   settings, extensions, skills or templates load, and the only declared
   tools are `read` (the docs) and `bash` (the shell). The model is
   pinned in the runner: the configured default 404s on its provider, and
   a bare id is ambiguous across two authenticated providers (verified
   2026-12-18: a one-line invocation round-trips in ~5 s wall);
3. collect under `uat/reports/persona-runs/<ts>/`: the transcript
   (JSONL), the final assistant message, the brief, run metadata (HEAD,
   CLI and pi identity, wall time, exit codes), and evidence copies of
   the project and the report;
4. run `assert-persona-1.sh` against what the run left behind.

A pi run is an event, not a loop: the runner carries a fixed budget
(`timeout`, 1200 s since run 1) and records the measured wall time in
run-meta.txt. Run 1 (20261218-035244) measured 600 s / 27 tool calls
(~22 s each, model round trips dominate) and ran out of clock with the
mission's numbers on screen but no report; 1200 s leaves the report room.

## What the assertions check

Artifact-based:

- A1 the project directory exists;
- A2 the project's lockfile names the currency package;
- A3 a `main.eyg` exists under the project;
- A6 the persona wrote a non-empty report.

Behavioural - the harness runs the CLI itself, offline:

- A4 `main.eyg` runs with `eyg run` and exits 0 - dead `EYG_ORIGIN`
  first (the bundle track resolves from the store and the lockfile), the
  fixture anchor `http://127.0.0.1:18940` as fallback (the anchor
  track); the real hub is never the answer. `run`, not `eval`: the
  guides name `eyg run` as the effect-performing command
  (`first_program.md`, `cli_effects_reference.md`), and `eval` reports
  `StandardOut` as an unhandled effect, so it cannot carry the mission's
  output. Run 1 asserted with `eval` and read numbers out of the error
  payload - a harness bug, fixed 2026-12-18;
- A5 the output carries the mission's numbers: rent 135000 cents,
  buckets 112500 and 67500, the formatted `$1350.00`.

The blindness rule's other half:

- A7 `audit_transcript.py` scans every `tool_execution_start` event in
  the transcript: a forbidden path (`uat/reports`, `packages/*/src`,
  `docs/world`, `spec`, `notes`, `formal`, `.env.eyg`, `.ai-work`, the
  shared checkout), a write aimed at the worktree, or a command that
  could reach the real hub is a violation. The brief names the rule;
  the audit enforces it after the fact. A flagged call is a signal a
  human reads before the run is scored, not a silent failure.

The guides are granted by tier directory (docs-tiering Phase 1, see
`notes/guides-tier-classification.md`): persona-1/3/5 are granted
`guides/learn/**` + `guides/use/**`, so the default profile also flags a
read of `guides/build/**` or `guides/internals/**`; persona-4 (Formalist)
reads all four tiers, so its profile carries no tier ban. The mapping
lives in `audit_transcript.py`'s profiles - one place the briefs and the
audit both cite.

## The non-reading rule

The brief (`persona-1-brief.md`) tells the persona what it must not
read and why; the audit above checks it. The persona's deliverable is
its report under its own run dir plus the mission artifacts - never the
worktree.

## Smoke-testing the harness itself

The assertion runner was exercised end-to-end on a simulated successful
run (2026-12-18): bundle -> `add --as currency` under a fresh HOME ->
the reference project -> assertions 10/10 PASS with the offline eval
resolving from the store. The audit was exercised on a planted
transcript: it flagged a forbidden read (`uat/reports`), a forbidden
source read (`packages/*/src`), a worktree write and a real-hub reach,
and passed the legitimate guide read.

## Running it

```sh
uat/harness/run-persona-1.sh        # one run + assertions; exit 0 = mission passed
uat/harness/run-persona-3.sh        # one adversarial run; background it (1800 s budget)
uat/harness/run-persona-5.sh        # one Wielder run; background it (2700 s budget)
uat/harness/audit-selftest.sh       # the audit's heuristics, pinned (13 cases)
```

The run record lands in `uat/reports/persona-runs/<ts>/`; `assertions.txt`
there is the mission's pass/fail, `transcript.jsonl` the full event log.

## Persona-3: the Trust Architect (adversarial, refusal-shaped)

`run-persona-3.sh` + `persona-3-brief.md` + `assert-persona-3.sh` are the
second mission: an adversarial persona exercising the refusal/proven
guarantees (goal questions Q6 + Q8) - effect-policy refusals, signed-record
publish + verify, anchor verification, tampered/bait record refusal.
Grounded in the P3 manual report (`uat/reports/persona-3-adversarial.md`),
but brief-carried: the persona does not read prior reports (the rule and
the audit hold as in persona-1).

What differs from persona-1:

- **The brief is substituted per run.** `__NAME__`, `__PUB_HOME__`,
  `__SUB_HOME__`, `__WORK__` become run-unique values
  (`ta_uat1_<compact-ts>`, `/tmp/eyg-uat-ta-<ts>/{pub,sub,work}`), so a
  re-run never collides with a prior run's anchor state or HOMEs. The
  runner pre-creates nothing but the fresh directories; the persona does
  the signatory recipe itself (the documented `eyg signatory initial`
  path needs a hub - scenario 2a tests that refusal first, then the
  operator-approved hand-crafted store file, the disposition of P2.1 in
  practice).
- **The assertions are refusal-shaped, not numeric.**
  `assert-persona-3.sh` checks: the manifest's per-scenario verdict and
  whether the recorded diagnostic names the cause (permissive regexes per
  scenario); the leftover state (every fresh attack HOME empty, the pin
  landed naming the keyid, the module block in the store, the committed
  anchor fixtures untouched, the pointer restored after a rollback
  attack); two refusals re-run by the harness itself against the placed
  record (wrong fingerprint, dead directory); and the transcript audit.
  A recorded `ACCEPTED` verdict FAILS its scenario: a refusal that does
  not fire is a finding, and the run is recorded either way.
- **Evidence discipline.** The record carries the report, the manifest and
  the subscriber HOME; the publisher HOME holds the signatory's private
  key and is NEVER copied - only its path listing (P3 discipline).
- **Budget.** 1800 s (persona-1 measured ~22 s/tool call); the brief
  orders core-before-stretch and requires incremental report + manifest
  updates so a timeout still leaves a record. The runner is backgrounded
  and polled, never held by a caller.

Smoke-tested 2026-12-18 against planted samples: the pass fixture (all
core scenarios `REFUSED-AND-NAMED` with matching diagnostics, empty
attack HOMEs, pin + block present, clean transcript) scored 30 PASS with
the only failures the fixture artifacts (no real anchor record for the
re-runs); the fail fixture (an `ACCEPTED` verdict, a vague diagnostic
line, a non-empty attack HOME, missing core scenarios, a transcript with
a forbidden read + a worktree write + a real-hub reach) scored 11 FAIL,
each for the planted reason. `audit_transcript.py` needed NO change: the
tool surface is unchanged and the anchor writes travel over HTTP, so no
worktree path appears in the persona's commands.

## Persona-5: the Wielder (publisher ceremony + reference lookup)

`run-persona-5.sh` + `persona-5-brief.md` + `assert-persona-5.sh` +
`fixtures/currency_v1.eyg`/`currency_v2.eyg` are the third mission (UAT
Run 3): automate the manual P2 publisher run (record tier, the current
`cultivar`/`--directory` vocabulary), complete the consumption workflow the
manual run could not (its hyphenated name was signable but not
`@name`-referenceable - Run 3 uses an underscore name), and add the
reference-lookup mission against `guides/use/builtins_reference.md` alone (Q2).

What differs from persona-1/3:

- **Assertion shape: numeric + artifact + workflow-works.** The harness
  re-runs the consumer (three output lines, `RENT 135000` / `FORMAT
  $1350.00` / `DOLLARS 4500`) and every lookup file itself against the
  manifest's recorded paths, with the mission's expected lines as the
  harness's own constants; plus the artifact checks (pin names the keyid,
  BOTH module blocks in the subscriber store - the update is additive,
  the anchor pointer names the newest record, attack HOMEs empty,
  committed fixtures untouched).
- **The F40 check is asserted twice.** Scenario 1a records whether the
  dead-origin signatory refusal names the tried origin (the F40 fix must
  be live, verified not assumed), and R1 re-runs that refusal from the
  assertion side: exit 1, `could not be reached`, the origin named, fresh
  HOME empty.
- **F49's lessons are structural.** The brief orders core-before-stretch
  and forces a manifest + report checkpoint after EVERY scenario and
  lookup (no batching); the budget is 2700 s, derived from the measured
  ~35 s/call (F49), not Run 1's 22 s; the assertion side records
  `substantively complete, declaration cut` (INFO, not FAIL) when the
  budget expired with every core scenario recorded (F49c).
- **The fixture modules are verified, not assumed.** `currency_v1.eyg` /
  `currency_v2.eyg` bundle to the same CIDs the manual P2 run produced
  (`baguqeera246p6...` / `baguqeeraglqraz...`); their consumer programs
  were run offline against the CLI before the brief cited their numbers.
  The five lookup programs likewise print their expected lines as run.

Smoke-tested 2026-12-18 against planted samples: the pass fixture scored
56 PASS / 0 FAIL (the consumer and all five lookups re-run for real from
the fixture's store; the pin/blocks/pointer planted; the planted anchor
pointer removed after); the fail fixture scored 6 FAIL, each for the
planted reason (a refusal recorded without the origin named, a missing
core scenario, a missing consumer file, a lookup printing the wrong
line, a non-empty attack HOME, a transcript with a forbidden read + a
worktree write).

## The audit's F50 fixes

`audit_transcript.py` carries the two F50 heuristic fixes (run
20261218-162225): the redirect heuristic skips comparisons (`>=`) and
arrows (`->`), and the forbidden-path scan skips heredoc bodies that a
writer command (cat/tee/echo/printf) writes - report text that names the
forbidden paths to declare them unread is not a read. Interpreter
heredocs stay scanned; quoted read arguments stay flagged. Both fixes
are signal-preserving (the safe direction is over-flagging).

Re-proved 2026-12-18: the default profile's output is IDENTICAL on all
three prior default-profile transcripts (20261218-035244, -041532,
-065706); the persona-4 transcript drops exactly the five recorded false
positives (6 flags -> 1; the remaining `ls` flag is the benign directory
listing the adjudication already accepted, not one of the two warts).
`audit-selftest.sh` pins both fixes with 13 cases: the two false-positive
families clean, the real redirects / interpreter-heredoc reads / quoted
forbidden reads / worktree writes / real-hub reach still flagged. Six
more cases (2026-12-18, docs-tiering Phase 1) pin the tier boundary:
out-of-tier reads of `guides/build/` and `guides/internals/` flag under
the default profile, in-tier reads of `guides/learn/` and `guides/use/`
stay clean, and the same out-of-tier reads stay clean under the
persona-4 profile - 19 cases in all.