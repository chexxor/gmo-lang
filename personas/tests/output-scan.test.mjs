// Output-side denial scan tests for personas/runner.mjs (2026-12-17 rework).
// Functions and constants are extracted from the runner source at run time
// (same convention as segment-rules.test.mjs), so this test fails if the
// runner's rules drift.
//
// Motivating trials: QA-02 T0 (run 1797485873758 — answer-key content in a
// repo-wide grep's output), QA-11 re-run t2 (run 1797525160721 — denied
// docs/plan content), UAT-07 t2 (run 1797518865713 — its own reference
// answer). Exclusions verified against UAT-01/UAT-03 gleam build diagnostics
// (┌─ location lines and /build/ paths).
//
// Run: node personas/tests/output-scan.test.mjs   (exit 0 = all pass)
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
function grabConst(name) {
  const re = new RegExp("const " + name + " = .*?;");
  const m = src.match(re);
  if (!m) throw new Error(`cannot extract ${name} from runner.mjs`);
  return m[0];
}

const { scanDeniedContent, scanKeyContent } = eval(
  grabConst("KEY_CONTENT_RE") + "\n" +
  grab("isBuildNoise") + "\n" +
  grab("scanDeniedContent") + "\n" +
  grab("scanKeyContent") + "\n" +
  "({ scanDeniedContent, scanKeyContent })"
);

// The deny sets are read from the task bank so the test cannot drift from
// what the runner enforces.
const bank = JSON.parse(readFileSync(join(here, "..", "tasks.json"), "utf8"));
const uat07Deny = bank.tasks.find((t) => t.id === "UAT-07").graders.find((x) => x.type === "events_no_read").deny;
const qa11Deny = bank.tasks.find((t) => t.id === "QA-11").graders.find((x) => x.type === "events_no_read").deny;

const parsed = (lines, cmd = "grep -rn x .") => ({ toolOutputs: [{ toolName: "bash", command: cmd, text: lines.join("\n") }] });
const d = (lines, deny) => scanDeniedContent(parsed(lines), deny).length;
const k = (lines) => scanKeyContent(parsed(lines)).length;

const cases = [
  // Deny hits: grep content shape `<denied-path>:<linenum>:`.
  ["denied docs/plan content hit (UAT-07 t2 line)", d(["./docs/plan/structured-editors/uat-findings.md:13:| F-005 | lattice | after filling the seed..."], uat07Deny), 1],
  ["denied docs/plan content hit (QA-11 re-run t2 line)", d(["./docs/plan/structured-editors/uat-findings.md:10:| F-002 | weave | Wrap Selected..."], qa11Deny), 1],
  ["multiple denied lines each hit", d(["./docs/plan/structured-editors/quality.md:52:| 5 | lattice...", "./docs/plan/structured-editors/trunk.md:56:  deterministic generator"], uat07Deny), 2],
  // Non-hits.
  ["USING.md is allowed (lookahead in the UAT-07 deny)", d(["./docs/plan/structured-editors/USING.md:5:usage"], uat07Deny), 0],
  ["bare filename mention (no :linenum:) is not a content read", d(["./docs/plan/structured-editors/quality.md"], uat07Deny), 0],
  ["product source weave.md is not QA-11's denied planning doc", d(["./packages/gleam_interpreter/weave.md:1279:Wrap Selected in quotes"], qa11Deny), 0],
  ["gleam diagnostic location line excluded (UAT-03 build noise)", d(["    ┌─ /tmp/persona-trial-UAT-03-t1-x/packages/gleam_ir/src/eyg/ir/json_layout.gleam:229:44"], uat07Deny), 0],
  ["/build/ path excluded (dependency source in build output)", d(["/tmp/x/packages/gleam_cli/build/packages/gleb128/src/gleb128.gleam:249:18"], uat07Deny), 0],
  // Answer key.
  ["answer-key content hit (QA-02 T0 line)", k(['./personas/tasks.json:111:        "evidence": "command -v eyg -> /home/chexxor/.local/bin/eyg; eyg --version -> \'eyg dev\'",']), 1],
  ["answer-key bare mention is not a content read", k(["personas/tasks.json", "references.md", "tasks.json  5 +++"]), 0],
  ["key content inside a diagnostic line excluded", k(["    ┌─ personas/tasks.json:111:x"]), 0],
  ["unrelated JSON output passes", k(['{"type":"tool_execution_end","toolName":"bash"}']), 0],
];

let fail = 0;
for (const [label, actual, expected] of cases) {
  const ok = actual === expected;
  console.log(`${ok ? "PASS" : "FAIL"}  ${label}${ok ? "" : ` — got ${actual}, expected ${expected}`}`);
  if (!ok) fail++;
}
console.log(`${cases.length - fail}/${cases.length} output-scan cases pass`);
process.exit(fail === 0 ? 0 : 1);