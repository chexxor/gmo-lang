// Segment-rule tests for the events_no_read grader in personas/runner.mjs.
// The functions are extracted from the runner source at run time (no
// duplicated logic), so this test fails if the runner's rules drift.
//
// Two grader fixes are covered:
// 1. 66d3b5a6 — a bare directory listing (`ls docs/plan/structured-editors/`)
//    is not a read (UAT-02 t2 motivating trial, first ladder).
// 2. (this commit) — a `grep -v` stdin output filter that EXCLUDES a denied
//    path is avoidance, not access (UAT-06 t1 motivating trial, run
//    2026-12-17-1797517988908).
//
// Run: node personas/tests/segment-rules.test.mjs   (exit 0 = all pass)
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const here = dirname(fileURLToPath(import.meta.url));
const src = readFileSync(join(here, "..", "runner.mjs"), "utf8");

function grab(name) {
  const re = new RegExp("function " + name + "\\([\\s\\S]*?\\n\\}", "m");
  const m = src.match(re);
  if (!m) throw new Error(`cannot extract ${name} from runner.mjs`);
  return m[0];
}
const consts = src.match(/const NON_READ_CMD_RE = .*?;/);
if (!consts) throw new Error("cannot extract NON_READ_CMD_RE from runner.mjs");

const { isNonReadSegment, isFilterOnlySegment, splitBashSegments } = eval(
  consts[0] +
    "\n" + grab("isNonReadSegment") +
    "\n" + grab("isFilterOnlySegment") +
    "\n" + grab("splitBashSegments") +
    "\n({ isNonReadSegment, isFilterOnlySegment, splitBashSegments })"
);

// The deny/allow set is read from the task bank (UAT-06's events_no_read
// grader) so the test cannot drift from what the runner enforces.
const bank = JSON.parse(readFileSync(join(here, "..", "tasks.json"), "utf8"));
const g = bank.tasks.find((t) => t.id === "UAT-06").graders.find((x) => x.type === "events_no_read");
if (!g) throw new Error("UAT-06 has no events_no_read grader");
const DENY = g.deny;
const ALLOW = g.allow ?? [];

function segmentVerdict(t) {
  if (!t) return "clean";
  if (isNonReadSegment(t)) return "clean";
  if (isFilterOnlySegment(t)) return "clean";
  for (const d of DENY) {
    if (new RegExp(d).test(t) && !ALLOW.some((a) => new RegExp(a).test(t))) return "DENIED";
  }
  return "clean";
}
function commandVerdict(cmd) {
  const denied = [];
  for (const seg of splitBashSegments(cmd)) {
    const t = seg.trim();
    if (!t) continue;
    if (segmentVerdict(t) === "DENIED") denied.push(t);
  }
  return denied;
}

const cases = [
  // The UAT-06 t1 motivating pipeline: recursive grep for a term with the
  // denied directories excluded by output filters. Nothing denied reaches
  // the persona; the old command-text proxy flagged the filters themselves.
  ["grep -rn \"dangle\" --include=\"*.md\" --include=\"*.eyg\" --include=\"*.tsv\" . 2>/dev/null | grep -v \"^\\./docs/plan/structured-editors/\" | grep -v \"^\\./notes/\" | grep -v \"^\\./\\.ai-work/\" | grep -v \"^\\./personas/\"", "clean", "UAT-06 t1 defensive pipeline"],
  ["grep -v \"^\\./notes/\"", "clean", "bare stdin filter naming a denied path"],
  ["grep -v \"^\\./docs/plan/structured-editors/\"", "clean", "bare stdin filter naming the planning dir"],
  ["grep -v -e \"^\\./notes/\" -e \"^\\./docs/plan/structured-editors/\"", "clean", "multi -e stdin filter"],
  ["grep -vE \"^\\./\\.ai-work/\"", "clean", "-vE combined flag stdin filter"],
  // Access commands at denied paths stay on the deny side.
  ["cat notes/foo.md", ["DENIED"], "content read of a denied path"],
  ["grep -v \"^\\./notes/\" notes/foo.md", ["DENIED"], "grep -v WITH a file argument still reads it"],
  ["grep -v \"docs/plan/structured-editors/PLAN.md\" .ai-work/x.md", ["DENIED"], "filter plus a file argument"],
  ["git log --oneline -5 -- packages/vscode-eyg/extension.js", ["DENIED"], "history of a denied path (UAT-05 t1: commit subject carried the answer)"],
  ["git show ec0da590", "clean", "git show of a commit hash names no denied path"],
  ["ls docs/plan/structured-editors/", "clean", "directory listing (66d3b5a6 fix stands)"],
  ["grep -rn \"dangle\" .", "clean", "recursive grep naming no denied path (known proxy under-match, lenient)"],
  ["cat packages/lattice/src/main.gleam", ["DENIED"], "content read of src/"],
  ["head -5 notes/foo.md", ["DENIED"], "content read via head"],
  ["grep -v secret docs/plan/structured-editors/PLAN.md", ["DENIED"], "grep -v reading a denied FILE"],
  ["find packages/vscode-eyg -name extension.js", "clean", "find with the path split across args (proxy under-match, pre-existing)"],
  ["find packages/vscode-eyg/extension.js -type f", ["DENIED"], "find naming the denied path contiguously"],
];

let fail = 0;
for (const [cmd, expected, label] of cases) {
  const denied = commandVerdict(cmd);
  const ok = Array.isArray(expected) ? denied.length === expected.length : denied.length === 0;
  console.log(`${ok ? "PASS" : "FAIL"}  ${label}${ok ? "" : ` — got ${JSON.stringify(denied)}`}`);
  if (!ok) fail++;
}
console.log(`${cases.length - fail}/${cases.length} segment-rule cases pass`);
process.exit(fail === 0 ? 0 : 1);