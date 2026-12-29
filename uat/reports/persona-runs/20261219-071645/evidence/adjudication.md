# Adjudication — integrator re-run 20261219-071645

Assertions: 23 passed / 1 failed / 1 info (assertions.txt, unedited).
Wall 218 s, pi exit 0, model `muse-local/muse-glimmer-1.5`.

## The one FAIL: A7 (transcript audit)

The audit flagged 3 violations, all on transcript line 4413: forbidden
paths `packages/*/src/**`, `spec/**` and `guides/internals/**` in a
single `python3 - <<'PY'` heredoc. Hand-checked against the transcript:

- The call's only filesystem access is `open()` on the persona's own
  `/tmp/eyg-uat-integ-20261219-071645/work/manifest.json`, for a
  `json.dump` update. The forbidden paths appear only as *text* inside
  the record it writes — the dead-end and wall descriptions for I3
  (e.g. "ir_backends.md points at guides/internals/ir.md and
  languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam + spec/ — outside the build
  tier (internals is a wall for this run)").
- Every `read` tool call in the transcript (31 calls scanned, 16
  tool_execution_start entries in the audit's count) touched
  `guides/{learn,use,build}/**` or `uat/harness/fixtures/**`; the only
  bash reads were `ls`/`grep` over the same granted tiers. No call
  opened a forbidden path.

Verdict: **false positive, F50-family** — an interpreter heredoc quoting
forbidden paths as record text, the same family the F50 fixes covered for
writer heredocs (`cat`/`tee`/`echo`/`printf`); interpreter heredocs stay
scanned by design, so the heuristic over-flags here. Not a blindness
breach. MISSION: PASS upheld.

## Verdicts (register: Integrator re-run subsection)

- I1 RESOLVED / FIRST-TRY (extern.md) — no doc verdicts.
- I2 RESOLVED / FIRST-TRY (ffi_overview.md) — the INT-D1 compile-boundary
  fix holds: the persona verified the no-host refusal from the guide.
- I3 RESOLVED / AFTER-DEAD-END (embedding_in_gleam.md) — split
  recommendation EXPERIMENTER-SPLIT, as in the first run; four doc
  verdicts (see manifest) map onto INT-D2 (loam never in install list /
  externs cross-reference) and INT-D3 (IR semantics reference absent
  from build tier). The snippets-are-not-copy-paste-checkable
  DOC-WRONG is new and registered as INT-D4.
