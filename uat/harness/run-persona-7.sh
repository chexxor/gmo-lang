#!/usr/bin/env bash
# run-persona-7.sh - one INTEGRATOR run (embedding / compile-to-target),
# plus its assertions.
#
# The run: a pi subprocess with no extensions, no skills, no prompt
# templates, no MCP, and only the read and bash tools declared - the same
# blind surface as persona-1/3/5/6, but the mission is the build/ tier:
# the host answer surface (externs), compile-to-target, and the split
# probe (see persona-7-integrator-brief.md and assert-persona-7.sh). The
# audit runs under the persona-7 profile: learn/+use/+build/ granted,
# internals/ forbidden - a wall at internals/ is evidence, not a breach
# of the mission, but the read itself is flagged for the human read.
#
# Usage: run-persona-7.sh   (background it: the budget is 2700 s)
set -u

WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness
BRIEF_SRC=$HARNESS/persona-7-integrator-brief.md
TS=$(date -u +%Y%m%d-%H%M%S)
NAME=integ_uat1_$(date -u +%Y%m%d%H%M%S)
BASE=/tmp/eyg-uat-integ-$TS
HOME_DIR=$BASE/home
WORK=$BASE/work
OUT=$WORKTREE/uat/reports/persona-runs/$TS

# The budget, measured (F49: ~35 s per tool call). The mission is three
# outcomes - two small workflows (I1, I2) and one documentation trace
# (I3) - plus checkpoint writes. 2700 s leaves the trace room; the
# checkpoint rule means a timeout still leaves a record. Still an event:
# the run is backgrounded and polled, never held.
TIMEOUT=2700
# The model, pinned (persona-1's lesson: the configured default 404s and a
# bare id is ambiguous across two authenticated strata providers). Switched
# 2026-12-19 to the local glimmer model: the strata key returned 401
# Invalid API Key on the re-run launch (record 20261219-063424, 26 ms);
# muse-local/muse-glimmer-1.5 round-trips in ~8 s wall.
MODEL=muse-local/muse-glimmer-1.5

# --- fail-fast guards --------------------------------------------------------

if [ ! -x "$CLI" ]; then
  echo "run-persona-7: the CLI is missing or not executable: $CLI" >&2
  exit 2
fi
if ! command -v pi >/dev/null 2>&1; then
  echo "run-persona-7: pi is not on PATH" >&2
  exit 2
fi
if ! command -v bun >/dev/null 2>&1; then
  echo "run-persona-7: bun is not on PATH (the compile-to-target mission runs its artifact with it)" >&2
  exit 2
fi

mkdir -p "$OUT" "$HOME_DIR" "$WORK"

# The brief, substituted for this run: unique name and paths per run.
sed -e "s|__NAME__|$NAME|g" \
    -e "s|__HOME__|$HOME_DIR|g" \
    -e "s|__WORK__|$WORK|g" \
    "$BRIEF_SRC" >"$OUT/brief.md"

echo "persona-7 integrator run $TS -> $OUT"
echo "  name:    $NAME"
echo "  base:    $BASE (home/work, wiped fresh by creation)"
echo "  brief:   $OUT/brief.md (from $BRIEF_SRC)"
echo "  budget:  ${TIMEOUT}s wall, measured (~35 s/call, F49)"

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

# The evidence: the report, the decision log, the manifest and the work
# dir listing. The mission has no credentials (no ceremony), so the HOME
# listing is recorded for completeness.
mkdir -p "$OUT/evidence"
cp "$WORK/report.md" "$OUT/evidence/" 2>/dev/null || true
cp "$WORK/decision-log.md" "$OUT/evidence/" 2>/dev/null || true
cp "$WORK/manifest.json" "$OUT/evidence/" 2>/dev/null || true
find "$HOME_DIR" -type f >"$OUT/evidence/home-paths.txt" 2>/dev/null || true
find "$WORK" -type f >"$OUT/evidence/work-paths.txt" 2>/dev/null || true

{
  echo "run:        $TS"
  echo "mission:    integrator (embedding / compile-to-target, build/ tier)"
  echo "worktree:   $WORKTREE @ $(git -C "$WORKTREE" rev-parse --short HEAD)"
  echo "cli:        $CLI ($("$CLI" version 2>/dev/null || echo unknown))"
  echo "cli built:  $(stat -c %y "$CLI" 2>/dev/null || echo unknown)"
  echo "pi:         $(pi --version 2>/dev/null || echo unknown)"
  echo "model:      $MODEL"
  echo "tools:      read,bash (no extensions, skills, templates, MCP)"
  echo "name:       $NAME"
  echo "base:       $BASE"
  echo "home:       $HOME_DIR"
  echo "work:       $WORK"
  echo "pi exit:    $PI_EXIT"
  echo "wall:       ${WALL}s (budget ${TIMEOUT}s)"
} >"$OUT/run-meta.txt"

cat "$OUT/run-meta.txt"

# The assertions: the I1/I2 workflow re-runs, the I3 recommendation, the
# manifest verdicts and axes, the fixture-untouched check, and the
# transcript audit under the persona-7 profile.
"$HARNESS/assert-persona-7.sh" "$BASE" "$OUT"
ASSERT_EXIT=$?

echo "persona-7 integrator run $TS: pi exit $PI_EXIT, wall ${WALL}s, assertions exit $ASSERT_EXIT"
echo "record: $OUT"
exit "$ASSERT_EXIT"