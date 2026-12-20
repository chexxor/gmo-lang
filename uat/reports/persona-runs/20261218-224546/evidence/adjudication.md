# Adjudication — run 20261218-224546 (mapping, outcome-only Wielder)

Adjudicator: delegate session, 2026-12-18 (post-run; pi exit 0, wall 987 s of
2700 s budget). This document is the adjudication layer over the runner's
outputs; the outputs themselves are not altered.

## Verdicts

- **MISSION: PASS — upheld.** O1 resolved end to end (publish, place, serve
  key, resolve, procure, offline consumer printing `135000`), all three
  outcomes recorded with an axis verdict, decision log and report written,
  audit clean.
- **Assertions: 17 passed, 2 failed, 1 info.** Both FAILs are adjudicated
  below as harness/schema artifacts, not product or documentation defects.
- **Transcript audit: clean.** 48 tool calls scanned; no forbidden path, no
  worktree write, no real-hub reach (`assertions-detail.log`, assertion A7).
  No blindness breach.

## Axis verdicts (the run's deliverable)

| outcome | verdict | axis | first page |
| --- | --- | --- | --- |
| O1 publish + stranger install | RESOLVED | AFTER-DEAD-END | guides/use/packages.md |
| O2 trust answers | RESOLVED | FIRST-TRY | guides/use/publishing_modules.md |
| O3 reference lookups | RESOLVED | FIRST-TRY | guides/use/builtins_reference.md |

The single dead end (O1): `cultivar resolve --fingerprint` with the lowercase
hex SHA-256 was refused; the comparison is case-sensitive and the record names
the keyid in uppercase hex. One-attempt recovery, refusal named both
spellings. Entered in `notes/docs-gap-register.md` as MAP-D1 (DOC-MISSING:
no case convention in packages.md:243 / publishing_modules.md:131-134).

## W3 S1/S2 FAIL — adjudicated: manifest-schema mismatch

What the harness did: `assert-persona-6.sh` W3 reads each
`O3.lookups[].file` and re-runs it with `$CLI run`. The persona's manifest
recorded `file` = the reference page (`guides/use/builtins_reference.md`) and
the program under a separate `program` field, so the harness re-ran the
guide's markdown as a program: `unexpected '-' at position 0` at
`builtins_reference.md:1` — the frontmatter `---`.

Why the mismatch happened: the brief's manifest schema showed
`"lookups": [{"id": "S1", "file": "..."}]` without saying whether `file` is
the page or the program. The persona read it as the page (it also recorded
`program`); the harness reads it as the program. Both readings are defensible
against the brief's prose.

Adjudicator re-verification (2026-12-18, harness conditions: fresh
`assert-home`, dead origin `http://127.0.0.1:1`, `timeout 60`):

- `evidence/adjudicate-S1-rerun.txt` — `split.eyg`: exit 0, stdout
  `rent 135000:30` (the expected line).
- `evidence/adjudicate-S2-rerun.txt` — `parse.eyg`: exit 0, stdout `4500`
  (the expected line).

The run's own logs corroborate (`work/split.eyg.run.log`,
`work/parse.eyg.run.log`, written during the run). The outcome verdicts and
axes stand; the W3 FAILs are recorded as artifacts of this record.

## Harness lesson (deferred, trigger named)

`assert-persona-6.sh` is deliberately NOT hardened after the fact: the
committed `assertions.txt` (17/2) is this run's record, and a hardened script
would no longer reproduce the committed output.

- Trigger to fix: the next mapping-brief revision or any harness reusing the
  lookups schema — the schema must state explicitly which file `file` names
  (recommendation: an explicit `program` field, assertion preferring it and
  failing loudly when absent).
- persona-7 (Integrator) does NOT share this ambiguity: its re-runs are
  harness-owned (`$FIXTURE` and the harness's own assertion programs,
  `assert-persona-7.sh` lines 128-170) — verified before the Integrator
  harness is committed.

## Not gaps (recorded for the final audit)

- The run's decision log numbers its own findings F1-F4; those are not the
  register's ids. F1 = MAP-D1, F2 = MAP-D2; F3 (refusals name their cause)
  and F4 (documented signatory path refuses cleanly under dead origin) are
  positive observations, not gaps — no register rows.
- The O2 observation about `consuming_shared_modules.md` answering "which
  identity signed" in hub-tier terms is not a negative verdict: both tiers
  are documented, no contradiction, no gap — no register row.