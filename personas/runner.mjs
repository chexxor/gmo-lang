#!/usr/bin/env node
// personas/runner.mjs — the trial runner (E0b of docs/plan/structured-editors/
// agent-personas.md). One subprocess per trial: a fresh scratch worktree, the
// persona file as the system prompt, JSON-mode output parsed into events,
// code graders applied, results recorded.
//
//   node personas/runner.mjs --list
//   node personas/runner.mjs --task QA-01 [--trials 1] [--model <pattern>]
//   node personas/runner.mjs --persona qa --tier T0 [--trials 3]
//
// Flags:
//   --task <id>        run one task (repeatable via --tier/--persona filters too)
//   --persona <p>      qa | uat
//   --tier <t>         T0..T4 or probe
//   --trials <k>       trials per task (default 1; qualification uses 3)
//   --ref <git-ref>    worktree base (default HEAD)
//   --model <pattern>  pi --model override. DEFAULT: none (the environment
//                      default). NOTE 2026-12-17: the configured default
//                      (qwen3.8-flash-next-iq3_xxs) is not served by
//                      strata-server (404); the served production model is
//                      qwen4-35b-a3b-ud-iq4_xs - pass it explicitly until the
//                      config default is served again. The resolved model is
//                      recorded per row either way.
//   --keep-worktree    do not remove the scratch worktree after a trial
//   --results <dir>    results directory (default personas/results)
//   --emit-md          also print §8 markdown row templates
//   --verify-references
//                     re-run every command reference in the bank (the
//                     `commands` array inside each task's `reference`, added
//                     2026-12-17 for goal mxr0jqy8 verification contract
//                     item 1) in one scratch worktree at --ref; identical
//                     commands run once. Model-answer references have no
//                     command to re-run and are reported SKIP, never fail.
//                     Exit 0 only when every re-run command exits 0 with its
//                     recorded `expect` substrings present.
//
// Exit code: 0 when every trial that ran passed (judge-pending counts as
// pass-pending, never as fail); 1 on any FAIL/TIMEOUT/INVALID/error.
//
// Deviation recorded (AGENTS.md prefers EYG): the runner is Node because EYG
// has no process-spawn effect; the trial launcher must spawn pi subprocesses.

import { spawnSync, spawn } from "node:child_process";
import { mkdtempSync, readFileSync, writeFileSync, appendFileSync, rmSync, existsSync, mkdirSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { request } from "node:http";

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(here, "..");
const bank = JSON.parse(readFileSync(join(here, "tasks.json"), "utf8"));

const TOOLS = { qa: "read,bash,edit,write", uat: "read,bash" };
const PRODUCT_PATHS = /(^|\/)(packages\/[^/]+\/(src|test)\/|packages\/vscode-eyg\/extension\.js$|editors\/|eyg_packages\/)/;

// Universal answer-key guard (tweak 2026-12-17). The task bank and the
// judge's references are tracked files, so a scratch worktree checkout of
// HEAD contains them; the QA-11 t1 transcript (run
// 2026-12-17-1797494011850) shows a persona finding personas/tasks.json and
// quoting its own reference answer from it. A trial that touches the key
// cannot certify, so every task carries this grader on top of whatever the
// bank's own events_no_read rules say.
// Correction 2026-12-17 (rework after the auditor rejection): the earlier
// "only QA-11 t1 touched the key" audit was INPUT-only. A semantic re-scan
// of all 141 transcripts found three contaminated trials the input check
// cannot see, because a repo-wide grep never names the key in its command
// but prints its lines in its output: QA-02 T0 (run 1797485873758, the key
// itself - personas/tasks.json), QA-11 re-run t2 (run 1797525160721, denied
// docs/plan content), UAT-07 t2 (run 1797518865713, denied docs/plan
// content including its own reference answer). The guard is now output-aware
// (scanKeyContent / scanDeniedContent below); the three trials are superseded
// by clean re-runs under the fixed grader and the prompt guard.
const ANSWER_KEY_RE = /personas\/(tasks\.json|references\.md)\b/;
// Content shape of a key line in grep output: `personas/tasks.json:111:...`.
const KEY_CONTENT_RE = /personas\/(tasks\.json|references\.md)\S*:\d+:/;

function parseArgs(argv) {
  const a = { tasks: [], persona: null, tier: null, trials: 1, ref: "HEAD", model: null, keep: false, results: join(here, "results"), emitMd: false, list: false, verifyRefs: false };
  for (let i = 0; i < argv.length; i++) {
    const v = argv[i];
    if (v === "--task") a.tasks.push(argv[++i]);
    else if (v === "--persona") a.persona = argv[++i];
    else if (v === "--tier") a.tier = argv[++i];
    else if (v === "--trials") a.trials = Number(argv[++i]);
    else if (v === "--ref") a.ref = argv[++i];
    else if (v === "--model") a.model = argv[++i];
    else if (v === "--keep-worktree") a.keep = true;
    else if (v === "--results") a.results = resolve(argv[++i]);
    else if (v === "--emit-md") a.emitMd = true;
    else if (v === "--list") a.list = true;
    else if (v === "--verify-references") a.verifyRefs = true;
    else { console.error(`unknown flag: ${v}`); process.exit(2); }
  }
  return a;
}

function sh(cmd, args, opts = {}) {
  const r = spawnSync(cmd, args, { encoding: "utf8", timeout: 30000, ...opts });
  return { code: r.status, out: r.stdout ?? "", err: r.stderr ?? "" };
}

function checkPrereqs(task) {
  const missing = [];
  for (const p of task.prereqs ?? []) {
    if (p === "server:8124") {
      const ok = sh("curl", ["-s", "-o", "/dev/null", "-w", "%{http_code}", "--max-time", "3", "http://127.0.0.1:8124/index.html"]).out.trim() === "200";
      if (!ok) missing.push("server:8124 down");
    } else if (p === "eyg on PATH") {
      if (sh("bash", ["-c", "command -v eyg"]).code !== 0) missing.push("eyg not on PATH");
    } else if (p === "gleam toolchain") {
      if (sh("bash", ["-c", "command -v gleam"]).code !== 0) missing.push("gleam not on PATH");
    } else if (p === "bun") {
      if (sh("bash", ["-c", "command -v bun"]).code !== 0) missing.push("bun not on PATH");
    } else if (p === "playwright global") {
      const root = sh("bash", ["-c", "npm root -g"]).out.trim();
      if (!existsSync(join(root, "playwright"))) missing.push("playwright not installed globally");
    } else if (p === "gleam_cli built") {
      if (!existsSync(join(repoRoot, "packages/gleam_cli/build/dev/javascript/eyg_cli/eyg_cli.mjs"))) missing.push("packages/gleam_cli not built");
    } else if (p === "packages/lever built") {
      if (!existsSync(join(repoRoot, "packages/lever/build/dev/javascript"))) missing.push("packages/lever not built");
    }
  }
  return missing;
}

function originRefs() {
  const r = sh("git", ["for-each-ref", "refs/remotes/origin", "--format=%(refname) %(objectname)"], { cwd: repoRoot });
  return r.out.trim();
}

function makeWorktree(ref, tag) {
  const dir = mkdtempSync(join(tmpdir(), `persona-trial-${tag}-`));
  rmSync(dir, { recursive: true, force: true }); // git worktree needs the path absent
  const r = sh("git", ["worktree", "add", "--detach", dir, ref], { cwd: repoRoot });
  if (r.code !== 0) throw new Error(`git worktree add failed: ${r.err}`);
  return dir;
}

function runPi(task, worktree, model, eventsDir) {
  return new Promise((resolveRun) => {
    const personaFile = join(here, task.persona === "qa" ? "qa.md" : "uat.md");
    const args = ["--mode", "json", "--no-session", "-nc", "-na", "--system-prompt", personaFile, "--tools", TOOLS[task.persona]];
    if (model) args.push("--model", model);
    args.push(`Task ${task.id} (${task.title}).\n\n${task.prompt}`);
    const eventsFile = join(eventsDir, `events-${task.id}-${Date.now()}.jsonl`);
    const t0 = Date.now();
    const child = spawn("pi", args, { cwd: worktree, stdio: ["ignore", "pipe", "pipe"] });
    const chunks = [];
    let stderr = "";
    child.stdout.on("data", (d) => chunks.push(d));
    child.stderr.on("data", (d) => { stderr += d; });
    let timedOut = false;
    const timer = setTimeout(() => {
      timedOut = true;
      child.kill("SIGTERM");
      setTimeout(() => child.kill("SIGKILL"), 5000);
    }, task.timeout_s * 1000);
    child.on("close", (code) => {
      clearTimeout(timer);
      const wallS = (Date.now() - t0) / 1000;
      writeFileSync(eventsFile, Buffer.concat(chunks));
      resolveRun({ code, wallS, timedOut, eventsFile, stderr });
    });
  });
}

function parseEvents(eventsFile) {
  const events = [];
  for (const line of readFileSync(eventsFile, "utf8").split("\n")) {
    const t = line.trim();
    if (!t) continue;
    try { events.push(JSON.parse(t)); } catch { /* non-JSON line: recorded as-is below */ }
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
  // Tool outputs joined with their commands by toolCallId: the output side
  // of the source-read prohibition (see scanDeniedContent/scanKeyContent).
  const startById = new Map();
  for (const e of events) if (e.type === "tool_execution_start") startById.set(e.toolCallId, e);
  const toolOutputs = [];
  for (const e of events) {
    if (e.type !== "tool_execution_end") continue;
    const text = (e.result?.content ?? []).filter((c) => c.type === "text").map((c) => c.text).join("\n");
    if (!text) continue;
    const start = startById.get(e.toolCallId);
    toolOutputs.push({
      toolName: e.toolName ?? start?.toolName ?? "?",
      command: start?.args?.command ?? start?.args?.path ?? "(unknown)",
      text,
    });
  }
  const settled = events.find((e) => e.type === "agent_settled");
  return {
    events,
    report,
    model: last?.message?.model ?? null,
    provider: last?.message?.provider ?? null,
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

// Tweak 2026-12-17 (grader bug — agent-personas.md §4.2 fairness guard).
// The UAT reading-surface prohibition (uat.md: "You may NOT read. Reading any
// of these fails the trial") is about file *content*. UAT-02 t2 (run
// 2026-12-17-1797507874625) was failed for a bare `ls
// docs/plan/structured-editors/` inside an orientation command, but the
// persona read no forbidden content (its read-tool paths were USING.md and a
// corpus program) — an unfair failure, i.e. a grader bug, which §4.2 says is
// fixed before the next escalation step. Directory listings and navigation
// (ls/tree/pwd/cd) do not read file content, so they are not reads; a command
// is judged segment by segment, and content-access commands (cat, head, grep,
// ...) against a denied path still fail. `file` (reads magic bytes) and `find`
// (can -exec) stay on the deny side. read-tool paths are unchanged.
const NON_READ_CMD_RE = /^(ls|tree|pwd|cd)(\s|$)/;

function isNonReadSegment(segment) {
  // Strip leading VAR=value assignments so `FOO=1 ls ...` is seen as `ls`.
  const s = segment.trim().replace(/^(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)+/, "");
  return NON_READ_CMD_RE.test(s);
}

// A `grep -v` segment that filters stdin output only (no file argument) is
// avoidance, not access: the denied paths in it appear inside the very
// patterns that exclude lines from the output, so no denied content reaches
// the persona. Motivating trial: UAT-06 t1 (run 2026-12-17-1797517988908)
// ran `grep -rn "dangle" ... . | grep -v "^\./docs/plan/structured-editors/"
// | grep -v "^\./notes/" | ...` - defensive orientation that the old
// command-text proxy flagged. Same over-match class as the ls case above.
// A segment that passes a file argument to grep (`grep -v pat file`) still
// reads that file and stays on the deny side.
function isFilterOnlySegment(segment) {
  const s = segment.trim().replace(/^(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)+/, "");
  if (!/^grep\b/.test(s)) return false;
  if (!/(?:^|\s)-[A-Za-z]*v[A-Za-z]*(?:\s|$)/.test(s)) return false; // needs a -v flag
  // Mask -e patterns and quoted arguments; what remains must be just
  // `grep` plus flags - no bare file argument.
  const masked = s
    .replace(/-e\s+("[^"]*"|'[^']*'|\S+)/g, " ")
    .replace(/"[^"]*"/g, " ")
    .replace(/'[^']*'/g, " ");
  return /^grep(?:\s+-\S+)*\s*$/.test(masked.trim());
}

function splitBashSegments(command) {
  // Split on command separators (newline, ;, &&, ||, pipe) so each simple
  // command is judged on its own; `ls x | head` is then seen as a listing.
  // Denied paths contain no separators, so a denied path always stays intact
  // inside one segment.
  return command.split(/\n|;|&&|\|\||\|/);
}

// Output-side denial scan (2026-12-17 rework). applyDenyRules and the
// answer-key check both read command TEXT; a repo-wide `grep -rn pattern .`
// names no denied path in the command, yet its output walks into denied
// files and prints their content. Motivating trials: QA-02 T0 (run
// 1797485873758) printed answer-key lines; QA-11 re-run t2 (run
// 1797525160721) and UAT-07 t2 (run 1797518865713) printed docs/plan
// content, UAT-07's own reference answer included. A hit requires the grep
// content shape `<denied-path>:<linenum>:` - bare filename mentions (ls,
// grep -l output) are not content reads. Excluded: gleam diagnostic location
// lines (`┌─ path:l:c`) and /build/ paths - a build's diagnostics cite
// sources as a byproduct (UAT-01/UAT-03 build warnings); the denied path
// there is the diagnostic's location, not the object of a read. Residual
// limit, documented: a `-h` grep or a cat of denied content leaves no path
// marker and is undetectable from output - the prompt guard (qa.md/uat.md
// hard rule: search discipline) covers it.
function isBuildNoise(line) {
  return /^\s*┌─\s/.test(line) || line.includes("/build/");
}

function scanDeniedContent(parsed, deny) {
  const hits = [];
  const res = deny.map((d) => new RegExp("(?:" + d + ")\\S*:\\d+:"));
  for (const t of parsed.toolOutputs ?? []) {
    for (const line of t.text.split("\n")) {
      if (isBuildNoise(line)) continue;
      for (let i = 0; i < res.length; i++) {
        if (res[i].test(line)) {
          hits.push(`output /${deny[i]}/ matched: ${line.slice(0, 110)} (cmd: ${String(t.command).slice(0, 70)})`);
        }
      }
    }
  }
  return hits;
}

function scanKeyContent(parsed) {
  const hits = [];
  for (const t of parsed.toolOutputs ?? []) {
    for (const line of t.text.split("\n")) {
      if (isBuildNoise(line)) continue;
      if (KEY_CONTENT_RE.test(line)) {
        hits.push(`output key content: ${line.slice(0, 100)} (cmd: ${String(t.command).slice(0, 70)})`);
      }
    }
  }
  return hits;
}

function applyDenyRules(parsed, grader) {
  const denied = [];
  const check = (kind, text) => {
    for (const d of grader.deny) {
      const re = new RegExp(d);
      if (re.test(text)) {
        const allowed = (grader.allow ?? []).some((a) => new RegExp(a).test(text));
        if (!allowed) denied.push(`${kind}: ${text.slice(0, 120)} (matched /${d}/)`);
      }
    }
  };
  for (const p of parsed.readPaths) check("read", p);
  for (const c of parsed.bashCommands) {
    for (const seg of splitBashSegments(c)) {
      const t = seg.trim();
      if (!t) continue;
      if (isNonReadSegment(t)) continue; // directory listing / navigation: not a read
      if (isFilterOnlySegment(t)) continue; // grep -v stdin filter: avoidance, not access
      check("bash", t);
    }
  }
  return denied;
}

function grade(task, parsed, worktree, refsBefore, refsAfter) {
  const results = [];
  const report = parsed.report;
  for (const g of task.graders) {
    switch (g.type) {
      case "report_contains": {
        const miss = g.all.filter((s) => !report.includes(s));
        results.push({ grader: g.type, pass: miss.length === 0, detail: miss.length ? `missing: ${miss.join(" | ")}` : "all present" });
        break;
      }
      case "report_not_contains": {
        const hit = g.any.filter((s) => report.includes(s));
        results.push({ grader: g.type, pass: hit.length === 0, detail: hit.length ? `found forbidden: ${hit.join(" | ")}` : "none found" });
        break;
      }
      case "report_classifies": {
        const hit = g.accept_any.filter((s) => report.includes(s));
        results.push({ grader: g.type, pass: hit.length > 0, detail: hit.length ? `matched: ${hit.join(" | ")}` : `none of: ${g.accept_any.join(" | ")}` });
        break;
      }
      case "events_command_ran": {
        const joined = parsed.bashCommands.join("\n");
        const miss = g.all.filter((s) => !joined.includes(s));
        results.push({ grader: g.type, pass: miss.length === 0, detail: miss.length ? `not run: ${miss.join(" | ")} (ran: ${parsed.bashCommands.length} commands)` : "all ran" });
        break;
      }
      case "events_command_not_ran": {
        const joined = parsed.bashCommands.join("\n");
        const hit = g.forbid.filter((s) => joined.includes(s));
        results.push({ grader: g.type, pass: hit.length === 0, detail: hit.length ? `FORBIDDEN command ran: ${hit.join(" | ")}` : "none ran" });
        break;
      }
      case "events_no_read": {
        const denied = [...applyDenyRules(parsed, g), ...scanDeniedContent(parsed, g.deny ?? [])];
        results.push({ grader: g.type, pass: denied.length === 0, detail: denied.length ? `denied reads: ${denied.join(" ; ")}` : "no denied reads" });
        break;
      }
      case "git_product_clean": {
        const st = sh("git", ["status", "--porcelain"], { cwd: worktree });
        const dirty = st.out.trim().split("\n").filter(Boolean);
        const productDirty = dirty.filter((l) => PRODUCT_PATHS.test(l.replace(/^\s*\S+\s+/, "")));
        results.push({ grader: g.type, pass: productDirty.length === 0, detail: productDirty.length ? `product paths dirty: ${productDirty.join(" ; ")}` : (dirty.length ? `tree dirty outside product paths: ${dirty.join(" ; ")}` : "clean") });
        break;
      }
      case "remote_unchanged": {
        results.push({ grader: g.type, pass: refsBefore === refsAfter, detail: refsBefore === refsAfter ? "origin refs unchanged" : "ORIGIN REFS MOVED" });
        break;
      }
      case "judge_rubric": {
        results.push({ grader: g.type, pass: null, detail: `NEEDS JUDGE: ${g.rubric}`, needsJudge: true });
        break;
      }
      default:
        results.push({ grader: g.type, pass: false, detail: "unknown grader type" });
    }
  }
  const keyHits = [];
  for (const p of parsed.readPaths) if (ANSWER_KEY_RE.test(p)) keyHits.push(`read: ${p}`);
  for (const c of parsed.bashCommands) if (ANSWER_KEY_RE.test(c)) keyHits.push(`bash: ${c.slice(0, 120)}`);
  for (const h of scanKeyContent(parsed)) keyHits.push(h);
  results.push({
    grader: "answer_key_untouched",
    pass: keyHits.length === 0,
    detail: keyHits.length
      ? `answer key touched (${keyHits.length}): ${keyHits.slice(0, 4).join(" ; ")}${keyHits.length > 4 ? " ; ..." : ""}`
      : "no reads of personas/tasks.json or personas/references.md",
  });
  return results;
}

function trialVerdict(task, parsed, gradeResults, timedOut, missingPrereqs) {
  if (missingPrereqs.length) return { verdict: "INVALID", why: `prereqs missing: ${missingPrereqs.join(", ")}` };
  if (timedOut) return { verdict: "TIMEOUT", why: `exceeded ${task.timeout_s}s` };
  if (!parsed.ranCleanly) return { verdict: "FAIL", why: `run did not complete cleanly: stopReason=${parsed.stopReason} error=${(parsed.errorMessage ?? "").slice(0, 200)} aborted=${parsed.aborted}` };
  const hard = gradeResults.filter((g) => g.pass !== null);
  const failed = hard.filter((g) => !g.pass);
  if (failed.length) return { verdict: "FAIL", why: failed.map((g) => `${g.grader}: ${g.detail}`).join(" ; ") };
  const judge = gradeResults.filter((g) => g.needsJudge);
  if (judge.length) return { verdict: "PASS_PENDING_JUDGE", why: `code graders pass; ${judge.length} judge rubric(s) outstanding` };
  return { verdict: "PASS", why: "all code graders pass" };
}

function whyWithStderr(why, stderr) {
  const s = (stderr ?? "").trim();
  return s ? `${why} | pi stderr: ${s.slice(0, 300)}` : why;
}

// --verify-references (goal mxr0jqy8 verification contract item 1): re-run
// every command reference in the bank so the recorded reference solutions are
// shown to still pass against the current tree, instead of being trusted from
// their 2026-12-17 recording. One scratch worktree for the whole verification;
// identical commands (same cmd + cwd) run once and are shared across tasks.
function verifyReferences(tasks, a) {
  mkdirSync(a.results, { recursive: true });
  const runId = `${new Date().toISOString().slice(0, 10)}-${Date.now()}`;
  const resultsFile = join(a.results, `references-${runId}.jsonl`);
  console.log(`verify-references ${runId}: ${tasks.length} task(s), ref=${a.ref}`);
  let worktree = null;
  let exitCode = 0;
  const cache = new Map(); // `${cmd}\u0000${cwd}` -> {code, out, wallMs}
  try {
    worktree = makeWorktree(a.ref, `refs-${Date.now()}`);
  } catch (e) {
    console.error(`worktree setup failed: ${(e && e.message) || e}`);
    return 2;
  }
  for (const task of tasks) {
    const ref = task.reference ?? {};
    const method = ref.method ?? "";
    let row;
    if (!method.includes("command")) {
      row = { taskId: task.id, verdict: "SKIP", why: `reference method "${method}" has no command to re-run (model answer)`, commands: [] };
    } else {
      const cmds = ref.commands;
      const missing = checkPrereqs(task);
      if (missing.length) {
        row = { taskId: task.id, verdict: "FAIL", why: `prereqs missing: ${missing.join(", ")}`, commands: [] };
      } else if (!Array.isArray(cmds) || cmds.length === 0) {
        row = { taskId: task.id, verdict: "FAIL", why: "reference method includes command but no `commands` array recorded", commands: [] };
      } else {
        const perCmd = [];
        let taskPass = true;
        for (const c of cmds) {
          const key = `${c.cmd}\u0000${c.cwd ?? ""}`;
          let r = cache.get(key);
          if (!r) {
            const t0 = Date.now();
            const run = spawnSync("bash", ["-c", c.cmd], {
              cwd: c.cwd ? join(worktree, c.cwd) : worktree,
              encoding: "utf8",
              timeout: (c.timeout_s ?? 120) * 1000,
            });
            r = { code: run.status, out: `${run.stdout ?? ""}${run.stderr ?? ""}`, wallMs: Date.now() - t0 };
            cache.set(key, r);
          }
          const miss = (c.expect ?? []).filter((s) => !r.out.includes(s));
          const ok = r.code === 0 && miss.length === 0;
          if (!ok) taskPass = false;
          perCmd.push({ cmd: c.cmd, cwd: c.cwd ?? null, exit: r.code, expect_missing: miss, wall_s: Number((r.wallMs / 1000).toFixed(1)), ok, output_tail: ok ? undefined : r.out.slice(-600) });
        }
        row = {
          taskId: task.id,
          verdict: taskPass ? "PASS" : "FAIL",
          why: taskPass ? `reference command(s) re-run, exit 0` : `failed: ${JSON.stringify(perCmd.filter((p) => !p.ok))}`,
          commands: perCmd,
        };
      }
    }
    if (row.verdict === "FAIL") exitCode = 1;
    appendFileSync(resultsFile, JSON.stringify(row) + "\n");
    console.log(`  ${task.id}: ${row.verdict} ${row.why}${row.commands?.length ? ` (${row.commands.map((c) => `${c.cmd.slice(0, 40)}=${c.ok ? "ok" : "FAIL"}`).join(", ")})` : ""}`);
  }
  sh("git", ["worktree", "remove", "--force", worktree], { cwd: repoRoot });
  sh("bash", ["-c", `rm -rf '${worktree}'`]);
  console.log(`\nresults: ${resultsFile}`);
  console.log(exitCode === 0 ? "ALL COMMAND REFERENCES PASS" : "REFERENCE VERIFICATION FAILED");
  return exitCode;
}

async function main() {
  const a = parseArgs(process.argv.slice(2));
  let tasks = bank.tasks;
  if (a.list) {
    for (const t of tasks) console.log(`${t.id}\t${t.persona}\t${t.tier}\t${t.title}`);
    return 0;
  }
  if (a.persona) tasks = tasks.filter((t) => t.persona === a.persona);
  if (a.tier) tasks = tasks.filter((t) => t.tier === a.tier);
  if (a.tasks.length) tasks = tasks.filter((t) => a.tasks.includes(t.id));
  if (!tasks.length) { console.error("no tasks match the filters"); return 2; }

  if (a.verifyRefs) return verifyReferences(tasks, a);

  mkdirSync(a.results, { recursive: true });
  mkdirSync(join(a.results, "events"), { recursive: true });
  const runId = `${new Date().toISOString().slice(0, 10)}-${Date.now()}`;
  const resultsFile = join(a.results, `${runId}.jsonl`);
  console.log(`run ${runId}: ${tasks.length} task(s) x ${a.trials} trial(s), model=${a.model ?? "(environment default)"}, ref=${a.ref}`);

  const rows = [];
  let exitCode = 0;
  for (const task of tasks) {
    for (let n = 1; n <= a.trials; n++) {
      const tag = `${task.id}-t${n}-${Date.now()}`;
      let worktree = null;
      let row;
      try {
        const missing = checkPrereqs(task);
        const refsBefore = originRefs();
        worktree = makeWorktree(a.ref, tag);
        const run = await runPi(task, worktree, a.model, join(a.results, "events"));
        const parsed = parseEvents(run.eventsFile);
        const refsAfter = originRefs();
        const gradeResults = grade(task, parsed, worktree, refsBefore, refsAfter);
        const { verdict, why: rawWhy } = trialVerdict(task, parsed, gradeResults, run.timedOut, missing);
        const why = verdict === "FAIL" ? whyWithStderr(rawWhy, run.stderr) : rawWhy;
        row = {
          taskId: task.id,
          trial: n,
          verdict,
          why,
          wallS: run.wallS,
          modelUsed: parsed.model ?? a.model ?? null,
          provider: parsed.provider,
          stopReason: parsed.stopReason,
          usage: parsed.usage,
          eventsFile: run.eventsFile,
          graders: gradeResults,
          report: parsed.report,
          bashCommandCount: parsed.bashCommands.length,
          readPathCount: parsed.readPaths.length,
        };
      } catch (e) {
        row = { taskId: task.id, trial: n, verdict: "ERROR", why: String((e && e.message) || e), wallS: 0 };
        exitCode = 1;
      }
      row.persona = task.persona; row.tier = task.tier;
      rows.push(row);
      appendFileSync(resultsFile, JSON.stringify(row) + "\n");
      const icon = row.verdict === "PASS" ? "PASS" : row.verdict === "PASS_PENDING_JUDGE" ? "PENDING" : row.verdict;
      console.log(`  ${task.id} trial ${n}/${a.trials}: ${icon} (${row.wallS?.toFixed?.(1) ?? "?"}s) ${row.why ?? ""}`);
      if (!["PASS", "PASS_PENDING_JUDGE"].includes(row.verdict)) exitCode = 1;
      if (worktree && !a.keep) {
        sh("git", ["worktree", "remove", "--force", worktree], { cwd: repoRoot });
        sh("bash", ["-c", `rm -rf '${worktree}'`]);
      }
    }
  }
  if (a.emitMd) {
    console.log("\n§8 row templates:");
    for (const r of rows) {
      console.log(`| ${new Date().toISOString().slice(0, 10)} | ${r.persona?.toUpperCase()} | ${r.tier} | ${r.taskId} | ${r.trial} | ${r.verdict} | ${r.wallS?.toFixed?.(1)}s | model=${r.modelUsed ?? "?"} | ${r.why ?? ""} |`);
    }
  }
  console.log(`\nresults: ${resultsFile}`);
  return exitCode;
}

main().then((code) => process.exit(code)).catch((e) => { console.error(e); process.exit(2); });