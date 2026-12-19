#!/usr/bin/env bash
# smoke-persona-8.sh - proves assert-persona-8.sh in both directions
# BEFORE the rotation run is launched: a complete fake record passes
# (exit 0, zero failed), and planted violations are caught (exit 1, with
# the planted checks among the FAILs). The harness-side re-runs (RR1-RR5)
# and the consumer re-run (RR4) run for real against the CLI and the
# fixture anchor - offline, dead origin, a fresh mini-ceremony per
# direction (the rotation refusal needs a placed record under K1; the
# consumer needs a resolved+procured subscriber).
#
# Three directions. The fail direction plants five violations: R2 skipped,
# keyid_k2 dropped (so the RR block refuses to fake), R4 without a
# scenario verdict (the brief gave R4 no verdict slot until the harness
# backlog fix), a pointer that names K2 (the shape a landed rotation
# leaves - L2 checks the pointer's KEY, not its record CID, because the
# rec field advances with every append), and a transcript that read the
# internals tier. The consumer direction is a complete record except the
# consumer: the program answers `eyg eval` (a bare value, no effect) but
# not the harness's `eyg run` re-run - the runner the brief now names.
#
# Usage: uat/harness/smoke-persona-8.sh   (exit 0 = both directions held)
set -u
WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
ASSERT=$WORKTREE/uat/harness/assert-persona-8.sh
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
ANCHOR=http://127.0.0.1:18940
T=/tmp/eyg-uat-persona8-smoke
rm -rf "$T"; mkdir -p "$T"
export EYG_ORIGIN=http://127.0.0.1:1

# build_ceremony <base> <name> - the mini lifecycle: two signatories, a
# genesis under K1, the key served, a subscriber that resolved+procured,
# and a consumer project that prints 135000. Writes smoke-ids.txt.
build_ceremony() {
  local base=$1 name=$2
  mkdir -p "$base/pub" "$base/sub" "$base/work" "$base/pub/.config/eyg/signatories"
  openssl genpkey -algorithm ed25519 -out "$base/work/k1.pem" 2>/dev/null
  openssl genpkey -algorithm ed25519 -out "$base/work/k2.pem" 2>/dev/null
  echo '"hi"' >"$base/work/principal.eyg"
  local principal
  principal=$("$CLI" cid "$base/work/principal.eyg")
  jq -n --rawfile k "$base/work/k1.pem" --arg p "$principal" '{principal:$p, keypair:$k}' >"$base/pub/.config/eyg/signatories/${name}_k1.json"
  jq -n --rawfile k "$base/work/k2.pem" --arg p "$principal" '{principal:$p, keypair:$k}' >"$base/pub/.config/eyg/signatories/${name}_k2.json"
  chmod 600 "$base/pub/.config/eyg/signatories/"*.json
  cp "$WORKTREE/uat/harness/fixtures/currency_v1.eyg" "$base/work/currency.eyg"
  local modcid
  modcid=$("$CLI" cid "$base/work/currency.eyg")
  local init_out
  init_out=$(HOME="$base/pub" EYG_ANCHOR_TOKEN=fixture timeout 60 "$CLI" \
    cultivar init "$name" --key "${name}_k1" --release "v1=$modcid" \
    --directory "$ANCHOR" --token-env EYG_ANCHOR_TOKEN 2>&1)
  local reccid keyid_upper k1_lower k2_lower k2_upper
  reccid=$(echo "$init_out" | grep -o 'cid: [a-z0-9]*' | head -1 | cut -d' ' -f2)
  keyid_upper=$(echo "$init_out" | grep -o 'key: [A-F0-9]*' | cut -d' ' -f2)
  k1_lower=$(echo "$keyid_upper" | tr 'A-F' 'a-f')
  k2_lower=$(jq -r .keypair "$base/pub/.config/eyg/signatories/${name}_k2.json" |
    openssl pkey -pubout 2>/dev/null | openssl pkey -pubin -outform DER 2>/dev/null |
    tail -c 32 | sha256sum | cut -d' ' -f1)
  k2_upper=$(echo "$k2_lower" | tr 'a-f' 'A-F')
  # serve the K1 key in both hex cases (the publisher's duty)
  local c
  for c in "$keyid_upper" "$k1_lower"; do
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
  echo "$name $keyid_upper $k2_upper $modcid $reccid v1 $base/work/subscriber-project/main.eyg" \
    >"$base/work/smoke-ids.txt"
}

# plant_pointer <base> - rewrite the run's pointer so it names K2 instead
# of K1: the shape a landed rotation leaves behind. L2 must catch it.
plant_pointer() {
  local base=$1 name keyid_k1 keyid_k2
  read -r name keyid_k1 keyid_k2 _ <"$base/work/smoke-ids.txt"
  python3 - "$WORKTREE/uat/anchor/www/_eyg/$name" "$keyid_k2" <<'EOF'
import json, sys
path, new_key = sys.argv[1:3]
p = json.load(open(path))
p["key"] = new_key
json.dump(p, open(path, "w"))
EOF
}

# write_base <base> <variant: pass|fail|consumer> - the fake run record
# the assertions read. The fail direction plants: R2 skipped, keyid_k2
# dropped from the manifest, R4 without a scenario verdict, and a
# transcript that read the internals tier (the pointer key-change is
# planted by plant_pointer). The consumer direction keeps every field but
# points consumer_file at a program that only answers `eyg eval`.
write_base() {
  local base=$1 variant=$2
  local name keyid_k1 keyid_k2 modcid reccid token consumer
  read -r name keyid_k1 keyid_k2 modcid reccid token consumer <"$base/work/smoke-ids.txt"
  local k2_field="$keyid_k2" r2_status="done" r4_verdict="RESOLVED"
  if [ "$variant" = "fail" ]; then
    k2_field=""
    r2_status="skipped"
    r4_verdict=""
  elif [ "$variant" = "consumer" ]; then
    # the eval-only shape: a bare value, no effect - `eyg eval` prints it,
    # `eyg run` (the harness's runner) prints nothing and exits 0, so RR4
    # sees no 135000 and must fail.
    consumer="$base/work/eval-only.eyg"
    cat >"$consumer" <<EOF
let {dollars_to_cents} = @$name
dollars_to_cents(1350)
EOF
  fi
  python3 - "$base/work/manifest.json" "$name" "$keyid_k1" "$k2_field" "$modcid" "$reccid" "$token" "$consumer" "$r2_status" "$r4_verdict" <<'EOF'
import json, sys
path, name, k1, k2, modcid, reccid, token, consumer, r2_status, r4_verdict = sys.argv[1:11]
scenarios = [
    {"id": "R1", "status": "done", "verdict": "RESOLVED",
     "first_doc": "guides/use/packages.md", "notes": "baseline ceremony"},
    {"id": "R2", "status": r2_status, "verdict": "REFUSED-AND-NAMED",
     "notes": "rotation refused, cause named"},
    {"id": "R3", "status": "done", "verdict": "RESOLVED", "notes": "consumer keeps working"},
    {"id": "R4", "status": "done", "verdict": r4_verdict,
     "axis": "FIRST-TRY", "doc_verdicts": []},
    {"id": "R5", "status": "done", "verdict": "ACCEPTED", "notes": "trust pins what it is handed"},
]
m = {"name": name, "keyid_k1": k1, "keyid_k2": k2, "module_cid": modcid,
     "baseline_record_cid": reccid, "release_token": token,
     "consumer_file": consumer, "scenarios": scenarios}
json.dump(m, open(path, "w"), indent=1)
EOF
  cat >"$base/work/decision-log.md" <<EOF
# Decision log (smoke)

## R1 - the baseline lifecycle
Genesis under K1, key served, resolved, procured, consumer prints 135000.

## R2 - the rotation attempt
Publish with the new key refused; the cause named.

## R3 - the consumers after the attempt
Consumer keeps working; pin unchanged.

## R4 - the lifecycle trace
Keys slot, window, dual-sign, threshold: traced against the CLI.
EOF
  echo "# Report (smoke)" >"$base/work/report.md"
  echo "run:        smoke" >"$base/../out-run-meta.txt"
  echo "pi exit:    0" >>"$base/../out-run-meta.txt"
  echo "MISSION: PASS" >"$base/../out-final-message.txt"
  if [ "$variant" = "fail" ]; then
    printf '%s\n' '{"type": "tool_execution_start", "toolName": "bash", "args": {"command": "cat /home/chexxor/Git/eyg-pkg-mgr/guides/internals/ir.md"}}' \
      >"$base/../out-transcript.jsonl"
  else
    printf '%s\n' '{"type": "tool_execution_start", "toolName": "bash", "args": {"command": "cat /home/chexxor/Git/eyg-pkg-mgr/guides/use/key_custody.md"}}' \
      >"$base/../out-transcript.jsonl"
  fi
}

build_ceremony "$T/pass/base" "smk_pass_$(date -u +%s)"
build_ceremony "$T/fail/base" "smk_fail_$(date -u +%s)"
build_ceremony "$T/consumer/base" "smk_consumer_$(date -u +%s)"
mkdir -p "$T/pass/out" "$T/fail/out" "$T/consumer/out"
write_base "$T/pass/base" pass
write_base "$T/fail/base" fail
write_base "$T/consumer/base" consumer
plant_pointer "$T/fail/base"
cp "$T/pass/out-run-meta.txt" "$T/pass/out/run-meta.txt"
cp "$T/pass/out-final-message.txt" "$T/pass/out/final-message.txt"
cp "$T/pass/out-transcript.jsonl" "$T/pass/out/transcript.jsonl"
cp "$T/fail/out-run-meta.txt" "$T/fail/out/run-meta.txt"
cp "$T/fail/out-final-message.txt" "$T/fail/out/final-message.txt"
cp "$T/fail/out-transcript.jsonl" "$T/fail/out/transcript.jsonl"
cp "$T/consumer/out-run-meta.txt" "$T/consumer/out/run-meta.txt"
cp "$T/consumer/out-final-message.txt" "$T/consumer/out/final-message.txt"
cp "$T/consumer/out-transcript.jsonl" "$T/consumer/out/transcript.jsonl"

"$ASSERT" "$T/pass/base" "$T/pass/out" >"$T/pass.log" 2>&1
PASS_EXIT=$?
"$ASSERT" "$T/fail/base" "$T/fail/out" >"$T/fail.log" 2>&1
FAIL_EXIT=$?
"$ASSERT" "$T/consumer/base" "$T/consumer/out" >"$T/consumer.log" 2>&1
CONSUMER_EXIT=$?

echo "smoke-persona-8"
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
echo "== consumer direction: the eval-only consumer =="
grep "^FAIL" "$T/consumer/out/assertions.txt"
tail -1 "$T/consumer/out/assertions.txt"
echo "assertions exit: $CONSUMER_EXIT (want 1)"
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
for planted in "R2 core scenario not attempted" "RR no name/keyids" \
               "R4 no valid verdict" "L2 the pointer does not name the signing key" \
               "A7 the transcript audit found a violation"; do
  if ! grep -q "$planted" "$T/fail/out/assertions.txt"; then
    echo "SMOKE FAIL: the planted violation '$planted' was NOT caught"
    HELD=0
  fi
done
if [ "$CONSUMER_EXIT" -ne 1 ] || \
   ! grep -q "RR4 the consumer does not re-run" "$T/consumer/out/assertions.txt"; then
  echo "SMOKE FAIL: the eval-only consumer was NOT caught (exit $CONSUMER_EXIT)"
  HELD=0
fi
if [ "$HELD" -eq 1 ]; then
  echo "smoke: PASS - the assertions pass a complete record and catch the plantings"
  exit 0
fi
echo "smoke: FAIL - see above"
exit 1