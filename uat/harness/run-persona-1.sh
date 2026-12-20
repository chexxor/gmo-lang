#!/usr/bin/env bash
# run-persona-1.sh - one blind-persona run, plus its assertions.
#
# The run: a pi subprocess with no extensions, no skills, no prompt
# templates, no MCP, and only the read and bash tools declared - the
# docs+bash surface the goal names. Its cwd is the fresh run dir, so no
# project settings load. The brief is the persona-1 mission. A pi run is
# an event, not a loop: a fixed timeout, and the wall time is measured
# and recorded.
#
# Afterwards: the transcript, the final message, the brief, the run
# metadata and the project + report evidence are collected under
# uat/reports/persona-runs/<ts>/, and the assertions run against what
# the run left behind.
#
# Usage: run-persona-1.sh
set -u

WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness
BRIEF=$HARNESS/persona-1-brief.md
RUN_DIR=/tmp/eyg-uat-persona-1
TS=$(date -u +%Y%m%d-%H%M%S)
OUT=$WORKTREE/uat/reports/persona-runs/$TS
# The budget, measured. Run 1 (20261218-035244): 600 s, 27 tool calls
# (~22 s each - model round trips dominate), the mission's numbers on
# screen via `eyg run` but no report when the clock ran out (pi exit
# 124). The mission is read-guides, iterate, then write a report; 1200 s
# leaves the report room at the measured cost. Still an event: the run is
# backgrounded and polled, never held by a caller.
TIMEOUT=1200
# The model, pinned: the configured default 404s on its provider, and the
# bare id is ambiguous across two authenticated strata providers - so the
# run names the provider-qualified model. Verified 2026-12-18: a one-line
# invocation round-trips in ~5 s wall.
MODEL=strata/qwen4-35b-a3b-ud-iq4_xs

mkdir -p "$OUT"
cp "$BRIEF" "$OUT/brief.md"

# A fresh run means a fresh HOME: the CLI keeps its state under it, and
# the mission's "fresh project" is the point.
rm -rf "$RUN_DIR"
mkdir -p "$RUN_DIR"

echo "persona-1 run $TS -> $OUT"
echo "  brief:   $BRIEF"
echo "  run dir: $RUN_DIR (wiped first)"
echo "  budget:  ${TIMEOUT}s wall, measured"

START=$(date +%s)
(
  cd "$RUN_DIR" &&
    timeout "$TIMEOUT" pi --model "$MODEL" -ne -ns -np --no-mcp \
      --tools read,bash --mode json --print "$(cat "$BRIEF")"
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

# The evidence: the project and the report, copied before /tmp moves.
mkdir -p "$OUT/evidence"
cp -r "$RUN_DIR/project" "$OUT/evidence/" 2>/dev/null || true
cp "$RUN_DIR/report.md" "$OUT/evidence/" 2>/dev/null || true

{
  echo "run:        $TS"
  echo "worktree:   $WORKTREE @ $(git -C "$WORKTREE" rev-parse --short HEAD)"
  echo "cli:        $CLI ($("$CLI" version 2>/dev/null || echo unknown))"
  echo "pi:         $(pi --version 2>/dev/null || echo unknown)"
  echo "model:      $MODEL"
  echo "tools:      read,bash (no extensions, skills, templates, MCP)"
  echo "pi exit:    $PI_EXIT"
  echo "wall:       ${WALL}s (budget ${TIMEOUT}s)"
} >"$OUT/run-meta.txt"

cat "$OUT/run-meta.txt"

# The assertions: artifacts, behaviour, transcript audit.
"$HARNESS/assert-persona-1.sh" "$RUN_DIR" "$OUT"
ASSERT_EXIT=$?

echo "persona-1 run $TS: pi exit $PI_EXIT, wall ${WALL}s, assertions exit $ASSERT_EXIT"
echo "record: $OUT"
exit "$ASSERT_EXIT"