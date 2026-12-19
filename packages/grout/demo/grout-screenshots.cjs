// Grout screenshot harness — captures the browser shell in the same
// editor states as demo/hazel-survey.cjs, driven only through UI
// gestures (clicks, field fills, keystrokes), never DOM edits.
//
// Run (from packages/grout, after `gleam build --target javascript`):
//   python3 -m http.server 8125 &
//   NODE_PATH="$(npm root -g)" node demo/grout-screenshots.cjs [out-dir]
// Default out-dir: demo/screenshots/grout-before (pass
// demo/screenshots/grout-after after a visual change).

const { chromium } = require("playwright");
const fs = require("node:fs");
const path = require("node:path");

const url = process.argv[2] && !process.argv[2].includes("/") ? process.argv[2] : (process.argv[3] || "http://127.0.0.1:8125/index.html");
const outDir = process.argv[2] && process.argv[2].includes("/") ? process.argv[2] : (process.argv[4] || path.join(__dirname, "screenshots", "grout-before"));
fs.mkdirSync(outDir, { recursive: true });

async function main() {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
  await page.goto(url);
  await page.waitForSelector("#canvas .shard", { timeout: 15000 });
  const shot = (name) => page.screenshot({ path: path.join(outDir, name) });

  // 01 — empty root hole.
  await shot("01-empty-hole.png");

  // 02 — typing/selection: build !int_add(todo), cursor on the hole.
  await page.selectOption("#wrap-kind", "apply_fun");
  await page.fill("#label", "x");
  await page.click("#wrap");
  await page.keyboard.type("!int_add");
  await page.keyboard.press("Enter");
  await page.click('button[data-motion="right"]');
  await page.click('button[data-motion="right"]');
  await page.click('button[data-motion="right"]');
  await shot("02-typed-selection.png");

  // 03 — membrane: wrong-typed fill at the hole.
  await page.fill("#label", "hello");
  await page.click("#fill-string");
  await shot("03-membrane.png");

  // 04 — complete record.
  await page.click("#new");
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
  await shot("04-complete-record.png");

  // 05 — corpus program loaded.
  await page.selectOption("#corpus", "small/01_arith");
  await page.click("#load-corpus");
  await shot("05-corpus-loaded.png");

  await browser.close();
  console.log(`grout screenshots written to ${outDir}`);
}

main().catch((e) => { console.error("grout-screenshots FAIL:", e.message); process.exit(1); });
