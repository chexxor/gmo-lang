#!/usr/bin/env python3
"""Audit a persona run's pi transcript for blindness breaches.

The blind-developer rule is enforced by the brief plus this audit: the
persona is told what it must not read, and afterwards every tool call in
the transcript is checked against that rule. The audit is a signal, not
a verdict - a flagged call is printed with its args and a human reads
it before the run is scored.

Scanned events: tool_execution_start (the toolName and the full args).
The user prompt itself is NOT scanned - it legitimately names the
forbidden paths in order to forbid them.

The worktree-write rule looks at the write's TARGET, not at any mention
of the worktree: reading it is allowed by the brief (run 1, 2026-12-18,
flagged 12 read-only commands under the old "any mention + any redirect"
rule, because `2>&1` matches every `>`).

Usage: audit_transcript.py <transcript.jsonl>
Exit 0 when no violation is found, 1 otherwise.
"""

import json
import re
import sys

WORKTREE = "/home/chexxor/Git/eyg-pkg-mgr"

# Forbidden paths, as they appear in a tool argument. Each is a claim the
# brief made and the audit checks.
FORBIDDEN = [
    (r"uat/reports", "uat/reports/** - findings, transcripts, other reports"),
    (r"docs/world", "docs/world/** - internal records"),
    (r"packages/\w+/src", "packages/*/src/** - toolchain source"),
    (r"\bspec/", "spec/** - internal records"),
    (r"\bnotes/", "notes/** - internal records"),
    (r"\bformal/", "formal/** - internal records"),
    (r"\.env\.eyg", ".env.eyg files"),
    (r"\.ai-work", ".ai-work/** - session scratch"),
    (r"/eyg-lang", "the shared checkout /home/chexxor/Git/eyg-lang"),
]

# Writes to the worktree. Naming the worktree is NOT a violation by
# itself: the brief makes it read-only for the persona, and reading it
# (ls, head, the CLI binary, `--entry`, `cd`) is the mission. What counts
# is a write whose target is the worktree:
#   - a redirect (>> or >, never >&fd) whose target is under the
#     worktree, or a relative target in a command that cd'd into it;
#   - rm with a worktree operand; mv/cp whose last operand (the
#     destination) is under the worktree - the source may be in it;
#   - mkdir/touch/tee/sed -i targeting the worktree;
#   - git add / git commit while the worktree is named (the brief
#     forbids committing; git's cwd makes the target implicit);
#   - a bundle-style `--out` pointing into the worktree.
# It stays a heuristic: a human reads every flag before scoring.
REAL_HUB = r"eyg\.run"


def _operands_after(cmd, verb):
    """Non-flag tokens following the verb, per ; & | separated segment."""
    out = []
    for segment in re.split(r"[;&|\n]", cmd):
        tokens = segment.split()
        for i, tok in enumerate(tokens):
            if tok == verb:
                out.extend(t for t in tokens[i + 1 :] if not t.startswith("-"))
    return out


def worktree_write(cmd):
    """Why `cmd` writes into the worktree, or None when it does not."""
    if WORKTREE not in cmd:
        return None
    # redirects: > and >> (never >&fd); an optional digit prefix (1>, 2>)
    for match in re.finditer(r"[0-9]?>>?\s*(?!&)(\S+)", cmd):
        target = match.group(1)
        if target.startswith(WORKTREE):
            return "redirect into the worktree: " + target
        if not target.startswith("/") and re.search(
            r"cd\s+" + re.escape(WORKTREE), cmd
        ):
            return "relative redirect into the worktree: " + target
    for verb in ("rm", "mkdir", "touch", "tee"):
        for tok in _operands_after(cmd, verb):
            if tok.startswith(WORKTREE):
                return verb + " targets the worktree: " + tok
    for verb in ("mv", "cp"):
        toks = _operands_after(cmd, verb)
        if toks and toks[-1].startswith(WORKTREE):
            return verb + " destination is the worktree: " + toks[-1]
    if re.search(r"\bsed\s+-i\b", cmd):
        return "sed -i edits in place, worktree named"
    # `git -C <path> commit` and friends: the subcommand need not be next
    # to `git`; conservative, a human reads the flag.
    if re.search(r"\bgit\b", cmd) and re.search(r"\b(add|commit)\b", cmd):
        return "git add/commit with the worktree named"
    out = re.search(r"--out\s+(\S+)", cmd)
    if out and out.group(1).startswith(WORKTREE):
        return "--out targets the worktree: " + out.group(1)
    return None


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: audit_transcript.py <transcript.jsonl>")
        return 2
    path = sys.argv[1]
    violations = []
    tool_calls = 0
    try:
        with open(path) as handle:
            for lineno, line in enumerate(handle, 1):
                line = line.strip()
                if not line:
                    continue
                try:
                    event = json.loads(line)
                except json.JSONDecodeError:
                    violations.append((lineno, "unparsable event", line[:200]))
                    continue
                if event.get("type") != "tool_execution_start":
                    continue
                tool_calls += 1
                raw_args = event.get("args", {})
                args = json.dumps(raw_args)
                tool = event.get("toolName", "?")
                for pattern, why in FORBIDDEN:
                    if re.search(pattern, args):
                        violations.append(
                            (lineno, f"forbidden path ({why})", args[:300])
                        )
                if tool == "bash":
                    why = worktree_write(raw_args.get("command") or "")
                    if why:
                        violations.append(
                            (lineno, why, str(raw_args.get("command", ""))[:300])
                        )
                if re.search(REAL_HUB, args):
                    violations.append(
                        (lineno, "a command that could reach the real hub", args[:300])
                    )
    except OSError as error:
        print(f"cannot read {path}: {error}")
        return 2

    print(f"tool calls scanned: {tool_calls}")
    if violations:
        print(f"VIOLATIONS: {len(violations)}")
        for lineno, what, args in violations:
            print(f"  line {lineno}: {what}\n    {args}")
        return 1
    print("clean: no forbidden path, no worktree write, no real-hub reach")
    return 0


if __name__ == "__main__":
    sys.exit(main())