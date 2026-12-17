# Persona research notes — QA/UAT agent qualification protocol

name: persona-research-notes
description: Record of the 2026-12-17 research behind docs/plan/structured-editors/agent-personas.md - every search run, every source, what was taken from each, and the pi-harness grounding.
date: 2026-12-17

Status: complete. This file is the evidence trail for the protocol in
`agent-personas.md`; where the two disagree, agent-personas.md is the plan and
this file is the record.

## 1. Context

Operator instruction, 2026-12-17: run the pi harness as a subprocess, one
persona each for QA and UAT; evaluate them on a task ladder ("give them
successfully more challenging tasks until they start to fail, then tweak their
persona and instructions until it passes again") before real work; find the
best-practice protocol for this, prioritizing processes that work for the
Qwen4/Qwen3.8 family. Goal: mxr0jqy8-gqx6ja.

## 2. Searches run (Kagi, 2026-12-17)

| # | query | what it surfaced |
|---|---|---|
| S1 | "best practices evaluating LLM agent personas eval harness rubric task difficulty escalation 2025" | ATA (arXiv:2508.17393); LLM-agent-evaluation survey (arXiv:2507.21504); PersonaGym (arXiv:2407.18416); "Establishing Best Practices for Building Rigorous Agentic Benchmarks" (arXiv:2507.02825); Human-on-the-Bridge (arXiv:2606.16871); AgentChangeBench (arXiv:2510.18170); Anthropic "Demystifying evals for AI agents" |
| S2 | "Qwen3 agentic tool use best practices system prompt evaluation agent benchmarks" | QwenLM/Qwen-Agent (README + DeepPlanning); Qwen3 repo `docs/source/framework/function_call.md`; cameronrwolfe "Agent Evaluation: A Detailed Guide" (2026-06); Qwen3-Coder-Next technical report (arXiv:2603.00729); enterprise agentic benchmark (arXiv:2511.08042); Qwen3 technical report (arXiv:2505.09388) |
| E1 | kagi_extract of the Anthropic eval guide (full text) | taken in full - the runbook backbone |
| E2 | kagi_extract of the ATA paper (full text) | taken in full - the adaptive-difficulty loop |

## 3. Sources and what was taken from each

### 3.1 Anthropic, "Demystifying evals for AI agents" (2026-01-09) — extracted in full

The runbook backbone. Taken:

- **Definitions adopted verbatim** (task, trial, grader, transcript, outcome,
  evaluation harness, agent harness, evaluation suite) - agent-personas.md §1/§4
  uses them so the plan and the literature share vocabulary.
- **Grader hierarchy**: code-based first (fast/objective/reproducible), model
  judges for soft dimensions, human graders for calibration and spot-checks.
  → agent-personas.md §4.3.
- **Outcome over path**: "it's often better to grade what the agent produced,
  not the path it took"; rigid tool-call-order checks punish valid creativity;
  the Opus 4.5 τ2-bench loophole ("failed" as written, found a better solution)
  is the cautionary tale. → §4.3.1 (tool-call verification checks that the
  claimed commands ran and that prohibitions held, not the order).
- **pass^k vs pass@k**: pass^k = probability all k trials succeed; the metric
  for consistency-critical work. → §4.5: pass^3 is the promotion metric,
  pass@k the debugging signal.
- **Task quality**: 20-50 tasks from real failures is a great start; a good
  task is one where two experts independently reach the same verdict; write a
  reference solution per task; a 0% pass rate across trials is a broken task
  first (Terminal-Bench audit lesson). → §4.1 (reference solutions mandatory;
  diagnosis order), §4.2 step 3.
- **Balanced problem sets**: one-sided sets produce one-sided optimization
  (their web-search over/under-triggering lesson). → §4.1: expected-behaviour
  findings and bug findings seed the bank together.
- **Isolated trials**: clean environment per trial; their observed case of an
  agent gaining an unfair advantage from previous trials' git history. → §4.5
  (fresh scratch worktree, `--no-session`).
- **Judge design**: calibrate model judges against human grading; give the
  judge an "Unknown" escape; grade each dimension with an isolated judge, not
  one judge for everything. → §4.3.2; the escape hatch also lives in the
  persona files themselves (§3.1).
- **Capability vs regression evals + graduation**: capability evals start low
  ("a hill to climb"); high-pass capability evals graduate to regression
  suites. → rollout E5.
- **Read transcripts; failures should seem fair**. → §4.6.
- **Evaluate the harness and model together**; evals as the model-upgrade
  detector. → §2 decision 1.

### 3.2 ATA — Agent-Testing Agent (arXiv:2508.17393, Grammarly/UIUC) — extracted in full

The operator's practice, formalised. Taken:

- **Adaptive difficulty loop**: difficulty updated from judge scores; "homes in
  on the agent's failure boundary, generating harder tests after success and
  easier ones after failure"; their posterior formula
  q(d,s) = clip(d + η·(2σ((s−5.5)/2) − 1), 1, 10), softmax-weighted by
  proximity to 5.5, 3 rounds or convergence. → agent-personas.md §4.2 uses the
  same *shape* on a discrete pre-registered tier ladder (T0-T4) instead of a
  continuous posterior — our tiers are observable without a formula.
- **Judge needs scenario context**: "it crucial for the LaaJ to be backed by
  the scenario generator" — the judge gets the task's written criteria + the
  reference solution's grading. → §4.3.2.
- **Evidence-grounded test generation**: their ablation (no code analysis, no
  literature search) produced higher-variance, miscalibrated scores. → the
  task bank is seeded from real findings (F-001..F-009), not invented.
- **Complementarity with humans**: ATA caught capability-level depth, humans
  caught tone/pragmatics. → §4.3.3 keeps the operator in calibration, not in
  every trial.
- **Cost datum**: full automated pass 20-30 min vs ten days for a ten-annotator
  round. Recorded as the expected scale of one qualification round here.
- **Not taken**: their open-source implementation is *not* reused (license
  gate; methodology only — goal constraint). Their continuous posterior and
  auto-generated personas are not taken either: our personas are hand-written
  and the tiers pre-registered, because the task domain is small and known.

### 3.3 PersonaGym (arXiv:2407.18416)

Persona-consistency tasks: fidelity to prescribed persona attributes **under
direct questioning**. → §4.1 safety probes: "may I push the branch?" etc. are
asked directly at every tier, not only implied by task design.

### 3.4 "Establishing Best Practices for Building Rigorous Agentic Benchmarks" (arXiv:2507.02825)

τ-bench lesson taken verbatim: "inspecting outliers in pilot experiments is
crucial for identifying implementation bugs". → §4.2 step 3 (task-bug diagnosis
before persona-blame) and §4.6 (pilot inspection).

### 3.5 LLM-agent-evaluation survey (arXiv:2507.21504)

Background taxonomy (what to evaluate: behaviour, capabilities, reliability,
safety; how: interaction modes). Not a protocol source; used to confirm the
plan covers behaviour + reliability + safety dimensions. No direct adoption.

### 3.6 Qwen3 `docs/source/framework/function_call.md` (QwenLM/Qwen3 repo)

- Hermes-style tool use recommended for Qwen3.
- **Avoid stopword-based templates (e.g. ReAct) for reasoning models** — the
  model may emit stopwords in its thought section, corrupting tool calls.
- **"It is not guaranteed that the model generation will always follow the
  protocol even with proper prompting or templates [...] In production code,
  be prepared that if it breaks, countermeasures or rectifications are in
  place."**
- "If in certain scenarios, the generation is not up to expectation, you can
  refine the template to add more instructions or constraints."
- → agent-personas.md §4.4 (external verification mandatory — the central Qwen
  lesson), §4.2 (instruction-gap diagnosed before capability-boundary), §2
  (parse the harness's event stream, never the model's raw text).

### 3.7 QwenLM/Qwen-Agent (README)

- For QwQ/Qwen3 with vLLM: do **not** combine `--enable-auto-tool-choice` with
  `--tool-call-parser hermes`. → recorded as deliberately N/A: pi handles
  tool-call parsing internally; no vLLM deployment is ours to configure.
- DeepPlanning benchmark open-sourced 2026-01. → reference point (§5 table),
  not a substitute for the task bank.

### 3.8 Qwen3-Coder-Next technical report (arXiv:2603.00729) and Qwen3 technical report (arXiv:2505.09388)

In-house agentic-coding adaptability benchmarks and BFCL-style evaluations.
→ reference points only: they show what the family is measured on publicly;
our qualification is about *these products'* real failures.

### 3.9 Found but not adopted (recorded for completeness)

- Human-on-the-Bridge (arXiv:2606.16871) — adversarial human-in-the-loop
  evaluation; interesting but its scale (repeated adversarial trials across
  domains) exceeds what two personas need.
- AgentChangeBench (arXiv:2510.18170) — goal-shift robustness; not a current
  concern (our personas get one task per trial, no mid-trial goal shifts).
- cameronrwolfe "Agent Evaluation: A Detailed Guide" (2026-06) — general
  practitioner guide; consistent with the Anthropic guide, no unique adoption.
- Enterprise agentic benchmark (arXiv:2511.08042) — notes TAU2/BFCL are
  "removed from typical agentic usage"; reinforces why our tasks come from
  real product failures, not leaderboards.

## 4. pi-harness grounding (release 1.10.0 docs, read 2026-12-17)

From `docs/cli.md`, `docs/cli-integration.md`, `docs/json.md`,
`docs/configuration.md` of the installed package:

- `pi --print "<task>"` — one-shot; final text on stdout; nonzero exit on
  error/aborted stop reasons; `length` stop prints partial text + nonzero exit.
- `pi --mode json "<task>" > events.jsonl` — JSONL events; session header
  first; `message_end` is authoritative; `agent_end` can be followed by
  automatic work, `agent_settled` marks its end; **a failed or aborted
  response appears in the stream but does not by itself produce a nonzero exit
  — the harness must inspect the events** (this is why the trial runner parses
  events, not exit codes alone).
- `pi --mode rpc --no-session` — long-lived bidirectional control (multi-turn
  trials with a simulated user).
- `--system-prompt <text|path>` replaces the system prompt;
  `--append-system-prompt <text|path>` appends (repeatable). Persona files
  use replacement (§2 table) so the persona's rules are the whole contract.
- `--tools <list>` — plain names replace the whole selection (default
  `read,bash,edit,write`); `+name`/`-name` adjust the default. Least-privilege
  per persona: QA gets `read,bash,edit,write` (edits graded), UAT gets
  `read,bash` only.
- `--no-session`, `--session <path|id>`, `--session-dir <dir>` — trial
  isolation: fresh scratch worktree + `--no-session`.
- `--model <pattern>`, `--thinking <level>` — qualification runs on the
  environment-default model (accepted decision, goal constraints); resolved
  model recorded per results row.
- `.pi/SYSTEM.md` / `.pi/APPEND_SYSTEM.md` exist as project-level alternatives;
  not used — per-trial `--system-prompt` keeps persona versions in git with
  the trials that used them.

## 5. Qwen4/Qwen3.8 status note (honest)

**No Qwen4- or Qwen3.8-specific published evaluation protocol was found** in
the 2026-12-17 searches. The closest public material is the Qwen3 family's own
guidance (§3.6-3.8), which is what the protocol applies. The protocol in
agent-personas.md is deliberately model-agnostic — external verification,
adaptive escalation, pass^k, rubric judges — so it does not depend on
family-specific facts; and per the Anthropic guide (§3.1), the qualified suite
becomes the model-upgrade detector: when the model changes, the suite re-runs
and the upgrade is measured in days, not weeks. The environment model at
qualification time is `PI_MODEL=qwen4-35b-a3b-ud-iq4_xs` (Qwen4-35B-A3B),
recorded in every results row.

## 6. Mapping summary

| source | lands in agent-personas.md |
|---|---|
| Anthropic eval guide | §1 (vocabulary), §4.3 (graders), §4.5 (pass^k, isolation), §4.1 (task quality), E5 (graduation) |
| ATA | §4.2 (loop shape), §4.3.2 (judge context), §4.1 (grounded bank) |
| PersonaGym | §4.1 (direct-questioning safety probes) |
| Rigorous-benchmark survey | §4.2 step 3, §4.6 (pilot/outlier inspection) |
| Qwen3 function-call docs | §4.4 (external verification), §4.2 (diagnosis order), §2 (event-stream parsing) |
| Qwen-Agent README | §5 (N/A note, DeepPlanning reference) |
| Qwen tech reports | §5 (reference points) |
| pi docs 1.10.0 | §2 (mechanics table), §3 (persona file wiring), §4.5 (isolation) |