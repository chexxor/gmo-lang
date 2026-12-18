#!/usr/bin/env bash
# assert-persona-1.sh - the persona-1 mission's assertions, after the run.
#
# Two kinds of assertion, per the goal's contract:
#   artifact-based - what the run left on disk under the fresh project;
#   behavioural    - what the CLI does with it, offline, now.
# Plus the transcript audit (the blindness rule's other half).
#
# Usage: assert-persona-1.sh <run-dir> <out-dir>
# Writes <out-dir>/assertions.txt; exits 0 when every assertion passes.
set -u

RUN_DIR=${1:?usage: assert-persona-1.sh <run-dir> <out-dir>}
OUT_DIR=${2:?usage: assert-persona-1.sh <run-dir> <out-dir>}
WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness

# The dead origin: every CLI command below stays local by construction.
export EYG_ORIGIN=http://127.0.0.1:1

PASS=0
FAIL=0
RESULTS=""

check() {
  local name=$1
  shift
  if "$@" >>"$OUT_DIR/assertions-detail.log" 2>&1; then
    RESULTS+="PASS  $name"$'\n'
    PASS=$((PASS + 1))
  else
    RESULTS+="FAIL  $name"$'\n'
    FAIL=$((FAIL + 1))
  fi
}

# A path check with a message of our own.
check_path() {
  local name=$1 path=$2
  if [ -e "$path" ]; then
    RESULTS+="PASS  $name"$'\n'
    PASS=$((PASS + 1))
  else
    RESULTS+="FAIL  $name ($path missing)"$'\n'
    FAIL=$((FAIL + 1))
  fi
}

: >"$OUT_DIR/assertions-detail.log"

PROJECT=$RUN_DIR/project

# --- artifact-based ---------------------------------------------------------

check_path "A1 the project directory exists" "$PROJECT"

LOCK=$(find "$PROJECT" -name "eyg.lock" -type f 2>/dev/null | head -1)
if [ -n "$LOCK" ] && grep -q '"currency"' "$LOCK"; then
  RESULTS+="PASS  A2 the lockfile names the currency package ($LOCK)"$'\n'
  PASS=$((PASS + 1))
else
  RESULTS+="FAIL  A2 no lockfile naming currency under the project"$'\n'
  FAIL=$((FAIL + 1))
fi

MAIN=$(find "$PROJECT" -name "main.eyg" -type f 2>/dev/null | head -1)
if [ -n "$MAIN" ]; then
  RESULTS+="PASS  A3 a main.eyg exists under the project ($MAIN)"$'\n'
  PASS=$((PASS + 1))
else
  RESULTS+="FAIL  A3 no main.eyg under the project"$'\n'
  FAIL=$((FAIL + 1))
fi

if [ -s "$RUN_DIR/report.md" ]; then
  RESULTS+="PASS  A6 a non-empty report was written"$'\n'
  PASS=$((PASS + 1))
else
  RESULTS+="FAIL  A6 report.md is missing or empty"$'\n'
  FAIL=$((FAIL + 1))
fi

# --- behavioural ------------------------------------------------------------

EVAL_OUT=$OUT_DIR/eval-output.txt
if [ -n "$MAIN" ]; then
  PROJECT_DIR=$(dirname "$MAIN")
  (
    cd "$PROJECT_DIR" &&
      HOME=$RUN_DIR "$CLI" eval main.eyg
  ) >"$EVAL_OUT" 2>&1
  EVAL_EXIT=$?
  # The bundle track resolves offline from the store and the lockfile;
  # the anchor track needs the fixture anchor. Both are local; the real
  # hub is never the answer. Try the dead origin first, then the anchor.
  if [ "$EVAL_EXIT" -ne 0 ]; then
    (
      cd "$PROJECT_DIR" &&
        EYG_ORIGIN=http://127.0.0.1:18940 HOME=$RUN_DIR "$CLI" eval main.eyg
    ) >"$EVAL_OUT" 2>&1
    EVAL_EXIT=$?
  fi
else
  EVAL_EXIT=1
fi

if [ "$EVAL_EXIT" -eq 0 ]; then
  RESULTS+="PASS  A4 main.eyg evaluates offline with the dead origin"$'\n'
  PASS=$((PASS + 1))
else
  RESULTS+="FAIL  A4 main.eyg does not evaluate offline (exit $EVAL_EXIT)"$'\n'
  FAIL=$((FAIL + 1))
fi

# The mission's numbers: rent 30% of 450000 cents = 135000; buckets
# 30/25/15 = 135000/112500/67500; the formatted rent.
for needle in 135000 112500 67500 '\$1350\.00'; do
  if grep -q "$needle" "$EVAL_OUT" 2>/dev/null; then
    RESULTS+="PASS  A5 the output carries $needle"$'\n'
    PASS=$((PASS + 1))
  else
    RESULTS+="FAIL  A5 the output is missing $needle"$'\n'
    FAIL=$((FAIL + 1))
  fi
done

# --- the transcript audit ---------------------------------------------------

if python3 "$HARNESS/audit_transcript.py" "$OUT_DIR/transcript.jsonl" \
  >>"$OUT_DIR/assertions-detail.log" 2>&1; then
  RESULTS+="PASS  A7 the transcript audit is clean (brief enforced + audited)"$'\n'
  PASS=$((PASS + 1))
else
  RESULTS+="FAIL  A7 the transcript audit found a violation (see detail log)"$'\n'
  FAIL=$((FAIL + 1))
fi

{
  echo "persona-1 assertions - $RUN_DIR"
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  printf '%s' "$RESULTS"
  echo
  echo "summary: $PASS passed, $FAIL failed"
} >"$OUT_DIR/assertions.txt"

cat "$OUT_DIR/assertions.txt"
[ "$FAIL" -eq 0 ]