# The persona-e2e harness

A blind-developer persona runs as a pi subprocess: docs and bash only,
the mission from a brief, and the results asserted afterwards - by the
harness, not by the persona grading itself.

## What runs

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
```

The run record lands in `uat/reports/persona-runs/<ts>/`; `assertions.txt`
there is the mission's pass/fail, `transcript.jsonl` the full event log.