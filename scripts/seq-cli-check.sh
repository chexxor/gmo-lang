#!/usr/bin/env bash
# End-to-end CLI checks for seq_compiler: builds the JavaScript
# artifact and drives it through the interpreter.
#
# Usage: scripts/seq-cli-check.sh [--no-build]
#   --no-build  skip `gleam build --target javascript` (artifact must
#               already exist under build/dev/javascript)
#
# Exits 0 only if every assertion passes. This is the check named by
# the goal's success criteria for runtime selection and evaluation.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="$ROOT/languages/seq/packages/seq_compiler"
cd "$PKG"

if [ "${1:-}" != "--no-build" ]; then
  gleam format --check src test
  gleam build --target javascript --warnings-as-errors
  gleam build --warnings-as-errors
  gleam test
  # QuickJS-transformed tree for the launcher's quickjs tier.
  node bin/build-quickjs.mjs >/dev/null
fi

NODE="$(command -v node || true)"
BUN="$(command -v bun || true)"

# Resolve a runnable CLI entry: the gleam@@private_main artifact when
# a `gleam run` produced one, else the wrapper bin/seq.mjs synthesizes
# over js_main.mjs (a plain `gleam build` ships no runnable entry).
ARTIFACT="$(ls build/dev/javascript/seq_compiler/gleam@@private_main_*.mjs 2>/dev/null | head -1 || true)"
if [ -z "$ARTIFACT" ]; then
  "$NODE" bin/seq.mjs --version >/dev/null 2>&1 || true
  ARTIFACT="build/dev/javascript/seq_compiler/seq_entry.mjs"
fi
[ -f "$ARTIFACT" ] || { echo "missing artifact: $ARTIFACT" >&2; exit 1; }

fail() { echo "FAIL: $*" >&2; exit 1; }

# assert_run <engine> <expected> <args...>: run the CLI, require exit 0
# and stdout exactly <expected>.
assert_run() {
  local engine="$1" expected="$2"; shift 2
  local out status
  out="$("$engine" "$ARTIFACT" "$@" 2>/tmp/seq-cli-check.err)" && status=0 || status=$?
  [ "$status" -eq 0 ] || fail "$engine $* exited $status: $(cat /tmp/seq-cli-check.err)"
  [ "$out" = "$expected" ] || fail "$engine $* printed '$out', expected '$expected'"
}

# assert_fail <engine> <expected-status> <needle> <args...>: require a
# non-zero exit and the needle on stderr.
assert_fail() {
  local engine="$1" status_want="$2" needle="$3"; shift 3
  local status=0
  "$engine" "$ARTIFACT" "$@" >/dev/null 2>/tmp/seq-cli-check.err || status=$?
  [ "$status" -eq "$status_want" ] || fail "$engine $* exited $status, expected $status_want"
  grep -qF -- "$needle" /tmp/seq-cli-check.err || fail "$engine $* stderr missing '$needle': $(cat /tmp/seq-cli-check.err)"
}

# --- runtime selection -------------------------------------------------

# Same-engine selection is a no-op.
assert_run "$NODE" "1" run --runtime node examples/todos.seq

# Re-exec under the other engine, in both directions.
if [ -n "$BUN" ]; then
  assert_run "$NODE" "1" run --runtime bun examples/todos.seq
  assert_run "$BUN" "1" run --runtime node examples/todos.seq
fi

# A runtime that is not installed reports clearly, exit 2.
if [ -n "$BUN" ]; then
  out="$(env PATH=/nonexistent "$BUN" "$ARTIFACT" run --runtime node examples/todos.seq 2>&1)" && status=0 || status=$?
  [ "$status" -eq 2 ] || fail "missing node exited $status, expected 2"
  case "$out" in *"node not found on PATH"*) ;; *) fail "missing node error unclear: $out";; esac
fi

# quickjs runs through the sandbox, not by re-exec.
assert_run "$NODE" "1" run --runtime quickjs examples/todos.seq

# --- sandbox modes ----------------------------------------------------

# Same program, trusted direct and sandboxed by default (-c):
# identical output, different execution environments.
assert_run "$NODE" "9" run --trusted -c '1 + 2 * 3'
assert_run "$NODE" "9" run -c '1 + 2 * 3'

# stdin is sandboxed by default too.
[ "$(echo '42' | "$NODE" "$ARTIFACT" run - 2>/dev/null)" = "42" ] \
  || fail "sandboxed stdin run did not print 42"

# The sandbox guest cannot see process/fetch/require/Bun/timers.
probe_out="$("$NODE" "$PKG/sandbox/runner.mjs" --probe 2>/dev/null)"
for field in process fetch require Bun setTimeout; do
  case "$probe_out" in
    *"\"$field\":\"undefined\""*) ;;
    *) fail "isolation probe: $field is visible inside the sandbox: $probe_out" ;;
  esac
done
case "$probe_out" in *'"seq":"function"'*) ;; *) fail "host capability seq missing from sandbox: $probe_out";; esac
case "$probe_out" in *'"seqLog":"function"'*) ;; *) fail "host capability seq.log missing from sandbox: $probe_out";; esac

# A sandboxed diagnostic crosses the boundary as a seq.log host
# function call: exit 1, message on stderr exactly once.
err_out="$("$NODE" "$ARTIFACT" run -c 'let x: Int = "hi"; x' 2>&1 >/dev/null)" && status=0 || status=$?
[ "$status" -eq 1 ] || fail "sandboxed bad-code run exited $status, expected 1"
case "$err_out" in *"runtime error: type mismatch"*) ;; *) fail "sandboxed diagnostic missing: $err_out";; esac

# Unknown runtime names are usage errors.
assert_fail "$NODE" 2 "--runtime takes node, bun, or quickjs" run --runtime deno examples/todos.seq

# Help documents the default order.
"$NODE" "$ARTIFACT" --help | grep -q "in the order bun, then node, then quickjs" \
  || fail "--help does not document the default runtime order"

# --- launcher default order (bin/seq.mjs) -----------------------------
# The launcher scans PATH in the order bun, then node, then quickjs.
# Fake engines record which one was selected and exec the real one.
launcher_dir="$(mktemp -d)"
trap 'rm -rf "$launcher_dir"; rm -f "${FOREIGN_JS:-}"' EXIT
printf '#!/bin/sh\necho bun-selected >> "%s/log"\nexec %s "$@"\n' \
  "$launcher_dir" "$BUN" > "$launcher_dir/bun"
printf '#!/bin/sh\necho node-selected >> "%s/log"\nexec %s "$@"\n' \
  "$launcher_dir" "$NODE" > "$launcher_dir/node"
printf '#!/bin/sh\necho qjs-selected "$@" >> "%s/log"\nexit 0\n' "$launcher_dir" > "$launcher_dir/quickjs"
chmod +x "$launcher_dir"/*

# bun beats node when both are on PATH.
rm -f "$launcher_dir/log"
out="$(PATH="$launcher_dir" "$NODE" bin/seq.mjs run --trusted -c '1 + 2 * 3' 2>/dev/null)" \
  || fail "launcher run with bun+node on PATH failed"
[ "$out" = "9" ] || fail "launcher printed '$out', expected 9"
[ "$(cat "$launcher_dir/log")" = "bun-selected" ] \
  || fail "launcher did not prefer bun: $(cat "$launcher_dir/log" 2>/dev/null)"

# node is used when it is the only engine on PATH.
rm -f "$launcher_dir/log"
rm "$launcher_dir/bun"
out="$(PATH="$launcher_dir" "$NODE" bin/seq.mjs run --runtime node examples/todos.seq 2>/dev/null)" \
  || fail "launcher run with node-only PATH failed"
[ "$out" = "1" ] || fail "launcher node-only run printed '$out', expected 1"
[ "$(cat "$launcher_dir/log")" = "node-selected" ] \
  || fail "launcher did not fall back to node"

# quickjs tier: the launcher selects qjs and runs the transformed
# tree with --std (fake engine records the invocation).
rm "$launcher_dir/node"
rm -f "$launcher_dir/log"
PATH="$launcher_dir" "$NODE" bin/seq.mjs run examples/todos.seq >/dev/null 2>&1 \
  || fail "quickjs-tier launcher run failed"
case "$(cat "$launcher_dir/log")" in *qjs-selected*--std*build/quickjs/seq_compiler/gleam@@private_main_*|*qjs-selected*--std*build/quickjs/seq_compiler/js_entry.mjs*) ;; *) fail "quickjs tier did not exec qjs --std on the transformed tree: $(cat "$launcher_dir/log")";; esac

# quickjs tier without the transformed tree: clear exit-2 error
# naming the one-time build step.
mv build/quickjs build/quickjs.bak
out="$(PATH="$launcher_dir" "$NODE" bin/seq.mjs run examples/todos.seq 2>&1)" && status=0 || status=$?
mv build/quickjs.bak build/quickjs
[ "$status" -eq 2 ] || fail "quickjs-no-tree launcher exited $status, expected 2"
case "$out" in *"no QuickJS build tree"*) ;; *) fail "quickjs-no-tree error unclear: $out";; esac

# No runtime at all: clear exit-2 error naming what was searched.
out="$(PATH=/nonexistent "$NODE" bin/seq.mjs run examples/todos.seq 2>&1)" && status=0 || status=$?
[ "$status" -eq 2 ] || fail "no-runtime launcher exited $status, expected 2"
case "$out" in *"no JS runtime found on PATH"*) ;; *) fail "no-runtime error unclear: $out";; esac

# --- foreign handles (host codata on the JS backend) -------------------
# A `host` declaration compiles to access on globalThis.__seq_host;
# a host harness installs the record and evaluates the script.
FOREIGN_JS="$(mktemp)"
"$NODE" "$ARTIFACT" js --out "$FOREIGN_JS" examples/foreign.seq >/dev/null 2>&1 \
  || fail "js emit of examples/foreign.seq failed"
out="$("$NODE" examples/host_foreign.mjs "$FOREIGN_JS")" \
  || fail "node host harness for examples/foreign.seq failed"
[ "$out" = "2" ] || fail "node foreign example printed '$out', expected 2"

# --- direct QuickJS (real qjs binary, if available) -------------------
# SEQ_QJS overrides detection; otherwise look on PATH.
QJS="${SEQ_QJS:-$(command -v qjs || command -v quickjs || true)}"
if [ -n "$QJS" ]; then
  QJS_ENTRY="$(ls build/quickjs/seq_compiler/gleam@@private_main_*.mjs build/quickjs/seq_compiler/js_entry.mjs 2>/dev/null | head -1 || true)"
  [ -n "$QJS_ENTRY" ] || fail "no QuickJS entry in build/quickjs/seq_compiler"
  # qjs's default stack overflows on the lexer's recursive
  # do_scan; the node tier gets --stack-size=16384 for the same
  # reason in bin/seq.mjs.
  "$QJS" --std --stack-size=16777216 "$QJS_ENTRY" run examples/todos.seq 2>/dev/null \
    | grep -qx 1 || fail "direct qjs run of todos.seq did not print 1"
  "$QJS" --std --stack-size=16777216 "$QJS_ENTRY" run --trusted -c '1 + 2 * 3' 2>/dev/null \
    | grep -qx 9 || fail "direct qjs -c run did not print 9"
  "$QJS" --std --stack-size=16777216 examples/host_foreign_qjs.mjs "$FOREIGN_JS" 2>/dev/null \
    | grep -qx 2 || fail "direct qjs foreign example did not print 2"
  [ "$(echo '42' | "$QJS" --std --stack-size=16777216 "$QJS_ENTRY" run - 2>/dev/null)" = "42" ] \
    || fail "direct qjs stdin run did not print 42"
  # The launcher's quickjs tier end-to-end.
  qjs_dir="$(mktemp -d)"
  ln -s "$QJS" "$qjs_dir/qjs"
  [ "$(PATH="$qjs_dir" "$NODE" bin/seq.mjs run examples/todos.seq 2>/dev/null)" = "1" ] \
    || fail "launcher quickjs tier did not run todos.seq to 1"
  rm -rf "$qjs_dir"
else
  echo "note: no qjs/quickjs binary on PATH (set SEQ_QJS to test direct QuickJS)"
fi

# --- run/eval ----------------------------------------------------------

# A program evaluated to a printed value through the interpreter.
assert_run "$NODE" "30" run examples/basics.seq
assert_run "$NODE" "42" eval examples/effects.seq
assert_run "$NODE" "1" run examples/todos.seq

# Every example also runs in the sandbox.
for example in basics codata data effects macros records todos; do
  assert_run "$NODE" "$(timeout 10 "$NODE" "$ARTIFACT" run examples/$example.seq 2>/dev/null)" \
    run --runtime quickjs examples/$example.seq
done

echo "seq-cli-check: all assertions passed"
