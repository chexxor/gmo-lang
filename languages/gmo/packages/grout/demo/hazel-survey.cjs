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
const path = require("node:path");

async function main() {
  const outDir = path.join(__dirname, "screenshots/hazel");
  fs.mkdirSync(outDir, { recursive: true });
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1280, height: 800 } });
  await p.goto("https://build.hazel.org/dev/", { waitUntil: "networkidle", timeout: 60000 });
  await p.waitForTimeout(2500);
  await p.screenshot({ path: path.join(outDir, "01-tutorial-holes.png") });

  // Selection + hole: click into the tutorial editor and type a partial
  // expression; the hole renders as a hexagon and the selection is pale.
  await p.locator(".code-container").first().click();
  await p.keyboard.type("42 + ");
  await p.waitForTimeout(800);
  await p.screenshot({ path: path.join(outDir, "02-selection-and-hole.png") });

  // Membrane: a wrong-typed fill is outlined red and the status bar
  // names the supplied and expected types.
  await p.keyboard.press("Control+a");
  await p.keyboard.type('1 + "x"');
  await p.waitForTimeout(800);
  await p.screenshot({ path: path.join(outDir, "03-membrane-type-error.png") });

  // Empty scratch editor.
  await p.selectOption("select:first-of-type", { label: "Scratch" });
  await p.waitForTimeout(1500);
  await p.screenshot({ path: path.join(outDir, "04-scratch-empty.png") });

  // Temporary invalid state: type an incomplete expression (trailing `+`),
  // then keep editing elsewhere in the same document. Observation only:
  // is the partial part highlighted while the rest stays editable?
  await p.locator(".code-container").first().click();
  await p.keyboard.type("1 + ");
  await p.waitForTimeout(800);
  await p.screenshot({ path: path.join(outDir, "05-invalid-partial.png") });
  await p.keyboard.type("42");
  await p.waitForTimeout(800);
  await p.screenshot({ path: path.join(outDir, "06-invalid-repaired.png") });
  await b.close();
  console.log("hazel survey screenshots written to packages/grout/demo/screenshots/hazel/");
}

main().catch((e) => { console.error("hazel-survey FAIL:", e); process.exit(1); });
