#!/usr/bin/env bash
# Evidence for the entrypoint-split byte-identity criterion
# (.ai-work/entrypoint-split/STATE.md): overlay origin/main's
# `packages/gleam_cli/src/eyg/cli` and `src/eyg_cli.gleam` onto a
# scratch copy of this worktree's tracked files and attempt a build.
#
# If the overlay builds, byte-identity is achievable and the adapter
# is a shortcut. It does not build: the upstream closure calls
# `execute.State` with 2 arguments while the fork's loam/execute.gleam
# requires 6 (store/records/offline/lock), `parser.render_error`
# does not exist in the fork parser, and `compiler.to_js` has a
# different signature. Making the overlay build requires reverting
# the fork's loam/analysis/parser/compiler - deleting fork work the
# goal's constraints forbid discarding. Exits 0 when the build fails
# with those incompatibilities (evidence confirmed), 1 if it builds
# or fails for an unrelated reason.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git -C "$ROOT" archive HEAD | tar -x -C "$WORK"
git -C "$ROOT" archive origin/main \
  packages/gleam_cli/src/eyg/cli \
  packages/gleam_cli/src/eyg_cli.gleam | tar -x -C "$WORK"

LOG="$WORK/build.log"
( cd "$WORK/packages/gleam_cli" && timeout 280 gleam build >"$LOG" 2>&1 )
rc=$?
if [ "$rc" -eq 0 ]; then
  echo "byte-identity: overlay BUILDS - byte-identity is achievable" >&2
  exit 1
fi

ok=0
grep -q "execute.State(config.client.origin, cache.empty())" "$LOG" \
  && grep -q "Expected 6 arguments, got 2" "$LOG" && ok=1
grep -q "parser.render_error" "$LOG" && ok=1
grep -q "compiler.to_js" "$LOG" && ok=1
if [ "$ok" -eq 1 ]; then
  echo "byte-identity: overlay fails to build against fork dependencies"
  echo "  (execute.State arity 2 vs 6; parser.render_error missing;"
  echo "   compiler.to_js signature differs) - byte-identity infeasible"
  echo "  under the constraints; option A adapter stands."
  grep -m 3 "^error" "$LOG" | sed 's/^/    /'
  exit 0
fi

echo "byte-identity: overlay failed but not with the expected errors" >&2
sed -n '1,40p' "$LOG" >&2
exit 1
