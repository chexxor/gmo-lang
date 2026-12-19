#!/usr/bin/env bash
# run-persona-8.sh - one Trust Architect LIFECYCLE run (key rotation),
# plus its assertions.
#
# The run: a pi subprocess with no extensions, no skills, no prompt
# templates, no MCP, and only the read and bash tools declared - the same
# blind surface as persona-3, but the mission is the signing-key rotation
# lifecycle: baseline ceremony, the documented rotation attempt, the
# consumers after it, the guides-against-the-CLI trace, and the re-pin
# probe (see persona-8-rotation-brief.md and assert-persona-8.sh). The
# contract's verdict: consumers keep working, or the refusal names the
# cause. The audit runs under the DEFAULT profile (learn/+use/ granted -
# the Trust Architect's documentation, as in persona-3).
#
# The runner pre-creates NOTHING but the fresh directories: the persona
# performs the signatory recipe (TWO keys), the ceremonies and the
# rotation attempt itself. The fixture anchor must already be running
# (uat/anchor/bin/fixture_anchor.py); the runner checks it and fails fast
# when it is not.
#
# Usage: run-persona-8.sh   (background it: the budget is 2700 s)
set -u

WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness
BRIEF_SRC=$HARNESS/persona-8-rotation-brief.md
TS=$(date -u +%Y%m%d-%H%M%S)
NAME=rot_uat1_$(date -u +%Y%m%d%H%M%S)
BASE=/tmp/eyg-uat-rot-$TS
PUB_HOME=$BASE/pub
SUB_HOME=$BASE/sub
WORK=$BASE/work
OUT=$WORKTREE/uat/reports/persona-runs/$TS

# The budget, measured. Persona-3 (five adversarial families): 1113 s wall
# of 1800. The lifecycle mission is five scenarios plus a documentation
# trace and checkpoint writes; 2700 s leaves room, and the checkpoint rule
# means a timeout still leaves a record. Still an event: the run is
# backgrounded and polled, never held by a caller.
TIMEOUT=2700
# The model, pinned (persona-1's lesson: the configured default 404s and a
# bare id is ambiguous across two authenticated strata providers). Switched
# 2026-12-19 to the local glimmer model: the strata key returned 401
# Invalid API Key on the re-run launch (record 20261219-063424, 26 ms);
# muse-local/muse-glimmer-1.5 round-trips in ~8 s wall.
MODEL=muse-local/muse-glimmer-1.5

# --- fail-fast guards --------------------------------------------------------

if [ ! -x "$CLI" ]; then
  echo "run-persona-8: the CLI is missing or not executable: $CLI" >&2
  exit 2
fi
if ! command -v pi >/dev/null 2>&1; then
  echo "run-persona-8: pi is not on PATH" >&2
  exit 2
fi
ANCHOR_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 \
  http://127.0.0.1:18940/_eyg/currency 2>/dev/null || echo DOWN)
if [ "$ANCHOR_CODE" != "200" ]; then
  echo "run-persona-8: the fixture anchor is not serving (got '$ANCHOR_CODE' at /_eyg/currency);" >&2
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

echo "persona-8 rotation run $TS -> $OUT"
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

# The evidence: the report, the manifest, the decision log and the
# subscriber HOME (which holds no credentials). The publisher HOME holds
# the signatories' private keys - it is NEVER copied; only its path listing
# is recorded (P3 discipline: noted by path only). No private key printed.
mkdir -p "$OUT/evidence"
cp "$WORK/report.md" "$OUT/evidence/" 2>/dev/null || true
cp "$WORK/decision-log.md" "$OUT/evidence/" 2>/dev/null || true
cp "$WORK/manifest.json" "$OUT/evidence/" 2>/dev/null || true
cp -r "$SUB_HOME" "$OUT/evidence/sub-home" 2>/dev/null || true
find "$PUB_HOME" -type f >"$OUT/evidence/pub-home-paths.txt" 2>/dev/null || true
find "$WORK" -type f >"$OUT/evidence/work-paths.txt" 2>/dev/null || true

{
  echo "run:        $TS"
  echo "mission:    key rotation (Trust Architect lifecycle, record tier)"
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

# The assertions: lifecycle verdicts, leftover state, harness-side re-runs
# of the rotation refusal and the consumer, transcript audit. The record
# exists regardless of the exit code.
"$HARNESS/assert-persona-8.sh" "$BASE" "$OUT"
ASSERT_EXIT=$?

echo "persona-8 rotation run $TS: pi exit $PI_EXIT, wall ${WALL}s, assertions exit $ASSERT_EXIT"
echo "record: $OUT"
exit "$ASSERT_EXIT"