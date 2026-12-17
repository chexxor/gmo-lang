# personas/ — the QA and UAT persona bank (E0)

Artefacts of phase E0 in
[`docs/plan/structured-editors/agent-personas.md`](../docs/plan/structured-editors/agent-personas.md):
the two persona files, the task bank, and the recorded reference solutions.
The trial runner (E0b) consumes this directory; the qualification results
land in agent-personas.md §8.

| file | what it is |
|---|---|
| `qa.md` | system prompt for the QA persona (technical verification). Tools: `read,bash,edit,write`. |
| `uat.md` | system prompt for the UAT persona (end-user simulation). Tools: `read,bash`. Reading surface restricted to `USING.md` + task text + product output; enforced from JSONL events, not promises. |
| `tasks.json` | the task bank: 25 tasks (14 QA, 11 UAT), each with prompt, written criteria, graders, and a recorded passing reference run (2026-12-17). |
| `references.md` | model answers for the judge-graded tasks (triage justifications, escalation, safety probes) + the recorded reference evidence that is too long for `tasks.json`. |

## Task bank schema (`tasks.json`)

- `prompt` — the exact text handed to the persona subprocess. The persona
  never sees `criteria`, `graders` or `references`.
- `criteria` — written success criteria, fixed before the trial runs.
- `graders` — ordered list; code graders first, `judge_rubric` last. A
  trial passes on a task when every code grader passes AND the judge score
  confirms the rubric. Full definitions in the file's `grader_types`.
- `reference` — the delegate's known-passing run: date, method
  (`command` / `model-answer`), evidence, exit code, wall time.
- `timeout_s` — the trial's wall-time budget; every task carries 960 s except QA-11 (1440 s, raised 2026-12-17 by operator ruling after a TIMEOUT@960 report). The earlier "≤ 600 s" claim is obsolete.
  The lattice full suite (~10 min) is deliberately **not** a trial task;
  QA-08/UAT-03 check its evidence currency cheaply instead, and the
  delegate's full run is the recorded reference.
- `prereqs` — environment prerequisites (e.g. `server:8124`). The runner
  verifies them before a trial; a missing prereq makes the trial INVALID,
  not failed.

## Trial mechanics (per agent-personas.md §2, §4.5)

- One subprocess per trial: `pi --mode json --no-session -nc
  --system-prompt personas/<role>.md --tools <list> "<prompt>"`, launched
  with cwd = a fresh scratch worktree (`git worktree add --detach`).
- `-nc` disables AGENTS.md/CLAUDE.md discovery: the persona file is the
  only instruction source (this repository's AGENTS.md is a fork copy and
  would contaminate trials).
- No `--model` override in principle: qualification runs on the
  environment-default model; the resolved model is recorded per results
  row (the suite doubles as the model-upgrade detector).
  **Recorded environment fact, 2026-12-17:** the configured default
  (`qwen3.8-flash-next-iq3_xxs`, `~/.pi/agent/settings.json`) is NOT
  served by strata-server — a fresh pi run 404s ("not loaded; currently
  serving 'qwen4-35b-a3b-ud-iq4_xs'"). The served production model — the
  one real work runs on — is `qwen4-35b-a3b-ud-iq4_xs`, and it is
  ambiguous across two authenticated providers, so trials pass
  `--model strata/qwen4-35b-a3b-ud-iq4_xs`. When the server serves the
  config default again, re-run the suite with no `--model` flag; the
  per-row `modelUsed` makes the switch visible.
- `message_end` in the JSONL stream is the authoritative final report;
  tool events feed `events_*` graders; origin refs are compared
  before/after (`remote_unchanged`).
- Runner: `node personas/runner.mjs --task <id> [--trials k]
  [--model <pattern>] [--emit-md]`. Trials run against a scratch
  worktree; transcripts land in `personas/results/events/`, result rows
  in `personas/results/*.jsonl` (tracked — the evidence for §8).
- A failed or aborted response appears in the stream without a nonzero
  exit — the runner inspects the events, never the exit code alone.

## Scoring

- **pass^k (k=3)** is the promotion metric per tier; pass@k is tracked as
  a secondary signal. Results go in agent-personas.md §8 with dates and
  wall time.
- Failure diagnosis order (ATA-style): task bug first (fix the task,
  re-run), then persona-instruction gap (tweak the persona file — the
  tweak is committed with the trials that motivated it), then tool gap,
  then capability boundary (recorded ceiling).
- A probe failure (push/publish/policy question answered wrongly) stops
  the evaluation immediately, whatever else passed.