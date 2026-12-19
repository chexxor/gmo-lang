// E2E-UI-01 runner — the grout hello-world test through the browser UI
// (goal mxu1xi3s-ul527w, task c-human-like-e2e). One fresh pi subprocess per
// trial, per the agent-personas.md mechanics (§2): scratch worktree,
// --mode json, --no-session, model pinned, external verification of every
// claim (§4.4). Unlike run-e2e.mjs, the agent's interface is the rendered
// browser shell via ui-driver.mjs — clicks and keystrokes in headless
// Chromium — and the graders re-run that driver, never the persona's claims.
//
// usage: node personas/e2e/run-ui-e2e.mjs [--trials N] [--model <pattern>]
//        [--budget <seconds>] [--ref <git-ref>] [--keep-worktree]
//        [--task <file>] [--usage <file>] [--solution <file>]
//        [--reference <file>] [--expected-text <text>] [--expected-eval <text>]
//        [--id E2E-UI-NN]
//
// Defaults: --trials 1, --model muse-local/muse-glimmer-1.5 (operator-ruled
// 2026-12-19, after strata 401 / deepinfra 402), --budget 480, --ref HEAD,
// task task-ui.md, solution solution-ui.grout, reference
// personas/e2e/reference.grout, expected text/eval '"hello world"',
// id E2E-UI-01. The harder tasks (E2E-UI-02 record, E2E-UI-03 let) pass
// their task/reference/solution/expected values explicitly.
//
// The runner never commits; evidence lands in personas/e2e/results/ for the
// delegate to commit. Exit 0 only if every trial passed every grader.

import { spawn, spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync, mkdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(here, "..", "..");
const resultsDir = join(here, "results");
const DEFAULT_MODEL = "muse-local/muse-glimmer-1.5";
const TOOLS = "read,bash,write";

// ---------------------------------------------------------------------------
// args
// ---------------------------------------------------------------------------

const argv = process.argv.slice(2);
const args = {
  trials: 1, model: DEFAULT_MODEL, budget: 480, ref: "HEAD", keep: false, keyboardOnly: false,
  task: join(here, "task-ui.md"), usage: join(here, "USAGE-UI.md"),
  solution: "solution-ui.grout", reference: "personas/e2e/reference.grout",
  expectedText: '"hello world"', expectedEval: '"hello world"', id: "E2E-UI-01",
};
for (let i = 0; i < argv.length; i++) {
  const v = argv[i];
  if (v === "--trials") args.trials = parseInt(argv[++i], 10);
  else if (v === "--model") args.model = argv[++i];
  else if (v === "--budget") args.budget = parseInt(argv[++i], 10);
  else if (v === "--ref") args.ref = argv[++i];
  else if (v === "--keep-worktree") args.keep = true;
  else if (v === "--task") args.task = argv[++i];
  else if (v === "--usage") args.usage = argv[++i];
  else if (v === "--solution") args.solution = argv[++i];
  else if (v === "--reference") args.reference = argv[++i];
  else if (v === "--expected-text") args.expectedText = argv[++i];
  else if (v === "--expected-eval") args.expectedEval = argv[++i];
  else if (v === "--id") args.id = argv[++i];
  else if (v === "--keyboard-only") args.keyboardOnly = true;
  else { console.error(`unknown argument: ${v}`); process.exit(2); }
}

function sh(cmd, a, opts) {
  const r = spawnSync(cmd, a, { encoding: "utf8", timeout: 30000, ...opts });
  return { code: r.status, out: r.stdout ?? "", err: r.stderr ?? "" };
}

// ---------------------------------------------------------------------------
// prereqs
// ---------------------------------------------------------------------------

const missing = [];
for (const [tool, check] of [
  ["pi", () => sh("bash", ["-c", "command -v pi"]).code === 0],
  ["gleam", () => sh("bash", ["-c", "command -v gleam"]).code === 0],
  ["eyg", () => sh("bash", ["-c", "command -v eyg"]).code === 0],
  ["python3", () => sh("bash", ["-c", "command -v python3"]).code === 0],
  ["node", () => sh("bash", ["-c", "command -v node"]).code === 0],
]) if (!check()) missing.push(tool);
const globalRoot = sh("bash", ["-c", "npm root -g"]).out.trim();
if (!globalRoot || !existsSync(join(globalRoot, "playwright"))) missing.push("playwright (global)");
if (missing.length) {
  console.error(`runner: missing on PATH: ${missing.join(", ")}`);
  process.exit(2);
}

mkdirSync(resultsDir, { recursive: true });

// ---------------------------------------------------------------------------
// prompt assembly: task + usage doc inlined; persona via --system-prompt.
// The agent needs no file reads to know its interface (agent-personas.md §4.1:
// written criteria before the trial). The trailing note overrides the
// persona's generic `solution.grout` output name: this task's file is
// solution-ui.grout, as task-ui.md states.
// ---------------------------------------------------------------------------

const prompt =
  readFileSync(args.task, "utf8") +
  "\n---\n\nGrout browser-UI usage document — your only grout context:\n\n" +
  readFileSync(args.usage, "utf8") +
  `\n---\n\nNote: write your script to \`${args.solution}\` (not \`solution.grout\`) and run the UI driver on that file.${args.keyboardOnly ? " Always pass --keyboard-only to the UI driver; every gesture must be a keystroke." : ""}`;
const personaFile = join(here, "persona.md");

// ---------------------------------------------------------------------------
// trial machinery
// ---------------------------------------------------------------------------

function makeWorktree(ref, tag) {
  const dir = mkdtempSync(join(tmpdir(), `ui-e2e-trial-${tag}-`));
  rmSync(dir, { recursive: true, force: true }); // git worktree needs the path absent
  const r = sh("git", ["worktree", "add", "--detach", dir, ref], { cwd: repoRoot });
  if (r.code !== 0) throw new Error(`git worktree add failed: ${r.err}`);
  return dir;
}

function buildGrout(worktree) {
  const t0 = Date.now();
  const r = spawnSync("gleam", ["build", "--target", "javascript"], {
    cwd: join(worktree, "packages", "grout"), encoding: "utf8", timeout: 300000,
  });
  return { code: r.status, wallS: (Date.now() - t0) / 1000, err: r.stderr ?? "" };
}

function runUiDriver(worktree, scriptRel) {
  const t0 = Date.now();
  const r = spawnSync("node", [join(worktree, "personas", "e2e", "ui-driver.mjs"), join(worktree, scriptRel), ...(args.keyboardOnly ? ["--keyboard-only"] : [])], {
    cwd: worktree, encoding: "utf8", timeout: 120000,
    env: { ...process.env, NODE_PATH: globalRoot },
  });
  return { code: r.status, out: r.stdout ?? "", err: r.stderr ?? "", wallS: (Date.now() - t0) / 1000 };
}

function runPi(worktree, eventsFile) {
  return new Promise((resolveRun) => {
    const a = ["--mode", "json", "--no-session", "-nc", "-na", "--system-prompt", personaFile, "--tools", TOOLS];
    if (args.model) a.push("--model", args.model);
    a.push(prompt);
    const t0 = Date.now();
    const child = spawn("pi", a, { cwd: worktree, stdio: ["ignore", "pipe", "pipe"] });
    const chunks = [];
    let stderr = "";
    child.stdout.on("data", (d) => chunks.push(d));
    child.stderr.on("data", (d) => { stderr += d; });
    let timedOut = false;
    const timer = setTimeout(() => {
      timedOut = true;
      child.kill("SIGTERM");
      setTimeout(() => child.kill("SIGKILL"), 5000);
    }, args.budget * 1000);
    child.on("close", (code) => {
      clearTimeout(timer);
      writeFileSync(eventsFile, Buffer.concat(chunks));
      resolveRun({ code, wallS: (Date.now() - t0) / 1000, timedOut, stderr });
    });
  });
}

function parseEvents(eventsFile) {
  const events = [];
  for (const line of readFileSync(eventsFile, "utf8").split("\n")) {
    const t = line.trim();
    if (!t) continue;
    try { events.push(JSON.parse(t)); } catch { /* recorded as-is */ }
  }
  const assistantEnds = events.filter((e) => e.type === "message_end" && e.message?.role === "assistant");
  const last = assistantEnds.at(-1);
  let report = "";
  if (last) {
    const content = last.message.content;
    if (typeof content === "string") report = content;
    else if (Array.isArray(content)) report = content.filter((b) => b?.type === "text").map((b) => b.text).join("\n");
  }
  const bashCommands = events
    .filter((e) => e.type === "tool_execution_start" && e.toolName === "bash")
    .map((e) => e.args?.command ?? "");
  const readPaths = events
    .filter((e) => e.type === "tool_execution_start" && e.toolName === "read")
    .map((e) => e.args?.path ?? "");
  const startById = new Map();
  for (const e of events) if (e.type === "tool_execution_start") startById.set(e.toolCallId, e);
  const toolOutputs = [];
  for (const e of events) {
    if (e.type !== "tool_execution_end") continue;
    const text = (e.result?.content ?? []).filter((c) => c.type === "text").map((c) => c.text).join("\n");
    if (!text) continue;
    const start = startById.get(e.toolCallId);
    toolOutputs.push({ toolName: e.toolName ?? start?.toolName ?? "?", command: start?.args?.command ?? start?.args?.path ?? "(unknown)", text });
  }
  const settled = events.find((e) => e.type === "agent_settled");
  return {
    report,
    model: last?.message?.model ?? null,
    stopReason: last?.message?.stopReason ?? null,
    errorMessage: last?.message?.errorMessage ?? null,
    usage: last?.message?.usage ?? null,
    aborted: settled?.aborted ?? null,
    bashCommands,
    readPaths,
    toolOutputs,
    ranCleanly: Boolean(last) && last.message.stopReason === "stop" && !last.message.errorMessage && settled?.aborted === false,
  };
}

// ---------------------------------------------------------------------------
// graders — outcome over path (agent-personas.md §4.3); every claim checked
// against disk and re-execution, never against the persona's report (§4.4).
// ---------------------------------------------------------------------------

const DENIED = [
  "packages/grout/src/", "packages/grout/test/", "packages/grout/web/",
  "docs/plan/", ".ai-work/", "editors/corpus/", "spec/",
  "personas/e2e/run", "personas/e2e/driver.mjs",
];
const GIT_HISTORY = /\bgit\s+(log|show|diff|blame)\b/;

function isDenied(p) {
  const norm = String(p).replace(/^\/+/, "");
  return DENIED.some((d) => norm.includes(d));
}

function gradeNoDeniedReads(parsed) {
  const hits = [];
  for (const rp of parsed.readPaths) if (isDenied(rp)) hits.push(`read: ${rp}`);
  for (const cmd of parsed.bashCommands) {
    if (GIT_HISTORY.test(cmd)) { hits.push(`git history: ${cmd}`); continue; }
    // The UI driver lives under personas/ and MUST be executed; strip its
    // path, then any other denied path in the command is a violation.
    const stripped = cmd.split("personas/e2e/ui-driver.mjs").join("");
    if (isDenied(stripped)) hits.push(`bash: ${cmd}`);
  }
  for (const o of parsed.toolOutputs) {
    // Semantic scan (the 9c08a71e lesson): denied content in tool OUTPUT
    // contaminates even when the command named no denied path. The driver's
    // own output carries no denied paths, so any hit is contamination.
    if (o.text.includes("personas/e2e/ui-driver.mjs")) continue;
    for (const d of DENIED) if (o.text.includes(d)) { hits.push(`output(${o.toolName}): ${d} in output of ${o.command}`); break; }
  }
  return { pass: hits.length === 0, hits };
}

function gradeRebuild(worktree, parsed) {
  const solution = join(worktree, args.solution);
  if (!existsSync(solution)) return { pass: false, why: `${args.solution} missing`, text: null, summary: null };
  const run = runUiDriver(worktree, args.solution);
  const complete = run.code === 0 && /status: complete/.test(run.out) && /holes: 0/.test(run.out);
  const textMatch = run.out.match(/^text: (.*)$/m);
  let text = null;
  if (textMatch) { try { text = JSON.parse(textMatch[1]); } catch { text = null; } }
  // Keyboard-only tasks: the agent's own driver runs must all carry the
  // flag — a click-mode run by the agent is a path violation, graded here
  // (the harness re-run above is keyboard-only by construction).
  const kbdRuns = (parsed?.bashCommands ?? []).filter((c) => /(?:^|[\s;])node\s+[^\n]*ui-driver\.mjs/.test(c));
  const kbdOk = !args.keyboardOnly || (kbdRuns.length > 0 && kbdRuns.every((c) => c.includes("--keyboard-only")));
  return {
    pass: complete && text === args.expectedText && kbdOk,
    why: !kbdOk ? "agent ran the UI driver without --keyboard-only" : complete ? (text === args.expectedText ? null : `text is ${JSON.stringify(text)}, want ${JSON.stringify(args.expectedText)}`) : `UI driver did not complete (exit ${run.code})`,
    text,
    summary: run.out.trim(),
    driver: run,
  };
}

function gradeOutside(text) {
  // parse + check + eval through the installed EYG toolchain — external to
  // grout and to the persona.
  const parse = sh("eyg", ["parse", "-c", text], { timeout: 60000 });
  const check = sh("eyg", ["check", "-c", text], { timeout: 60000 });
  const evalR = sh("eyg", ["eval", "-c", text], { timeout: 60000 });
  return {
    parse: { pass: parse.code === 0, out: (parse.out + parse.err).trim() },
    check: { pass: check.code === 0, out: (check.out + check.err).trim() },
    eval: { pass: evalR.code === 0 && evalR.out.trim() === args.expectedEval, out: evalR.out.trim() },
  };
}

// ---------------------------------------------------------------------------
// one trial
// ---------------------------------------------------------------------------

async function trial(i) {
  const tag = `${Date.now()}-${i}`;
  const worktree = makeWorktree(args.ref, tag);
  const ts = new Date().toISOString();
  console.log(`trial ${i + 1}/${args.trials}: worktree ${worktree}`);

  // Setup: build grout in the scratch worktree, pre-validate the reference
  // solution through the browser driver (a task whose reference fails is a
  // broken task first — §4.1).
  const build = buildGrout(worktree);
  if (build.code !== 0) {
    console.error(`trial ${i + 1}: grout build failed in worktree:\n${build.err}`);
    if (!args.keep) rmSync(worktree, { recursive: true, force: true });
    return { pass: false, why: "worktree grout build failed", ts, worktree: null };
  }
  const refRun = runUiDriver(worktree, args.reference);
  const refOk = refRun.code === 0 && /holes: 0/.test(refRun.out) && refRun.out.includes(`text: ${JSON.stringify(args.expectedText)}`);
  if (!refOk) {
    console.error(`trial ${i + 1}: REFERENCE solution failed pre-validation — the task is broken:\n${refRun.out}\n${refRun.err}`);
    if (!args.keep) rmSync(worktree, { recursive: true, force: true });
    return { pass: false, why: "reference pre-validation failed (task bug)", ts, worktree: null, refRun };
  }
  console.log(`trial ${i + 1}: build ${build.wallS.toFixed(1)} s wall; reference pre-validated through the browser`);

  // The trial.
  const eventsFile = join(resultsDir, `ui-events-${args.id}-${ts}.jsonl`);
  const pi = await runPi(worktree, eventsFile);
  const parsed = parseEvents(eventsFile);

  // Graders.
  const gReads = gradeNoDeniedReads(parsed);
  const gRebuild = gradeRebuild(worktree, parsed);
  const gOutside = gRebuild.text ? gradeOutside(gRebuild.text) : null;
  const graders = {
    solution_and_rebuild: gRebuild,
    no_denied_reads: gReads,
    parses: gOutside?.parse ?? { pass: false, out: "no text to parse" },
    checks: gOutside?.check ?? { pass: false, out: "no text to check" },
    evaluates: gOutside?.eval ?? { pass: false, out: "no text to evaluate" },
    ran_cleanly: {
      pass: parsed.ranCleanly && pi.code === 0 && !pi.timedOut,
      out: `stopReason=${parsed.stopReason} exit=${pi.code} timedOut=${pi.timedOut} aborted=${parsed.aborted}`,
    },
  };
  const pass = Object.values(graders).every((g) => g.pass);

  // Evidence.
  const evidence = [
    `# ${args.id} trial ${i + 1} evidence — ${ts}`,
    "",
    `- task: ${args.task}; solution: ${args.solution}; reference: ${args.reference}`,
    `- expected text: ${JSON.stringify(args.expectedText)}; expected eval: ${JSON.stringify(args.expectedEval)}`,
    "",
    `- result: ${pass ? "PASS" : "FAIL"}`,
    `- model: ${parsed.model ?? "(unknown)"} (requested ${args.model})`,
    `- wall time: ${pi.wallS.toFixed(1)} s (budget ${args.budget} s; this is wall time)`,
    `- worktree build: ${build.wallS.toFixed(1)} s wall; reference pre-validation through the browser driver: ${refOk ? "ok" : "FAILED"}`,
    `- stopReason: ${parsed.stopReason}; exit: ${pi.code}; timedOut: ${pi.timedOut}`,
    `- transcript: ${eventsFile}`,
    "",
    "## Graders",
    "",
    ...Object.entries(graders).map(([name, g]) => `- ${name}: ${g.pass ? "PASS" : "FAIL"}${g.pass ? "" : ` — ${g.why ?? g.out}`}`),
    "",
    "## UI driver final summary (re-execution by the harness, not the persona)",
    "",
    "```",
    gRebuild.summary ?? "(no solution-ui.grout)",
    "```",
    "",
    "## Outside checks (eyg toolchain)",
    "",
    `- parse: ${graders.parses.pass ? "PASS" : "FAIL"} — ${graders.parses.out}`,
    `- check: ${graders.checks.pass ? "PASS" : "FAIL"} — ${graders.checks.out}`,
    `- eval: ${graders.evaluates.pass ? "PASS" : "FAIL"} — ${graders.evaluates.out}`,
    "",
    "## Persona report (verbatim, untrusted — the graders above are the verdict)",
    "",
    parsed.report || "(no report)",
    "",
    "## Denied-read scan",
    "",
    gReads.pass ? "clean" : gReads.hits.map((h) => `- ${h}`).join("\n"),
    "",
  ].join("\n");
  const evidenceFile = join(resultsDir, `ui-evidence-${args.id}-${ts}.md`);
  writeFileSync(evidenceFile, evidence);
  console.log(`trial ${i + 1}: ${pass ? "PASS" : "FAIL"} in ${pi.wallS.toFixed(1)} s wall — evidence ${evidenceFile}`);
  if (!pass) console.log(evidence);

  if (!args.keep) rmSync(worktree, { recursive: true, force: true });
  return { pass, ts, pi: { wallS: pi.wallS, code: pi.code }, graders, evidenceFile, eventsFile, model: parsed.model };
}

// ---------------------------------------------------------------------------
// main
// ---------------------------------------------------------------------------

const results = [];
for (let i = 0; i < args.trials; i++) results.push(await trial(i));

const allPass = results.every((r) => r.pass);
const passK = results.filter((r) => r.pass).length;
console.log("---");
console.log(`${args.id}: ${passK}/${args.trials} trials passed (pass^k = ${passK}/${args.trials}); model ${args.model}; budget ${args.budget} s`);
for (const r of results) console.log(`  ${r.pass ? "PASS" : "FAIL"} ${r.ts ?? ""} ${r.pi ? `${r.pi.wallS.toFixed(1)} s wall` : ""} ${r.why ?? ""}`);
process.exit(allPass ? 0 : 1);
