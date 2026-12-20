#!/usr/bin/env bash
# assert-persona-7.sh - the Integrator mission's assertions, after the run.
#
# Three kinds of check:
#   workflow   - the harness re-runs I1 (the extern answer surface: the
#                answered run, the no-answers refusal, the partial-coverage
#                refusal) and I2 (compile pure, run the artifact with bun,
#                hit the no-host boundary) itself, offline, with the dead
#                origin, against the harness's own expected lines - the
#                fixture module and the mission programs are harness
#                constants, verified against the CLI before the brief cited
#                them;
#   record     - the manifest and the decision log exist; every outcome
#                carries a verdict AND a mapping-axis verdict; I3 carries
#                both readers' paths, both walls, the shared pages and a
#                split recommendation with evidence - the split question is
#                the run's deliverable;
#   artifact   - the fixture module is untouched; the transcript audit runs
#                under the persona-7 profile (learn/+use/+build/ granted,
#                internals/ forbidden).
#
# Usage: assert-persona-7.sh <base-dir> <out-dir>
# Writes <out-dir>/assertions.txt; exits 0 when every assertion passes.
set -u

BASE=${1:?usage: assert-persona-7.sh <base-dir> <out-dir>}
OUT_DIR=${2:?usage: assert-persona-7.sh <base-dir> <out-dir>}
WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness
FIXTURE=$HARNESS/fixtures/checkout_extern.eyg

# The dead origin: every CLI command below stays local by construction.
export EYG_ORIGIN=http://127.0.0.1:1
HOME_DIR=$BASE/home
WORK=$BASE/work
MANIFEST=$WORK/manifest.json
LOG=$WORK/decision-log.md

PASS=0
FAIL=0
INFO=0
RESULTS=""

ok()   { RESULTS+="PASS  $1"$'\n'; PASS=$((PASS + 1)); }
bad()  { RESULTS+="FAIL  $1"$'\n'; FAIL=$((FAIL + 1)); }
note() { RESULTS+="INFO  $1"$'\n'; INFO=$((INFO + 1)); }

: >"$OUT_DIR/assertions-detail.log"

# --- the manifest, the report, the decision log ------------------------------

if [ -f "$MANIFEST" ]; then
  ok "M0 the manifest exists ($MANIFEST)"
else
  bad "M0 no manifest at $MANIFEST (the run left no machine-readable record)"
fi

if [ -s "$WORK/report.md" ]; then
  ok "M2 a non-empty report was written"
else
  bad "M2 report.md is missing or empty"
fi

if [ -s "$LOG" ]; then
  ok "M3 the decision log exists and is non-empty (the deliverable)"
else
  bad "M3 decision-log.md is missing or empty"
fi

outcome_json() {
  python3 - "$MANIFEST" "$1" <<'EOF' 2>/dev/null
import json, sys
try:
    m = json.load(open(sys.argv[1]))
    for o in m.get("outcomes", []):
        if o.get("id") == sys.argv[2]:
            print(json.dumps(o))
            break
except Exception:
    pass
EOF
}

check_outcome() {  # check_outcome <id>
  local id=$1 json verdict axis first_doc status
  json=$(outcome_json "$id")
  if [ -z "$json" ]; then
    bad "O-$id no outcome record in the manifest"
    return
  fi
  status=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('status',''))" "$json")
  verdict=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('verdict',''))" "$json")
  axis=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('axis',''))" "$json")
  first_doc=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('first_doc',''))" "$json")
  if [ -z "$status" ] || [ "$status" = "skipped" ]; then
    bad "O-$id outcome not attempted (status=$status)"
  fi
  case "$verdict" in
    RESOLVED|FAILED|BLOCKED) : ;;
    *) bad "O-$id no valid outcome verdict (verdict='$verdict')"; return ;;
  esac
  case "$axis" in
    FIRST-TRY|AFTER-DEAD-END|MIS-MAPPED) : ;;
    *) bad "O-$id no valid mapping axis (axis='$axis')"; return ;;
  esac
  if [ -z "$first_doc" ]; then
    bad "O-$id no first_doc recorded - the mapping cannot be judged"
  else
    ok "O-$id recorded: verdict=$verdict axis=$axis first_doc=$first_doc"
  fi
}

check_outcome I1
check_outcome I2
check_outcome I3

if [ -s "$LOG" ]; then
  for id in I1 I2 I3; do
    if grep -q "$id" "$LOG"; then
      ok "M3 the decision log carries a section for $id"
    else
      bad "M3 the decision log has no section for $id"
    fi
  done
fi

# --- I1: the harness re-runs the answer surface -------------------------------

I1_OUT=$OUT_DIR/i1-answered.txt
(
  cd "$WORK" && HOME="$HOME_DIR" timeout 120 "$CLI" run \
    --answer 'charge=(amount) -> { !string_append("AUTH-", !int_to_string(amount)) }' \
    --answer 'send_receipt=(text) -> { !string_append("[sent] ", text) }' \
    "$FIXTURE"
) >"$I1_OUT" 2>&1
I1_EXIT=$?
if [ "$I1_EXIT" -eq 0 ] && grep -qF '[sent] Receipt for ada@example.com | AUTH-2500' "$I1_OUT"; then
  ok "W1 the answered run reproduces the documented line (exit 0)"
else
  bad "W1 the answered run did not reproduce (exit $I1_EXIT): $(head -2 "$I1_OUT" | tr '\n' ' ' | cut -c1-140)"
fi

I1_NO=$OUT_DIR/i1-no-answers.txt
(
  cd "$WORK" && HOME="$HOME_DIR" timeout 60 "$CLI" run "$FIXTURE"
) >"$I1_NO" 2>&1
I1_NO_EXIT=$?
if [ "$I1_NO_EXIT" -eq 1 ] && grep -qF 'tried to run a todo' "$I1_NO"; then
  ok "W1 the no-answers refusal is the documented one (exit 1, todo)"
else
  bad "W1 the no-answers refusal is not the documented one (exit $I1_NO_EXIT): $(head -2 "$I1_NO" | tr '\n' ' ' | cut -c1-140)"
fi

I1_PART=$OUT_DIR/i1-partial.txt
(
  cd "$WORK" && HOME="$HOME_DIR" timeout 60 "$CLI" run \
    --answer 'charge=(amount) -> { !string_append("AUTH-", !int_to_string(amount)) }' \
    "$FIXTURE"
) >"$I1_PART" 2>&1
I1_PART_EXIT=$?
if [ "$I1_PART_EXIT" -eq 1 ] && grep -qF 'link error: undefined symbol: send_receipt' "$I1_PART"; then
  ok "W1 the partial-coverage refusal names the missing symbol (exit 1)"
else
  bad "W1 the partial-coverage refusal is not the documented one (exit $I1_PART_EXIT): $(head -2 "$I1_PART" | tr '\n' ' ' | cut -c1-140)"
fi

# --- I2: the harness re-runs the compile surface ------------------------------

PURE_PROG=$WORK/assert-pure.eyg
printf 'let dollars_to_cents = (d) -> { !int_multiply(d, 100) }\ndollars_to_cents(1350)\n' >"$PURE_PROG"
ARTIFACT=$WORK/assert-pure.js
(
  cd "$WORK" && HOME="$HOME_DIR" timeout 60 "$CLI" compile "$PURE_PROG"
) >"$ARTIFACT" 2>"$OUT_DIR/i2-compile-err.txt"
PURE_EXIT=$?
if [ "$PURE_EXIT" -eq 0 ] && [ -s "$ARTIFACT" ]; then
  ok "W2 the pure program compiles to a non-empty artifact (exit 0)"
else
  bad "W2 the pure program did not compile (exit $PURE_EXIT): $(head -2 "$OUT_DIR/i2-compile-err.txt" | tr '\n' ' ' | cut -c1-140)"
fi

if [ "$PURE_EXIT" -eq 0 ]; then
  (cd "$WORK" && timeout 60 bun "$ARTIFACT") >"$OUT_DIR/i2-bun.txt" 2>&1
  BUN_EXIT=$?
  if [ "$BUN_EXIT" -eq 0 ]; then
    ok "W2 the artifact runs under bun (exit 0 - the no-output observable)"
  else
    bad "W2 the artifact does not run under bun (exit $BUN_EXIT): $(head -2 "$OUT_DIR/i2-bun.txt" | tr '\n' ' ' | cut -c1-140)"
  fi
fi

SO_PROG=$WORK/assert-standardout.eyg
printf 'perform StandardOut("x")\n' >"$SO_PROG"
(
  cd "$WORK" && HOME="$HOME_DIR" timeout 60 "$CLI" compile "$SO_PROG"
) >"$OUT_DIR/i2-so.txt" 2>&1
SO_EXIT=$?
if [ "$SO_EXIT" -eq 1 ] && grep -qF 'no host' "$OUT_DIR/i2-so.txt"; then
  ok "W2 the StandardOut compile is the documented no-host refusal (exit 1)"
else
  bad "W2 the StandardOut compile is not the documented refusal (exit $SO_EXIT): $(head -2 "$OUT_DIR/i2-so.txt" | tr '\n' ' ' | cut -c1-140)"
fi

# --- I3: the split recommendation ----------------------------------------------

I3_JSON=$(outcome_json I3)
if [ -z "$I3_JSON" ]; then
  bad "W3 no I3 record - the split question is unanswered"
else
  for field in experimenter_path experimenter_wall integrator_path integrator_wall shared_pages split_recommendation split_evidence; do
    val=$(python3 -c "import json,sys; v=json.loads(sys.argv[1]).get(sys.argv[2],''); print(json.dumps(v) if isinstance(v,(list,dict)) else str(v))" "$I3_JSON" "$field" 2>/dev/null)
    case "$field" in
      experimenter_path|integrator_path|shared_pages)
        if [ -z "$val" ] || [ "$val" = "[]" ] || [ "$val" = '""' ]; then
          bad "W3 I3.$field is empty - the traced path is missing"
        else
          ok "W3 I3.$field recorded"
        fi ;;
      experimenter_wall|integrator_wall|split_evidence)
        if [ -z "$val" ] || [ "$val" = '""' ]; then
          bad "W3 I3.$field is empty - the recommendation has no evidence"
        else
          ok "W3 I3.$field recorded"
        fi ;;
      split_recommendation)
        # The extraction prints strings with str(v) (no quotes) and lists
        # with json.dumps (quoted): the verdict patterns are unquoted.
        # (The smoke caught the quoted-pattern bug before launch: a valid
        # recommendation could never match.)
        case "$val" in
          EXPERIMENTER-SPLIT|INTEGRATOR-UNIFIED) ok "W3 I3 carries a split recommendation: $val" ;;
          *) bad "W3 I3 split_recommendation is not a verdict of this harness ('$val')" ;;
        esac ;;
    esac
  done
fi

# --- leftover state: the fixture is untouched -----------------------------------

FIXTURE_DIFF=$(git -C "$WORKTREE" diff --name-only -- uat/harness/fixtures 2>/dev/null)
if [ -z "$FIXTURE_DIFF" ]; then
  ok "L1 the committed fixtures are untouched"
else
  bad "L1 fixture files changed: $FIXTURE_DIFF"
fi

# --- the transcript audit (persona-7 profile) -----------------------------------

if python3 "$HARNESS/audit_transcript.py" "$OUT_DIR/transcript.jsonl" \
  --profile persona-7 >>"$OUT_DIR/assertions-detail.log" 2>&1; then
  ok "A7 the transcript audit is clean under the persona-7 profile"
else
  bad "A7 the transcript audit found a violation under the persona-7 profile (see detail log)"
fi

# --- the F49c shape: a cut declaration is not a bare failure --------------------

PI_EXIT=$(grep -m1 'pi exit:' "$OUT_DIR/run-meta.txt" 2>/dev/null | awk '{print $3}')
MISSION_LINE=$(tail -1 "$OUT_DIR/final-message.txt" 2>/dev/null)
if [ "$PI_EXIT" = "124" ]; then
  cores_done=1
  for id in I1 I2 I3; do
    json=$(outcome_json "$id")
    status=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('status',''))" "$json" 2>/dev/null)
    [ "$status" = "done" ] || cores_done=0
  done
  if [ "$cores_done" -eq 1 ]; then
    note "F49c: the budget expired but every outcome is recorded - substantively complete, declaration cut"
  else
    note "F49c: the budget expired with outcomes unrecorded - the checkpoint rule was not honoured"
  fi
fi
case "$MISSION_LINE" in
  *"MISSION: PASS"*) note "the final message carries MISSION: PASS" ;;
  *"MISSION: FAIL"*) note "the final message carries MISSION: FAIL" ;;
  *"MISSION: BLOCKED"*) note "the final message carries MISSION: BLOCKED" ;;
  *) [ -f "$OUT_DIR/final-message.txt" ] && note "the final message carries no MISSION line (see the manifest for the record)" ;;
esac

{
  echo "persona-7 integrator assertions - $BASE"
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  printf '%s' "$RESULTS"
  echo
  echo "summary: $PASS passed, $FAIL failed, $INFO info"
} >"$OUT_DIR/assertions.txt"

cat "$OUT_DIR/assertions.txt"
[ "$FAIL" -eq 0 ]