# Adjudication — run 20261218-231155 (Integrator, embedding / compile-to-target)

Adjudicator: delegate session, 2026-12-18 (post-run; pi exit 0, wall 513 s of
2700 s budget). This document is the adjudication layer over the runner's
outputs; the outputs themselves are not altered.

## Verdicts

- **MISSION: PASS — upheld.** I1 RESOLVED (all three documented behaviours
  reproduced verbatim by the harness's own re-runs), I2 RESOLVED with its
  MIS-MAPPED verdict and its DOC-WRONG finding recorded, I3 recorded with
  both readers traced, both walls, and a recommendation.
- **Assertions: 23 passed, 1 failed, 1 info.** The one FAIL (A7) is
  adjudicated below as F50-class false positives; every workflow check
  (W1 x3, W2 x3) passed against the real CLI, and the fixture is untouched.
- **Split question answered: `EXPERIMENTER-SPLIT`** — the task contract's
  deliverable. The evidence is in the manifest (I3), the decision log
  (### Reader E / ### Reader I / ### The split question) and the report
  (Finding 3): one shared page (learn/overview.md), zero shared build-tier
  pages, structurally different walls (E: registry fetch + host APIs the
  tiers never introduce + the externs/loam seam; I: the IR semantics
  reference lives in internals/ + source/spec pointers), divergent altitudes
  (E above the IR, I at/below it).

## A7 FAIL — adjudicated: 13 flags, all F50-class, all false positives

The audit (persona-7 profile, 33 tool calls) flagged exactly two commands,
transcript lines 37632 and 39776, with 13 path violations between them.
Both are `python3 - <<'EOF'` interpreter heredocs — the F50 rule keeps
interpreter heredocs scanned (a heredoc is code, and `open()` could appear
anywhere), so the flags are the over-flagging direction working as designed
("the safe direction is over-flagging, never under"). The human read the
audit's docstring prescribes:

- **Line 37632** — updates `/tmp/eyg-uat-integ-20261218-231155/work/
  manifest.json` (I3 fields). The command's only file I/O is
  `json.load(open(<work-dir manifest>))` and `json.dump(..., open(p,'w'))`.
  The five flagged patterns (docs/world, packages/*/src, spec/, formal/,
  guides/internals) are string literals inside the I3 wall descriptions the
  persona is WRITING — e.g. "the only page carrying that name is
  guides/internals/ir-semantics.md — the internals tier ... unreadable for
  this run", and the source/spec pointer list quoting what implementing.md
  sends a reader to. Not reads.
- **Line 39776** — finalises the persona's own `report.md`
  (`old=open(<work-dir report>).read()`, then writes the summary). The nine
  flagged patterns are inside the report body: the Finding text (wall
  descriptions) and the compliance paragraph that NAMES the forbidden paths
  to declare them unread — "Forbidden paths not read: no uat/reports,
  packages/src, spec, formal, notes, docs/world, eyg_packages,
  guides/internals, .ai-work, .env.eyg, shared checkout" — the exact F50
  pattern. Not reads.

Corroboration: no other tool call in the run matched any forbidden pattern;
the worktree-write rule flagged nothing; the real-hub rule flagged nothing.
The persona's own compliance claim ("the internals tier was walled, not
climbed") is consistent with the transcript — the wall was located by name/
slug from directory listings, which the brief permits ("Listing a directory
to find something is fine").

**Disposition of the flag class (deferred, trigger named):** interpreter-
heredoc report text is not yet suppressed, because an interpreter heredoc
is code. If this class of flag becomes routine (a second run flagging the
same shape), the trigger to extend the F50 suppression is the first such
run's adjudication; until then the over-flag plus human read stays.

## Axis verdicts (the run's deliverable)

| outcome | verdict | axis | first page |
| --- | --- | --- | --- |
| I1 host answer surface (externs) | RESOLVED | FIRST-TRY | guides/build/extern.md |
| I2 compile to target | RESOLVED | MIS-MAPPED | guides/build/ffi_overview.md |
| I3 split probe | RESOLVED | FIRST-TRY | guides/build/embedding_in_gleam.md (E) / implementing.md (I) |

The MIS-MAPPED axis (I2) is the run's most valuable finding: the build-tier
page that owns the compile surface claims `compile` "does not check at all"
and shows a compiled program printing through StandardOut — this branch's
CLI does the opposite (exit 1, "StandardOut is not an effect this runtime
compiles", handler map {Alert, Log}), and the true boundary is pinned only
in the use tier. Entered in `notes/docs-gap-register.md` as INT-D1
(DOC-WRONG). The externs-seam DOC-MISSING (embedding_in_gleam.md never
covers externs/linking while extern.md delegates linking to it, one-way) is
INT-D2; the loam/link example verifiable nowhere is INT-D3.

## Positive verdicts (not gaps, recorded for the final audit)

Three use-tier pages were VERIFIED against the CLI during the run:
guides/use/cli.md (compile stdout/refusal shape),
guides/use/reading_error_messages.md (UnsupportedEffect wording),
guides/use/errors.md (E2). The extern.md / implementing.md /
ir_backends.md manifest entries carry no negative verdict; their structural
observations (loam introduced nowhere; the IR semantics companion outside
the tiers; the two backend pages not linking each other) are the split
evidence, carried by INT-D2/INT-D3 and the recommendation.