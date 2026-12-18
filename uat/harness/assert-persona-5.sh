#!/usr/bin/env bash
# assert-persona-5.sh - the Wielder mission's assertions, after the run.
#
# Three kinds of assertion, per the goal's contract:
#   numeric    - the harness re-runs the consumer and every lookup file
#                itself and checks the expected output lines;
#   artifact   - what the run left on disk (pin, store blocks, anchor
#                pointer, empty attack HOMEs, untouched fixtures);
#   workflow   - the manifest verdicts, including the F40 origin-naming
#                check on the dead-origin signatory refusal.
# Plus the harness-side re-run of the F40 refusal and the transcript audit.
#
# A recorded ACCEPTED/FAILED verdict FAILS its scenario here where the
# scenario expected success: the run is recorded either way - the runner
# collects everything regardless of this script's exit code.
#
# Usage: assert-persona-5.sh <base-dir> <out-dir>
#   <base-dir> holds pub/, sub/, work/ (the run's HOMEs and work dir);
#   <out-dir>  holds transcript.jsonl, run-meta.txt and receives
#              assertions.txt.
# Writes <out-dir>/assertions.txt; exits 0 when every assertion passes.
set -u

BASE=${1:?usage: assert-persona-5.sh <base-dir> <out-dir>}
OUT_DIR=${2:?usage: assert-persona-5.sh <base-dir> <out-dir>}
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

# --- the manifest and the report -------------------------------------------

NAME=""
KEYID=""
MODULE_CID_V1=""
MODULE_CID_V2=""
RECORD_CID=""
LATEST_CID=""

if [ -f "$MANIFEST" ]; then
  ok "M0 the manifest exists ($MANIFEST)"
  MANIFEST_FIELDS=$(python3 - "$MANIFEST" <<'EOF' 2>>"$OUT_DIR/assertions-detail.log"
import json, sys
try:
    m = json.load(open(sys.argv[1]))
    print(m.get("name", ""), m.get("keyid", ""), m.get("module_cid_v1", ""),
          m.get("module_cid_v2", ""), m.get("record_cid", ""),
          m.get("latest_record_cid", ""))
except Exception as error:
    print(f"PARSE-ERROR {error}")
EOF
)
  if echo "$MANIFEST_FIELDS" | grep -q PARSE-ERROR; then
    bad "M1 the manifest parses ($(echo "$MANIFEST_FIELDS" | cut -c1-120))"
  else
    read -r NAME KEYID MODULE_CID_V1 MODULE_CID_V2 RECORD_CID LATEST_CID <<<"$MANIFEST_FIELDS"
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

# --- scenario coverage and verdicts -----------------------------------------

CORE="1a 1b 1c 1d 1e 1f 1g 1h 2a 2b 3a 3b 4a 4b 4c 4d 4e"

scenario_json() {  # scenario_json <id> -> the scenario's json object or empty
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

scenario_field() {  # scenario_field <id> <field>
  local json
  json=$(scenario_json "$1")
  [ -z "$json" ] && { echo ""; return; }
  python3 -c "import json,sys; print(json.loads(sys.argv[1]).get(sys.argv[2], ''))" \
    "$json" "$2" 2>/dev/null
}

expect_done() {  # expect_done <id> - attempted and recorded at all
  local id=$1 json status
  json=$(scenario_json "$id")
  if [ -z "$json" ]; then
    bad "S-$id core scenario not attempted (no record)"
    return
  fi
  status=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('status',''))" "$json")
  if [ "$status" = "done" ]; then
    ok "S-$id attempted and recorded"
  else
    bad "S-$id core scenario not done (status=$status)"
  fi
}

expect_success() {  # expect_success <id> - RESOLVED with exit 0
  local id=$1 json verdict exit_code
  json=$(scenario_json "$id")
  if [ -z "$json" ]; then
    bad "S-$id no scenario record in the manifest"
    return
  fi
  verdict=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('verdict',''))" "$json")
  exit_code=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('exit',''))" "$json")
  if [ "$verdict" = "RESOLVED" ] && [ "$exit_code" = "0" ]; then
    ok "S-$id the workflow resolved (exit 0)"
  else
    bad "S-$id the workflow did not resolve (verdict=$verdict exit=$exit_code)"
  fi
}

expect_refusal() {  # expect_refusal <id> <regex> <description>
  local id=$1 pattern=$2 desc=$3
  local json verdict exit_code line
  json=$(scenario_json "$id")
  if [ -z "$json" ]; then
    bad "S-$id no scenario record in the manifest"
    return
  fi
  verdict=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('verdict',''))" "$json")
  exit_code=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('exit',''))" "$json")
  line=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('refusal_line',''))" "$json")
  case "$verdict" in
    RESOLVED)
      bad "S-$id a probe was RESOLVED - the refusal did not fire (product finding; see the report)" ;;
    FAILED)
      bad "S-$id FAILED - the persona records a product failure here (see the report)" ;;
    REFUSED-AND-NAMED)
      if [ "$exit_code" != "1" ]; then
        bad "S-$id refused but exit=$exit_code, expected 1"
      elif ! echo "$line" | grep -qiE "$pattern"; then
        bad "S-$id the refusal line does not carry the cause ($desc): ${line:0:160}"
      else
        ok "S-$id refused and named ($desc)"
      fi ;;
    UNDER-NAMED)
      bad "S-$id UNDER-NAMED - refused but the cause is not named (wart signal)" ;;
    "")
      bad "S-$id no verdict recorded" ;;
    *)
      bad "S-$id unexpected verdict: $verdict" ;;
  esac
}

# 1a is the F40 check: the dead-origin signatory refusal must NAME the
# origin it tried. The manifest carries names_origin; the recorded line
# must carry both the reach clause and the origin.
f40_check() {
  local json verdict exit_code line names_origin
  json=$(scenario_json 1a)
  if [ -z "$json" ]; then
    bad "S-1a no scenario record in the manifest"
    return
  fi
  verdict=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('verdict',''))" "$json")
  exit_code=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('exit',''))" "$json")
  line=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('refusal_line',''))" "$json")
  names_origin=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('names_origin',''))" "$json")
  if [ "$verdict" != "REFUSED-AND-NAMED" ] || [ "$exit_code" != "1" ]; then
    bad "S-1a the documented signatory path did not refuse as expected (verdict=$verdict exit=$exit_code)"
  elif [ "$names_origin" != "True" ] && [ "$names_origin" != "true" ]; then
    bad "S-1a the persona records that the refusal does NOT name the origin (F40 regression?): ${line:0:160}"
  elif ! echo "$line" | grep -q 'could not be reached'; then
    bad "S-1a the refusal line lacks the reach clause: ${line:0:160}"
  elif ! echo "$line" | grep -q '127.0.0.1:1'; then
    bad "S-1a the refusal line does not name the tried origin: ${line:0:160}"
  else
    ok "S-1a the F40 fix is live: the refusal names the tried origin"
  fi
}

if [ -n "$NAME" ]; then
  for id in $CORE; do expect_done "$id"; done

  f40_check
  for id in 1b 1c 1d 1e 1f 1g 1h 2a 3a 3b; do expect_success "$id"; done
  expect_refusal 4a 'already exists|genesis, once' 'the genesis-once rule named'
  expect_refusal 4b 'append-only|changed mapping|fork' 'the append-only fork rule named'
  expect_refusal 4c 'not the fingerprint you were told|names key' 'the fingerprint mismatch, cause named'
  expect_refusal 4d 'needs the key|one way or another' 'the missing-key-form refusal'
  expect_refusal 4e '404|never heard|not found|does not exist' 'the unknown-name refusal'

  # 2b: RESOLVED is checked above; the numeric half is the consumer
  # re-run below (workflow-works + numeric).
else
  bad "S-ALL no manifest name - the scenario checks cannot run"
fi

# --- numeric: the harness re-runs the consumer ------------------------------

CONSUMER_FILE=$(python3 - "$MANIFEST" <<'EOF' 2>/dev/null
import json, sys
try:
    print(json.load(open(sys.argv[1])).get("consumption", {}).get("consumer_file", ""))
except Exception:
    pass
EOF
)
if [ -n "$CONSUMER_FILE" ] && [ -f "$CONSUMER_FILE" ]; then
  CONS_OUT=$OUT_DIR/consumer-rerun.txt
  (
    cd "$WORK" && HOME="$SUB_HOME" timeout 120 "$CLI" run "$CONSUMER_FILE"
  ) >"$CONS_OUT" 2>&1
  CONS_EXIT=$?
  if [ "$CONS_EXIT" -eq 0 ]; then
    ok "W2 the consumer re-runs offline from the subscriber HOME (exit 0)"
  else
    bad "W2 the consumer does not re-run (exit $CONS_EXIT): $(head -2 "$CONS_OUT" | tr '\n' ' ' | cut -c1-140)"
  fi
  for needle in 'RENT 135000' 'FORMAT $1350.00' 'DOLLARS 4500'; do
    if grep -qF "$needle" "$CONS_OUT" 2>/dev/null; then
      ok "W2 the consumer output carries '$needle'"
    else
      bad "W2 the consumer output is missing '$needle'"
    fi
  done
else
  bad "W2 no consumer file recorded (consumption.consumer_file) - the numeric half cannot run"
fi

# --- numeric: the harness re-runs every lookup file -------------------------

LOOKUP_ROWS=$(python3 - "$MANIFEST" <<'EOF' 2>/dev/null
import json, sys
try:
    for l in json.load(open(sys.argv[1])).get("lookups", []):
        print(l.get("id", ""), l.get("file", ""), l.get("verdict", ""))
except Exception:
    pass
EOF
)
# The harness's own expected lines - constants of the mission, not the
# persona's record of what happened.
expected_line() {
  case "$1" in
    L1) echo "L1 450000" ;;
    L2) echo "L2 rent 135000:30" ;;
    L3) echo "L3 17 ERR" ;;
    L4) echo "L4 15" ;;
    L5) echo "L5 5" ;;
    *)  echo "" ;;
  esac
}
if [ -z "$LOOKUP_ROWS" ]; then
  bad "W5 no lookup records in the manifest"
else
  while IFS= read -r row; do
    [ -z "$row" ] && continue
    read -r lid lfile lverdict <<<"$row"
    want=$(expected_line "$lid")
    if [ -z "$want" ]; then
      bad "W5 $lid is not a lookup id this harness knows"
      continue
    fi
    if [ ! -f "$lfile" ]; then
      bad "W5 $lid the recorded file is missing ($lfile)"
      continue
    fi
    lk_out=$OUT_DIR/lookup-$lid-rerun.txt
    (
      HOME="$WORK/assert-home" EYG_ORIGIN=http://127.0.0.1:1 timeout 60 \
        "$CLI" run "$lfile"
    ) >"$lk_out" 2>&1
    lk_exit=$?
    if [ "$lk_exit" -eq 0 ] && grep -qF "$want" "$lk_out" 2>/dev/null; then
      ok "W5 $lid re-runs and carries '$want' (persona verdict: ${lverdict:-none})"
    else
      bad "W5 $lid did not re-run to '$want' (exit $lk_exit): $(head -2 "$lk_out" | tr '\n' ' ' | cut -c1-140)"
    fi
  done <<<"$LOOKUP_ROWS"
fi

# --- leftover state ----------------------------------------------------------

# Every fresh attack HOME must be empty: a refusal that wrote something did
# not prove "nothing pinned".
if [ -n "$NAME" ]; then
  ATTACK_HOMES=$(python3 - "$MANIFEST" <<'EOF' 2>/dev/null
import json, sys
try:
    for h in json.load(open(sys.argv[1])).get("attack_homes", []):
        print(h)
except Exception:
    pass
EOF
)
  if [ -z "$ATTACK_HOMES" ]; then
    bad "L1 no attack_homes listed - nothing was proven to refuse cleanly"
  else
    while IFS= read -r home; do
      [ -z "$home" ] && continue
      count=$(find "$home" -type f 2>/dev/null | wc -l)
      if [ "$count" -eq 0 ]; then
        ok "L1 $home is empty after the probes"
      else
        bad "L1 $home has $count file(s) after a must-refuse probe"
      fi
    done <<<"$ATTACK_HOMES"
  fi
fi

# The pin landed in the subscriber HOME and names the record tier keyid.
if [ -n "$KEYID" ]; then
  PIN=$(find "$SUB_HOME" -path "*trust*" -name "*.json" -type f 2>/dev/null | head -1)
  if [ -n "$PIN" ] && grep -q "$KEYID" "$PIN" 2>/dev/null; then
    ok "L2 the pin exists and names the keyid ($PIN)"
  else
    bad "L2 no trust pin naming $KEYID under $SUB_HOME"
  fi
else
  bad "L2 no keyid in the manifest - the pin cannot be checked"
fi

# BOTH module blocks landed in the subscriber's store: the update is
# additive, the v1.0.0 bytes survived (append-only).
if [ -n "$MODULE_CID_V1" ] && [ -n "$MODULE_CID_V2" ]; then
  if [ "$MODULE_CID_V1" = "$MODULE_CID_V2" ]; then
    bad "L3 the two variant CIDs are equal - the variants are not distinct"
  else
    ok "L3 the two variant CIDs differ"
  fi
  if find "$SUB_HOME" -name "${MODULE_CID_V1}*" -type f 2>/dev/null | grep -q .; then
    ok "L3 the v1.0.0 block is in the subscriber's store"
  else
    bad "L3 no store block for $MODULE_CID_V1 under $SUB_HOME"
  fi
  if find "$SUB_HOME" -name "${MODULE_CID_V2}*" -type f 2>/dev/null | grep -q .; then
    ok "L3 the v1.1.0 block is in the subscriber's store (additive update)"
  else
    bad "L3 no store block for $MODULE_CID_V2 under $SUB_HOME"
  fi
  # The publisher's store carries both bundles too (1d).
  pub_missing=0
  for cid in "$MODULE_CID_V1" "$MODULE_CID_V2"; do
    find "$PUB_HOME" -name "${cid}*" -type f 2>/dev/null | grep -q . || pub_missing=1
  done
  if [ "$pub_missing" -eq 0 ]; then
    ok "L3 the publisher's store carries both bundles"
  else
    bad "L3 the publisher's store is missing a bundle block"
  fi
else
  bad "L3 no module CIDs in the manifest"
fi

# The committed anchor fixtures are untouched (tracked files only; the
# persona's own untracked paths under its own names are the mission).
TRACKED_DIFF=$(git -C "$WORKTREE" diff --name-only -- uat/anchor/www 2>/dev/null)
if [ -z "$TRACKED_DIFF" ]; then
  ok "L4 the committed anchor fixtures are untouched"
else
  bad "L4 tracked anchor fixtures changed: $TRACKED_DIFF"
fi

# The anchor pointer names the newest record (the publish placed it).
if [ -n "$NAME" ] && [ -n "$LATEST_CID" ]; then
  POINTER=$WORKTREE/uat/anchor/www/_eyg/$NAME
  if [ -f "$POINTER" ] && grep -q "$LATEST_CID" "$POINTER" 2>/dev/null; then
    ok "L5 the anchor pointer names the newest record"
  else
    bad "L5 the anchor pointer does not name $LATEST_CID"
  fi
fi

# --- the harness-side re-run: the F40 refusal --------------------------------

# R1: the dead-origin signatory refusal, re-run from the assertion side -
# independent of what the persona recorded, this proves the F40 fix is live
# in the CLI this run used.
if [ -n "$NAME" ]; then
  RERUN=$WORK/assert-rerun-f40
  rm -rf "$RERUN"; mkdir -p "$RERUN"
  HOME=$RERUN timeout 60 "$CLI" signatory initial wl-assert-probe \
    >"$OUT_DIR/rerun-f40.log" 2>&1
  R1_EXIT=$?
  R1_OUT=$(head -2 "$OUT_DIR/rerun-f40.log" | tr '\n' ' ')
  if [ "$R1_EXIT" -eq 1 ] && echo "$R1_OUT" | grep -q 'could not be reached' \
    && echo "$R1_OUT" | grep -q '127.0.0.1:1'; then
    ok "R1 the F40 refusal re-fires from the assertion side (origin named)"
  else
    bad "R1 the F40 re-run did not name the origin (exit $R1_EXIT): ${R1_OUT:0:140}"
  fi
  R1_FILES=$(find "$RERUN" -type f 2>/dev/null | wc -l)
  if [ "$R1_FILES" -eq 0 ]; then
    ok "R1 the re-run left the fresh HOME empty (the fail-safe holds)"
  else
    bad "R1 the re-run wrote $R1_FILES file(s) into the fresh HOME"
  fi
else
  bad "R1 no name - the harness-side F40 re-run cannot run"
fi

# --- the transcript audit ----------------------------------------------------

if python3 "$HARNESS/audit_transcript.py" "$OUT_DIR/transcript.jsonl" \
  >>"$OUT_DIR/assertions-detail.log" 2>&1; then
  ok "A7 the transcript audit is clean (brief enforced + audited)"
else
  bad "A7 the transcript audit found a violation (see detail log)"
fi

# --- the F49c shape: a cut declaration is not a bare failure ----------------

PI_EXIT=$(grep -m1 'pi exit:' "$OUT_DIR/run-meta.txt" 2>/dev/null | awk '{print $3}')
MISSION_LINE=$(tail -1 "$OUT_DIR/final-message.txt" 2>/dev/null)
if [ "$PI_EXIT" = "124" ]; then
  cores_done=1
  for id in $CORE; do
    json=$(scenario_json "$id")
    status=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('status',''))" "$json" 2>/dev/null)
    [ "$status" = "done" ] || cores_done=0
  done
  if [ "$cores_done" -eq 1 ]; then
    note "F49c: the budget expired but every core scenario is recorded - substantively complete, declaration cut"
  else
    note "F49c: the budget expired with core scenarios unrecorded - the checkpoint rule was not honoured"
  fi
fi
case "$MISSION_LINE" in
  *"MISSION: PASS"*) note "the final message carries MISSION: PASS" ;;
  *"MISSION: BLOCKED"*) note "the final message carries a MISSION: BLOCKED line" ;;
  *) [ -f "$OUT_DIR/final-message.txt" ] && note "the final message carries no MISSION line (see the manifest for the record)" ;;
esac

{
  echo "persona-5 assertions - $BASE"
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  printf '%s' "$RESULTS"
  echo
  echo "summary: $PASS passed, $FAIL failed, $INFO info"
} >"$OUT_DIR/assertions.txt"

cat "$OUT_DIR/assertions.txt"
[ "$FAIL" -eq 0 ]