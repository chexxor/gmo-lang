#!/usr/bin/env python3
"""Rewrite relative guide links to absolute /guides/<slug> links.

Mirrors languages/gmo/packages/website/test/website/guides_test.gleam: slugs derive
from frontmatter `name` (spaces/_ -> '-', lowercase, trim). Relative
targets resolving to a guides/*.md become /guides/<slug> (any #anchor
is dropped: the gate does not accept anchors on absolute links).
Relative targets resolving to non-guide files are unwrapped to plain
text, since the gate accepts no other form for them.
"""
import os, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GUIDES = ROOT / "guides"

def slug_of(text):
    m = re.search(r"^name:\s*(.+)$", text, re.M)
    if not m:
        return None
    return m.group(1).strip().replace(" ", "-").replace("_", "-").lower()

slugs = {}  # resolved repo-relative path -> slug
for p in sorted(GUIDES.rglob("*.md")):
    s = slug_of(p.read_text())
    if s:
        slugs[str(p.relative_to(ROOT))] = s

LINK = re.compile(r"\[([^\]]*)\]\(([^)]*)\)")

def fix_line(line, src_dir):
    def repl(m):
        text, target = m.group(1), m.group(2)
        if target.startswith(("http", "mailto:", "#", "/guides")):
            if target.startswith("/guides/"):
                rest = target[len("/guides/"):]
                base = rest.split("#", 1)[0]
                if base in set(slugs.values()) and "#" in rest:
                    return f"[{text}](/guides/{base})"
            return m.group(0)
        # relative target
        path_part, _, anchor = target.partition("#")
        resolved = os.path.normpath(os.path.join(src_dir, path_part))
        rp = Path(resolved)
        if str(rp) in slugs:
            return f"[{text}](/guides/{slugs[str(rp)]})"
        if str(rp).endswith(".md") and not str(rp).startswith("guides/"):
            # Non-guide markdown file: keep the reference as plain text.
            return f"`{target}`"
        # Non-guide asset (examples, docs, ...): unwrap to plain text.
        return text
    return LINK.sub(repl, line)

changed = 0
for p in sorted(GUIDES.rglob("*.md")):
    lines = p.read_text().split("\n")
    out, in_fence = [], False
    for line in lines:
        if line.startswith("```"):
            in_fence = not in_fence
            out.append(line)
        elif in_fence:
            out.append(line)
        else:
            out.append(fix_line(line, str(p.parent.relative_to(ROOT))))
    if out != lines:
        p.write_text("\n".join(out))
        changed += 1
        print("rewrote", p.relative_to(ROOT))
print(f"{changed} files changed")
