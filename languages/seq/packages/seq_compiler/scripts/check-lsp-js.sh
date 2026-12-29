#!/usr/bin/env bash
# check-lsp-js.sh - the `seq lsp` end-to-end check against the
# JavaScript build (src/seq_compiler/js_lsp_main.gleam): build the JS
# target, then drive it over stdio (scripts/lsp_e2e.mjs js).
#
# Runs alongside scripts/check-lsp.sh (BEAM) in scripts/check.sh.
set -euo pipefail

cd "$(dirname "$0")/.."
gleam build --target javascript --warnings-as-errors
node scripts/lsp_e2e.mjs js
