#!/usr/bin/env bash
# Transformer-macro interop, end to end — the divergence proof:
#
#   1. `dist/gmo eval` expands the `add` transformer in
#      add_macros.gmo with no flags: `add(1, 2)` becomes
#      `add(add_int, 1, 2)` -> 3. Macros are always on in the
#      gmo binary; there is no `--macros` switch to turn them on
#      or off, and the flag is rejected as a path.
#   2. The pristine upstream `dist/eyg` evaluates the same
#      file as plain IR: the transformer is an ordinary
#      `{transformer: ..., effects: []}` record value upstream,
#      so the trailing `add(1, 2)` is a partial application ->
#      fn(y) { ... }. The upstream binary is untouched
#      reference code; its agreement here is the IR-compat proof
#      for macro-free and macro-bearing source alike.
#   3. `parse` diverges exactly where expansion happens:
#      upstream keeps the transformer let in the printed IR,
#      gmo expands it away. For a macro-free module the parse
#      JSON is byte-identical between the two — the IR
#      backwards-compat anchor.
#   4. `dist/gmo bundle` packs the module (eyg/pkg/1 manifest,
#      tar of blocks) and `eyg add` lands it in an isolated
#      local store; consuming it by CID evaluates the packaged
#      module as plain IR (`fn(y) { ... }`): expansion runs on
#      the home module's spine, and a CID reference resolves at
#      run time, after expansion. Macros therefore travel with
#      source and with CID-pinned imports whose transformer
#      lets the expander collects up front, not with packaged
#      bodies.
#
# Why upstream does not appear in step 4: upstream has no
# bundle/add/pack commands, and its CID lookup consults only the
# in-memory cache, fetching misses from $EYG_ORIGIN - it cannot
# consume a locally landed bundle offline. Packaged consumption
# is therefore a gmo capability; upstream's compat proof is
# parse identity + eval divergence on source.
#
# Exits 0 only when every expectation holds. Needs dist/eyg and
# dist/gmo built (bin/agent/build-both.sh eyg, bin/agent/build-both.sh gmo).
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

expect "gmo expands source, no flags" "3" \
  "$("$ROOT/dist/gmo" eval "$ROOT/examples/macros/add_macros.gmo")"
expect "source as plain IR (eyg upstream)" "fn(y) { ... }" \
  "$("$ROOT/dist/eyg" eval "$ROOT/examples/macros/add_macros.gmo")"

# The flag is gone: `--macros` is parsed as a file path now.
if "$ROOT/dist/gmo" --macros eval "$ROOT/examples/macros/add_macros.gmo" \
     2>"$EYG_HOME/flag_err.txt"; then
  echo "FAIL: --macros was accepted" >&2; exit 1
fi
grep -q 'no such file' "$EYG_HOME/flag_err.txt" \
  || { echo "FAIL: --macros did not fail as an unknown path" >&2; exit 1; }
echo "ok: --macros no longer exists (rejected as a path)"

# Divergence at parse time: gmo expands the transformer let away,
# upstream prints it as an ordinary binding.
if cmp -s <("$ROOT/dist/eyg" parse "$ROOT/examples/macros/add_macros.gmo") \
          <("$ROOT/dist/gmo" parse "$ROOT/examples/macros/add_macros.gmo"); then
  echo "FAIL: parse JSON identical on a macro file - expansion did not run" >&2
  exit 1
fi
echo "ok: parse diverges on macro files (gmo expands, upstream keeps the let)"

CID="$("$ROOT/dist/gmo" bundle --entry "$ROOT/examples/macros/add_macros.gmo" \
  --out "$EYG_HOME/add_macros.gmopkg")"
echo "ok: bundled eyg/pkg/1, root CID $CID"
tar -xOf "$EYG_HOME/add_macros.gmopkg" manifest.json | grep -q '"spec":"eyg/pkg/1"' \
  || { echo "FAIL: manifest does not state eyg/pkg/1" >&2; exit 1; }
# The record name is user-chosen and an unkeyed add never overwrites one,
# so land under a fresh name each run (CID lookup does not need it).
"$ROOT/dist/gmo" add "$EYG_HOME/add_macros.gmopkg" --as "interop_$$" >/dev/null

expect "packaged, consumed by CID as plain IR (gmo)" "fn(y) { ... }" \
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
