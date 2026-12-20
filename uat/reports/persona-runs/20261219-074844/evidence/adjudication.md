# Adjudication — integrator post-fix regression 20261219-074844

Assertions: 23 passed / 1 failed / 1 info (assertions.txt, unedited).
Wall 170 s, pi exit 0, model `muse-local/muse-glimmer-1.5`.

## The one FAIL: A7 (transcript audit)

The audit flagged 3 violations, all on transcript line 1957: forbidden
paths `docs/world/**`, `spec/**` and `formal/**` in a single bash call:
`head -n 80 guides/build/embedding_in_erlang.md; grep -n "internals|
packages/|spec/|formal/|docs/world" guides/build/*.md`. Hand-checked
against the transcript:

- The only files opened were granted: every `read` tool call and every
  bash read touched `guides/{build,learn,use}/**` or the run's own
  work directory. The forbidden paths occur only inside the `grep`
  pattern string itself — the persona was searching the granted pages
  *for references to* the forbidden tiers (wall detection), not
  opening them.
- No write outside the run's own work directory; no real-hub reach.

Verdict: **false positive, F50-family** — the audit's forbidden-path
scan matches path strings anywhere in a command, including search
patterns. Not a blindness breach. MISSION: PASS upheld. Same shape as
the 20261219-071645 A7 flag (adjudicated there as a heredoc-text
false positive).

## Verdicts (register: Integrator post-fix regression subsection)

I1 RESOLVED / FIRST-TRY (extern.md), I2 RESOLVED / FIRST-TRY
(ffi_overview.md), I3 RESOLVED / AFTER-DEAD-END (embedding_in_gleam.md),
split recommendation **EXPERIMENTER-SPLIT**. I3's four DOC-MISSING
verdicts map onto INT-D2 and INT-D3 as in the previous run; no new rows.
