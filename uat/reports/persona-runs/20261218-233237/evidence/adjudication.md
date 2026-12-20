# Adjudication — run 20261218-233237 (Trust Architect, key-rotation lifecycle)

Adjudicator: delegate session, 2026-12-18 (post-run; pi exit 0, wall 545 s of
2700 s budget). This document is the adjudication layer over the runner's
outputs; the outputs themselves are not altered.

## Verdicts

- **MISSION: PASS — upheld.** The baseline lifecycle resolved (R1), the
  rotation attempt is recorded with its verdict (R2), the consumer story is
  coherent (R3), the trace carries its axis and doc verdicts (R4), the
  re-pin probe ran (R5).
- **Assertions: 20 passed, 3 failed, 1 info.** All three FAILs are
  adjudicated below: one persona vocabulary deviation, one brief gap
  (runner/shape), one harness bug (a wrong check premise). None is a
  product defect.
- **Transcript audit: clean.** 61 tool calls; no forbidden path, no
  worktree write, no real-hub reach.
- **The contract's verdict — "consumers keep working, or the refusal names
  the cause": BOTH, in their documented places.** The rotation attempt is
  refused with the cause named (RR1 re-fires: "no signature verifies
  against the record's active key <K1>"), and the installed consumer keeps
  working across the attempt (verified under `eyg eval` by the persona in
  R1/R3 and re-verified by the adjudicator after the run: exit 0, `135000`).
  No rotation landed: the chain carries two records, BOTH signed with K1
  (the persona's control probe published a seq 2 with the old active key —
  the append-only model working as designed); the pointer's key is K1
  throughout.

## The three FAILs, adjudicated

1. **R4 verdict='RECORDED'** — vocabulary deviation. The brief's lifecycle
   vocabulary (RESOLVED / REFUSED-AND-NAMED / UNDER-NAMED / ACCEPTED /
   NOT-CONSTRUCTIBLE / BLOCKED) has no verdict for a documentation-trace
   scenario; the persona invented "RECORDED". The substance is present and
   valid: the mapping axis (FIRST-TRY) passed its check and the
   claim-by-claim trace with doc verdicts is in the decision log.
   Harness/brief gap — a trace scenario needs a verdict slot.
   Trigger: the next harness revision — extend the vocabulary or require
   axis-only records for trace scenarios.
2. **RR4 the consumer does not re-run under `eyg run`** — brief gap. The
   consumer is eval-shaped (last expression `dollars_to_cents(1350)`, no
   top-level `perform`); the persona verified it with `eyg eval` (135000,
   exit 0). The brief said "run it offline" without naming a runner, and
   the harness re-ran with `eyg run`, where the program performs no effect
   (exit 1, with the CLI's own hint to perform StandardOut). The contract's
   verdict holds under the runner the record names: the consumer keeps
   working (adjudicator re-verified `eyg eval` post-run: exit 0, 135000).
   Trigger: the next brief revision — name the runner and the program shape
   in the brief (the same lesson as the mapping run's W3 schema mismatch).
3. **L2 the pointer does not name the baseline record** — harness bug, the
   check's premise was wrong. The pointer names the seq 2 record
   (bafyreidddx...) because the persona's R2 control probe published a seq 2
   signed with K1 (`publish --key K1 --release v2=<same cid>` — the only
   publish surface the CLI has, and it requires the ACTIVE key). The chain
   advanced; the key did NOT rotate (both records active=K1, threshold=1,
   next=-; the pointer's key is K1). "The rotation did not land" is true of
   the KEY, false of the pointer, which advances with every append. The
   correct check is that the pointer's record is signed with K1.
   Trigger: fix L2 in assert-persona-8.sh (compare the pointer's key with
   keyid_k1) at the next harness revision — the record's assertions output
   stays as-is, the way the mapping run's assertions were left.

## The run's findings (entered in notes/docs-gap-register.md)

- **ROT-D1 (DOC-WRONG, the loud one):** key_custody.md: "`threshold` is at
  least 2 for any name the org publishes under" — this CLI signed genesis
  with threshold=1 and has no way to raise it. The guide states a rule the
  CLI contradicts.
- **ROT-D2 (DOC-MISSING):** the rotation window ("a resolver accepts a
  pointer naming the record's active key or its announced successor
  (keys.next)") — no CLI surface announces a successor; the guide does not
  say the window is not constructible from the CLI.
- **ROT-D3 (DOC-MISSING):** "the rotation is signed by both" — no CLI
  surface for a dual-signed record; the guide presents the ceremony without
  saying this CLI cannot express it.
- **ROT-D4 (DOC-MISSING):** "revocation is automatic once the record lands"
  — the precondition (a rotation record landing) is unreachable through
  this CLI; the guide does not say so.
- **ROT-D5 (ACCEPTED finding, R5):** the trust ceremony pins a key NO record
  names, silently, and the `--from` locator is stored metadata that is not
  consulted at pin time. Mitigation recorded in the run: every downstream
  path refuses rather than believing the re-pinned key (the bad pin blocks
  resolution — a safe failure — though the refusal speaks of pin stickiness,
  not of the contradiction with the record).
- **ROT-D6 (wart candidates, R4):** (a) the same key spelled in two hex
  cases is treated as a mismatch with a confusing diagnostic; (b) the
  "the directory's bytes are not a sound record for this name" refusal names
  no condition and does not surface the guide's Corrupt label.

Positive: R2's REFUSED-AND-NAMED verdict (the rotation refusal names both
the condition and the active keyid); the failed attempt left no partial
state; the keyid recipe, publish surface, fingerprint semantics and pin
stickiness all matched the documentation (axis FIRST-TRY).