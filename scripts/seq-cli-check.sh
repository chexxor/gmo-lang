#!/usr/bin/env bash
# seq-cli-check.sh - scripted check for the standalone seq entry point.
#
#   gleam run -m seq_compiler/main -- [command] [flags] <file.seq>...
#
# Usage: scripts/seq-cli-check.sh
# Exit 0 when the entry point compiles valid programs to dag_json IR
# and reports golden errors for broken ones, for every shipped flag:
# compile (default), check, parse, elaborate, run/eval (deferred),
# -c, stdin -, --format text|json, --out, multiple files,
# --help, --version, and exit codes 0/1/2.
set -u

root="$(git rev-parse --show-toplevel)"
cd "$root/languages/seq/packages/seq_compiler"

fail=0
expect_exit() { # expect_exit <wanted> <description> <command...>
  local wanted="$1" desc="$2"; shift 2
  "$@" >/dev/null 2>&1
  local got=$?
  if [ "$got" -ne "$wanted" ]; then
    echo "FAIL: $desc: wanted exit $wanted, got $got"
    fail=1
  fi
}

run() { gleam run -m seq_compiler/main -- "$@"; }

# --help / --version
expect_exit 0 "--help" run --help
expect_exit 0 "--version" run --version

# Default compile of a file: valid dag_json on stdout.
out="$(run examples/basics.seq 2>/dev/null)" || fail=1
printf '%s' "$out" | python3 -m json.tool >/dev/null 2>&1 || {
  echo "FAIL: entry point did not print valid JSON for examples/basics.seq"
  fail=1
}

# check: silent on success, exit 1 on a parse error with an excerpt.
expect_exit 0 "check -c" run check -c '1 + 2'
expect_exit 0 "check multiple files" run check examples/basics.seq examples/records.seq examples/todos.seq
broken="$(mktemp)"
printf 'let x: Int = ;' > "$broken"
err="$(run check "$broken" 2>&1 >/dev/null)" && fail=1
case "$err" in
  *"parse error: $broken: unexpected ; at 13..14"*)
    case "$err" in *"  --> $broken:1:14"*) ;; *) echo "FAIL: missing excerpt header: $err"; fail=1 ;; esac
    case "$err" in *"1 | let x: Int = ;"*) ;; *) echo "FAIL: missing excerpt line: $err"; fail=1 ;; esac
    ;;
  *) echo "FAIL: expected golden parse error, got: $err"; fail=1 ;;
esac
rm -f "$broken"

# --format json diagnostics (gleam prints its own chatter to stderr;
# keep only the JSON line).
err="$(run --format json check -c 'let x: Int = ;' 2>&1 >/dev/null | grep '^{')" || fail=1
case "$err" in
  '{"kind":"parse","input":"<code>","message":"unexpected ; at 13..14","span":[13,14],"line":1,"column":14,"excerpt":"let x: Int = ;"}') ;;
  *) echo "FAIL: expected JSON diagnostic, got: $err"; fail=1 ;;
esac

# -c and stdin.
expect_exit 0 "-c compile" run -c 'let x: Int = 1; x'
printf '1 + 2' | run check - >/dev/null 2>&1 || fail=1
printf 'let x: Int = ;' | run check - >/dev/null 2>&1 && fail=1

# parse / elaborate stage dumps.
expect_exit 0 "parse dump" run parse -c 'let x: Int = 1; x'
dump="$(run elaborate -c 'codata Logger { log(msg: Str): Unit }
with log: Logger = Logger { log = fn(msg: Str): Unit { unit } } do unit' 2>/dev/null)" || fail=1
case "$dump" in *"let log"* ) ;; *) echo "FAIL: elaborate dump should show desugared let: $dump"; fail=1 ;; esac

# --out (single input only).
out_file="$(mktemp)"
run --out "$out_file" -c '1 + 2' >/dev/null 2>&1 || fail=1
python3 -m json.tool "$out_file" >/dev/null 2>&1 || {
  echo "FAIL: --out did not write valid JSON"
  fail=1
}
rm -f "$out_file"
expect_exit 2 "--out with two files" run --out /tmp/seq-cli-out.json examples/basics.seq examples/records.seq

# run/eval: deferred to the JavaScript build, but must compile first and say so plainly.
err="$(run run -c '1 + 2' 2>&1 >/dev/null)" && fail=1
case "$err" in
  *"seq run/eval needs the JavaScript build"*) ;;
  *) echo "FAIL: expected run/eval deferral, got: $err"; fail=1 ;;
esac
err="$(run eval -c 'let x: Int = ;' 2>&1 >/dev/null)" && fail=1
case "$err" in
  *"parse error"* ) ;; *) echo "FAIL: eval should surface compile errors first, got: $err"; fail=1 ;;
esac

# Usage errors exit 2.
expect_exit 2 "no input" run
expect_exit 2 "bad --format" run --format bogus check -c '1'

if [ "$fail" -eq 0 ]; then
  echo "seq CLI check: PASS"
fi
exit "$fail"
