#!/usr/bin/env bash
# run-persona-5.sh - one Wielder run (UAT Run 3), plus its assertions.
#
# The run: a pi subprocess with no extensions, no skills, no prompt
# templates, no MCP, and only the read and bash tools declared - the same
# blind surface as persona-1/3, but the mission is the publisher ceremony +
# reference lookup (see persona-5-brief.md and assert-persona-5.sh). Its
# cwd is the fresh work dir, so no project settings load. The brief is
# substituted for this run: unique names and paths, so a re-run never
# collides with a prior run's anchor state or HOMEs.
#
# The runner pre-creates NOTHING but the fresh directories: the persona
# performs the signatory recipe, the ceremonies and the lookups itself. The
# fixture anchor must already be running (uat/anchor/bin/fixture_anchor.py);
# the runner checks it and fails fast when it is not.
#
# The CLI must be THIS branch's build: run bin/compile before a run that
# is meant to exercise recent package changes (Run 3 exercises the F39/F40
# diagnostic fixes). run-meta.txt records the HEAD and the CLI identity.
#
# Usage: run-persona-5.sh   (background it: the budget is 2700 s)
set -u

WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness
BRIEF_SRC=$HARNESS/persona-5-brief.md
TS=$(date -u +%Y%m%d-%H%M%S)
NAME=wl_uat3_$(date -u +%Y%m%d%H%M%S)
BASE=/tmp/eyg-uat-wl-$TS
PUB_HOME=$BASE/pub
SUB_HOME=$BASE/sub
WORK=$BASE/work
OUT=$WORKTREE/uat/reports/persona-runs/$TS

# The budget, measured (F49): Run 2's formalist mission measured 34.8 s per
# tool call (69 calls in 2400 s), reading-heavy with large tool results.
# This mission is ~75 calls (18 core scenarios + 5 lookups + incremental
# report/manifest checkpoints): 2700 s ~ 77 calls at the measured cost.
# Core-before-stretch, and the brief's checkpoint rule (manifest after
# EVERY scenario and lookup) means a timeout still leaves a record. Still
# an event: the run is backgrounded and polled, never held by a caller.
TIMEOUT=2700
# The model, pinned (persona-1's lesson: the configured default 404s and a
# bare id is ambiguous across two authenticated strata providers).
MODEL=strata/qwen4-35b-a3b-ud-iq4_xs

# --- fail-fast guards --------------------------------------------------------

if [ ! -x "$CLI" ]; then
  echo "run-persona-5: the CLI is missing or not executable: $CLI" >&2
  exit 2
fi
if ! command -v pi >/dev/null 2>&1; then
  echo "run-persona-5: pi is not on PATH" >&2
  exit 2
fi
ANCHOR_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 \
  http://127.0.0.1:18940/_eyg/currency 2>/dev/null || echo DOWN)
if [ "$ANCHOR_CODE" != "200" ]; then
  echo "run-persona-5: the fixture anchor is not serving (got '$ANCHOR_CODE' at /_eyg/currency);" >&2
  echo "  start it: cd $WORKTREE && nohup python3 uat/anchor/bin/fixture_anchor.py 18940 uat/anchor/www > uat/anchor/server.log 2>&1 &" >&2
  exit 2
fi

mkdir -p "$OUT" "$PUB_HOME" "$SUB_HOME" "$WORK"

# The brief, substituted for this run: unique names and paths per run.
sed -e "s|__NAME__|$NAME|g" \
    -e "s|__PUB_HOME__|$PUB_HOME|g" \
    -e "s|__SUB_HOME__|$SUB_HOME|g" \
    -e "s|__WORK__|$WORK|g" \
    "$BRIEF_SRC" >"$OUT/brief.md"

echo "persona-5 run $TS -> $OUT"
echo "  name:    $NAME"
echo "  base:    $BASE (pub/sub/work, wiped fresh by creation)"
echo "  brief:   $OUT/brief.md (from $BRIEF_SRC)"
echo "  budget:  ${TIMEOUT}s wall, measured (~35 s/call, F49)"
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
  echo "cli built:  $(stat -c %y "$CLI" 2>/dev/null || echo unknown)"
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

# The assertions: numeric + artifact + workflow-works, the manifest verdicts,
# the harness-side re-runs, and the transcript audit. The record exists
# regardless of the exit code.
"$HARNESS/assert-persona-5.sh" "$BASE" "$OUT"
ASSERT_EXIT=$?

echo "persona-5 run $TS: pi exit $PI_EXIT, wall ${WALL}s, assertions exit $ASSERT_EXIT"
echo "record: $OUT"
exit "$ASSERT_EXIT"