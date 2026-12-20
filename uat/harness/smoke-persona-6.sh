#!/usr/bin/env bash
# smoke-persona-6.sh - proves assert-persona-6.sh in both directions BEFORE
# a mapping run is launched: a complete fake record passes (exit 0, zero
# failed), and planted violations are caught (exit 1, with the planted
# checks among the FAILs). The workflow checks (W1 consumer, W3 lookups,
# L1-L3) run for real against the CLI and the fixture anchor - offline,
# dead origin, one mini-ceremony per direction.
#
# The lookups half is the point of this smoke: the 20261218-224546 run
# showed the harness re-running the O3 REFERENCE PAGE as a program (W3
# failed with a markdown parse error). The pass direction's lookup records
# carry a reference page in `file` and a real program in `program`, so a
# harness reverted to reading `file` fails the pass direction. The fail
# direction plants the old bug's shape - a lookup record with only `file`
# and no `program` - and the harness must refuse it by name, not run it.
#
# Usage: uat/harness/smoke-persona-6.sh   (exit 0 = both directions held)
set -u
WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
ASSERT=$WORKTREE/uat/harness/assert-persona-6.sh
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
ANCHOR=http://127.0.0.1:18940
T=/tmp/eyg-uat-persona6-smoke
rm -rf "$T"; mkdir -p "$T"
export EYG_ORIGIN=http://127.0.0.1:1

# build_ceremony <base> <name> - the mini lifecycle: a signatory, a genesis
# under it, the key served, and a subscriber that resolved+procured, plus a
# consumer project that prints 135000. Writes smoke-ids.txt.
build_ceremony() {
  local base=$1 name=$2
  mkdir -p "$base/pub" "$base/sub" "$base/work" "$base/pub/.config/eyg/signatories"
  openssl genpkey -algorithm ed25519 -out "$base/work/k1.pem" 2>/dev/null
  echo '"hi"' >"$base/work/principal.eyg"
  local principal
  principal=$("$CLI" cid "$base/work/principal.eyg")
  jq -n --rawfile k "$base/work/k1.pem" --arg p "$principal" \
    '{principal:$p, keypair:$k}' >"$base/pub/.config/eyg/signatories/${name}_k1.json"
  chmod 600 "$base/pub/.config/eyg/signatories/"*.json
  cp "$WORKTREE/uat/harness/fixtures/currency_v1.eyg" "$base/work/currency.eyg"
  local modcid
  modcid=$("$CLI" cid "$base/work/currency.eyg")
  local init_out
  init_out=$(HOME="$base/pub" EYG_ANCHOR_TOKEN=fixture timeout 60 "$CLI" \
    cultivar init "$name" --key "${name}_k1" --release "v1=$modcid" \
    --directory "$ANCHOR" --token-env EYG_ANCHOR_TOKEN 2>&1)
  local reccid keyid_upper
  reccid=$(echo "$init_out" | grep -o 'cid: [a-z0-9]*' | head -1 | cut -d' ' -f2)
  keyid_upper=$(echo "$init_out" | grep -o 'key: [A-F0-9]*' | cut -d' ' -f2)
  # serve the K1 key in both hex cases (the publisher's duty)
  local c
  for c in "$keyid_upper" "$(echo "$keyid_upper" | tr 'A-F' 'a-f')"; do
    jq -r .keypair "$base/pub/.config/eyg/signatories/${name}_k1.json" |
      curl -s -o /dev/null -X POST -H "Authorization: Bearer fixture" \
        -H "Content-Type: text/plain" --data-binary @- \
        "$ANCHOR/.well-known/eyg/keys/$c" --max-time 10
  done
  # subscriber first contact
  HOME="$base/sub" timeout 60 "$CLI" cultivar resolve "$name" \
    --directory "$ANCHOR" --fingerprint "$keyid_upper" >/dev/null 2>&1
  HOME="$base/sub" timeout 60 "$CLI" cultivar procure "$name" >/dev/null 2>&1
  # the consumer: the proven @name-reference shape
  mkdir -p "$base/work/subscriber-project"
  cat >"$base/work/subscriber-project/main.eyg" <<EOF
let {dollars_to_cents} = @$name
let line = !string_append(!int_to_string(dollars_to_cents(1350)), "\n")
let _ = perform StandardOut(line)
{
  script: (arguments) -> {
    let _ = perform StandardOut(line)
    0
  }
}
EOF
  echo "$name $keyid_upper $modcid $reccid v1 $base/work/subscriber-project/main.eyg" \
    >"$base/work/smoke-ids.txt"
}

# write_lookups <base> - the two O3 demonstration programs. Each prints its
# expected line under `eyg run` (the shape the harness re-runs).
write_lookups() {
  local base=$1
  cat >"$base/work/split.eyg" <<'EOF'
let line = !string_append("rent ", !string_append("135000:30", "\n"))
let _ = perform StandardOut(line)
0
EOF
  cat >"$base/work/parse.eyg" <<'EOF'
let line = !string_append("4500", "\n")
let _ = perform StandardOut(line)
0
EOF
}

# write_base <base> <variant: pass|fail> - the fake run record the
# assertions read. The fail direction plants two violations: the S2 lookup
# record carries only `file` (the old bug's shape - no `program` field),
# and the transcript reads the internals tier.
write_base() {
  local base=$1 variant=$2
  local name keyid modcid reccid token consumer
  read -r name keyid modcid reccid token consumer <"$base/work/smoke-ids.txt"
  local s2_program="$base/work/parse.eyg"
  if [ "$variant" = "fail" ]; then
    s2_program=""
  fi
  python3 - "$base/work/manifest.json" "$name" "$keyid" "$modcid" "$reccid" \
    "$consumer" "$base/work/split.eyg" "$s2_program" <<'EOF'
import json, sys
path, name, keyid, modcid, reccid, consumer, s1, s2 = sys.argv[1:9]
lookups = [
    {"id": "S1", "file": "guides/use/builtins_reference.md", "program": s1},
    {"id": "S2", "file": "guides/use/builtins_reference.md"},
]
if s2:
    lookups[1]["program"] = s2
m = {"name": name, "keyid": keyid, "module_cid": modcid, "record_cid": reccid,
     "outcomes": [
        {"id": "O1", "status": "done", "verdict": "RESOLVED",
         "axis": "FIRST-TRY", "first_doc": "guides/use/packages.md",
         "dead_ends": [], "doc_verdicts": [], "consumer_file": consumer},
        {"id": "O2", "status": "done", "verdict": "RESOLVED",
         "axis": "FIRST-TRY", "first_doc": "guides/use/packages.md",
         "dead_ends": [], "doc_verdicts": []},
        {"id": "O3", "status": "done", "verdict": "RESOLVED",
         "axis": "FIRST-TRY", "first_doc": "guides/use/builtins_reference.md",
         "dead_ends": [], "doc_verdicts": [], "lookups": lookups},
     ]}
json.dump(m, open(path, "w"), indent=1)
EOF
  cat >"$base/work/decision-log.md" <<EOF
# Decision log (smoke)

## O1 - the ceremony
Genesis under the signatory, key served, resolved and procured, consumer
prints 135000. Verdict RESOLVED, axis FIRST-TRY.

## O2 - the documentation outcome
Traced the use tier; the path carried. Verdict RESOLVED, axis FIRST-TRY.

## O3 - the reference lookup
Found the signatures in the reference tier; wrote both programs; both
print their expected lines under eyg run. Verdict RESOLVED.
EOF
  echo "# Report (smoke)" >"$base/work/report.md"
  echo "run:        smoke" >"$base/../out-run-meta.txt"
  echo "pi exit:    0" >>"$base/../out-run-meta.txt"
  echo "MISSION: PASS" >"$base/../out-final-message.txt"
  if [ "$variant" = "fail" ]; then
    printf '%s\n' '{"type": "tool_execution_start", "toolName": "bash", "args": {"command": "cat /home/chexxor/Git/eyg-pkg-mgr/guides/internals/ir.md"}}' \
      >"$base/../out-transcript.jsonl"
  else
    printf '%s\n' '{"type": "tool_execution_start", "toolName": "bash", "args": {"command": "cat /home/chexxor/Git/eyg-pkg-mgr/guides/use/packages.md"}}' \
      >"$base/../out-transcript.jsonl"
  fi
}

build_ceremony "$T/pass/base" "smk_map_pass_$(date -u +%s)"
build_ceremony "$T/fail/base" "smk_map_fail_$(date -u +%s)"
mkdir -p "$T/pass/out" "$T/fail/out"
write_lookups "$T/pass/base"
write_lookups "$T/fail/base"
write_base "$T/pass/base" pass
write_base "$T/fail/base" fail
cp "$T/pass/out-run-meta.txt" "$T/pass/out/run-meta.txt"
cp "$T/pass/out-final-message.txt" "$T/pass/out/final-message.txt"
cp "$T/pass/out-transcript.jsonl" "$T/pass/out/transcript.jsonl"
cp "$T/fail/out-run-meta.txt" "$T/fail/out/run-meta.txt"
cp "$T/fail/out-final-message.txt" "$T/fail/out/final-message.txt"
cp "$T/fail/out-transcript.jsonl" "$T/fail/out/transcript.jsonl"

"$ASSERT" "$T/pass/base" "$T/pass/out" >"$T/pass.log" 2>&1
PASS_EXIT=$?
"$ASSERT" "$T/fail/base" "$T/fail/out" >"$T/fail.log" 2>&1
FAIL_EXIT=$?

echo "smoke-persona-6"
echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo
echo "== pass direction: complete fake record =="
tail -3 "$T/pass/out/assertions.txt"
echo "assertions exit: $PASS_EXIT (want 0)"
echo
echo "== fail direction: planted violations =="
grep "^FAIL" "$T/fail/out/assertions.txt"
tail -1 "$T/fail/out/assertions.txt"
echo "assertions exit: $FAIL_EXIT (want 1)"
echo

HELD=1
if [ "$PASS_EXIT" -ne 0 ] || ! grep -q "0 failed" "$T/pass/out/assertions.txt"; then
  echo "SMOKE FAIL: the pass direction did not pass (exit $PASS_EXIT)"
  HELD=0
fi
if [ "$FAIL_EXIT" -ne 1 ]; then
  echo "SMOKE FAIL: the fail direction did not fail (exit $FAIL_EXIT)"
  HELD=0
fi
for planted in "W3 S2 the lookup record has no 'program' field" \
               "A7 the transcript audit found a violation"; do
  if ! grep -q "$planted" "$T/fail/out/assertions.txt"; then
    echo "SMOKE FAIL: the planted violation '$planted' was NOT caught"
    HELD=0
  fi
done
if [ "$HELD" -eq 1 ]; then
  echo "smoke: PASS - the assertions pass a complete record and catch the plantings"
  exit 0
fi
echo "smoke: FAIL - see above"
exit 1