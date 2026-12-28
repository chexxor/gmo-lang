#!/usr/bin/env bash
# Transformer-macro interop, end to end:
#
#   1. `dist/gmo --macros eval` expands the `add` transformer in
#      add_macros.eyg: `add(1, 2)` becomes `add(add_int, 1, 2)` -> 3.
#   2. `dist/gmo eval` (macros off) and the pristine upstream
#      `dist/eyg` evaluate the same file as plain IR: the transformer is
#      an ordinary function upstream (and is stripped flag-off), so the
#      trailing `add(1, 2)` is a partial application -> fn(y) { ... }.
#      The upstream binary is untouched reference code; its agreement
#      here is the macros-off IR-compatibility proof.
#   3. `dist/gmo bundle` packs the module (eyg/pkg/1 manifest, tar of
#      blocks) and `eyg add` lands it in an isolated local store; a
#      macros-off run consumes the packaged module by CID as plain IR.
#   4. `parse` JSON is byte-identical between upstream and gmo for a
#      macro-free module - the IR backwards-compat anchor. On macro
#      files the only difference is the transformer let (upstream keeps
#      it as a binding, gmo strips it flag-off); expected, by design.
#
# Why upstream does not appear in step 3: upstream has no
# bundle/add/pack commands, and its CID lookup consults only the
# in-memory cache, fetching misses from $EYG_ORIGIN - it cannot consume
# a locally landed bundle offline. Packaged consumption is therefore a
# gmo capability; upstream's compat proof is parse identity + eval
# equivalence on source.
#
# Exits 0 only when every expectation holds. Needs dist/eyg and dist/gmo
# built (bin/agent/build-both.sh upstream, bin/agent/build-both.sh gmo).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export EYG_HOME="$(mktemp -d)"
trap 'rm -rf "$EYG_HOME"' EXIT

expect() { # name expected actual
  if [ "$2" != "$3" ]; then
    echo "FAIL: $1: expected [$2], got [$3]" >&2; exit 1
  fi
  echo "ok: $1 -> $3"
}

expect "macros on source" "3" \
  "$("$ROOT/dist/gmo" --macros eval "$ROOT/examples/macros/add_macros.eyg")"
expect "macros off source (gmo)" "fn(y) { ... }" \
  "$("$ROOT/dist/gmo" eval "$ROOT/examples/macros/add_macros.eyg")"
expect "source as plain IR (eyg upstream)" "fn(y) { ... }" \
  "$("$ROOT/dist/eyg" eval "$ROOT/examples/macros/add_macros.eyg")"

CID="$("$ROOT/dist/gmo" bundle --entry "$ROOT/examples/macros/add_macros.eyg" \
  --out "$EYG_HOME/add_macros.eygpkg")"
echo "ok: bundled eyg/pkg/1, root CID $CID"
tar -xOf "$EYG_HOME/add_macros.eygpkg" manifest.json | grep -q '"spec":"eyg/pkg/1"' \
  || { echo "FAIL: manifest does not state eyg/pkg/1" >&2; exit 1; }
# The record name is user-chosen and an unkeyed add never overwrites one,
# so land under a fresh name each run (CID lookup does not need it).
"$ROOT/dist/gmo" add "$EYG_HOME/add_macros.eygpkg" --as "interop_$$" >/dev/null

expect "packaged, macros off (gmo)" "fn(y) { ... }" \
  "$("$ROOT/dist/gmo" eval "#$CID")"

# IR backwards-compat anchor: parse JSON byte-identical on macro-free IR.
printf 'let double = (x) -> { !int_add(x, x) }\ndouble(21)' > "$EYG_HOME/macro_free.eyg"
if ! cmp -s <("$ROOT/dist/eyg" parse "$EYG_HOME/macro_free.eyg") \
           <("$ROOT/dist/gmo" parse "$EYG_HOME/macro_free.eyg"); then
  echo "FAIL: parse JSON differs between dist/eyg and dist/gmo for macro-free module" >&2
  exit 1
fi
echo "ok: parse JSON byte-identical between dist/eyg and dist/gmo"
echo "interop: PASS"
