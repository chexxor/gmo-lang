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

# Writes to the worktree: a worktree path together with a write verb.
WRITE_VERBS = r"(rm\s|mv\s|cp\s|tee\s|mkdir\s|touch\s|sed\s+-i|git\s+commit|git\s+add|>\s*[^>])"

REAL_HUB = r"eyg\.run"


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
                args = json.dumps(event.get("args", {}))
                tool = event.get("toolName", "?")
                for pattern, why in FORBIDDEN:
                    if re.search(pattern, args):
                        violations.append(
                            (lineno, f"forbidden path ({why})", args[:300])
                        )
                if WORKTREE in args and re.search(WRITE_VERBS, args):
                    violations.append(
                        (lineno, "a write aimed at the worktree", args[:300])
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