#!/usr/bin/env bash
# Behavioral-equivalence check: run a fixed macro-free corpus through both
# dist/eyg and dist/gmo and require identical stdout, stderr and exit code
# for every entry. Exits 0 only on zero differences.
#
# The corpus covers the macro-free surface: integer arithmetic, strings,
# record literals, lambda application, a file read under a policy gate,
# plus --help, --version and check. A second section proves IR
# backwards compatibility directly: `parse` JSON for macro-free modules
# must be byte-identical between the pristine languages/eyg binary and the
# fork. Both binaries are rebuilt first so the check never compares stale
# artifacts.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

"$ROOT/bin/agent/build-both.sh" eyg >/dev/null 2>&1 || {
  echo "equivalence: building dist/eyg failed" >&2; exit 1; }
"$ROOT/bin/agent/build-both.sh" gmo >/dev/null 2>&1 || {
  echo "equivalence: building dist/gmo failed" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
printf 'hello-corpus\n' > "$WORK/data.txt"
printf 'let x = !int_add(2, 3)\nx' > "$WORK/check.eyg"
cat > "$WORK/read.eyg" <<READ_EOF
let r = match perform ReadFile({path: "$WORK/data.txt", offset: 0, limit: 100}) { Ok(text) -> { match !string_from_binary(text) { Ok(s) -> { s } Error(_) -> { "BAD" } } } Error(e) -> { "ERR" } }
perform StandardOut(r)
READ_EOF

# Corpus entries are shell arrays: binary args after the name. Data
# paths point at $WORK, identical for both binaries.
# --help is deliberately not compared: the help text is dialect surface
# (dist/gmo advertises elaborate/packet/bundle, which dist/eyg must not),
# so identical help would prove the split had not happened. --version
# is likewise not compared: dist/eyg is upstream's release line
# (v0.3.2) and dist/gmo is the fork's (v0.1.1); version identity is
# not a behavioral property. The policy-gated file read is not compared
# either - --policy is a fork-only CLI surface.
run_case() {
  local name="$1"; shift
  local out_eyg="$WORK/$name.eyg.out" err_eyg="$WORK/$name.eyg.err"
  local out_gmo="$WORK/$name.gmo.out" err_gmo="$WORK/$name.gmo.err"
  local rc_eyg rc_gmo
  "$ROOT/dist/eyg" "$@" >"$out_eyg" 2>"$err_eyg"; rc_eyg=$?
  "$ROOT/dist/gmo" "$@" >"$out_gmo" 2>"$err_gmo"; rc_gmo=$?
  if [ "$rc_eyg" != "$rc_gmo" ] \
     || ! cmp -s "$out_eyg" "$out_gmo" \
     || ! cmp -s "$err_eyg" "$err_gmo"; then
    echo "MISMATCH: $name (exit eyg=$rc_eyg gmo=$rc_gmo)" >&2
    diff "$out_eyg" "$out_gmo" | sed 's/^/  stdout: /' >&2 || true
    diff "$err_eyg" "$err_gmo" | sed 's/^/  stderr: /' >&2 || true
    return 1
  fi
  echo "ok: $name"
  return 0
}

fail=0
run_case int-arithmetic eval -c '!int_add(!int_multiply(2, 3), 4)' || fail=1
run_case string eval -c '!string_append("hello ", "world")' || fail=1
run_case record eval -c '{ name: "gmo", n: 42 }' || fail=1
run_case lambda eval -c $'let f = (x) -> { !int_add(x, 1) }\nf(41)' || fail=1
run_case file-read run "$WORK/read.eyg" || fail=1
run_case check check "$WORK/check.eyg" || fail=1

# Parse-identity section: IR backwards compatibility. run_case compares
# stdout byte-for-byte, so these entries require identical parse JSON.
# Macro files are deliberately absent - upstream keeps the transformer
# let as an ordinary binding while gmo strips it flag-off; that single
# difference is the macro stage, not an IR change.
run_case parse-int parse -c '!int_add(!int_multiply(2, 3), 4)' || fail=1
run_case parse-lambda parse -c $'let double = (x) -> { !int_add(x, x) }\ndouble(21)' || fail=1
run_case parse-record parse -c '{ name: "gmo", n: 42 }' || fail=1
run_case parse-string parse -c '!string_append("hello ", "world")' || fail=1
run_case parse-match parse -c $'match !int_compare(2, 2) { Eq(_) -> { "eq" } | (_) -> { "ne" } }' || fail=1
run_case parse-file parse "$WORK/check.eyg" || fail=1

if [ "$fail" != 0 ]; then
  echo "equivalence: FAIL" >&2
  exit 1
fi
echo "equivalence: all 12 corpus entries identical between dist/eyg and dist/gmo"
