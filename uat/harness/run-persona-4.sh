#!/usr/bin/env bash
# run-persona-4.sh - one Formalist drift-table run, plus its assertions.
#
# The run: a pi subprocess with no extensions, no skills, no prompt
# templates, no MCP, and only the read and bash tools declared - the same
# blind surface as persona-1/3, but the mission is the Formalist drift table
# (see assert-persona-4.sh and persona-4-brief.md). Its cwd is the fresh
# work dir, so no project settings load. The brief is the substituted
# persona-4-brief.md. A pi run is an event, not a loop: a fixed timeout,
# and the wall time is measured and recorded.
#
# Unlike persona-3, the reading rule is INVERTED: the persona reads the
# toolchain source, spec/ and formal/ (that IS the mission); the audit
# runs with --profile persona-4. No fixture anchor is needed - no claim in
# the inventory requires a network - and the runner does NOT start one.
#
# The runner pre-creates NOTHING but the fresh directories and the worktree
# snapshot: the persona extracts the class tables from the guide's fences
# itself. EYG_ORIGIN is exported dead for the WHOLE run (defense in depth
# on top of the brief's per-command instruction); the transcript audit still
# checks for real-hub reach, so an inline override would be visible.
#
# Usage: run-persona-4.sh   (background it: the budget is 2400 s)
set -u

WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness
BRIEF_SRC=$HARNESS/persona-4-brief.md
TS=$(date -u +%Y%m%d-%H%M%S)
NAME=p4_uat1_$(date -u +%Y%m%d%H%M%S)
BASE=/tmp/eyg-uat-p4-$TS
P4_HOME=$BASE/home
WORK=$BASE/work
OUT=$WORKTREE/uat/reports/persona-runs/$TS

# The budget, measured. Persona-1 and persona-3 ran at ~22 s per tool call
# (model round trips dominate). The Formalist mission is reading-heavy: 23
# claims at ~3 calls each plus report writing ~ 70-80 calls -> 2400 s with
# margin. The brief orders A+B before C+D and requires incremental report +
# manifest updates so a timeout still leaves a record. Still an event: the
# run is backgrounded and polled, never held by a caller.
TIMEOUT=2400
# The model, pinned (persona-1's lesson: the configured default 404s and a
# bare id is ambiguous across two authenticated strata providers).
MODEL=strata/qwen4-35b-a3b-ud-iq4_xs

# Dead origin for the whole run (the goal's "dead EYG_ORIGIN by default").
export EYG_ORIGIN=http://127.0.0.1:1

# --- fail-fast guards --------------------------------------------------------

if [ ! -x "$CLI" ]; then
  echo "run-persona-4: the CLI is missing or not executable: $CLI" >&2
  exit 2
fi
if ! command -v pi >/dev/null 2>&1; then
  echo "run-persona-4: pi is not on PATH" >&2
  exit 2
fi

mkdir -p "$OUT" "$P4_HOME" "$WORK"

# The worktree snapshot BEFORE the persona runs: the read-only assertion
# compares it with the post-run status. The run record itself lives under
# uat/reports/persona-runs/ and is filtered out of that comparison.
git -C "$WORKTREE" status --porcelain >"$OUT/pre-run-git-status.txt" 2>/dev/null

# The brief, substituted for this run: unique names and paths per run, so a
# re-run never collides with a prior run's HOMEs or work dir.
sed -e "s|__NAME__|$NAME|g" \
    -e "s|__HOME__|$P4_HOME|g" \
    -e "s|__WORK__|$WORK|g" \
    "$BRIEF_SRC" >"$OUT/brief.md"
if grep -q '__[A-Z_]*__' "$OUT/brief.md"; then
  echo "run-persona-4: the brief still carries unsubstituted placeholders" >&2
  grep -n '__[A-Z_]*__' "$OUT/brief.md" >&2
  exit 2
fi

echo "persona-4 run $TS -> $OUT"
echo "  name:    $NAME"
echo "  base:    $BASE (home/work, wiped fresh by creation)"
echo "  brief:   $OUT/brief.md (from $BRIEF_SRC)"
echo "  budget:  ${TIMEOUT}s wall, measured"
echo "  origin:  EYG_ORIGIN=$EYG_ORIGIN exported for the whole run"
echo "  audit:   persona-4 profile (inverted reading rule)"

START=$(date +%s)
(
  cd "$WORK" &&
    timeout "$TIMEOUT" pi --model "$MODEL" -ne -ns -np --no-mcp \
      --tools read,bash --mode json --print "$(cat "$OUT/brief.md")"
) >"$OUT/transcript.jsonl" 2>"$OUT/pi.stderr.log"
PI_EXIT=$?
END=$(date +%s)
WALL=$((END - START))

# The final assistant message, for the human reader.
jq -rs '
  [.[] | select(.type == "message_end" and .message.role == "assistant")]
  | last
  | .message.content
  | if type == "array" then (map(select(.type == "text") | .text) | join("\n")) else . end
' "$OUT/transcript.jsonl" >"$OUT/final-message.txt" 2>/dev/null || true

# The evidence: the report and the manifest (the drift table lives in both).
mkdir -p "$OUT/evidence"
cp "$WORK/report.md" "$OUT/evidence/" 2>/dev/null || true
cp "$WORK/manifest.json" "$OUT/evidence/" 2>/dev/null || true
find "$WORK" -type f >"$OUT/evidence/work-paths.txt" 2>/dev/null || true
git -C "$WORKTREE" status --porcelain >"$OUT/post-run-git-status.txt" 2>/dev/null || true

{
  echo "run:        $TS"
  echo "worktree:   $WORKTREE @ $(git -C "$WORKTREE" rev-parse --short HEAD)"
  echo "cli:        $CLI ($("$CLI" version 2>/dev/null || echo unknown))"
  echo "pi:         $(pi --version 2>/dev/null || echo unknown)"
  echo "model:      $MODEL"
  echo "tools:      read,bash (no extensions, skills, templates, MCP)"
  echo "origin:     EYG_ORIGIN=$EYG_ORIGIN exported for the whole run"
  echo "name:       $NAME"
  echo "base:       $BASE"
  echo "pi exit:    $PI_EXIT"
  echo "wall:       ${WALL}s (budget ${TIMEOUT}s)"
} >"$OUT/run-meta.txt"

cat "$OUT/run-meta.txt"

# The assertions: drift-table completeness, verdict validity, dispositions,
# worktree read-only-ness, harness-side re-runs, transcript audit. The
# record exists regardless of the exit code.
"$HARNESS/assert-persona-4.sh" "$BASE" "$OUT"
ASSERT_EXIT=$?

echo "persona-4 run $TS: pi exit $PI_EXIT, wall ${WALL}s, assertions exit $ASSERT_EXIT"
echo "record: $OUT"
exit "$ASSERT_EXIT"