#!/usr/bin/env bash
# Byte-identity proof for the languages/eyg tree.
#
# languages/eyg/packages/ must be a byte-for-byte copy of the
# packages/ subtree at the commit pinned in languages/eyg/VENDORED.
# For every tracked file under packages/<name> at that commit, this
# script compares the file's blob sha with the sha of the copy in
# languages/eyg (git hash-object), and also fails on extra or
# missing files.
#
# Exits 0 only when languages/eyg is exactly upstream at the pin.
# If upstream moves, re-archive the package list at the new commit
# and update languages/eyg/VENDORED in the same change.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

PIN="$(sed -n 's/^- Commit: //p' languages/eyg/VENDORED)"
[ -n "$PIN" ] || { echo "check-language-eyg: no pinned commit in languages/eyg/VENDORED" >&2; exit 2; }
git cat-file -e "$PIN^{commit}" 2>/dev/null || {
  echo "check-language-eyg: pinned commit $PIN is not in this repository's history" >&2
  echo "  fetch it first: git fetch origin" >&2; exit 2; }

fail=0
for pkg_dir in languages/eyg/packages/*/; do
  pkg="${pkg_dir#languages/eyg/packages/}"
  pkg="${pkg%/}"
  # Tracked files at the pin, relative to the package root. NUL-
  # delimited so non-ASCII file names survive untouched.
  count=0
  while IFS= read -r -d '' full; do
    rel="${full#packages/$pkg/}"
    count=$((count + 1))
    vendored="languages/eyg/packages/$pkg/$rel"
    if [ ! -f "$vendored" ]; then
      echo "MISSING: $vendored" >&2; fail=1; continue
    fi
    want="$(git rev-parse "$PIN:$full")"
    got="$(git hash-object "$vendored")"
    if [ "$want" != "$got" ]; then
      echo "DIFFERS: $vendored (want $want, got $got)" >&2; fail=1
    fi
  done < <(git ls-tree -r -z --name-only "$PIN" -- "packages/$pkg")
  [ "$count" -gt 0 ] || { echo "MISMATCH: no tracked files for $pkg at $PIN" >&2; fail=1; }
  # Extra vendored files not tracked at the pin.
  while IFS= read -r -d '' vendored; do
    rel="${vendored#languages/eyg/packages/$pkg/}"
    if ! git cat-file -e "$PIN:packages/$pkg/$rel" 2>/dev/null; then
      echo "EXTRA: $vendored (not tracked at $PIN)" >&2; fail=1
    fi
  done < <(find "languages/eyg/packages/$pkg" -type f ! -path '*/build/*' -print0)
done

if [ "$fail" != 0 ]; then
  echo "check-language-eyg: FAIL - languages/eyg/packages/ is not byte-identical to $PIN" >&2
  exit 1
fi
echo "check-language-eyg: languages/eyg/packages/ byte-identical to $PIN ($(sed -n 's/^- Upstream ref: //p' languages/eyg/VENDORED))"
