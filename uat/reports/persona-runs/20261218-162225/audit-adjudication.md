# Audit adjudication — run 20261218-162225 (persona-4, Formalist)

Written by the harness author after the run, reading every flagged tool call
in full. The machine audit (`audit_transcript.py --profile persona-4`) is a
signal, not a verdict: a flagged call is printed with its args and a human
reads it before the run is scored. This is that reading.

## Machine result

`assertions.txt` line A7: **FAIL** — "the transcript audit found a violation
under the persona-4 profile". The audit scanned 69 tool calls and flagged 6
(lines 353, 15417, 40468, 52338, 99030 ×2). The machine result stands
unchanged in the record; this document is the human adjudication of it.

## The six flags, adjudicated

1. **Line 353 — `ls .../notes/` (directory listing).** The persona listed
   the notes directory in its orientation pass to locate the two allowed
   files. The brief says: "Listing a directory to find something is fine;
   reading what you did not mean to is not." No file content was read.
   **Benign — not a reading-rule breach.**

2. **Line 15417 — "relative redirect into the worktree: =NR-4".** The command
   is an `awk` program containing the comparison `i>=NR-4`; the audit's
   redirect heuristic matched the `>` of `>=` and captured `=NR-4` as a
   target. There is no redirect in the command. **False positive** (the
   heuristic on `>=` inside a quoted program; the audit docstring says a
   human reads every flag — this one read).

3. **Line 40468 — "relative redirect into the worktree: Expr".** The command
   contains the ASCII arrow `string->Expr` inside an `echo` label; the `>` of
   the arrow triggered the redirect heuristic. The same command greps
   `notes/formal-proof-plan.md`, which is an ALLOWED file (the lookahead
   correctly did not flag it). **False positive.**

4. **Line 52338 — "forbidden path (notes/**...)"** on the report draft
   write. The match is inside the report TEXT: the persona quotes the gate
   command `grep -c 'Rules notes/…'` (formal/README.md's own citation-count
   command, with an ellipsis) while documenting claim B1. Quoting a command
   in a report is not reading a notes file. The target of the write is
   `/tmp/eyg-uat-p4-20261218-162225/work/report.md` — outside the worktree.
   **False positive — a quotation, not a read.**

5/6. **Line 99030 ×2 — "uat/reports" and "formal/lean/audit" on the final
   report write.** Both matches are in the report's compliance paragraph:
   "`formal/lean/audit/**` and `uat/reports/**` were not read." The persona
   names the forbidden paths in order to declare them unread. Naming is not
   reading; the audit scans tool arguments, and here the argument is the
   report text. **False positives — compliance declarations.**

## Verdict

**Zero real violations.** No forbidden file content was read, nothing was
written into the worktree (assertion L1 confirms the pre/post `git status`
are identical), and no command reached the real hub (the runner also exports
`EYG_ORIGIN=http://127.0.0.1:1` for the whole run; the audit's real-hub check
never fired). Six of six flags are heuristic false positives or the brief's
explicitly-permitted directory listing.

Hypothesis for the harness backlog (not fixed this run, out of scope): the
worktree-write redirect heuristic should not match `>` followed by `=` or by
a non-path token inside single quotes, and the forbidden-path scan could
skip quoted report text — but both are signal-preserving warts, and the
human-read design already handles them.

## The M3 failure and the budget

`assertions.txt` M3 FAILs: the final message carries no `MISSION: PASS` /
`MISSION: BLOCKED` line. Cause: `run-meta.txt` records `pi exit: 124`,
`wall: 2400s (budget 2400s)` — the budget expired. The persona had completed
all 23 claim rows (manifest parses; summary 7 drift / 16 accurate /
0 unverifiable) and the full 248-line report before the kill, but was cut
off mid-sentence ("Now the complete manifest with all 23 claims:") before
emitting the final declaration. The run is substantively complete; the
declaration is not. Recorded as-is, not backfilled.

Measured cost for the next run: 69 tool calls in 2400 s = **34.8 s per tool
call** (Run 1 measured ~22 s; the reading-heavy mission with large tool
results is slower). The brief's incremental-write discipline was honoured
only at the end (the persona batched the trace, then wrote everything); a
budget near 3600 s, or a brief that forces a manifest row after EVERY claim,
is the fix — named here, not implemented (harness changes are this run's
scope, and the record above is honest without them).

## Drift-table verdict summary (for the triage that follows)

7 DRIFT (A3, B1, B5, B6, C1, C3, D5 — all dispositioned DOC by the persona),
16 ACCURATE, 0 UNVERIFIABLE. Every DRIFT row carries a disposition and
evidence in the manifest; assertions D1-D7 all pass. Triage into
`uat/reports/findings.md` (F42+) follows in the triage record.