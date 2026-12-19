// grout UI smoke harness — drives the browser shell the way a human would:
// clicks buttons, types into the label field, reads the canvas/status.
// Not a package dependency: uses the host's globally installed playwright.
//
// Run (from packages/grout, app built with `gleam build --target javascript`):
//   python3 -m http.server 8125 &
//   NODE_PATH="$(npm root -g)" node demo/ui_smoke.cjs http://127.0.0.1:8125/index.html

const url = process.argv[2] || "http://127.0.0.1:8125/index.html";

async function main() {
  const { chromium } = require("playwright");
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const errors = [];
  page.on("pageerror", (e) => errors.push("pageerror: " + String(e)));
  page.on("console", (m) => { if (m.type() === "error") errors.push("console: " + m.text()); });

  await page.goto(url);
  await page.waitForSelector("#canvas .shard", { timeout: 15000 });

  const evidence = [];
  const log = (step, detail) => { evidence.push([step, detail]); console.log("[" + step + "] " + detail); };

  // Build {name: "A", age: 31} through the UI only (F-G1 in the browser).
  await page.click('button[data-motion="empty"]');
  await page.selectOption("#member-kind", "record");
  await page.fill("#label", "name");
  await page.click("#insert-member");
  await page.fill("#label", "A");
  await page.click("#insert-string");
  await page.fill("#label", "age");
  await page.click("#insert-member");
  await page.fill("#label", "31");
  await page.click("#insert-integer");

  const canvas = await page.$eval("#canvas", (el) => el.textContent.trim());
  const status = await page.$eval("#status", (el) => el.textContent.trim());
  log("record", `canvas=${JSON.stringify(canvas)} status=${JSON.stringify(status)}`);
  if (canvas !== '{name: "A", age: 31}') throw new Error("expected two-member record, got: " + canvas);
  if (!status.includes("holes: 0")) throw new Error("expected holes: 0, got: " + status);

  // The result panel is derived from the document (V5): a complete record shows.
  const panel = await page.$eval("#panel", (el) => el.textContent.trim());
  log("panel", panel);
  if (!panel) throw new Error("result panel is empty");

  // Keyboard: Tab then type a token at a fresh hole in a new document.
  await page.click("#new");
  await page.keyboard.type('"hi"');
  await page.keyboard.press("Enter");
  const typed = await page.$eval("#canvas", (el) => el.textContent.trim());
  log("keyboard", `canvas=${JSON.stringify(typed)}`);
  if (typed !== '"hi"') throw new Error("expected keyboard-built string, got: " + typed);

  // Corpus loader: a shipped program renders through the core projection.
  await page.selectOption("#corpus", "small/01_arith");
  await page.click("#load-corpus");
  const loaded = await page.$eval("#canvas", (el) => el.textContent.trim());
  log("corpus", `canvas=${JSON.stringify(loaded)}`);
  if (!loaded.includes("let x = 5")) throw new Error("corpus load did not render: " + loaded);

  if (errors.length) throw new Error("page errors: " + errors.join("; "));
  log("errors", "none");
  await browser.close();
  console.log("UI SMOKE PASS");
}

main().catch((e) => { console.error("UI SMOKE FAIL:", e.message); process.exit(1); });
