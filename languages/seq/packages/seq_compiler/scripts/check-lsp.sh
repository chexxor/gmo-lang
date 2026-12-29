#!/usr/bin/env bash
# check-lsp.sh - the `seq lsp` end-to-end check: build the BEAM package,
# then drive the real server over stdio (scripts/lsp_e2e.mjs).
#
# Runs alongside the gleam gates (CONTRIBUTING.md): it exercises the
# stdio shell (seq_compiler/lsp_main) and the framing, which the
# in-process tests in test/seq/lsp_test.gleam cannot reach.
set -euo pipefail

cd "$(dirname "$0")/.."
gleam build --warnings-as-errors
node scripts/lsp_e2e.mjs
