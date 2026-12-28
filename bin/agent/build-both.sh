#!/usr/bin/env bash
# Build both CLI binaries, one per peer language:
#   eyg       -> dist/eyg  (languages/eyg/packages/ - a byte-for-byte
#                            copy of the upstream path-dependency
#                            closure at the pin in languages/eyg/
#                            VENDORED, proven identical by
#                            bin/agent/check-language-eyg.sh; never
#                            touched by fork code, so dist/eyg is a
#                            reference point for IR backwards compat)
#   gmo       -> dist/gmo  (languages/gmo/packages/gleam_cli's
#                            gmo_cli.gleam dispatcher)
#
# EYG_VERSION is pinned explicitly to the gleam_cli-* tag nearest
# each build's HEAD, with the -<distance>-g<sha> describe suffix
# stripped. Both builds share the toolchain but never the source:
# the eyg binary compiles only languages/eyg code, the gmo binary
# only languages/gmo code. Dialects are built on top of this tree
# (see gmo_cli.gleam); languages/eyg is read-only.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
EYG_PKG="$ROOT/languages/eyg/packages/gleam_cli"

usage() {
  echo "usage: $0 {eyg|gmo}" >&2
  exit 2
}

[ $# -eq 1 ] || usage

pin_version() { # repo ref -> gleam_cli-* tag value, suffix stripped
  local describe
  describe="$(git -C "$1" describe --tags --match 'gleam_cli-*' "$2" 2>/dev/null || true)"
  local version="${describe#gleam_cli-}"
  version="${version%%-*}"
  printf '%s' "${version:-dev}"
}

build_gmo() {
  local pkg="$ROOT/languages/gmo/packages/gleam_cli"
  local version
  version="$(pin_version "$ROOT" HEAD)"
  echo "build-both: gmo -> dist/gmo (EYG_VERSION=$version)"
  ( cd "$pkg" && gleam build )
  mkdir -p "$ROOT/dist"
  bun build "$pkg/build/dev/javascript/eyg_cli/gmo_cli.mjs" \
    --compile \
    --define EYG_VERSION="\"$version\"" \
    --footer="main();" \
    --outfile "$ROOT/dist/gmo"
  echo "build-both: wrote $ROOT/dist/gmo"
}

build_eyg() {
  # The reference build root: the languages/eyg tree at
  # languages/eyg/packages/, containing only upstream code at the
  # commit pinned in languages/eyg/VENDORED. Refresh deliberately
  # (git archive origin/main packages/<name>) and update the pin in
  # the same change; never edit the files in place.
  git -C "$ROOT" fetch origin --quiet
  local pin
  pin="$(sed -n 's/^- Commit: //p' "$ROOT/languages/eyg/VENDORED")"
  local version
  version="$(pin_version "$ROOT" "$pin")"
  echo "build-both: eyg -> dist/eyg (EYG_VERSION=$version, from languages/eyg at $pin)"
  mkdir -p "$ROOT/dist"
  ( cd "$EYG_PKG" && gleam build )
  bun build "$EYG_PKG/build/dev/javascript/eyg_cli/eyg_cli.mjs" \
    --compile \
    --define EYG_VERSION="\"$version\"" \
    --footer="main();" \
    --outfile "$ROOT/dist/eyg"
  echo "build-both: wrote $ROOT/dist/eyg"
}

case "$1" in
  eyg)      build_eyg ;;
  gmo)      build_gmo ;;
  *)        usage ;;
esac
