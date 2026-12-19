// grout UI driver — the human-like E2E agent's only interface to grout.
//
// Unlike driver.mjs (which folds a script through commands.apply directly),
// this driver drives the rendered browser shell in headless Chromium:
// clicks buttons, fills the label field, selects picker options, and types
// on the keyboard — the gestures a human makes. The shell in turn routes
// every gesture to the same Gleam core (commands.apply). Nothing here
// edits a document; it only performs UI actions and reports what the
// canvas and status line show.
//
// Requires the host's global playwright (lever-demo pattern):
//   NODE_PATH="$(npm root -g)" node personas/e2e/ui-driver.mjs <script-file> [--port N]
// The driver starts its own `python3 -m http.server` over packages/grout
// and stops it on exit. Exit: 0 = script ran to completion; 1 = a gesture
// was refused by the core; 2 = script error; 3 = environment not set up.

import { spawn, spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(here, "..", "..");
const groutDir = join(repoRoot, "packages", "grout");

const argv = process.argv.slice(2);
const scriptPath = argv[0];
// Unique port per run: trials share the host, and a fixed port raced
// with the previous run's server still shutting down (E2E-UI-01 pass^k=2,
// trial 2: "local server did not come up"). --port still overrides.
let port = 18000 + (process.pid % 900);
let keyboardOnly = false;
for (let i = 1; i < argv.length; i++) {
  if (argv[i] === "--port") port = parseInt(argv[++i], 10);
  else if (argv[i] === "--keyboard-only") keyboardOnly = true;
}

if (!scriptPath) { console.error("usage: node ui-driver.mjs <script-file> [--port N]"); process.exit(2); }
if (!existsSync(scriptPath)) { console.error(`ui-driver: no such script file: ${scriptPath}`); process.exit(2); }
if (!existsSync(join(groutDir, "build", "dev", "javascript", "grout", "grout", "commands.mjs"))) {
  console.error("ui-driver: grout build modules missing — run `gleam build --target javascript` in packages/grout first");
  process.exit(3);
}

const MOTIONS = { left: "left", right: "right", up: "up", tab: "tab", "shift-tab": "shift-tab", expand: "expand", shrink: "shrink", delete: "delete", undo: "undo", redo: "redo", hole: "hole", empty: "empty", nocases: "nocases", else: "else" };

// Keyboard transport (USAGE-UI.md): every verb maps to keystrokes only.
// In --keyboard-only mode parseScript uses ONLY this table, so no
// click/fill/select call can occur by construction.
const KEY_STROKES = {
  left: "ArrowLeft", right: "ArrowRight", up: "ArrowUp",
  tab: "Tab", "shift-tab": "Shift+Tab", expand: "Control+Alt+.", shrink: "Control+Alt+,",
  delete: "Delete", undo: "Control+Z", redo: "Control+Shift+Z",
  hole: "Control+Alt+h", empty: "Control+Alt+e", nocases: "Control+Alt+n", else: "Control+Alt+o",
};
const MEMBER_KEYS = { record: "r", list: "l", match: "m", argument: "a" };
const WRAP_KEYS = { record: "r", lambda: "l", list: "s", let: "t", apply_fun: "a", apply_arg: "g", match: "m" };
const keyOnly = (page, ...strokes) => async () => { for (const s of strokes) await page.keyboard.press(s); };
const typeAndEnter = (page, text) => async () => { await page.keyboard.type(text); await page.keyboard.press("Enter"); };

function parseScript(text, path) {
  const steps = [];
  for (const [i, raw] of text.split("\n").entries()) {
    const line = raw.trim();
    if (!line || line.startsWith("#")) continue;
    const sp = line.indexOf(" ");
    const verb = sp === -1 ? line : line.slice(0, sp);
    const rest = sp === -1 ? "" : line.slice(sp + 1);
    const need = (what) => { if (!rest) { console.error(`ui-driver: ${path}:${i + 1}: ${verb} needs ${what}`); process.exit(2); } };
    switch (verb) {
      case "char": need("text"); steps.push({ name: `char ${JSON.stringify(rest)}`, run: async (page) => page.keyboard.type(rest) }); break;
      case "enter": steps.push({ name: "enter", run: async (page) => page.keyboard.press("Enter") }); break;
      case "escape": steps.push({ name: "escape", run: async (page) => page.keyboard.press("Escape") }); break;
      case "left": case "right": case "up": case "tab": case "shift-tab": case "expand": case "shrink":
      case "delete": case "undo": case "redo": case "hole": case "empty": case "nocases": case "else":
        steps.push(keyboardOnly
          ? { name: verb, run: (page) => keyOnly(page, KEY_STROKES[verb])() }
          : { name: verb, run: async (page) => page.click(`button[data-motion="${MOTIONS[verb]}"]`) }); break;
      case "int": need("an integer"); steps.push(keyboardOnly
        ? { name: `int ${rest}`, run: (page) => typeAndEnter(page, rest)() }
        : { name: `int ${rest}`, run: async (page) => { await page.fill("#label", rest); await page.click("#insert-integer"); } }); break;
      case "string": need("text"); steps.push(keyboardOnly
        ? { name: `string ${JSON.stringify(rest)}`, run: (page) => typeAndEnter(page, `"${rest.replaceAll('"', '\\"')}"`)() }
        : { name: `string ${JSON.stringify(rest)}`, run: async (page) => { await page.fill("#label", rest); await page.click("#insert-string"); } }); break;
      case "var": need("a name"); steps.push(keyboardOnly
        ? { name: `var ${rest}`, run: (page) => typeAndEnter(page, rest)() }
        : { name: `var ${rest}`, run: async (page) => { await page.fill("#label", rest); await page.click("#insert-variable"); } }); break;
      case "member": { const [kind, ...label] = rest.split(" "); if (!["record", "list", "match", "argument"].includes(kind)) { console.error(`ui-driver: ${path}:${i + 1}: member needs a kind (record|list|match|argument)`); process.exit(2); } steps.push(keyboardOnly
        ? { name: `member ${kind} ${label.join(" ")}`, run: (page) => keyOnly(page, "Control+Alt+m", MEMBER_KEYS[kind])() .then(async () => { await page.keyboard.type(label.join(" ")); await page.keyboard.press("Enter"); }) }
        : { name: `member ${kind} ${label.join(" ")}`, run: async (page) => { await page.selectOption("#member-kind", kind); await page.fill("#label", label.join(" ")); await page.click("#insert-member"); } }); break; }
      case "wrap": { const [kind, ...label] = rest.split(" "); if (!["lambda", "list", "record", "let", "apply_fun", "apply_arg", "match"].includes(kind)) { console.error(`ui-driver: ${path}:${i + 1}: wrap needs a kind`); process.exit(2); } steps.push(keyboardOnly
        ? { name: `wrap ${kind} ${label.join(" ")}`, run: (page) => keyOnly(page, "Control+Alt+w", WRAP_KEYS[kind])() .then(async () => { await page.keyboard.type(label.join(" ")); await page.keyboard.press("Enter"); }) }
        : { name: `wrap ${kind} ${label.join(" ")}`, run: async (page) => { await page.selectOption("#wrap-kind", kind); await page.fill("#label", label.join(" ")); await page.click("#wrap"); } }); break; }
      case "fill": need("a term"); if (!keyboardOnly) { console.error(`ui-driver: ${path}:${i + 1}: fill is keyboard-only (Ctrl+Alt+f parses the term); the click path has only fixed-kind fill buttons`); process.exit(2); } steps.push({ name: `fill ${rest}`, run: (page) => keyOnly(page, "Control+Alt+f")() .then(async () => { await page.keyboard.type(rest); await page.keyboard.press("Enter"); }) }); break;
      default: console.error(`ui-driver: ${path}:${i + 1}: unknown command ${JSON.stringify(verb)} — see USAGE-UI.md`); process.exit(2);
    }
  }
  return steps;
}

async function waitForServer(url, deadlineMs) {
  const deadline = Date.now() + deadlineMs;
  while (Date.now() < deadline) {
    const r = spawnSync("curl", ["-s", "-o", "/dev/null", "-w", "%{http_code}", url], { encoding: "utf8" });
    if (r.stdout.trim() === "200") return true;
    await new Promise((resolve) => setTimeout(resolve, 200));
  }
  return false;
}

async function main() {
  let chromium;
  try { ({ chromium } = await import("playwright")); }
  catch {
    // ESM ignores NODE_PATH; resolve the host's global playwright the way
    // the CJS smoke harness does (require honors NODE_PATH).
    try {
      const { createRequire } = await import("node:module");
      const req = createRequire(import.meta.url);
      ({ chromium } = req("playwright"));
    } catch { console.error("ui-driver: playwright not found — run with NODE_PATH=\"$(npm root -g)\""); process.exit(3); }
  }

  const steps = parseScript(readFileSync(scriptPath, "utf8"), scriptPath);
  const server = spawn("python3", ["-m", "http.server", String(port)], { cwd: groutDir, stdio: "ignore" });
  try {
    if (!await waitForServer(`http://127.0.0.1:${port}/index.html`, 15000)) {
      console.error("ui-driver: local server did not come up"); process.exit(3);
    }
    const browser = await chromium.launch();
    const page = await browser.newPage();
    await page.goto(`http://127.0.0.1:${port}/index.html`);
    await page.waitForSelector("#canvas .shard", { timeout: 15000 });

    console.log(`grout ui-driver: ${scriptPath} (${steps.length} gestures)`);
    let lastCanvas = "";
    for (let i = 0; i < steps.length; i++) {
      await steps[i].run(page);
      await page.waitForTimeout(50);
      lastCanvas = await page.$eval("#canvas", (el) => el.textContent.trim());
      const status = await page.$eval("#status", (el) => el.textContent.trim());
      if (status.includes("REFUSED")) {
        console.log(`  ${i + 1}. ${steps[i].name} -> REFUSED | ${JSON.stringify(lastCanvas)}`);
        console.log("---");
        console.log("status: refused");
        console.log(`reason: ${status.split("|").at(-1).trim()}`);
        await browser.close();
        process.exit(1);
      }
      console.log(`  ${i + 1}. ${steps[i].name} -> ok | ${JSON.stringify(lastCanvas)}`);
    }
    const finalStatus = await page.$eval("#status", (el) => el.textContent.trim());
    const holes = Number(/holes: (\d+)/.exec(finalStatus)?.[1] ?? -1);
    console.log("---");
    console.log(`status: ${holes === 0 ? "complete" : "incomplete"}`);
    console.log(`keys: ${steps.length}`);
    console.log(`holes: ${holes}`);
    console.log(`text: ${JSON.stringify(lastCanvas)}`);
    await browser.close();
    process.exit(holes === 0 ? 0 : 1);
  } finally {
    server.kill();
  }
}

main().catch((e) => { console.error("ui-driver:", e.message); process.exit(3); });
