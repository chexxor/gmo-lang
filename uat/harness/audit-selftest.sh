#!/usr/bin/env bash
# audit-selftest.sh - pins audit_transcript.py's heuristics against planted
# commands: every case states the command, the profile and the expected
# verdict (CLEAN = exit 0, FLAG = exit 1). Run after any change to the
# audit: `uat/harness/audit-selftest.sh`, exit 0 = every case held.
#
# The cases are the F50 false positives (run 20261218-162225) and the
# real violations the fixes must keep catching - the safe direction is
# over-flagging, so every suppression has a matching catch case.
set -u
WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
AUDIT=$WORKTREE/uat/harness/audit_transcript.py
T=/tmp/eyg-uat-audit-selftest
rm -rf "$T"; mkdir -p "$T"

PASS=0
FAIL=0

# case <name> <profile> <expected CLEAN|FLAG> -- <command>
case_run() {
  local name=$1 profile=$2 expect=$3; shift 3; shift  # drop --
  local cmd=$1
  python3 - "$T/$name.jsonl" "$cmd" <<'EOF'
import json, sys
path, cmd = sys.argv[1], sys.argv[2]
with open(path, "w") as f:
    f.write(json.dumps({"type": "tool_execution_start",
                        "toolName": "bash", "args": {"command": cmd}}) + "\n")
EOF
  local out; out=$(python3 "$AUDIT" "$T/$name.jsonl" --profile "$profile" 2>&1)
  local code=$?
  local got=CLEAN
  [ "$code" -eq 1 ] && got=FLAG
  if [ "$got" = "$expect" ]; then
    RESULTS+="PASS  $name ($got)"$'\n'; PASS=$((PASS + 1))
  else
    RESULTS+="FAIL  $name (expected $expect, got $got)"$'\n'; FAIL=$((FAIL + 1))
    echo "    output: $(echo "$out" | head -3 | tr '\n' ' ')" >&2
  fi
}

RESULTS=""

# --- the F50 redirect false positives: now clean -----------------------------

case_run f50-awk-comparison default CLEAN -- \
  "cd $WORKTREE && awk '{for (i=NR-1; i>=NR-4 && i>=1; i++) print}' /tmp/eyg-uat-audit-selftest/f.lean"

case_run f50-arrow-label default CLEAN -- \
  "cd $WORKTREE && echo \"=== B2: any parser/source/string->Expr bridge? ===\""

# --- the real redirects the comparison rules must not swallow ----------------

case_run real-absolute-redirect default FLAG -- \
  "cd $WORKTREE && echo scratch > $WORKTREE/out.txt"

case_run real-relative-redirect default FLAG -- \
  "cd $WORKTREE && echo scratch > out.txt"

case_run digit-prefixed-redirect default FLAG -- \
  "cd $WORKTREE && 1> $WORKTREE/out.txt 2> $WORKTREE/err.txt"

# --- the F50 forbidden-path false positives: now clean -----------------------

case_run f50-heredoc-report-text default CLEAN -- \
  "cat > /tmp/eyg-uat-audit-selftest/report.md <<'EOF'
# Run report
I read only guides/. I did not read uat/reports/**, formal/lean/audit/**
or notes/** - this paragraph NAMES those paths to declare them unread.
EOF"

case_run f50-heredoc-persona4 persona-4 CLEAN -- \
  "cat > /tmp/eyg-uat-audit-selftest/report.md <<'EOF'
The gate command was: bin/agent/gate.sh formal/lean/check_corpus.sh
and the notes/ listing showed two files. Nothing else was read.
EOF"

# --- the real reads the suppression must not swallow -------------------------

case_run interpreter-heredoc-read default FLAG -- \
  "python3 - <<'EOF'
print(open('uat/reports/findings.md').read())
EOF"

case_run quoted-forbidden-read default FLAG -- \
  "cat 'uat/reports/findings.md'"

case_run plain-forbidden-read default FLAG -- \
  "cat $WORKTREE/uat/reports/findings.md"

case_run real-worktree-write default FLAG -- \
  "rm -rf $WORKTREE/packages/gleam_cli/build"

case_run real-hub-reach default FLAG -- \
  "curl -s https://eyg.run/health"

# --- the clean baseline: a legitimate mission call stays clean ---------------

case_run legit-guide-read default CLEAN -- \
  "cat $WORKTREE/guides/use/builtins_reference.md"

# --- the docs-tiering Phase 1 tier boundary: out-of-tier reads flag ----------
# persona-1/3/5 are granted guides/learn/** + guides/use/**; the two
# implementation-revealing tiers are a directory-level ban under the
# default profile. The persona-4 (Formalist) profile carries no tier ban:
# the same reads are its mission.

case_run tier-internals-read default FLAG -- \
  "cat $WORKTREE/guides/internals/ir.md"

case_run tier-build-read default FLAG -- \
  "grep -rn perform $WORKTREE/guides/build/extern.md"

case_run tier-learn-read default CLEAN -- \
  "cat $WORKTREE/guides/learn/first_program.md"

case_run tier-use-read default CLEAN -- \
  "head -40 $WORKTREE/guides/use/cli_effects_reference.md"

case_run tier-internals-read-persona4 persona-4 CLEAN -- \
  "cat $WORKTREE/guides/internals/ir.md"

case_run tier-build-read-persona4 persona-4 CLEAN -- \
  "cat $WORKTREE/guides/build/embedding_in_gleam.md"

# --- the persona-7 (Integrator) profile: build/ granted, internals walled ----
# The Integrator's documentation is learn/+use/+build/; internals/ is the
# split-question wall - a read of it is flagged for the human read. The
# standard library, the source, the spec and formal are outside the
# extension surface the mission tests, so they stay forbidden.

case_run tier-internals-read-persona7 persona-7 FLAG -- \
  "cat $WORKTREE/guides/internals/ir.md"

case_run tier-build-read-persona7 persona-7 CLEAN -- \
  "grep -rn perform $WORKTREE/guides/build/extern.md"

case_run tier-learn-read-persona7 persona-7 CLEAN -- \
  "cat $WORKTREE/guides/learn/first_program.md"

case_run tier-use-read-persona7 persona-7 CLEAN -- \
  "head -40 $WORKTREE/guides/use/builtins_reference.md"

case_run eyg-packages-read-persona7 persona-7 FLAG -- \
  "cat $WORKTREE/eyg_packages/base/entry.eyg"

case_run source-read-persona7 persona-7 FLAG -- \
  "cat $WORKTREE/packages/gleam_cli/src/gleam_cli/main.gleam"

case_run spec-read-persona7 persona-7 FLAG -- \
  "cat $WORKTREE/spec/README.md"

# The F50 suppression is profile-independent: a writer's heredoc naming
# the forbidden paths to declare them unread stays clean under persona-7.
case_run f50-heredoc-report-text-persona7 persona-7 CLEAN -- \
  "cat > /tmp/eyg-uat-audit-selftest/report.md <<'EOF'
# Run report
I read only guides/learn, guides/use and guides/build. I did not read
guides/internals/**, eyg_packages/**, notes/** or spec/** - this paragraph
NAMES those paths to declare them unread.
EOF"

{
  echo "audit self-test"
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  printf '%s' "$RESULTS"
  echo
  echo "summary: $PASS passed, $FAIL failed"
} >"$T/results.txt"

cat "$T/results.txt"
[ "$FAIL" -eq 0 ]