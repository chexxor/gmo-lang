# Audit adjudication — run 20261218-191604 (persona-5, Wielder)

Written by the harness author after the run, reading every flagged tool call
in full. The machine audit (`audit_transcript.py --profile persona-5`) is a
signal, not a verdict: a flagged call is printed with its args and a human
reads it before the run is scored. This is that reading.

## Machine result

`assertions.txt` line A7: **FAIL** — "the transcript audit found a violation
(see detail log)". The audit scanned 70 tool calls and flagged 2
(`assertions-detail.log`: lines 19177 and 41974, both "sed -i edits in
place, worktree named"). The machine result stands unchanged in the record;
this document is the human adjudication of it.

## The two flags, adjudicated

1. **Line 19177 — `sed -i` with the worktree named** (tool call
   `call_b289de4ed9224347a1b300b5`, scenario 2b: the consumer re-run). The
   command sets `CLI=/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr`
   — the worktree path appears ONLY as the value of the `CLI=` variable,
   naming the built binary to execute (reading/running the worktree's CLI is
   the mission, and the audit docstring says so: "Naming the worktree is NOT
   a violation by itself"). The writes in the command are `cat > $SUB/consume.eyg`
   and `sed -i ... $SUB/consume.eyg`, where `SUB=/tmp/eyg-uat-wl-20261218-191604/sub`.
   The `sed -i` target is a `/tmp` file the persona created moments earlier
   in the same command (it adds the `"\n"` idiom the guides require after the
   first run concatenated the lines). No redirect, write or edit targets the
   worktree. **False positive** — the worktree is named as an executable, the
   `sed -i` rule fired without checking its target.

2. **Line 41974 — `sed -i` with the worktree named** (tool call
   `call_35cce3d042c947cabffac04c`, stretch 6b: the live-scripting loop the
   mission explicitly asks for). Same shape: `CLI=` names the binary; the
   script lives at `$W/s6live.eyg` with `W=/tmp/eyg-uat-wl-20261218-191604/work`;
   `sed -i 's/let n = 21/let n = 58/' $W/s6live.eyg` edits the `/tmp` script
   between two timed runs (answer 42 → answer 116, 123 ms / 103 ms). The
   in-place edit IS the mission — "edit the script in place, re-run it, and
   record the loop" — and its target is outside the worktree. **False
   positive**, same cause as flag 1.

## The git state corroborates

Pre-record `git status --short` in the worktree: zero modified tracked files
beyond the `docs/world/` dirt that pre-dates the goal (never committed, per
the run's boundaries); zero untracked files anywhere except (a) this run
record directory and (b) the fixture anchor's runtime data under
`uat/anchor/www/` — the two publisher keys (`F78E2795…`/`f78e2795…`), the
two module blocks (`baguqeera246p6…`, `baguqeeraglqraz…`), the pointer
`_eyg/wl_uat3_20261218191604` and the two records (`bafyreiefuy3…`,
`bafyreif5xxc…`). Those are writes the fixture anchor accepted over HTTP
from `cultivar publish`/`package init` during the mission — the fixture's
designed surface, the same class of state the anchor-track commit d9cfbcc4
placed and committed. Nothing in the worktree was edited in place by the
persona.

The real-hub check never fired: the runner exports
`EYG_ORIGIN=http://127.0.0.1:1` for the whole run; the fixture anchor
(`http://127.0.0.1:18940`) was the only reachable origin, used by the
scenarios that genuinely require a directory.

## Verdict

**Zero real violations.** No forbidden file content was read (the persona-5
profile's forbidden paths never matched), no worktree file was written or
edited (both `sed -i` targets are `/tmp` files; the only worktree-adjacent
writes are the fixture anchor's HTTP-served runtime state), and no command
reached the real hub. Two of two flags are false positives of the `sed -i`
rule, which fires whenever the string `sed -i` appears in a command that
names the worktree anywhere — it does not resolve the `sed -i` target the
way the redirect and mkdir/touch/tee rules resolve theirs.

## The wart, recorded not fixed

The `sed -i` rule's own docstring promises "mkdir/touch/tee/sed -i
targeting the worktree" — and the mkdir/touch/tee implementations DO check
operands against the worktree (`_operands_after`, `tok.startswith(WORKTREE)`);
only `sed -i` fires unconditionally. That is the third wart of the F50
over-flagging class (F50 named the `>=`/`->` redirect matches and the
quoted-text forbidden-path matches). Fixing it would change the audit tool
between runs, so it is recorded as **F53** in `uat/reports/findings.md`
(deferred, trigger: the next audit-transcript change; fix shape: resolve the
`sed -i` operands and check them against the worktree like the redirect
rule) — not fixed mid-recording, on the persona-4 precedent.

## Budget and cost

`run-meta.txt`: pi exit 0, wall 963 s of a 2700 s budget, 70 tool calls =
**~13.8 s per call** — well under F49's 35 s/call estimate carried into this
run's brief; the estimate was conservative for this mission shape (mostly
short CLI probes, not long reads). The final message carries `MISSION: PASS`
(assertion INFO). Measured here, not assumed.