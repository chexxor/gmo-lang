#!/usr/bin/env bash
# check.sh - extra checks for this package that the standard gleam
# loops cannot express. gate.sh runs it after format/build/test when
# present and executable.
#
# Here: the `seq lsp` stdio shells (BEAM and JavaScript) end to end.
set -euo pipefail

cd "$(dirname "$0")"
./check-lsp.sh
./check-lsp-js.sh
