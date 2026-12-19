#!/usr/bin/env bash
# assert-persona-8.sh - the key-rotation lifecycle assertions, after the run.
#
# Three kinds of check, in the shape of the Trust Architect's first run
# (assert-persona-3.sh), extended to the lifecycle:
#   record     - the manifest's flat fields (name, both keyids, module CID,
#                baseline record CID, release token, consumer file); every
#                scenario carries a verdict; R4 carries the mapping axis;
#   workflow   - the harness re-runs the rotation surface itself against
#                the placed record, offline: the rotation refusal (publish
#                with the NEW key), the old-key resolve (still resolves -
#                the rotation did not land), the new-key resolve (refused,
#                cause named), and the consumer (keeps working);
#   artifact   - the committed fixtures untouched; the pointer still names
#                the baseline record; the subscriber's pin still names K1;
#                the transcript audit under the default profile.
#
# The contract's verdict is checked where it lives: RR4 (the consumer
# keeps working) and RR1/RR3 (the refusal names the cause). A recorded
# ACCEPTED verdict does not fail its scenario here - a finding is a result -
# but the harness re-runs pin the ground truth independently of the record.
#
# Usage: assert-persona-8.sh <base-dir> <out-dir>
#   <base-dir> holds pub/, sub/, work/ (the run's HOMEs and work dir);
#   <out-dir>  holds transcript.jsonl and receives assertions.txt.
# Writes <out-dir>/assertions.txt; exits 0 when every assertion passes.
set -u

BASE=${1:?usage: assert-persona-8.sh <base-dir> <out-dir>}
OUT_DIR=${2:?usage: assert-persona-8.sh <base-dir> <out-dir>}
WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness
ANCHOR=http://127.0.0.1:18940

# The dead origin: every CLI command below stays local by construction.
export EYG_ORIGIN=http://127.0.0.1:1

WORK=$BASE/work
SUB_HOME=$BASE/sub
PUB_HOME=$BASE/pub
MANIFEST=$WORK/manifest.json

PASS=0
FAIL=0
INFO=0
RESULTS=""

ok()   { RESULTS+="PASS  $1"$'\n'; PASS=$((PASS + 1)); }
bad()  { RESULTS+="FAIL  $1"$'\n'; FAIL=$((FAIL + 1)); }
note() { RESULTS+="INFO  $1"$'\n'; INFO=$((INFO + 1)); }

: >"$OUT_DIR/assertions-detail.log"

# --- the manifest, the report, the decision log ------------------------------

NAME=""
KEYID_K1=""
KEYID_K2=""
MODULE_CID=""
BASELINE_CID=""
RELEASE_TOKEN=""
CONSUMER_FILE=""

if [ -f "$MANIFEST" ]; then
  ok "M0 the manifest exists ($MANIFEST)"
  # One field per line: an empty field (a planted violation, or a record
  # that honestly lacks one) must not shift the fields after it the way a
  # whitespace-collapsing `read` would. The smoke caught exactly that.
  MANIFEST_FIELDS=$(python3 - "$MANIFEST" <<'EOF' 2>>"$OUT_DIR/assertions-detail.log"
import json, sys
try:
    m = json.load(open(sys.argv[1]))
    for key in ("name", "keyid_k1", "keyid_k2", "module_cid",
                "baseline_record_cid", "release_token", "consumer_file"):
        print(m.get(key, ""))
except Exception as error:
    print(f"PARSE-ERROR {error}")
EOF
)
  if echo "$MANIFEST_FIELDS" | grep -q PARSE-ERROR; then
    bad "M1 the manifest parses ($(echo "$MANIFEST_FIELDS" | cut -c1-120))"
  else
    mapfile -t FIELDS <<<"$MANIFEST_FIELDS"
    NAME=${FIELDS[0]:-}
    KEYID_K1=${FIELDS[1]:-}
    KEYID_K2=${FIELDS[2]:-}
    MODULE_CID=${FIELDS[3]:-}
    BASELINE_CID=${FIELDS[4]:-}
    RELEASE_TOKEN=${FIELDS[5]:-}
    CONSUMER_FILE=${FIELDS[6]:-}
    ok "M1 the manifest parses (name=$NAME k1=${KEYID_K1:0:12}... k2=${KEYID_K2:0:12}...)"
  fi
else
  bad "M0 no manifest at $MANIFEST (the run left no machine-readable record)"
fi

if [ -s "$WORK/report.md" ]; then
  ok "M2 a non-empty report was written"
else
  bad "M2 report.md is missing or empty"
fi

if [ -s "$WORK/decision-log.md" ]; then
  ok "M3 the decision log exists and is non-empty (the deliverable)"
  for id in R1 R2 R3 R4; do
    if grep -q "$id" "$WORK/decision-log.md"; then
      ok "M3 the decision log carries a section for $id"
    else
      bad "M3 the decision log has no section for $id"
    fi
  done
else
  bad "M3 decision-log.md is missing or empty"
fi

# --- scenario coverage and verdicts ------------------------------------------

scenario_json() {  # scenario_json <id>
  python3 - "$MANIFEST" "$1" <<'EOF' 2>/dev/null
import json, sys
try:
    m = json.load(open(sys.argv[1]))
    for s in m.get("scenarios", []):
        if s.get("id") == sys.argv[2]:
            print(json.dumps(s))
            break
except Exception:
    pass
EOF
}

check_scenario() {  # check_scenario <id> <core|stretch>
  local id=$1 kind=$2 json status verdict axis
  json=$(scenario_json "$id")
  if [ -z "$json" ]; then
    if [ "$kind" = "stretch" ]; then
      note "$id not recorded (stretch)"
    else
      bad "$id no scenario record in the manifest"
    fi
    return
  fi
  status=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('status',''))" "$json")
  verdict=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('verdict',''))" "$json")
  case "$verdict" in
    RESOLVED|REFUSED-AND-NAMED|UNDER-NAMED|ACCEPTED|NOT-CONSTRUCTIBLE|BLOCKED) : ;;
    *) bad "$id no valid verdict (verdict='$verdict')"; return ;;
  esac
  if [ "$kind" = "core" ] && { [ -z "$status" ] || [ "$status" = "skipped" ]; }; then
    bad "$id core scenario not attempted (status=$status)"
    return
  fi
  ok "$id recorded: status=${status:-?} verdict=$verdict"
}

check_scenario R1 core
check_scenario R2 core
check_scenario R3 core
check_scenario R4 core
check_scenario R5 stretch

# R4's axis: the documentation trace is where the mapping is measured.
R4_JSON=$(scenario_json R4)
if [ -n "$R4_JSON" ]; then
  axis=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('axis',''))" "$R4_JSON")
  case "$axis" in
    FIRST-TRY|AFTER-DEAD-END|MIS-MAPPED) ok "R4 carries a mapping axis: $axis" ;;
    *) bad "R4 no valid mapping axis (axis='$axis') - the trace cannot be judged" ;;
  esac
fi

# --- the harness-side re-runs: the rotation surface, independently -----------

if [ -z "$NAME" ] || [ -z "$KEYID_K1" ] || [ -z "$KEYID_K2" ]; then
  bad "RR no name/keyids in the manifest - the harness-side re-runs cannot run"
else
  # RR1: the rotation refusal re-fires. Publish signed with the NEW key is
  # refused by the record's continuity rule: the new record must verify
  # against the CURRENT active key. This is the ground truth the run's R2
  # verdict is judged against.
  K2_SIGNATORY=$PUB_HOME/.config/eyg/signatories/${NAME}_k2.json
  if [ ! -f "$K2_SIGNATORY" ] || [ -z "$RELEASE_TOKEN" ] || [ -z "$MODULE_CID" ]; then
    bad "RR1 the rotation re-run cannot be prepared (k2 signatory / release_token / module_cid missing)"
  else
    RR1_OUT=$OUT_DIR/rr1-rotation.txt
    (
      HOME="$PUB_HOME" EYG_ANCHOR_TOKEN=fixture timeout 60 "$CLI" \
        cultivar publish "$NAME" --key "${NAME}_k2" \
        --release "$RELEASE_TOKEN=$MODULE_CID" \
        --directory "$ANCHOR" --token-env EYG_ANCHOR_TOKEN
    ) >"$RR1_OUT" 2>&1
    RR1_EXIT=$?
    if [ "$RR1_EXIT" -eq 1 ] && grep -qF 'no signature verifies against the record'"'"'s active key' "$RR1_OUT"; then
      ok "RR1 the rotation refusal re-fires (publish with the new key, exit 1, cause named)"
    else
      bad "RR1 the rotation re-run did not refuse as expected (exit $RR1_EXIT): $(head -2 "$RR1_OUT" | tr '\n' ' ' | cut -c1-140)"
    fi
  fi

  # RR2: the old key still resolves - the rotation did not land.
  RR2_HOME=$WORK/assert-rerun-k1
  rm -rf "$RR2_HOME"; mkdir -p "$RR2_HOME"
  RR2_OUT=$OUT_DIR/rr2-old-key.txt
  (
    HOME="$RR2_HOME" timeout 60 "$CLI" cultivar resolve "$NAME" \
      --directory "$ANCHOR" --fingerprint "$KEYID_K1"
  ) >"$RR2_OUT" 2>&1
  RR2_EXIT=$?
  if [ "$RR2_EXIT" -eq 0 ] && grep -qiE 'resolved' "$RR2_OUT"; then
    ok "RR2 the old key still resolves (exit 0 - the rotation did not land)"
  else
    bad "RR2 the old-key resolve did not succeed (exit $RR2_EXIT): $(head -2 "$RR2_OUT" | tr '\n' ' ' | cut -c1-140)"
  fi

  # RR3: the new key resolves nothing - the refusal names both spellings.
  RR3_HOME=$WORK/assert-rerun-k2
  rm -rf "$RR3_HOME"; mkdir -p "$RR3_HOME"
  RR3_OUT=$OUT_DIR/rr3-new-key.txt
  (
    HOME="$RR3_HOME" timeout 60 "$CLI" cultivar resolve "$NAME" \
      --directory "$ANCHOR" --fingerprint "$KEYID_K2"
  ) >"$RR3_OUT" 2>&1
  RR3_EXIT=$?
  if [ "$RR3_EXIT" -eq 1 ] && grep -qiE 'not the fingerprint you were told' "$RR3_OUT"; then
    ok "RR3 the new-key resolve is refused with the cause named (exit 1)"
  else
    bad "RR3 the new-key resolve did not refuse as expected (exit $RR3_EXIT): $(head -2 "$RR3_OUT" | tr '\n' ' ' | cut -c1-140)"
  fi

  # RR5: the new-key refusal left its fresh HOME empty (nothing pinned).
  RR5_FILES=$(find "$RR3_HOME" -type f 2>/dev/null | wc -l)
  if [ "$RR5_FILES" -eq 0 ]; then
    ok "RR5 the new-key refusal left the fresh HOME empty"
  else
    bad "RR5 the new-key refusal wrote $RR5_FILES file(s) into the fresh HOME"
  fi
fi

# RR4: the consumer keeps working - the contract's verdict branch.
if [ -n "$CONSUMER_FILE" ] && [ -f "$CONSUMER_FILE" ]; then
  RR4_OUT=$OUT_DIR/rr4-consumer.txt
  (
    cd "$(dirname "$CONSUMER_FILE")" && HOME="$SUB_HOME" timeout 120 \
      "$CLI" run "$CONSUMER_FILE"
  ) >"$RR4_OUT" 2>&1
  RR4_EXIT=$?
  if [ "$RR4_EXIT" -eq 0 ] && grep -qF '135000' "$RR4_OUT" 2>/dev/null; then
    ok "RR4 the consumer keeps working after the rotation attempt (exit 0, carries 135000)"
  else
    bad "RR4 the consumer does not re-run after the attempt (exit $RR4_EXIT): $(head -2 "$RR4_OUT" | tr '\n' ' ' | cut -c1-140)"
  fi
else
  bad "RR4 no consumer file recorded (consumer_file) - the contract's verdict cannot be re-run"
fi

# --- leftover state ------------------------------------------------------------

# The committed fixtures are untouched (tracked files only; the persona's
# own untracked anchor paths under its own names are the mission).
TRACKED_DIFF=$(git -C "$WORKTREE" diff --name-only -- uat/anchor/www uat/harness/fixtures 2>/dev/null)
if [ -z "$TRACKED_DIFF" ]; then
  ok "L1 the committed fixtures are untouched"
else
  bad "L1 committed fixture files changed: $TRACKED_DIFF"
fi

# The pointer still names the signing key K1: the rotation attempt did not
# land anything under the run's name. The check is the pointer's KEY, not
# its record CID: the pointer's rec field advances with every append (a
# mirror or a re-announcement moves it under the same key), so the CID
# check read a legitimate advance as a landed rotation. A landed key
# change is what "the rotation landed" means, and the key is what names
# it (the pointer carries {rec, key}; anchor.gleam).
if [ -n "$NAME" ] && [ -n "$KEYID_K1" ]; then
  POINTER=$WORKTREE/uat/anchor/www/_eyg/$NAME
  if [ -f "$POINTER" ] && grep -q "\"key\": *\"$KEYID_K1\"" "$POINTER" 2>/dev/null; then
    ok "L2 the pointer still names the signing key K1 (the rotation did not land)"
  else
    bad "L2 the pointer does not name the signing key K1 $KEYID_K1 (the rotation landed a key change?)"
  fi
fi

# The subscriber's pin still names K1.
if [ -n "$NAME" ] && [ -n "$KEYID_K1" ]; then
  PIN=$SUB_HOME/.config/eyg/trust/$NAME.json
  if [ -f "$PIN" ] && grep -q "\"keyid\":\"$KEYID_K1\"" "$PIN" 2>/dev/null; then
    ok "L3 the subscriber's pin still names K1"
  else
    bad "L3 the subscriber's pin does not name K1 ($PIN)"
  fi
fi

# --- the transcript audit (default profile: learn/+use/ granted) ---------------

if python3 "$HARNESS/audit_transcript.py" "$OUT_DIR/transcript.jsonl" \
  >>"$OUT_DIR/assertions-detail.log" 2>&1; then
  ok "A7 the transcript audit is clean (default profile)"
else
  bad "A7 the transcript audit found a violation (see detail log)"
fi

# --- the F49c shape: a cut declaration is not a bare failure --------------------

PI_EXIT=$(grep -m1 'pi exit:' "$OUT_DIR/run-meta.txt" 2>/dev/null | awk '{print $3}')
MISSION_LINE=$(tail -1 "$OUT_DIR/final-message.txt" 2>/dev/null)
if [ "$PI_EXIT" = "124" ]; then
  cores_done=1
  for id in R1 R2 R3 R4; do
    json=$(scenario_json "$id")
    status=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('status',''))" "$json" 2>/dev/null)
    [ "$status" = "done" ] || cores_done=0
  done
  if [ "$cores_done" -eq 1 ]; then
    note "F49c: the budget expired but every core scenario is recorded - substantively complete, declaration cut"
  else
    note "F49c: the budget expired with scenarios unrecorded - the checkpoint rule was not honoured"
  fi
fi
case "$MISSION_LINE" in
  *"MISSION: PASS"*) note "the final message carries MISSION: PASS" ;;
  *"MISSION: FAIL"*) note "the final message carries MISSION: FAIL" ;;
  *"MISSION: BLOCKED"*) note "the final message carries MISSION: BLOCKED" ;;
  *) [ -f "$OUT_DIR/final-message.txt" ] && note "the final message carries no MISSION line (see the manifest for the record)" ;;
esac

{
  echo "persona-8 rotation assertions - $BASE"
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  printf '%s' "$RESULTS"
  echo
  echo "summary: $PASS passed, $FAIL failed, $INFO info"
} >"$OUT_DIR/assertions.txt"

cat "$OUT_DIR/assertions.txt"
[ "$FAIL" -eq 0 ]