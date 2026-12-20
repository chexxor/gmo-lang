#!/usr/bin/env bash
# assert-persona-6.sh - the mapping mission's assertions, after the run.
#
# The mapping run measures the documentation's tier mapping, so the
# assertions carry three kinds of check:
#   record     - the manifest and the decision log exist, and every
#                outcome carries a verdict AND a mapping-axis verdict
#                (FIRST-TRY / AFTER-DEAD-END / MIS-MAPPED) - the axis is
#                the deliverable and a missing one fails the record;
#   workflow   - the harness re-runs the O1 consumer from the subscriber
#                HOME and the two O3 lookup programs itself, offline, with
#                the dead origin, against the harness's own expected
#                lines - not the persona's record of what happened. The
#                lookup record's `program` field is what runs; `file` is
#                the reference page consulted and is never run (W3 read
#                `file` until the 20261218-224546 run showed the harness
#                re-running a markdown page as a program);
#   artifact   - the anchor pointer names the record, the module block is
#                in the subscriber store, committed fixtures untouched.
# Plus the transcript audit under the DEFAULT profile (learn/ + use/ only:
# an out-of-tier read is a blindness breach here too).
#
# A FAILED/BLOCKED O1 fails the workflow assertions - the run is recorded
# either way; the findings are the point.
#
# Usage: assert-persona-6.sh <base-dir> <out-dir>
# Writes <out-dir>/assertions.txt; exits 0 when every assertion passes.
set -u

BASE=${1:?usage: assert-persona-6.sh <base-dir> <out-dir>}
OUT_DIR=${2:?usage: assert-persona-6.sh <base-dir> <out-dir>}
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

NAME=""
KEYID=""
MODULE_CID=""
RECORD_CID=""

if [ -f "$MANIFEST" ]; then
  ok "M0 the manifest exists ($MANIFEST)"
  MANIFEST_FIELDS=$(python3 - "$MANIFEST" <<'EOF' 2>>"$OUT_DIR/assertions-detail.log"
import json, sys
try:
    m = json.load(open(sys.argv[1]))
    print(m.get("name", ""), m.get("keyid", ""), m.get("module_cid", ""),
          m.get("record_cid", ""))
except Exception as error:
    print(f"PARSE-ERROR {error}")
EOF
)
  if echo "$MANIFEST_FIELDS" | grep -q PARSE-ERROR; then
    bad "M1 the manifest parses ($(echo "$MANIFEST_FIELDS" | cut -c1-120))"
  else
    read -r NAME KEYID MODULE_CID RECORD_CID <<<"$MANIFEST_FIELDS"
    ok "M1 the manifest parses (name=$NAME keyid=${KEYID:0:12}...)"
  fi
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
  bad "M3 decision-log.md is missing or empty - the deliverable of a mapping run"
fi

# --- outcome records: verdict AND axis, per outcome --------------------------

outcome_json() {  # outcome_json <id> -> the outcome's json object or empty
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

outcome_field() {  # outcome_field <id> <field>
  local json
  json=$(outcome_json "$1")
  [ -z "$json" ] && { echo ""; return; }
  python3 -c "import json,sys; print(json.loads(sys.argv[1]).get(sys.argv[2], ''))" \
    "$json" "$2" 2>/dev/null
}

check_outcome() {  # check_outcome <id> - attempted, verdict and axis recorded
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
    *) bad "O-$id no valid mapping axis (axis='$axis') - the run's deliverable is missing"; return ;;
  esac
  if [ -z "$first_doc" ]; then
    bad "O-$id no first_doc recorded - the mapping cannot be judged"
  else
    ok "O-$id recorded: verdict=$verdict axis=$axis first_doc=$first_doc"
  fi
}

check_outcome O1
check_outcome O2
check_outcome O3

# The decision log carries the same three outcomes in prose.
if [ -s "$LOG" ]; then
  for id in O1 O2 O3; do
    if grep -q "$id" "$LOG"; then
      ok "M3 the decision log carries a section for $id"
    else
      bad "M3 the decision log has no section for $id"
    fi
  done
fi

# --- O1 workflow: the harness re-runs the consumer ----------------------------

if [ -n "$NAME" ]; then
  CONSUMER_FILE=$(outcome_field O1 consumer_file)
  if [ -n "$CONSUMER_FILE" ] && [ -f "$CONSUMER_FILE" ]; then
    CONS_OUT=$OUT_DIR/consumer-rerun.txt
    (
      cd "$(dirname "$CONSUMER_FILE")" && HOME="$SUB_HOME" timeout 120 "$CLI" run "$CONSUMER_FILE"
    ) >"$CONS_OUT" 2>&1
    CONS_EXIT=$?
    if [ "$CONS_EXIT" -eq 0 ]; then
      ok "W1 the consumer re-runs offline from the subscriber HOME (exit 0)"
    else
      bad "W1 the consumer does not re-run (exit $CONS_EXIT): $(head -2 "$CONS_OUT" | tr '\n' ' ' | cut -c1-140)"
    fi
    if grep -qF '135000' "$CONS_OUT" 2>/dev/null; then
      ok "W1 the consumer output carries '135000' (dollars_to_cents(1350))"
    else
      bad "W1 the consumer output is missing '135000'"
    fi
  else
    bad "W1 no consumer file recorded (O1.consumer_file) - the workflow half cannot run"
  fi

  # The anchor pointer names the record (the publish placed it).
  if [ -n "$RECORD_CID" ]; then
    POINTER=$WORKTREE/uat/anchor/www/_eyg/$NAME
    if [ -f "$POINTER" ] && grep -q "$RECORD_CID" "$POINTER" 2>/dev/null; then
      ok "L1 the anchor pointer names the record ($NAME -> ${RECORD_CID:0:20}...)"
    else
      bad "L1 the anchor pointer does not name $RECORD_CID"
    fi
  else
    bad "L1 no record_cid in the manifest - the publish cannot be checked"
  fi

  # The module block landed in the subscriber's store (the install fetched it).
  if [ -n "$MODULE_CID" ]; then
    if find "$SUB_HOME" -name "${MODULE_CID}*" -type f 2>/dev/null | grep -q .; then
      ok "L2 the module block is in the subscriber's store"
    else
      bad "L2 no store block for $MODULE_CID under $SUB_HOME"
    fi
  else
    bad "L2 no module_cid in the manifest - the install cannot be checked"
  fi

  if [ -z "$KEYID" ]; then
    bad "L3 no keyid in the manifest - the signing identity is unrecorded"
  else
    ok "L3 the manifest records the signing keyid"
  fi
else
  bad "ALL no manifest name - the outcome checks cannot run"
fi

# --- O3 lookups: the harness re-runs both programs ----------------------------

LOOKUP_ROWS=$(python3 - "$MANIFEST" <<'EOF' 2>/dev/null
import json, sys
try:
    m = json.load(open(sys.argv[1]))
    for o in m.get("outcomes", []):
        if o.get("id") == "O3":
            for l in o.get("lookups", []):
                # unit-separated: a missing field must stay empty, and any
                # IFS whitespace (space or tab) would collapse it into the
                # next field on read
                print("\x1f".join([l.get("id", ""), l.get("program", ""),
                                   l.get("file", ""), l.get("verdict", "")]))
except Exception:
    pass
EOF
)
# The harness's own expected lines - constants of the mission, not the
# persona's record of what happened.
expected_line() {
  case "$1" in
    S1) echo "rent 135000:30" ;;
    S2) echo "4500" ;;
    *)  echo "" ;;
  esac
}
if [ -z "$LOOKUP_ROWS" ]; then
  bad "W3 no lookup records in the manifest (O3.lookups)"
else
  while IFS= read -r row; do
    [ -z "$row" ] && continue
    IFS=$'\x1f' read -r lid lprogram lfile lverdict <<<"$row"
    want=$(expected_line "$lid")
    if [ -z "$want" ]; then
      bad "W3 $lid is not a lookup id this harness knows"
      continue
    fi
    if [ -z "$lprogram" ]; then
      bad "W3 $lid the lookup record has no 'program' field - the harness does not re-run reference pages ('file' names the page consulted, not a program)"
      continue
    fi
    if [ ! -f "$lprogram" ]; then
      bad "W3 $lid the recorded program is missing ($lprogram)"
      continue
    fi
    lk_out=$OUT_DIR/lookup-$lid-rerun.txt
    (
      HOME="$WORK/assert-home" EYG_ORIGIN=http://127.0.0.1:1 timeout 60 \
        "$CLI" run "$lprogram"
    ) >"$lk_out" 2>&1
    lk_exit=$?
    if [ "$lk_exit" -eq 0 ] && grep -qF "$want" "$lk_out" 2>/dev/null; then
      ok "W3 $lid re-runs and carries '$want' (page consulted: ${lfile:-none}; persona verdict: ${lverdict:-none})"
    else
      bad "W3 $lid did not re-run to '$want' (exit $lk_exit): $(head -2 "$lk_out" | tr '\n' ' ' | cut -c1-140)"
    fi
  done <<<"$LOOKUP_ROWS"
fi

# --- leftover state ------------------------------------------------------------

# The committed anchor fixtures are untouched (tracked files only; the
# persona's own untracked paths under its own names are the mission).
TRACKED_DIFF=$(git -C "$WORKTREE" diff --name-only -- uat/anchor/www 2>/dev/null)
if [ -z "$TRACKED_DIFF" ]; then
  ok "L4 the committed anchor fixtures are untouched"
else
  bad "L4 tracked anchor fixtures changed: $TRACKED_DIFF"
fi

# --- the transcript audit ------------------------------------------------------

if python3 "$HARNESS/audit_transcript.py" "$OUT_DIR/transcript.jsonl" \
  >>"$OUT_DIR/assertions-detail.log" 2>&1; then
  ok "A7 the transcript audit is clean (tiers enforced + audited)"
else
  bad "A7 the transcript audit found a violation (see detail log)"
fi

# --- the F49c shape: a cut declaration is not a bare failure ------------------

PI_EXIT=$(grep -m1 'pi exit:' "$OUT_DIR/run-meta.txt" 2>/dev/null | awk '{print $3}')
MISSION_LINE=$(tail -1 "$OUT_DIR/final-message.txt" 2>/dev/null)
if [ "$PI_EXIT" = "124" ]; then
  cores_done=1
  for id in O1 O2 O3; do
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
  echo "persona-6 mapping assertions - $BASE"
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  printf '%s' "$RESULTS"
  echo
  echo "summary: $PASS passed, $FAIL failed, $INFO info"
} >"$OUT_DIR/assertions.txt"

cat "$OUT_DIR/assertions.txt"
[ "$FAIL" -eq 0 ]