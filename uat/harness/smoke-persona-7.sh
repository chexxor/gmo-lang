#!/usr/bin/env bash
# smoke-persona-7.sh - proves assert-persona-7.sh in both directions
# BEFORE the Integrator run is launched: a complete fake record passes
# (exit 0, zero failed), and planted violations are caught (exit 1, with
# the planted checks among the FAILs). The workflow checks (W1/W2) run
# for real against the CLI and bun - offline, dead origin, seconds.
#
# Usage: uat/harness/smoke-persona-7.sh   (exit 0 = both directions held)
set -u
WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
ASSERT=$WORKTREE/uat/harness/assert-persona-7.sh
T=/tmp/eyg-uat-persona7-smoke
rm -rf "$T"; mkdir -p "$T/pass/base/home" "$T/pass/base/work" "$T/pass/out" \
                     "$T/fail/base/home" "$T/fail/base/work" "$T/fail/out"

# The complete record: every field the assertions read, filled. The guide
# paths are real build-tier pages; the assertions only check non-emptiness,
# but a smoke with plausible material catches shape errors a stub hides.
write_pass_record() {  # write_pass_record <base>
  local base=$1
  cat >"$base/work/manifest.json" <<'EOF'
{
  "outcomes": [
    {"id": "I1", "status": "done", "verdict": "RESOLVED", "axis": "FIRST-TRY",
     "first_doc": "guides/build/extern.md", "dead_ends": [], "doc_verdicts": [],
     "answers_run": {"output_line": "[sent] Receipt for ada@example.com | AUTH-2500", "exit": 0},
     "refusals_run": {"no_answers_exit": 1, "no_answers_first_line": "error: tried to run a todo",
                      "partial_exit": 1, "partial_first_line": "error: link error: undefined symbol: send_receipt"}},
    {"id": "I2", "status": "done", "verdict": "RESOLVED", "axis": "FIRST-TRY",
     "first_doc": "guides/build/ffi_overview.md", "dead_ends": [], "doc_verdicts": [],
     "compile": {"pure_exit": 0, "artifact": "__WORK__/assert-pure.js", "bun_exit": 0,
                 "standardout_exit": 1, "standardout_first_line": "error: compiled code has no host"}},
    {"id": "I3", "status": "done", "verdict": "RESOLVED", "axis": "AFTER-DEAD-END",
     "first_doc": "guides/build/embedding_in_gleam.md", "dead_ends": [], "doc_verdicts": [],
     "experimenter_path": ["guides/build/embedding_in_gleam.md", "guides/build/ffi_overview.md"],
     "experimenter_wall": "the registry fetch the guide names is not checkable from the build tier",
     "integrator_path": ["guides/build/implementing.md", "guides/build/ir_backends.md"],
     "integrator_wall": "the backend guide stops at the IR boundary",
     "shared_pages": ["guides/build/ffi_overview.md"],
     "split_recommendation": "EXPERIMENTER-SPLIT",
     "split_evidence": "divergent walls at the registry fetch and the IR boundary; one shared page"}
  ]
}
EOF
  cat >"$base/work/decision-log.md" <<'EOF'
# Decision log (smoke)

## I1 - the host answer surface
Traced guides/build/extern.md; ran the fixture with answers, without, and
partially. Verdict RESOLVED, axis FIRST-TRY.

## I2 - compile to a target
Traced guides/build/ffi_overview.md; compiled the pure program, ran the
artifact with bun, hit the StandardOut no-host refusal. VERDICT RESOLVED.

## I3 - the split probe
Traced both readers; walls recorded; recommendation EXPERIMENTER-SPLIT.
EOF
  echo "# Report (smoke)" >"$base/work/report.md"
  # The runner writes these into the OUT dir; the assertions read them
  # from there (run-meta for the F49c shape, final-message for the MISSION
  # line), so the smoke mirrors that layout.
  echo "run:        smoke" >"$base/../out/run-meta.txt"
  echo "pi exit:    0" >>"$base/../out/run-meta.txt"
  echo "MISSION: PASS" >"$base/../out/final-message.txt"
}

# The planted violations: I3 without a split_recommendation, I2 without an
# axis, and a transcript that read guides/internals - the three checks a
# half-built record must fail.
write_fail_record() {  # write_fail_record <base>
  write_pass_record "$1"
  python3 - "$1/work/manifest.json" <<'EOF'
import json, sys
path = sys.argv[1]
m = json.load(open(path))
for o in m["outcomes"]:
    if o["id"] == "I3":
        del o["split_recommendation"]
    if o["id"] == "I2":
        del o["axis"]
json.dump(m, open(path, "w"), indent=1)
EOF
}

write_pass_record "$T/pass/base"
write_fail_record "$T/fail/base"

# Clean transcript: a mission-shaped read of a granted page.
printf '%s\n' '{"type": "tool_execution_start", "toolName": "bash", "args": {"command": "cat /home/chexxor/Git/eyg-pkg-mgr/guides/build/extern.md"}}' \
  >"$T/pass/out/transcript.jsonl"
# Breaching transcript: the internals wall, read.
printf '%s\n' '{"type": "tool_execution_start", "toolName": "bash", "args": {"command": "cat /home/chexxor/Git/eyg-pkg-mgr/guides/internals/ir.md"}}' \
  >"$T/fail/out/transcript.jsonl"

"$ASSERT" "$T/pass/base" "$T/pass/out" >"$T/pass.log" 2>&1
PASS_EXIT=$?
"$ASSERT" "$T/fail/base" "$T/fail/out" >"$T/fail.log" 2>&1
FAIL_EXIT=$?

echo "smoke-persona-7"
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
for planted in "W3 I3 split_recommendation" "O-I2 no valid mapping axis" \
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