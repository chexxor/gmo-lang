#!/usr/bin/env python3
"""Generate the lever LR-L4 perf corpus snapshot.

Reads every editors/corpus/large/*.eyg program - the stress tier, and the tier
M0's click-to-result latency was measured on (lever.md, "Large-program
latency", 112-151 ms at ~2400-3200 objects) - and writes
packages/lever/test/lever/lr4_perf_corpus.gleam with each program embedded as
a Gleam string literal. The snapshot is the live corpus at generation time, so
the standing latency test over it is a demonstration over the corpus.
Re-run after any corpus change:

  python3 <repo_root>/packages/lever/generate/lr4_perf_corpus.py \
    <repo_root> \
    packages/lever/test/lever/lr4_perf_corpus.gleam
"""
import os
import sys


def esc(s: str) -> str:
    out = []
    for ch in s:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        else:
            out.append(ch)
    return "".join(out)


def main() -> int:
    root, out_path = sys.argv[1], sys.argv[2]
    corpus_dir = os.path.join(root, "editors", "corpus", "large")
    entries = []
    for name in sorted(os.listdir(corpus_dir)):
        if not name.endswith(".eyg"):
            continue
        with open(os.path.join(corpus_dir, name), encoding="utf-8") as f:
            text = f.read()
        entries.append((f"large/{name[:-4]}", text))

    lines = []
    lines.append("//// GENERATED FILE - do not edit by hand.")
    lines.append("////")
    lines.append("//// Source: every editors/corpus/large/*.eyg program, embedded verbatim. The")
    lines.append("//// large tier is the stress tier and the one M0's click-to-result latency was")
    lines.append("//// measured on (lever.md, 112-151 ms at ~2400-3200 objects); the LR-L4 standing")
    lines.append("//// latency test over this snapshot is a demonstration over that tier.")
    lines.append("//// Regenerate after any corpus change:")
    lines.append("////")
    lines.append("////   python3 packages/lever/generate/lr4_perf_corpus.py <repo_root> \\")
    lines.append("////     packages/lever/test/lever/lr4_perf_corpus.gleam")
    lines.append("")
    lines.append("pub type Entry {")
    lines.append("  Entry(id: String, text: String)")
    lines.append("}")
    lines.append("")
    lines.append("pub const programs: List(Entry) = [")
    for path, text in entries:
        lines.append("  Entry(")
        lines.append(f'    id: "{path}",')
        lines.append(f'    text: "{esc(text)}",')
        lines.append("  ),")
    lines.append("]")
    lines.append("")

    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print(f"wrote {out_path} ({len(entries)} programs)")
    return 0


if __name__ == "__main__":
    sys.exit(main())