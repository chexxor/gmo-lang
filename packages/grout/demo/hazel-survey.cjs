// Hazel UI survey — observation only. Captures build.hazel.org/dev in
// editor states with a headless browser and saves screenshots under
// screenshots/hazel/. No Hazel source is downloaded or copied; the
// conventions recorded in hazel-survey.md come from the rendered page
// only (reference code is read-only, AGENTS.md).
//
// Run: NODE_PATH="$(npm root -g)" node demo/hazel-survey.cjs
// Requires network access to build.hazel.org; screenshots are evidence,
// not a gate.

const { chromium } = require("playwright");
const fs = require("node:fs");

async function main() {
  const outDir = new URL("./screenshots/hazel/", import.meta.url);
  fs.mkdirSync(outDir, { recursive: true });
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1280, height: 800 } });
  await p.goto("https://build.hazel.org/dev/", { waitUntil: "networkidle", timeout: 60000 });
  await p.waitForTimeout(2500);
  await p.screenshot({ path: new URL("01-tutorial-holes.png", outDir) });

  // Selection + hole: click into the tutorial editor and type a partial
  // expression; the hole renders as a hexagon and the selection is pale.
  await p.locator(".code-container").first().click();
  await p.keyboard.type("42 + ");
  await p.waitForTimeout(800);
  await p.screenshot({ path: new URL("02-selection-and-hole.png", outDir) });

  // Membrane: a wrong-typed fill is outlined red and the status bar
  // names the supplied and expected types.
  await p.keyboard.press("Control+a");
  await p.keyboard.type('1 + "x"');
  await p.waitForTimeout(800);
  await p.screenshot({ path: new URL("03-membrane-type-error.png", outDir) });

  // Empty scratch editor.
  await p.selectOption("select:first-of-type", { label: "Scratch" });
  await p.waitForTimeout(1500);
  await p.screenshot({ path: new URL("04-scratch-empty.png", outDir) });
  await b.close();
  console.log("hazel survey screenshots written to packages/grout/demo/screenshots/hazel/");
}

main().catch((e) => { console.error("hazel-survey FAIL:", e); process.exit(1); });
