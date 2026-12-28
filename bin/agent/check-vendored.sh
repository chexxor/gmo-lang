#!/usr/bin/env bash
# Deprecated alias kept for callers that still invoke the old name
# (notably goal contracts written before the rename). The check itself
# lives in check-language-eyg.sh; this script only forwards to it.
exec "$(dirname "$0")/check-language-eyg.sh" "$@"
