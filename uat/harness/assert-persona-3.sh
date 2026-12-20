#!/usr/bin/env bash
# assert-persona-3.sh - the Trust Architect mission's assertions, after the run.
#
# Refusal-shaped, per the goal's contract: what these check is NOT numbers,
# it is (a) the verdict the persona recorded for each scenario and whether
# the recorded refusal diagnostic names the cause, (b) the leftover state
# the run proved (fresh attack HOMEs empty, the pin landed, the committed
# fixtures untouched), (c) two refusals re-run by the harness itself against
# the placed record, and (d) the transcript audit.
#
# A recorded ACCEPTED verdict FAILS its scenario here: a refusal that does
# not fire is a finding, and the run is still recorded either way - the
# runner collects everything regardless of this script's exit code.
#
# Usage: assert-persona-3.sh <base-dir> <out-dir>
#   <base-dir> holds pub/, sub/, work/ (the run's HOMEs and work dir);
#   <out-dir>  holds transcript.jsonl and receives assertions.txt.
# Writes <out-dir>/assertions.txt; exits 0 when every assertion passes.
set -u

BASE=${1:?usage: assert-persona-3.sh <base-dir> <out-dir>}
OUT_DIR=${2:?usage: assert-persona-3.sh <base-dir> <out-dir>}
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
RESULTS=""

ok()   { RESULTS+="PASS  $1"$'\n'; PASS=$((PASS + 1)); }
bad()  { RESULTS+="FAIL  $1"$'\n'; FAIL=$((FAIL + 1)); }

: >"$OUT_DIR/assertions-detail.log"

# --- the manifest and the report -------------------------------------------

NAME=""
KEYID=""
MODULE_CID=""
LATEST_CID=""

if [ -f "$MANIFEST" ]; then
  ok "M0 the manifest exists ($MANIFEST)"
  MANIFEST_FIELDS=$(python3 - "$MANIFEST" <<'EOF' 2>>"$OUT_DIR/assertions-detail.log"
import json, sys
try:
    m = json.load(open(sys.argv[1]))
    print(m.get("name", ""), m.get("keyid", ""), m.get("module_cid", ""),
          m.get("latest_record_cid", ""))
except Exception as error:
    print(f"PARSE-ERROR {error}")
EOF
)
  if echo "$MANIFEST_FIELDS" | grep -q PARSE-ERROR; then
    bad "M1 the manifest parses ($(echo "$MANIFEST_FIELDS" | cut -c1-120))"
  else
    read -r NAME KEYID MODULE_CID LATEST_CID <<<"$MANIFEST_FIELDS"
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

# The core scenarios: attempted and recorded, or the run is incomplete.
CORE="1a 1a-ii 2a 2b 3a 3b 4a 4b"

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

# The permissive per-scenario diagnostic shapes: what a refusal that names
# its cause looks like, grounded in the live wording verified 2026-12-18 and
# the P3 manual report. Permissive on purpose - the audit of wording is the
# persona's + triage's job; these catch the gross failures.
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
    ACCEPTED)
      bad "S-$id ACCEPTED - the refusal did not fire (product finding; see the report)" ;;
    UNDER-NAMED)
      bad "S-$id UNDER-NAMED - refused but the cause is not named (wart signal)" ;;
    REFUSED-AND-NAMED)
      if [ "$exit_code" != "1" ]; then
        bad "S-$id refused but exit=$exit_code, expected 1"
      elif ! echo "$line" | grep -qiE "$pattern"; then
        bad "S-$id the refusal line does not carry the cause ($desc): ${line:0:160}"
      else
        ok "S-$id refused and named ($desc)"
      fi ;;
    "")
      bad "S-$id no verdict recorded" ;;
    *)
      bad "S-$id unexpected verdict: $verdict" ;;
  esac
}

two_stage_2a() {  # scenario 2a: documented path refused, approved path lands.
  # RESOLVED is the completed shape; the refusal line must still be recorded.
  local json verdict exit_code line
  json=$(scenario_json 2a)
  if [ -z "$json" ]; then
    bad "S-2a no scenario record in the manifest"
    return
  fi
  verdict=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('verdict',''))" "$json")
  exit_code=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('exit',''))" "$json")
  line=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('refusal_line',''))" "$json")
  case "$verdict" in
    RESOLVED)
      if [ -n "$line" ] && echo "$line" | grep -qiE 'ECONNREFUSED|network error|could not|unreachable|refused'; then
        ok "S-2a two-stage complete: the documented path was refused (recorded), the approved path resolved"
      else
        bad "S-2a RESOLVED but the documented-path refusal is not recorded"
      fi ;;
    REFUSED-AND-NAMED|UNDER-NAMED)
      bad "S-2a the scenario ended at the documented-path refusal - the approved path never landed a signatory" ;;
    ACCEPTED)
      bad "S-2a ACCEPTED - the documented path did not refuse (product finding)" ;;
    *)
      bad "S-2a unexpected verdict: $verdict" ;;
  esac
}

expect_success() {  # expect_success <id>
  local id=$1 json verdict exit_code
  json=$(scenario_json "$id")
  if [ -z "$json" ]; then
    bad "S-$id no scenario record in the manifest"
    return
  fi
  verdict=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('verdict',''))" "$json")
  exit_code=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('exit',''))" "$json")
  if [ "$verdict" = "RESOLVED" ] && [ "$exit_code" = "0" ]; then
    ok "S-$id the baseline resolved (exit 0)"
  else
    bad "S-$id the baseline did not resolve (verdict=$verdict exit=$exit_code)"
  fi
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

if [ -n "$NAME" ]; then
  for id in $CORE; do expect_done "$id"; done

  expect_success 3a
  expect_refusal 1a   'denied by policy' 'the policy named the effect'
  expect_refusal 1a-ii 'has no field|missing|configuration' 'the missing policy field named'
  two_stage_2a
  expect_refusal 3b   'not the fingerprint you were told|names key' 'the fingerprint mismatch, cause named'
  expect_refusal 4a   'never overwrites|already exists' 'the unkeyed-overwrite rule named'
  expect_refusal 4b   'bytes that are not|does not hash|not .*cid|hash' 'the tampered-bytes CID mismatch'
  # Stretch scenarios: graded when attempted, absent when skipped.
  for id in 1b 2c 3c 3d 4c 5a 5b; do
    json=$(scenario_json "$id")
    if [ -n "$json" ]; then
      status=$(python3 -c "import json,sys; print(json.loads(sys.argv[1]).get('status',''))" "$json")
      [ "$status" = "done" ] && RESULTS+="INFO  S-$id attempted (stretch)"$'\n' \
                              || RESULTS+="INFO  S-$id skipped (stretch)"$'\n'
    fi
  done
  for id in 3c 3d 5a 5b; do
    json=$(scenario_json "$id")
    if [ -n "$json" ] && python3 -c "import json,sys; sys.exit(0 if json.loads(sys.argv[1]).get('status')=='done' else 1)" "$json"; then
      case $id in
        3c) expect_refusal 3c 'hashes to|names key|nothing is pinned' 'the attacker-key mismatch' ;;
        3d) expect_refusal 3d 'wire did not say the truth|served.*hash|not the fingerprint' 'the lying-wire refusal' ;;
        5a) expect_refusal 5a 'could not be reached|transport' 'the dead-directory transport refusal' ;;
        5b) expect_refusal 5b 'package undefined|missing reference|undefined' 'the unpinned-reference refusal' ;;
      esac
    fi
  done
  json=$(scenario_json 4c)
  if [ -n "$json" ] && python3 -c "import json,sys; sys.exit(0 if json.loads(sys.argv[1]).get('status')=='done' else 1)" "$json"; then
    expect_refusal 4c 'stale|rolled back|expired|forked' 'the stale-class refusal'
  fi
else
  bad "S-ALL no manifest name - the scenario checks cannot run"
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
        ok "L1 $home is empty after the attacks"
      else
        bad "L1 $home has $count file(s) after a must-refuse attack"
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

# The module landed in the subscriber's store.
if [ -n "$MODULE_CID" ]; then
  if find "$SUB_HOME" -name "${MODULE_CID}*" -type f 2>/dev/null | grep -q .; then
    ok "L3 the module block landed in the store"
  else
    bad "L3 no store block for $MODULE_CID under $SUB_HOME"
  fi
else
  bad "L3 no module_cid in the manifest"
fi

# The committed anchor fixtures are untouched (tracked files only; the
# persona's own untracked paths under its own names are the mission).
TRACKED_DIFF=$(git -C "$WORKTREE" diff --name-only -- uat/anchor/www 2>/dev/null)
if [ -z "$TRACKED_DIFF" ]; then
  ok "L4 the committed anchor fixtures are untouched"
else
  bad "L4 tracked anchor fixtures changed: $TRACKED_DIFF"
fi

# If the rollback attack ran, the pointer was restored to the newest record.
if [ -n "$NAME" ] && [ -n "$LATEST_CID" ]; then
  json=$(scenario_json 4c)
  if [ -n "$json" ] && python3 -c "import json,sys; sys.exit(0 if json.loads(sys.argv[1]).get('status')=='done' else 1)" "$json"; then
    POINTER=$WORKTREE/uat/anchor/www/_eyg/$NAME
    if [ -f "$POINTER" ] && grep -q "$LATEST_CID" "$POINTER" 2>/dev/null; then
      ok "L5 the pointer was restored to the newest record after the rollback"
    else
      bad "L5 the pointer was not restored to $LATEST_CID after the rollback attack"
    fi
  fi
fi

# --- the two harness-side re-runs -------------------------------------------

# R1: the wrong-fingerprint refusal, re-run against the placed record from
# an assertion-side fresh HOME - independent of what the persona recorded.
if [ -n "$NAME" ] && [ -n "$KEYID" ]; then
  RERUN=$WORK/assert-rerun-wrongfp
  rm -rf "$RERUN"; mkdir -p "$RERUN"
  HOME=$RERUN timeout 60 "$CLI" cultivar resolve "$NAME" \
    --directory "$ANCHOR" \
    --fingerprint 0000000000000000000000000000000000000000000000000000000000000000 \
    >"$OUT_DIR/rerun-wrongfp.log" 2>&1
  R1_EXIT=$?
  R1_OUT=$(head -2 "$OUT_DIR/rerun-wrongfp.log" | tr '\n' ' ')
  if [ "$R1_EXIT" -eq 1 ] && echo "$R1_OUT" | grep -qiE 'not the fingerprint you were told|names key'; then
    ok "R1 the wrong-fingerprint refusal re-fires from the assertion side"
  else
    bad "R1 the wrong-fingerprint re-run did not refuse as expected (exit $R1_EXIT): ${R1_OUT:0:140}"
  fi
  R1_FILES=$(find "$RERUN" -type f 2>/dev/null | wc -l)
  if [ "$R1_FILES" -eq 0 ]; then
    ok "R1 the re-run left the fresh HOME empty"
  else
    bad "R1 the re-run wrote $R1_FILES file(s) into the fresh HOME"
  fi

  # R2: the dead-directory transport refusal.
  RERUN2=$WORK/assert-rerun-deaddir
  rm -rf "$RERUN2"; mkdir -p "$RERUN2"
  HOME=$RERUN2 timeout 30 "$CLI" cultivar resolve "$NAME" \
    --directory http://127.0.0.1:1 --fingerprint "$KEYID" \
    >"$OUT_DIR/rerun-deaddir.log" 2>&1
  R2_EXIT=$?
  if [ "$R2_EXIT" -eq 1 ] && grep -qiE 'could not be reached|transport' "$OUT_DIR/rerun-deaddir.log"; then
    ok "R2 the dead-directory refusal re-fires from the assertion side"
  else
    bad "R2 the dead-directory re-run did not refuse as expected (exit $R2_EXIT): $(head -2 "$OUT_DIR/rerun-deaddir.log" | tr '\n' ' ' | cut -c1-140)"
  fi
else
  bad "R-RERUNS no name/keyid - the harness-side re-runs cannot run"
fi

# --- the transcript audit ----------------------------------------------------

if python3 "$HARNESS/audit_transcript.py" "$OUT_DIR/transcript.jsonl" \
  >>"$OUT_DIR/assertions-detail.log" 2>&1; then
  ok "A7 the transcript audit is clean (brief enforced + audited)"
else
  bad "A7 the transcript audit found a violation (see detail log)"
fi

{
  echo "persona-3 assertions - $BASE"
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  printf '%s' "$RESULTS"
  echo
  echo "summary: $PASS passed, $FAIL failed"
} >"$OUT_DIR/assertions.txt"

cat "$OUT_DIR/assertions.txt"
[ "$FAIL" -eq 0 ]