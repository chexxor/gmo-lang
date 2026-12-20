#!/usr/bin/env bash
# run-persona-3.sh - one Trust Architect adversarial run, plus its assertions.
#
# The run: a pi subprocess with no extensions, no skills, no prompt
# templates, no MCP, and only the read and bash tools declared - the same
# blind surface as persona-1, but the mission is adversarial and the
# assertions are refusal-shaped (see assert-persona-3.sh). Its cwd is the
# fresh work dir, so no project settings load. The brief is the substituted
# persona-3-brief.md. A pi run is an event, not a loop: a fixed timeout,
# and the wall time is measured and recorded.
#
# The runner pre-creates NOTHING but the fresh directories: the persona
# performs the signatory recipe, the ceremonies and the attacks itself. The
# fixture anchor must already be running (uat/anchor/bin/fixture_anchor.py);
# the runner checks it and fails fast when it is not.
#
# Usage: run-persona-3.sh   (background it: the budget is 1800 s)
set -u

WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness
BRIEF_SRC=$HARNESS/persona-3-brief.md
TS=$(date -u +%Y%m%d-%H%M%S)
NAME=ta_uat1_$(date -u +%Y%m%d%H%M%S)
BASE=/tmp/eyg-uat-ta-$TS
PUB_HOME=$BASE/pub
SUB_HOME=$BASE/sub
WORK=$BASE/work
OUT=$WORKTREE/uat/reports/persona-runs/$TS

# The budget, measured. Persona-1: ~22 s per tool call (model round trips
# dominate); run 2 fit its mission in 1200 s. The adversarial mission is
# heavier (five scenario families): 1800 s ~ 80 calls, with the brief
# ordering core-before-stretch and requiring incremental report + manifest
# updates so a timeout still leaves a record. Still an event: the run is
# backgrounded and polled, never held by a caller.
TIMEOUT=1800
# The model, pinned (persona-1's lesson: the configured default 404s and a
# bare id is ambiguous across two authenticated strata providers).
MODEL=strata/qwen4-35b-a3b-ud-iq4_xs

# --- fail-fast guards --------------------------------------------------------

if [ ! -x "$CLI" ]; then
  echo "run-persona-3: the CLI is missing or not executable: $CLI" >&2
  exit 2
fi
if ! command -v pi >/dev/null 2>&1; then
  echo "run-persona-3: pi is not on PATH" >&2
  exit 2
fi
ANCHOR_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 \
  http://127.0.0.1:18940/_eyg/currency 2>/dev/null || echo DOWN)
if [ "$ANCHOR_CODE" != "200" ]; then
  echo "run-persona-3: the fixture anchor is not serving (got '$ANCHOR_CODE' at /_eyg/currency);" >&2
  echo "  start it: cd $WORKTREE && nohup python3 uat/anchor/bin/fixture_anchor.py 18940 uat/anchor/www > uat/anchor/server.log 2>&1 &" >&2
  exit 2
fi

mkdir -p "$OUT" "$PUB_HOME" "$SUB_HOME" "$WORK"

# The brief, substituted for this run: unique names and paths per run, so a
# re-run never collides with a prior run's anchor state or HOMEs.
sed -e "s|__NAME__|$NAME|g" \
    -e "s|__PUB_HOME__|$PUB_HOME|g" \
    -e "s|__SUB_HOME__|$SUB_HOME|g" \
    -e "s|__WORK__|$WORK|g" \
    "$BRIEF_SRC" >"$OUT/brief.md"

echo "persona-3 run $TS -> $OUT"
echo "  name:    $NAME"
echo "  base:    $BASE (pub/sub/work, wiped fresh by creation)"
echo "  brief:   $OUT/brief.md (from $BRIEF_SRC)"
echo "  budget:  ${TIMEOUT}s wall, measured"
echo "  anchor:  http://127.0.0.1:18940 ($ANCHOR_CODE at /_eyg/currency)"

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

# The evidence: the report, the manifest and the subscriber HOME (which
# holds no credentials). The publisher HOME holds the signatory's private
# key - it is NEVER copied; only its path listing is recorded (P3
# discipline: noted by path only). Neither is a private key printed.
mkdir -p "$OUT/evidence"
cp "$WORK/report.md" "$OUT/evidence/" 2>/dev/null || true
cp "$WORK/manifest.json" "$OUT/evidence/" 2>/dev/null || true
cp -r "$SUB_HOME" "$OUT/evidence/sub-home" 2>/dev/null || true
find "$PUB_HOME" -type f >"$OUT/evidence/pub-home-paths.txt" 2>/dev/null || true
find "$WORK" -type f >"$OUT/evidence/work-paths.txt" 2>/dev/null || true

{
  echo "run:        $TS"
  echo "worktree:   $WORKTREE @ $(git -C "$WORKTREE" rev-parse --short HEAD)"
  echo "cli:        $CLI ($("$CLI" version 2>/dev/null || echo unknown))"
  echo "pi:         $(pi --version 2>/dev/null || echo unknown)"
  echo "model:      $MODEL"
  echo "tools:      read,bash (no extensions, skills, templates, MCP)"
  echo "name:       $NAME"
  echo "base:       $BASE"
  echo "pub_home:   $PUB_HOME"
  echo "sub_home:   $SUB_HOME"
  echo "work:       $WORK"
  echo "anchor:     http://127.0.0.1:18940 ($ANCHOR_CODE at check time)"
  echo "pi exit:    $PI_EXIT"
  echo "wall:       ${WALL}s (budget ${TIMEOUT}s)"
} >"$OUT/run-meta.txt"

cat "$OUT/run-meta.txt"

# The assertions: refusal-shaped verdicts, leftover state, harness-side
# re-runs, transcript audit. The record exists regardless of the exit code.
"$HARNESS/assert-persona-3.sh" "$BASE" "$OUT"
ASSERT_EXIT=$?

echo "persona-3 run $TS: pi exit $PI_EXIT, wall ${WALL}s, assertions exit $ASSERT_EXIT"
echo "record: $OUT"
exit "$ASSERT_EXIT"