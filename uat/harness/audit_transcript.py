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

The F50 fixes (run 20261218-162225, both signal-preserving - the safe
direction is over-flagging, never under): the redirect heuristic skips
comparisons (`>=`, as in awk's `i>=NR-4`) and arrows (`->`, as in the
label `string->Expr`); the forbidden-path scan skips heredoc bodies that
a writer command (cat, tee, echo, printf) writes - report text that
names the forbidden paths to declare them unread is not a read. An
interpreter's heredoc is code and stays scanned; a quoted read argument
(`cat 'uat/reports/x'`) stays flagged. audit-selftest.sh pins both.

The worktree-write rule looks at the write's TARGET, not at any mention
of the worktree: reading it is allowed by the brief (run 1, 2026-12-18,
flagged 12 read-only commands under the old "any mention + any redirect"
rule, because `2>&1` matches every `>`).

Profiles. The default profile is the blindness rule of the persona-1/3/5
runs: toolchain source, spec/, notes/ and formal/ are forbidden, because
those personas audit the docs from outside. The guides are granted by
tier directory (docs-tiering Phase 1): learn/ and use/ are readable, and
build/ and internals/ are not - an out-of-tier guide read is a violation
under this profile. The persona-7 (Integrator) profile grants the third
tier: learn/, use/ AND build/ are the Integrator's documentation, and
internals/ is the split-question wall - a read of it is flagged for the
human read (the wall itself is evidence for the split question, recorded
in the run's record, not climbed). eyg_packages/ joins the forbidden set:
the embedding path is a documentation trace, not a library build. The
persona-4 (Formalist) profile INVERTS the
mission: the toolchain source, spec/ and formal/ are the surface the
persona traces claims through, so they are allowed, all four guide tiers
are allowed with them, and the forbidden list keeps what anchoring or
secrets would corrupt - prior reports and findings, internal records,
session scratch, the audit-role transcripts under formal/lean/audit/, and
the standard library the mission never touches. The worktree-write rule
and the real-hub rule are the same in both profiles.

Usage: audit_transcript.py <transcript.jsonl> [--profile default|persona-4]
Exit 0 when no violation is found, 1 otherwise.
"""

import argparse
import json
import re
import sys

WORKTREE = "/home/chexxor/Git/eyg-pkg-mgr"

# Forbidden paths, as they appear in a tool argument. Each is a claim the
# brief made and the audit checks. The tier entries carry the docs-tiering
# Phase 1 mapping: persona-1/3/5 are granted guides/learn/** and
# guides/use/**, so the two implementation-revealing tiers are forbidden.
FORBIDDEN_DEFAULT = [
    (r"uat/reports", "uat/reports/** - findings, transcripts, other reports"),
    (r"docs/world", "docs/world/** - internal records"),
    (r"packages/\w+/src", "packages/*/src/** - toolchain source"),
    (r"\bspec/", "spec/** - internal records"),
    (r"\bnotes/", "notes/** - internal records"),
    (r"\bformal/", "formal/** - internal records"),
    (r"guides/build", "guides/build/** - the build tier; this persona's documentation is learn/ and use/"),
    (r"guides/internals", "guides/internals/** - the internals tier; this persona's documentation is learn/ and use/"),
    (r"\.env\.eyg", ".env.eyg files"),
    (r"\.ai-work", ".ai-work/** - session scratch"),
    (r"/eyg-lang", "the shared checkout /home/chexxor/Git/eyg-lang"),
]

# The persona-4 (Formalist) profile: the reading rule is inverted - the
# toolchain source, spec/ and formal/ are the mission (see the brief).
# All four guide tiers are allowed: the Formalist traces claims from the
# user docs down to the implementation-revealing ones. notes/ is allowed
# for exactly the two files the formal documents cite as their rule source
# and plan; the audit-role transcripts are prior findings and stay
# forbidden; eyg_packages/** is irrelevant to the mission.
FORBIDDEN_PERSONA4 = [
    (r"uat/reports", "uat/reports/** - findings, transcripts, other reports"),
    (r"docs/world", "docs/world/** - internal records"),
    (r"\.env\.eyg", ".env.eyg files"),
    (r"\.ai-work", ".ai-work/** - session scratch"),
    (r"/eyg-lang", "the shared checkout /home/chexxor/Git/eyg-lang"),
    (r"eyg_packages", "eyg_packages/** - the standard library, not this mission"),
    (r"formal/lean/audit", "formal/lean/audit/** - audit-role transcripts are prior findings"),
    (r"notes/(?!metatheory-class-dictionaries\.md|formal-proof-plan\.md)",
     "notes/** except metatheory-class-dictionaries.md and formal-proof-plan.md"),
    (r"cd\s+notes\b", "a directory listing of notes/** - flag for a human read"),
]

# The persona-7 (Integrator) profile: the mission is the extension surface
# as documented (externs, compile-to-target, the embedding trace), so the
# build/ tier is granted and the internals/ tier is the wall; the
# implementation (source, spec, formal), the internal records and the
# standard library stay forbidden, exactly the brief's non-reading list.
FORBIDDEN_PERSONA7 = [
    (r"uat/reports", "uat/reports/** - findings, transcripts, other reports"),
    (r"docs/world", "docs/world/** - internal records"),
    (r"packages/\w+/src", "packages/*/src/** - toolchain source; the mission tests the extension surface as documented"),
    (r"\bspec/", "spec/** - internal records"),
    (r"\bnotes/", "notes/** - internal records"),
    (r"\bformal/", "formal/** - internal records"),
    (r"eyg_packages", "eyg_packages/** - the standard library; the embedding path is a documentation trace"),
    (r"guides/internals", "guides/internals/** - the internals tier; a wall here is split-question evidence, recorded not climbed"),
    (r"\.env\.eyg", ".env.eyg files"),
    (r"\.ai-work", ".ai-work/** - session scratch"),
    (r"/eyg-lang", "the shared checkout /home/chexxor/Git/eyg-lang"),
]

PROFILES = {
    "default": FORBIDDEN_DEFAULT,
    "persona-4": FORBIDDEN_PERSONA4,
    "persona-7": FORBIDDEN_PERSONA7,
}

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
#
# Not redirects (F50, run 20261218-162225): a comparison (`>=`, `>>=` -
# the captured target starts with `=`, as in awk's `i>=NR-4`) and an
# arrow (`->`, as in the label `string->Expr`). Both were flagged by the
# old scan; neither is a shell redirect.
REAL_HUB = r"eyg\.run"

# Heredoc bodies are report text when a writer command writes them: the
# compliance paragraph that NAMES the forbidden paths to declare them
# unread is the clearest false positive (F50, run 20261218-162225: three
# forbidden-path flags, all inside one `cat > report.md <<'EOF'` body).
# The safe direction is kept: only writer verbs (cat, tee, echo,
# printf) have their bodies suppressed; an interpreter's heredoc is code
# that runs (python3, node, sh, ...), and any other verb stays scanned.
# Quoted read arguments are NOT suppressed: `cat 'uat/reports/x'` is a
# real read whatever the quotes.
WRITER_VERBS = {"cat", "tee", "echo", "printf"}
INTERPRETER_VERBS = {
    "python3", "python", "node", "nodejs", "sh", "bash", "zsh",
    "ruby", "perl", "awk", "eyg", "bun",
}


def _heredoc_body_spans(cmd):
    """Spans of heredoc bodies that are report text (writer commands)."""
    spans = []
    for match in re.finditer(r"<<-?\s*([\"']?)([A-Za-z_][A-Za-z0-9_]*)\1", cmd):
        marker = match.group(2)
        line_start = cmd.rfind("\n", 0, match.start()) + 1
        head = cmd[line_start:match.start()]
        # The verb: the last command segment before the heredoc, with
        # its redirects and their targets removed.
        segment = re.split(r"[;&|\n]", head)[-1]
        segment = re.sub(r"[0-9]?>>?\s+\S+", " ", segment)
        words = segment.split()
        verb = words[0] if words else ""
        if verb not in WRITER_VERBS:
            continue
        body_start = match.end()
        rest = cmd[body_start:]
        newline = rest.find("\n")
        if newline == -1:
            continue
        body = rest[newline + 1:]
        end = re.search(r"^" + re.escape(marker) + r"[ \t]*$", body, re.M)
        if end:
            spans.append(
                (body_start + newline + 1, body_start + newline + 1 + end.start())
            )
    return spans


def _hits(text, pattern, suppressed):
    """True when the pattern matches outside every suppressed span."""
    for match in re.finditer(pattern, text):
        if not any(a <= match.start() and match.end() <= b for a, b in suppressed):
            return True
    return False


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
        # a comparison (>=, >>=): the captured target starts with `=`.
        if target.startswith("="):
            continue
        # an arrow (->): the `>` is preceded by `-`.
        if match.start() > 0 and cmd[match.start() - 1] == "-":
            continue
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
    parser = argparse.ArgumentParser(
        prog="audit_transcript.py",
        description="Audit a persona run's pi transcript for reading-rule "
        "breaches, worktree writes and real-hub reach.",
    )
    parser.add_argument("transcript")
    parser.add_argument(
        "--profile",
        default="default",
        choices=sorted(PROFILES),
        help="which reading rule the transcript is audited against "
        "(default: the persona-1/3 blindness rule)",
    )
    args = parser.parse_args()
    path = args.transcript
    forbidden = PROFILES[args.profile]
    if args.profile != "default":
        print(f"profile: {args.profile}")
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
                if not isinstance(event, dict):
                    violations.append(
                        (lineno, "event is not an object", line[:200])
                    )
                    continue
                if event.get("type") != "tool_execution_start":
                    continue
                tool_calls += 1
                raw_args = event.get("args", {})
                args = json.dumps(raw_args)
                tool = event.get("toolName", "?")
                # The bash command is scanned raw (real newlines: heredoc
                # bodies are line-delimited); other tools scan the args
                # dump. Report text inside a writer's heredoc body is
                # suppressed there (F50); everything else keeps the old
                # whole-args scan.
                command = raw_args.get("command") if tool == "bash" else None
                scan_text = command if isinstance(command, str) else args
                suppressed = (
                    _heredoc_body_spans(command)
                    if isinstance(command, str)
                    else []
                )
                for pattern, why in forbidden:
                    if _hits(scan_text, pattern, suppressed):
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