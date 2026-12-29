#!/usr/bin/env bash
# run_uat.sh - docs-only acceptance run for the seq compiler.
#
# Drives the real loops a maintainer would: the seq gate (format,
# warnings-as-errors build, tests incl. examples + golden errors) and
# the linearity mutation proof. Captures a transcript under uat/seq/.
# Usage: uat/seq/run_uat.sh
set -u

root="$(git rev-parse --show-toplevel)"
cd "$root"

out="uat/seq/transcript.txt"
{
  echo "# seq UAT transcript - $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "host: $(uname -srm)  gleam: $(gleam --version 2>/dev/null || echo missing)"
  echo
  echo "\$ bin/agent/gate.sh seq_compiler"
  bin/agent/gate.sh seq_compiler
  echo "gate exit: $?"
  echo
  echo "\$ node scripts/mutation-check-seq.mjs"
  node scripts/mutation-check-seq.mjs
  echo "mutation exit: $?"
} | tee "$out"
