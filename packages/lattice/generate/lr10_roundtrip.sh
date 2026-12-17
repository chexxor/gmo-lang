#!/usr/bin/env bash
# LR10: parse(to_text(program)) == program over all 32 corpus programs.
#
# The lattice suite has no EYG parser of its own: adding `eyg_parser` to its
# gleam.toml is a new gleam.toml dependency, and the goal's hard constraint
# forbids new ones (the LR4 Review recorded the same boundary). So the
# property runs as an external differential check - the same shape as
# corpus_ir_snapshot.sh, which this check also leans on:
#
#   1. the dump test (test/lattice/lr10_dump_test.gleam) prints each corpus
#      program's text-notation rendering between `@@LR10 <id>` markers;
#   2. this script feeds every rendering to the CLI's `eyg parse`;
#   3. each result is compared against the snapshot's canonical dag_json
#      (verified byte-in-sync with this CLI over all 32 on 2026-12-16).
#
# A program PASSES when `eyg parse` accepts the rendering and the produced
# dag_json equals the snapshot byte for byte. The failure list IS the fix
# list (P2.9): every failure is printed with its reason; the gate is an
# empty list, or every remaining exception recorded with a reason in
# lattice.md's Review.
#
# Usage:
#   bash packages/lattice/generate/lr10_roundtrip.sh            # run the suite
#   bash packages/lattice/generate/lr10_roundtrip.sh --dump LOG # reuse a log
#
# Needs: the lattice package built (`gleam test` compiles it), the CLI at
# packages/gleam_cli/dist/eyg (override with $EYG), python3.
set -uo pipefail

root="$(cd "$(dirname "$0")/../../.." && pwd)"
pkg="$root/packages/lattice"
EYG="${EYG:-$root/packages/gleam_cli/dist/eyg}"

dump=""
if [ "${1:-}" = "--dump" ]; then
  dump="${2:?--dump needs a log file path}"
else
  [ -x "$EYG" ] || { echo "no CLI at $EYG (set \$EYG)" >&2; exit 2; }
  log="$(mktemp /tmp/lr10_dump.XXXXXX.txt)"
  echo "running the lattice suite for the dump (the morph echo makes it slow)..." >&2
  (cd "$pkg" && gleam test --target javascript) > "$log" 2>&1
  dump="$log"
fi

python3 - "$dump" "$pkg/test/lattice/corpus_ir_snapshot.gleam" "$EYG" <<'PY'
import json
import re
import subprocess
import sys
import tempfile

dump_path, snapshot_path, eyg = sys.argv[1], sys.argv[2], sys.argv[3]

# --- the dump: @@LR10 <id> ... @@END-LR10 blocks (ANSI stripped) ----------
ansi = re.compile(r"\x1b\[[0-9;]*m")
blocks = {}
order = []
current = None
lines = []
for line in ansi.sub("", open(dump_path, encoding="utf-8", errors="replace").read()).splitlines():
    line = line.rstrip("\n")
    m = re.match(r"^@@LR10 (\S+)$", line)
    if m:
        current, lines = m.group(1), []
        continue
    if line == "@@END-LR10" and current is not None:
        blocks[current] = "\n".join(lines)
        order.append(current)
        current = None
        continue
    if current is not None:
        lines.append(line)

# --- the snapshot: id -> escaped dag_json ----------------------------------
snap_text = open(snapshot_path, encoding="utf-8").read()
entries = dict(
    re.findall(r'#\(\n    "([^"]+)",\n    "(.*?)",\n  \),', snap_text, re.S)
)

def unescape(s):
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == "\\" and i + 1 < len(s):
            m = {"\\": "\\", '"': '"', "n": "\n", "r": "\r", "t": "\t"}.get(s[i + 1])
            if m is not None:
                out.append(m)
                i += 2
                continue
        out.append(c)
        i += 1
    return "".join(out)

# --- the property -----------------------------------------------------------
failures = []
passed = 0
for pid in order:
    canonical = entries.get(pid)
    if canonical is None:
        failures.append((pid, "program not in the snapshot"))
        continue
    canonical = unescape(entries[pid])
    with tempfile.NamedTemporaryFile(
        mode="w", suffix=".eyg", delete=False
    ) as handle:
        handle.write(blocks[pid])
        handle.write("\n")
        path = handle.name
    result = subprocess.run(
        [eyg, "parse", path], capture_output=True, text=True
    )
    if result.returncode != 0:
        first_error = next(
            (l for l in result.stderr.splitlines() if l.strip()), "no diagnostic"
        )
        failures.append((pid, "parse refused: " + first_error))
        continue
    produced = result.stdout.strip()
    if produced != canonical:
        failures.append((pid, "parsed IR differs from the snapshot"))
        continue
    passed += 1

missing = [pid for pid in entries if pid not in blocks]
for pid in missing:
    failures.append((pid, "no dump block in the suite output"))

for pid, reason in failures:
    print(f"FAIL {pid}: {reason}")
print(f"{passed} passed, {len(failures)} failures")
sys.exit(1 if failures else 0)
PY