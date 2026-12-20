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

  // Inline `? : T` decoration (T1A): the empty root hole carries one, as a
  // DOM sibling of its shard; the status names the selection kind.
  const deco = await page.$eval("#canvas .decoration", (el) => el.textContent.trim()).catch(() => "");
  const initialStatus = await page.$eval("#status", (el) => el.textContent.trim());
  log("decoration", `deco=${JSON.stringify(deco)} status=${JSON.stringify(initialStatus)}`);
  if (!deco.startsWith("? : ")) throw new Error("hole has no ? : T decoration, got: " + JSON.stringify(deco));
  if (!initialStatus.includes("EXP / Expression hole")) throw new Error("status does not name selection kind, got: " + initialStatus);
  // Clicking a decoration must not move the cursor (it is not a shard;
  // pointer-events: none, so dispatch the event directly).
  await page.$eval("#canvas .decoration", (el) => el.dispatchEvent(new MouseEvent("click", { bubbles: true })) );
  const afterDecoClick = await page.$eval("#status", (el) => el.textContent.trim());
  if (!afterDecoClick.includes("sel 0-0")) throw new Error("clicking decoration moved the cursor: " + afterDecoClick);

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
  // T1B: the focus shard is a non-hole (the integer 31) — the status
  // names its actual inferred type, not just a hole expectation.
  if (!status.includes("EXP / Integer literal : Integer")) throw new Error("expected actual type in status, got: " + status);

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

  // Invalid-state editing (Hazel parity): an in-progress token that is
  // not yet a committable shape renders live, red-dashed, on the hole;
  // Escape abandons it and the hole is untouched.
  await page.click("#new");
  await page.keyboard.type("!");
  const invalid = await page.$eval("#canvas .shard.token-invalid", (el) => el.textContent.trim()).catch(() => "");
  log("invalid-token", `invalid=${JSON.stringify(invalid)}`);
  if (invalid !== "!") throw new Error("in-progress invalid token not rendered red, got: " + JSON.stringify(invalid));
  await page.keyboard.press("Escape");
  // Shard-only text: `? : T` decorations are siblings, not canvas text.
  const abandoned = await page.$$eval("#canvas .shard", (els) => els.map((e) => e.textContent).join(""));
  log("invalid-abandoned", `canvas=${JSON.stringify(abandoned)}`);
  if (abandoned !== "todo") throw new Error("Escape did not restore the hole, got: " + abandoned);

  // Corpus loader: a shipped program renders through the core projection.
  await page.selectOption("#corpus", "small/01_arith");
  await page.click("#load-corpus");
  const loaded = await page.$eval("#canvas", (el) => el.textContent.trim());
  log("corpus", `canvas=${JSON.stringify(loaded)}`);
  if (!loaded.includes("let x = 5")) throw new Error("corpus load did not render: " + loaded);

  // Holes panel (expect map): the argument hole of !int_add expects Integer.
  await page.click("#new");
  await page.selectOption("#wrap-kind", "apply_fun");
  await page.fill("#label", "x");
  await page.click("#wrap");
  await page.keyboard.type("!int_add");
  await page.keyboard.press("Enter");
  const holes = await page.$eval("#holes", (el) => el.textContent.trim());
  log("holes", holes);
  if (!holes.includes("Integer")) throw new Error("expected hole expectation Integer, got: " + holes);
  // The argument hole's decoration shows the same expectation inline.
  const argDeco = await page.$eval("#canvas .decoration", (el) => el.textContent.trim()).catch(() => "");
  log("arg-decoration", argDeco);
  if (argDeco !== "? : Integer") throw new Error("expected argument hole decoration '? : Integer', got: " + JSON.stringify(argDeco));

  // Membrane: filling that hole with a string goes inside the hole and the
  // verdict renders in the membranes panel; the document keeps its hole.
  // Three motions land on the hole's closing-delimiter shard, the shard
  // whose path the core resolves to the hole (a collapsed selection on
  // the hole shard itself does not).
  await page.click('button[data-motion="right"]');
  await page.click('button[data-motion="right"]');
  await page.click('button[data-motion="right"]');
  await page.fill("#label", "hello");
  await page.click("#fill-string");
  const membranes = await page.$eval("#membranes", (el) => el.textContent.trim());
  const afterFill = await page.$$eval("#canvas .shard", (els) => els.map((e) => e.textContent).join(""));
  const fillStatus = await page.$eval("#status", (el) => el.textContent.trim());
  log("membrane", `status=${JSON.stringify(fillStatus)} membranes=${JSON.stringify(membranes)} canvas=${JSON.stringify(afterFill)}`);
  if (!membranes.includes("supplied String, hole requires Integer")) throw new Error("expected membrane mismatch verdict, got: " + membranes);
  if (afterFill !== "!int_add(todo)") throw new Error("membrane fill moved the document: " + afterFill);

  // Persistence: the holey document with a membrane saves as IR only —
  // loading it back restores the document, not the membrane.
  await page.click("#save");
  await page.click("#new");
  await page.click("#load");
  const reloaded = await page.$$eval("#canvas .shard", (els) => els.map((e) => e.textContent).join(""));
  const reloadedMembranes = await page.$eval("#membranes", (el) => el.textContent.trim());
  log("persistence", `canvas=${JSON.stringify(reloaded)} membranes=${JSON.stringify(reloadedMembranes)}`);
  if (reloaded !== "!int_add(todo)") throw new Error("load did not restore the document: " + reloaded);
  if (!reloadedMembranes.includes("membranes: none")) throw new Error("ephemeral membrane state leaked into persistence: " + reloadedMembranes);

  // Export/import through the textarea, including a refusal for garbage.
  await page.click("#export");
  const exported = await page.$eval("#saved-text", (el) => el.value);
  if (!exported) throw new Error("export produced no text");
  await page.click("#new");
  await page.fill("#saved-text", "not a document");
  await page.click("#import");
  const refusedStatus = await page.$eval("#status", (el) => el.textContent.trim());
  log("import-refusal", refusedStatus);
  if (!refusedStatus.includes("REFUSED")) throw new Error("garbage import did not refuse: " + refusedStatus);
  await page.fill("#saved-text", exported);
  await page.click("#import");
  const imported = await page.$$eval("#canvas .shard", (els) => els.map((e) => e.textContent).join(""));
  log("import", `canvas=${JSON.stringify(imported)}`);
  if (imported !== "!int_add(todo)") throw new Error("import did not restore the document: " + imported);

  if (errors.length) throw new Error("page errors: " + errors.join("; "));
  log("errors", "none");
  await browser.close();
  console.log("UI SMOKE PASS");
}

main().catch((e) => { console.error("UI SMOKE FAIL:", e.message); process.exit(1); });
