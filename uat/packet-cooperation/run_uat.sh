#!/usr/bin/env bash
# Blind CLI UAT for §8 steps 2-4 (packet cooperation), re-runnable.
#
# The persona side uses only the CLI and the fixture sources in
# fixtures/ (class-declaring `stock`, class-using `ledger`, the
# `tables.json` class table, and the persona's own `main.eyg`,
# `ledger_main.eyg`, `own.eyg`). Fixtures are landed with local
# `bundle` + `add` only - no hub contact, no implementation code
# read. Every command's output and exit code is captured into
# transcript.txt (rewritten on each run); a step that expects a
# failure asserts its exit code instead of aborting the script.
#
# Run from anywhere:  bash uat/packet-cooperation/run_uat.sh
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
FIXTURES="$SCRIPT_DIR/fixtures"
WORK="$(mktemp -d /tmp/eyg-uat.XXXXXX)"
export HOME="$WORK/home"
TRANSCRIPT="$SCRIPT_DIR/transcript.txt"

cd "$ROOT/packages/gleam_cli" || exit 2
# Build first so the transcript carries only CLI output, not compile
# noise; the binary under test is the freshly built source tree.
gleam build >/dev/null 2>&1 || { echo "gleam build failed" >&2; exit 2; }

eyg() {
  gleam run -- "$@" 2>&1
}

run() {
  {
    echo "+ eyg $*"
    eyg "$@"
    echo "exit: $?"
    echo
  } | tee -a "$TRANSCRIPT"
}

run_expect_fail() {
  {
    echo "+ eyg $*   (expected to fail)"
    eyg "$@"
    code=$?
    echo "exit: $code"
    echo
    if [ "$code" -eq 0 ]; then
      echo "UAT FAILURE: expected non-zero exit" >&2
      exit 1
    fi
  } | tee -a "$TRANSCRIPT"
}

: > "$TRANSCRIPT"
echo "# Blind CLI UAT - packet cooperation (fixtures landed by bundle + add only)" >> "$TRANSCRIPT"
echo "# HOME=$HOME (isolated, fresh)" >> "$TRANSCRIPT"
echo "# CLI: languages/gmo/packages/, freshly built from $ROOT" >> "$TRANSCRIPT"
echo >> "$TRANSCRIPT"

# Operator side: pack the fixtures, land them under names.
run bundle --entry "$FIXTURES/stock.eyg" --out "$WORK/stock.eygpkg"
run bundle --entry "$FIXTURES/ledger.eyg" --out "$WORK/ledger.eygpkg" --classes "$FIXTURES/tables.json"
run bundle --entry "$FIXTURES/stock.eyg" --out "$WORK/stock-with-source.eygpkg" --with-source
run add "$WORK/stock.eygpkg" --as stock
run add "$WORK/ledger.eygpkg" --as ledger
run add "$WORK/stock-with-source.eygpkg" --as stocksrc

# Persona side: use the landed packets through the CLI alone.
run run "$FIXTURES/main.eyg"
run run "$FIXTURES/ledger_main.eyg"
run check "$FIXTURES/main.eyg"
run_expect_fail run "$FIXTURES/own.eyg"
run run "$FIXTURES/own.eyg" --classes "$FIXTURES/tables.json"
run_expect_fail add "$WORK/stock.eygpkg" --as stock

echo "UAT complete; transcript written to $TRANSCRIPT"
