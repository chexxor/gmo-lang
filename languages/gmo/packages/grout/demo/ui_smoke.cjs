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
  // The single FontMetrics source (web/font_metrics.mjs, AI-7);
  // app.mjs already imported it, this makes the dependency explicit.
  await page.addScriptTag({ path: require("path").join(__dirname, "../web/font_metrics.mjs") });
  // Default layout is G (studio): button groups live in the closed
  // drawer, so open the drawer and unfold them once here; the main
  // flow drives buttons directly (renderAll does not re-close groups
  // except on a variation switch, tested at the end).
  await page.evaluate(() => { const drawer = document.querySelector("#drawer"); if (drawer) drawer.open = true; document.querySelectorAll("details.chrome-group").forEach((d) => { d.open = true; }); });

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
  // Syntax highlighting: Hazel sort colors by role proxy. `let` is a
  // bold keyword, the binder `x` is a Pat (blue), `5` is an Exp atom.
  const syn = await page.$$eval("#canvas .shard", (els) =>
    els.map((e) => [e.textContent, e.className]));
  log("syntax", JSON.stringify(syn));
  const synOf = (t) => (syn.find(([text]) => text === t) || [])[1] || "";
  if (!synOf("let").includes("syn-keyword")) throw new Error("let not highlighted as keyword: " + JSON.stringify(syn));
  if (!synOf("=").includes("syn-keyword")) throw new Error("= not highlighted identically to `let`: " + JSON.stringify(syn));
  // Saturated Drv green, not the default ink: `let` and `=` must
  // actually render in oklch(58% 0.16 150) (saturated past Hazel's
  // --token-drv so `let` is visible against the slate ink).
  const kwColors = await page.evaluate(() => {
    const byText = (t) => [...document.querySelectorAll("#canvas .shard")].find((e) => e.textContent === t);
    return { let: getComputedStyle(byText("let")).color, eq: getComputedStyle(byText("=")).color };
  });
  log("keyword-colors", JSON.stringify(kwColors));
  if (!kwColors.let.includes("0.58")) throw new Error("`let` not rendered in saturated Drv green: " + JSON.stringify(kwColors));
  if (kwColors.eq !== kwColors.let) throw new Error("`=` color differs from `let`: " + JSON.stringify(kwColors));
  // Indicated Drv wash behind the selected `let` (Hazel --shard-drv).
  const letBg = await page.evaluate(() => getComputedStyle([...document.querySelectorAll("#canvas .shard")].find((e) => e.textContent === "let")).backgroundColor);
  log("let-background", letBg);
  if (!letBg.includes("0.952")) throw new Error("selected `let` has no Drv wash behind it: " + letBg);
  // Selecting `let` washes the paired `=` (same level path) too.
  const eqBg = await page.evaluate(() => getComputedStyle([...document.querySelectorAll("#canvas .shard")].find((e) => e.textContent === "=")).backgroundColor);
  log("eq-background", eqBg);
  if (!eqBg.includes("0.952")) throw new Error("paired `=` has no Drv wash when `let` is selected: " + eqBg);
  if (!synOf("x").includes("syn-pat")) throw new Error("binder x not highlighted as Pat: " + JSON.stringify(syn));
  if (!synOf("5").includes("syn-exp")) throw new Error("5 not highlighted as Exp: " + JSON.stringify(syn));

  // Char/row metrics: the one measureFontMetrics source shared with
  // app.mjs (web/font_metrics.mjs). Extent assertions below are
  // derived from these, never assumed. Border widths stay local:
  // they are not part of FontMetrics.
  const metrics = () => page.evaluate(() => {
    const canvas = document.querySelector("#canvas");
    const m = globalThis.measureFontMetrics(canvas);
    const cs = getComputedStyle(canvas);
    return {
      charW: m.col_width,
      rowH: m.row_height,
      padL: m.pad_left,
      padT: m.pad_top,
      borderL: parseFloat(cs.borderLeftWidth) || 0,
      borderT: parseFloat(cs.borderTopWidth) || 0,
    };
  });

  // P2-2 spike: Hazel-style SVG highlights over the multi-row corpus
  // program. The initial focus is `let`, which draws no border:
  // only the 1px let-underline under the whole level.
  const hl = await page.evaluate(() => {
    const q = (sel) => [...document.querySelectorAll(sel)]
      .map((el) => el.querySelector("path")?.getAttribute("d") || "");
    return {
      selected: q("#canvas svg.highlight-overlay.selected"),
      indicated: q("#canvas svg.highlight-overlay.indicated"),
      letUnderline: q("#canvas svg.highlight-overlay.let-underline"),
    };
  });
  log("highlights", JSON.stringify(hl));
  if (hl.selected.length !== 0 || hl.indicated.length !== 0)
    throw new Error("initial `let` focus should draw no borders: " + JSON.stringify(hl));
  if (hl.letUnderline.length === 0 || !hl.letUnderline[0].startsWith("M"))
    throw new Error("no let-underline rendered for initial `let` focus: " + JSON.stringify(hl));
  // The overlay must be one row tall in *pixels* (a unitless lineHeight
  // read as pixels once squashed every outline to a thin sliver).
  const hlH = await page.evaluate(() => {
    const el = document.querySelector("#canvas svg.highlight-overlay.let-underline");
    return el
      ? { h: el.getBoundingClientRect().height, expected: globalThis.measureFontMetrics(document.querySelector("#canvas")).row_height }
      : null;
  });
  log("highlight-height", JSON.stringify(hlH));
  if (!hlH || hlH.h < hlH.expected * 0.9) throw new Error("highlight overlay squashed vertically: " + JSON.stringify(hlH));
  // Clicking `=` draws no border at all: the whole level is a
  // 1px solid underline instead of any outline around the header.
  const eqShards = await page.$$("#canvas .shard");
  for (const shard of eqShards) {
    if ((await shard.textContent()) === "=") { await shard.click(); break; }
  }
  const eqs = await page.evaluate(() => {
    const canvas = document.querySelector("#canvas");
    return [...document.querySelectorAll("#canvas svg.highlight-overlay.indicated")].map((el) => {
      const r = el.getBoundingClientRect();
      return {
        d: el.querySelector("path").getAttribute("d"),
        viewBox: el.getAttribute("viewBox"),
        left: r.left - canvas.getBoundingClientRect().left,
        top: r.top - canvas.getBoundingClientRect().top,
        width: r.width,
        height: r.height,
      };
    });
  });
  const mEq = await metrics();
  log("equals-indicated", JSON.stringify({ eqs, metrics: mEq }));
  if (eqs.length !== 0) throw new Error("expected no indicated outline for `=`, got " + eqs.length + ": " + JSON.stringify(eqs));
  // The whole level `let x = 5` (cols 0..9) is one solid underline,
  // not a border: a let-underline path at the row baseline, no dash.
  const letUnder = await page.evaluate(() => {
    const canvas = document.querySelector("#canvas");
    const el = document.querySelector("#canvas svg.highlight-overlay.let-underline");
    if (!el) return null;
    const r = el.getBoundingClientRect();
    return {
      d: el.querySelector("path").getAttribute("d"),
      dash: getComputedStyle(el.querySelector("path")).strokeDasharray,
      strokeWidth: getComputedStyle(el.querySelector("path")).strokeWidth,
      left: r.left - canvas.getBoundingClientRect().left,
      top: r.top - canvas.getBoundingClientRect().top,
      width: r.width,
      height: r.height,
    };
  });
  log("let-underline", JSON.stringify(letUnder));
  if (!letUnder) throw new Error("no let-underline drawn for `=` selection");
  if (letUnder.d !== "M 0 0.88 H 9") throw new Error("let-underline should span cols 0..9, got: " + JSON.stringify(letUnder));
  if (letUnder.dash !== "none") throw new Error("let-underline should be solid, got dash: " + JSON.stringify(letUnder));
  if (letUnder.strokeWidth !== "1px") throw new Error("let-underline should be 1px high, got: " + JSON.stringify(letUnder));
  if (Math.abs(letUnder.width - 9 * mEq.charW) > 1 || Math.abs(letUnder.left - (mEq.borderL + mEq.padL)) > 1)
    throw new Error("let-underline extent/position wrong: " + JSON.stringify({ letUnder, metrics: mEq }));
  // The measured char width must match a rendered single-character
  // shard (probe span and canvas must share the font).
  const singleCharWidth = await page.evaluate(() => {
    const shard = [...document.querySelectorAll("#canvas .shard")].find((el) => el.textContent === "x");
    return shard ? shard.getBoundingClientRect().width : null;
  });
  if (singleCharWidth === null || Math.abs(singleCharWidth - mEq.charW) > 1)
    throw new Error("measured charW disagrees with rendered shard width: " + JSON.stringify({ singleCharWidth, charW: mEq.charW }));
  // Click a *use* of x (not the binder, whose click now indicates the
  // binder itself): the second x in the corpus program.
  const xs = await page.$$("#canvas .shard");
  let seen = 0;
  for (const shard of xs) {
    if ((await shard.textContent()) === "x" && ++seen === 2) { await shard.click(); break; }
  }
  const varHl = await page.evaluate(() => document.querySelectorAll("#canvas svg.highlight-overlay.var-highlight").length);
  log("var-highlight", `groups=${varHl}`);
  if (varHl < 1) throw new Error("var-highlight did not render for a bound name");
  // Blinking caret at the focus shard's grapheme caret, and highlight
  // fills behind the shard text (underlay z-index 0, shards 1).
  const caretInfo = await page.evaluate(() => {
    const caret = document.querySelector("#canvas .shard-caret");
    const underlay = document.querySelector("#canvas .highlight-underlay");
    const shard = document.querySelector("#canvas .shard");
    const path = document.querySelector("#canvas svg.highlight-overlay.var-highlight .hl-underline");
    return {
      caretCount: document.querySelectorAll("#canvas .shard-caret").length,
      caretAnim: caret ? getComputedStyle(caret).animationName : null,
      underlayZ: underlay ? getComputedStyle(underlay).zIndex : null,
      shardZ: shard ? getComputedStyle(shard).zIndex : null,
      varDash: path ? getComputedStyle(path).strokeDasharray : null,
    };
  });
  log("caret-underlay", JSON.stringify(caretInfo));
  if (caretInfo.caretCount !== 1 || caretInfo.caretAnim !== "caret-blink")
    throw new Error("blinking caret missing or not animating: " + JSON.stringify(caretInfo));
  if (caretInfo.underlayZ !== "0" || caretInfo.shardZ !== "1")
    throw new Error("highlights are not behind the text: " + JSON.stringify(caretInfo));
  if (!caretInfo.varDash || caretInfo.varDash === "none")
    throw new Error("var-highlight is not a dotted underline: " + JSON.stringify(caretInfo));

  // P2-2 measured click caret: click the multi-grapheme shard
  // `int_add` at the measured midpoint of grapheme boundary 3 and
  // assert the core's caret lands exactly there.
  await page.evaluate(() => {
    const span = [...document.querySelectorAll("#canvas .shard")].find((el) => el.textContent === "int_add");
    // The focus shard's text may be split around the caret span;
    // measure the text node that actually holds the token.
    const textNode = [...span.childNodes].find((n) => n.nodeType === 3 && n.data.length >= 3);
    const range = document.createRange();
    range.setStart(textNode, 0); range.setEnd(textNode, 3);
    const rect = range.getBoundingClientRect();
    span.dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: (rect.left + rect.right) / 2, clientY: rect.top + rect.height / 2 }));
  });
  const caretStatus = await page.$eval("#status", (el) => el.textContent.trim());
  log("click-caret", caretStatus);
  if (!caretStatus.includes("caret: 3")) throw new Error("measured click caret did not land on grapheme 3: " + caretStatus);

  // P2-2 drag selection: press on shard 0, drag to shard 5, release;
  // the selection becomes the shard range 0-5.
  await page.selectOption("#corpus", "small/01_arith");
  await page.click("#load-corpus");
  await page.locator("#canvas").scrollIntoViewIfNeeded();
  const shardBoxes = await page.$$eval("#canvas .shard", (els) => els.map((el) => { const r = el.getBoundingClientRect(); return { x: r.left + r.width / 2, y: r.top + r.height / 2 }; }));
  await page.mouse.move(shardBoxes[0].x, shardBoxes[0].y);
  await page.mouse.down();
  await page.mouse.move(shardBoxes[5].x, shardBoxes[5].y, { steps: 5 });
  await page.mouse.up();
  const dragStatus = await page.$eval("#status", (el) => el.textContent.trim());
  log("drag", dragStatus);
  if (!dragStatus.includes("sel 0-5")) throw new Error("drag selection did not produce sel 0-5: " + dragStatus);
  // Two-row extent (AI-3): shards 0-5 span rows 0-1, so the selected
  // overlay must be two row heights tall, not one.
  const dragH = await page.evaluate(() => {
    const el = document.querySelector("#canvas svg.highlight-overlay.selected");
    return el ? el.getBoundingClientRect().height : 0;
  });
  const mDrag = await metrics();
  log("drag-height", JSON.stringify({ dragH, rowH: mDrag.rowH }));
  if (Math.abs(dragH - 2 * mDrag.rowH) > 1)
    throw new Error(`selected overlay for sel 0-5 is not two rows tall: h=${dragH} rowH=${mDrag.rowH}`);

  // P2-2 smart-rounded: two Shift+Right moves put the caret at
  // grapheme 2 inside `let`, but the selected outline displays the
  // whole shard (its width covers the shard's rect), while the
  // status caret stays exact at 2.
  await page.selectOption("#corpus", "small/01_arith");
  await page.click("#load-corpus");
  await page.keyboard.press("Shift+ArrowRight");
  await page.keyboard.press("Shift+ArrowRight");
  const rounded = await page.evaluate(() => {
    const shard = document.querySelector("#canvas .shard");
    const svg = document.querySelector("#canvas svg.highlight-overlay.selected");
    return { shardW: shard.getBoundingClientRect().width, svgW: svg ? svg.getBoundingClientRect().width : 0, status: document.querySelector("#status").textContent };
  });
  log("smart-rounded", JSON.stringify(rounded));
  if (!rounded.status.includes("caret: 2")) throw new Error("caret did not stay grapheme-exact at 2: " + rounded.status);
  // A single-shard selection on `let` draws no expanded context
  // ring: the whole level is a solid let-underline instead.
  const underlineCount = await page.evaluate(() => document.querySelectorAll("#canvas svg.highlight-overlay.let-underline").length);
  const expandedCount = await page.evaluate(() => document.querySelectorAll("#canvas svg.highlight-overlay.selected-expanded").length);
  log("let-underline-smart-rounded", `groups=${underlineCount} expanded=${expandedCount}`);
  if (underlineCount < 1) throw new Error("let-underline did not render for single-shard `let` selection");
  if (expandedCount !== 0) throw new Error(`header shard drew an expanded ring (${expandedCount}), expected none`);

  // `let` draws no selected outline at all (underline only, above),
  // so there is no outline width to round — the caret-exactness
  // check above is the remaining smart-rounded contract for `let`.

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
  // P2-2 error highlight: the membrane hole draws a dashed-stroke
  // error outline alongside the membranes panel verdict.
  const errorCount = await page.evaluate(() => document.querySelectorAll("#canvas svg.highlight-overlay.error").length);
  log("error-highlight", `groups=${errorCount}`);
  if (errorCount < 1) throw new Error("error highlight did not render for the membrane hole");
  if (afterFill !== "!int_add(todo)") throw new Error("membrane fill moved the document: " + afterFill);

  // T3C suggestions: the Integer hole offers proved fillings; Ctrl+Alt+;
  // cycles to the first, Enter fills it through KeyFillWith and the
  // membrane clears (the fill fits).
  const suggestions = await page.$eval("#suggestions", (el) => el.textContent.trim());
  log("suggestions", suggestions);
  if (!suggestions.includes("0")) throw new Error("expected suggestion 0 for the Integer hole, got: " + suggestions);
  await page.keyboard.press("Control+Alt+;");
  const cycledStatus = await page.$eval("#status", (el) => el.textContent.trim());
  log("suggestion-cycled", cycledStatus);
  if (!cycledStatus.includes("suggestion 1/1: 0")) throw new Error("chord did not select the suggestion: " + cycledStatus);
  await page.keyboard.press("Enter");
  const filledStatus = await page.$eval("#status", (el) => el.textContent.trim());
  const clearedMembranes = await page.$eval("#membranes", (el) => el.textContent.trim());
  const filledCanvas = await page.$$eval("#canvas .shard", (els) => els.map((e) => e.textContent).join(""));
  log("suggestion-filled", `status=${JSON.stringify(filledStatus)} membranes=${JSON.stringify(clearedMembranes)} canvas=${JSON.stringify(filledCanvas)}`);
  if (filledCanvas !== "!int_add(0)") throw new Error("suggestion fill did not fill the hole: " + filledCanvas);
  if (!clearedMembranes.includes("membranes: none")) throw new Error("membrane not cleared after fitting suggestion fill: " + clearedMembranes);
  if (!filledStatus.includes("holes: 0")) throw new Error("expected holes: 0 after suggestion fill: " + filledStatus);

  // Rebuild the holey document for the persistence section (the
  // suggestion fill above completed it).
  await page.click("#new");
  await page.selectOption("#wrap-kind", "apply_fun");
  await page.fill("#label", "x");
  await page.click("#wrap");
  await page.keyboard.type("!int_add");
  await page.keyboard.press("Enter");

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

  // Crash recovery: a reload restores the autosaved draft (the
  // imported document above), with a note naming the restore.
  await page.reload();
  await page.waitForSelector("#canvas .shard", { timeout: 15000 });
  await page.evaluate(() => { const drawer = document.querySelector("#drawer"); if (drawer) drawer.open = true; document.querySelectorAll("details.chrome-group").forEach((d) => { d.open = true; }); });
  const restored = await page.$$eval("#canvas .shard", (els) => els.map((e) => e.textContent).join(""));
  const restoredStatus = await page.$eval("#status", (el) => el.textContent.trim());
  log("draft-restore", `canvas=${JSON.stringify(restored)} status=${JSON.stringify(restoredStatus)}`);
  if (restored !== "!int_add(todo)") throw new Error("reload did not restore the autosaved draft: " + restored);
  if (!restoredStatus.includes("restored unsaved draft")) throw new Error("reload restore was not reported: " + restoredStatus);

  // T2B exercise mode: load a lesson, fill its hole by keyboard,
  // grade through the core, then reveal a hint on a fresh load.
  await page.click("#mode-exercise");
  await page.selectOption("#lesson", "add-one");
  await page.click("#load-lesson");
  const prompt = await page.$eval("#prompt", (el) => el.textContent.trim());
  log("exercise-load", prompt);
  if (!prompt.includes("add-one")) throw new Error("exercise prompt did not render: " + prompt);
  await page.click("#canvas .shard.hole");
  await page.keyboard.type("1");
  await page.keyboard.press("Enter");
  const exerciseCanvas = await page.$$eval("#canvas .shard", (els) => els.map((e) => e.textContent).join(""));
  log("exercise-fill", exerciseCanvas);
  if (exerciseCanvas !== "!int_add(1,1)") throw new Error("exercise fill failed: " + exerciseCanvas);
  await page.click("#grade-btn");
  const grade = await page.$eval("#grade", (el) => el.textContent.trim());
  log("exercise-grade", grade);
  if (!grade.includes("passed 1/1")) throw new Error("expected passed 1/1, got: " + grade);
  await page.click("#load-lesson");
  await page.click("#hint");
  const hintStatus = await page.$eval("#status", (el) => el.textContent.trim());
  log("exercise-hint", hintStatus);
  if (!hintStatus.includes("hint 1/2")) throw new Error("hint did not reveal: " + hintStatus);

  // T4C probes: load small/01_arith (let x = 5; let y = !int_add(x, 3);
  // let z = !int_multiply(y, 2); z), show every node's values from one
  // traced run, then show just the focus shard's.
  await page.selectOption("#corpus", "small/01_arith");
  await page.click("#load-corpus");
  await page.click("#probe-all");
  const probesAll = await page.$eval("#probes", (el) => el.textContent.trim());
  log("probes-all", probesAll);
  if (!probesAll.includes("probe [0]:") || !probesAll.includes("  5")) throw new Error("ShowAll did not show node values: " + probesAll);
  await page.click("#probe-one");
  const probeOne = await page.$eval("#probes", (el) => el.textContent.trim());
  log("probe-one", probeOne);
  if (!probeOne.startsWith("probe [")) throw new Error("ShowOne did not render a probe: " + probeOne);
  // Root probe reports the program's final result (01_arith -> z = 16),
  // and the focus readout names the selected node's type + value.
  const focusProbe = await page.$eval("#focus-probe", (el) => el.textContent.trim());
  log("focus-probe", focusProbe);
  if (!focusProbe.includes(": Integer") || !focusProbe.includes("value:")) throw new Error("focus readout should show type and value: " + focusProbe);
  // Keyboard-only probe flow (T4C): #probe-one already attached a
  // ShowAll probe at the cursor, so Ctrl+Alt+p cycles ShowAll ->
  // ShowOne (still attached), then detaches, then attaches again.
  // The root path's three header shards each carry a cell, so the
  // assertions are on attachment (probes: n), not cell counts.
  await page.keyboard.press("Control+Alt+KeyP");
  const statusAfterOne = await page.$eval("#status", (el) => el.textContent.trim());
  log("probe-keyboard", statusAfterOne);
  if (!statusAfterOne.includes("probes: 1")) throw new Error("first Ctrl+Alt+p should cycle ShowAll -> ShowOne, still attached: " + statusAfterOne);
  await page.keyboard.press("Control+Alt+KeyP");
  const detachedCount = await page.$$eval("#canvas .probe-cell", (els) => els.length);
  const statusAfterTwo = await page.$eval("#status", (el) => el.textContent.trim());
  if (detachedCount !== 0 || !statusAfterTwo.includes("probes: 0")) throw new Error("second Ctrl+Alt+p should detach the probe: cells=" + detachedCount + " status=" + statusAfterTwo);
  await page.keyboard.press("Control+Alt+KeyP");
  const reattached = await page.$eval("#status", (el) => el.textContent.trim());
  if (!reattached.includes("probes: 1")) throw new Error("third Ctrl+Alt+p should attach a fresh probe: " + reattached);

  // Round 4, Milestone 1: in-place variable-name editing. Insert a
  // variable, click at the left edge of its shard (offset 0), type a
  // character — it lands at the click position, not appended — and
  // Enter commits. Escape abandons the edit.
  await page.click("#new");
  await page.fill("#label", "count");
  await page.click("#insert-variable");
  let canvasAfterInsert = await page.$eval("#canvas", (el) => el.textContent.trim());
  if (canvasAfterInsert !== "count") throw new Error("insert-variable did not land, got: " + canvasAfterInsert);
  await page.click("#canvas .shard", { position: { x: 1, y: 2 } });
  await page.keyboard.type("x");
  const renamingStatus = await page.$eval("#status", (el) => el.textContent.trim());
  if (!renamingStatus.includes("renaming")) throw new Error("typing on a variable name did not start a rename edit: " + renamingStatus);
  await page.keyboard.press("Enter");
  const renamedCanvas = await page.$eval("#canvas", (el) => el.textContent.trim());
  if (renamedCanvas !== "xcount") throw new Error("rename at offset 0 did not land, got: " + renamedCanvas);
  await page.click("#canvas .shard", { position: { x: 1, y: 2 } });
  await page.keyboard.type("y");
  await page.keyboard.press("Escape");
  const abandonedCanvas = await page.$eval("#canvas", (el) => el.textContent.trim());
  if (abandonedCanvas !== "xcount") throw new Error("Escape did not abandon the edit, got: " + abandonedCanvas);

  // P2-2 (operator 2026-12-21, Hazel parity): clicking a delimiter
  // indicates just that shard — `let` highlights the keyword alone,
  // not the binding. Expand stays header-first, then whole node:
  // from a single `let` shard, one expand reaches the header
  // (`let x = 5`), the second reaches the whole program.
  await page.selectOption("#corpus", "small/01_arith");
  await page.click("#load-corpus");
  const shardCount = await page.$$eval("#canvas .shard", (els) => els.length);
  await page.locator("#canvas .shard", { hasText: "=" }).first().click();
  const eqStatus = await page.$eval("#status", (el) => el.textContent.trim());
  if (!eqStatus.includes("sel 2-2")) throw new Error("clicking `=` did not indicate just the delimiter: " + eqStatus);
  await page.locator("#canvas .shard", { hasText: /^let$/ }).first().click();
  const letStatus = await page.$eval("#status", (el) => el.textContent.trim());
  if (!letStatus.includes("sel 0-0")) throw new Error("clicking `let` did not indicate just the keyword: " + letStatus);
  await page.click('button[data-motion="expand"]');
  const headerStatus = await page.$eval("#status", (el) => el.textContent.trim());
  if (!headerStatus.includes("sel 0-3")) throw new Error("first expand did not reach the binding header: " + headerStatus);
  await page.click('button[data-motion="expand"]');
  const wholeStatus = await page.$eval("#status", (el) => el.textContent.trim());
  const wholeSel = wholeStatus.match(/sel (\d+)-(\d+)/);
  if (!wholeSel || Number(wholeSel[1]) !== 0 || Number(wholeSel[2]) !== shardCount - 1) throw new Error("second expand did not reach the whole program: " + wholeStatus);

  // Round 4, Milestone 3: evaluation stepper over the materialized
  // trace. The document is small/01_arith (let x = 5; ...): the stepper
  // starts paused before the first step, advances, steps back, and the
  // path filter lists the definition at path 0.
  const stepperStart = await page.$eval("#stepper", (el) => el.textContent.trim());
  if (!stepperStart.includes("paused before the first step")) throw new Error("stepper did not start paused: " + stepperStart);
  await page.click("#step-forward");
  const stepperStepped = await page.$eval("#stepper", (el) => el.textContent.trim());
  if (!/^stepper: 1\//.test(stepperStepped) || !stepperStepped.includes(" at ")) throw new Error("step-forward did not advance the stepper: " + stepperStepped);
  await page.click("#step-backward");
  const stepperBack = await page.$eval("#stepper", (el) => el.textContent.trim());
  if (!stepperBack.includes("paused before the first step")) throw new Error("step-backward did not return to the start: " + stepperBack);
  await page.fill("#stepper-path", "0");
  const stepperFiltered = await page.$eval("#stepper", (el) => el.textContent.trim());
  if (!stepperFiltered.includes("filter at 0:")) throw new Error("stepper path filter did not render: " + stepperFiltered);

  // Round 4, Milestone 4: command palette (host-only). Open, filter to
  // "insert variable", pick it with the mouse, then reopen and pick
  // "expand" by keyboard; Ctrl+K toggles it. All dispatch existing
  // Key consts — no core change.
  await page.click("#new");
  await page.keyboard.press("Control+k"); // G hides the palette button row; Ctrl+K is the entry
  await page.fill("#palette-filter", "insert variable");
  const paletteEntries = await page.$$eval("#palette .palette-entry", (els) => els.map((e) => e.textContent));
  log("palette-filter", JSON.stringify(paletteEntries));
  if (paletteEntries.length !== 1 || !paletteEntries[0].startsWith("Insert variable")) throw new Error("palette filter did not isolate insert-variable: " + JSON.stringify(paletteEntries));
  await page.fill("#label", "palvar");
  await page.click('button[data-palette-id="insert-variable"]');
  const paletteCanvas = await page.$eval("#canvas", (el) => el.textContent.trim());
  if (paletteCanvas !== "palvar") throw new Error("palette dispatch did not insert variable: " + paletteCanvas);
  await page.keyboard.press("Control+KeyK");
  const paletteVisible = await page.$eval("#palette", (el) => el.style.display !== "none");
  if (!paletteVisible) throw new Error("Ctrl+K did not open the palette");
  await page.fill("#palette-filter", "expand");
  await page.keyboard.press("Enter");
  const paletteClosed = await page.$eval("#palette", (el) => el.style.display === "none");
  if (!paletteClosed) throw new Error("Enter in palette did not dispatch and close");

  // P2 Shift+Arrow: grapheme motion stays inside the focus shard until
  // its end, then crosses. Rebuild the record (cursor lands on `31`),
  // then two Shift+Left presses stay on the same shard; the third crosses.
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
  const selOf = async () => {
    const st = await page.$eval("#status", (el) => el.textContent.trim());
    const m = st.match(/sel (\d+)-(\d+)/);
    return m ? [Number(m[1]), Number(m[2])] : null;
  };
  const beforeShift = await selOf();
  await page.keyboard.press("Shift+ArrowLeft");
  await page.keyboard.press("Shift+ArrowLeft");
  const inside = await selOf();
  log("shift-caret-inside", `before=${JSON.stringify(beforeShift)} inside=${JSON.stringify(inside)}`);
  if (JSON.stringify(inside) !== JSON.stringify(beforeShift)) throw new Error("Shift+Left moved shards inside the focus shard: " + JSON.stringify(inside));
  await page.keyboard.press("Shift+ArrowLeft");
  const crossed = await selOf();
  log("shift-caret-cross", `crossed=${JSON.stringify(crossed)}`);
  if (!crossed || crossed[1] !== beforeShift[1] - 1) throw new Error("Shift+Left did not cross to the previous shard at the boundary: " + JSON.stringify(crossed));
  // Visual motion on a single-row document is the fixed point.
  await page.keyboard.press("Shift+ArrowDown");
  const visual = await selOf();
  if (JSON.stringify(visual) !== JSON.stringify(crossed)) throw new Error("Shift+Down moved on a single-row document: " + JSON.stringify(visual));
  log("shift-visual-fixed", "single-row fixed point ok");

  // Plain vs Ctrl+Alt arrows (Hazel parity): plain arrows move the
  // grapheme caret / visual row; Ctrl+Alt+arrows move shards.
  await page.selectOption("#corpus", "small/01_arith");
  await page.click("#load-corpus");
  await page.locator("#canvas .shard", { hasText: /^let$/ }).first().click();
  const caretH = await page.evaluate(() => {
    const c = document.querySelector("#canvas .shard-caret");
    return c ? c.getBoundingClientRect().height : 0;
  });
  log("caret-height", `height=${caretH}`);
  if (!(caretH > 0)) throw new Error("caret rect has zero height (invisible): " + caretH);
  const arrowStatus = async () => await page.$eval("#status", (el) => el.textContent.trim());
  const beforePlain = await arrowStatus();
  await page.keyboard.press("ArrowLeft");
  const afterPlainLeft = await arrowStatus();
  log("plain-arrow-left", `before=${JSON.stringify(beforePlain)} after=${JSON.stringify(afterPlainLeft)}`);
  if (!/sel 0-0/.test(afterPlainLeft)) throw new Error("plain ArrowLeft moved the shard selection: " + afterPlainLeft);
  const caretOf = (s) => { const m = s.match(/caret: (\d+)/); return m ? Number(m[1]) : null; };
  if (!(caretOf(afterPlainLeft) < caretOf(beforePlain))) throw new Error("plain ArrowLeft did not move the caret back: " + beforePlain + " -> " + afterPlainLeft);
  await page.keyboard.press("ArrowRight");
  const afterPlainRight = await arrowStatus();
  if (!/sel 0-0/.test(afterPlainRight) || caretOf(afterPlainRight) !== caretOf(beforePlain))
    throw new Error("plain ArrowRight did not restore the caret on the same shard: " + afterPlainRight);
  await page.keyboard.press("ArrowDown");
  const afterPlainDown = await arrowStatus();
  log("plain-arrow-down", afterPlainDown);
  if (/sel 0-0/.test(afterPlainDown)) throw new Error("plain ArrowDown did not move to the next row: " + afterPlainDown);
  const selOf2 = (s) => { const m = s.match(/sel (\d+)-(\d+)/); return m ? [Number(m[1]), Number(m[2])] : null; };
  const beforeChord = selOf2(afterPlainDown);
  await page.keyboard.press("Control+Alt+ArrowRight");
  const afterChord = selOf2(await arrowStatus());
  log("ctrl-alt-arrow-right", `before=${JSON.stringify(beforeChord)} after=${JSON.stringify(afterChord)}`);
  if (!beforeChord || !afterChord || afterChord[1] !== beforeChord[1] + 1)
    throw new Error("Ctrl+Alt+ArrowRight did not move to the next shard: " + JSON.stringify({ beforeChord, afterChord }));

  // Hazel binder parity: the cursor on a `let` binder highlights
  // only the name (`<person>`, plus var-highlight of its uses) — no
  // `>let person =<` indicated header and no selected-expanded
  // ring underlining the whole `let` line.
  await page.selectOption("#corpus", "small/04_record");
  await page.click("#load-corpus");
  const binderShards = await page.$$( "#canvas .shard");
  for (const shard of binderShards) {
    if ((await shard.textContent()) === "person") { await shard.scrollIntoViewIfNeeded(); await shard.click(); break; }
  }
  // A binding name washes just its own span (right-edge shadow +
  // bottom border, no chevron outline): the binder span carries
  // `name-indicated`, and no indicated overlay is drawn.
  const binderHl = await page.evaluate(() => {
    const q = (sel) => document.querySelector(sel);
    const binder = [...document.querySelectorAll("#canvas .shard")].find((el) => el.textContent === "person");
    return {
      washed: binder ? binder.classList.contains("name-indicated") : false,
      hasIndicated: !!q("#canvas svg.highlight-overlay.indicated"),
      hasExpanded: !!q("#canvas svg.highlight-overlay.selected-expanded"),
    };
  });
  log("binder-highlight", JSON.stringify(binderHl));
  if (binderHl.hasExpanded) throw new Error("binder click drew a selected-expanded ring underlining the let line");
  if (binderHl.hasIndicated || !binderHl.washed) throw new Error("binder click should wash just its span, not draw an indicated outline: " + JSON.stringify(binderHl));

  // Delete-then-retype a variable use (the destructuring-let RHS
  // shape in the operator's report, here `person.name`): Delete
  // clears the use to a hole, typing shows an uncommitted token
  // (status says Enter commits, and the `? : T` decoration is
  // suppressed while the preview is up), Enter commits the node.
  await page.selectOption("#corpus", "small/04_record");
  await page.click("#load-corpus");
  // Record-member indication: clicking `age` draws no indicated
  // outline — the member underline under `age: 30` is the highlight,
  // as for `let`. (The old outward-chevron test for `age` no longer
  // applies: members underline instead of outlining.)
  const ageShards = await page.$$( "#canvas .shard");
  for (const shard of ageShards) {
    if ((await shard.textContent()) === "age") { await shard.click(); break; }
  }
  const ageHl = await page.evaluate(() => ({
    indicated: document.querySelectorAll("#canvas svg.highlight-overlay.indicated").length,
    underlines: [...document.querySelectorAll("#canvas svg.highlight-overlay.let-underline path")].map((el) => el.getAttribute("d")),
  }));
  log("age-highlight", JSON.stringify(ageHl));
  if (ageHl.indicated !== 0) throw new Error("expected no indicated outline for `age`, got " + ageHl.indicated);
  if (JSON.stringify(ageHl.underlines) !== JSON.stringify(["M 0 0.88 H 7"])) throw new Error("expected member underline under `age: 30`, got " + JSON.stringify(ageHl));
  // var-highlight occurrences: medium/03_record_pipeline is the
  // operator's `updated` shape. Click the `updated` binder and assert
  // each use draws its own one-row outline — not one fused span
  // across the consecutive rows of `home:`/`enabled:`.
  await page.selectOption("#corpus", "medium/03_record_pipeline");
  await page.click("#load-corpus");
  const updShards = await page.$$( "#canvas .shard");
  for (const shard of updShards) {
    if ((await shard.textContent()) === "updated") { await shard.click(); break; }
  }
  const updHl = await page.evaluate(() => [...document.querySelectorAll("#canvas svg.highlight-overlay.var-highlight")].map((el) => ({
    viewBox: el.getAttribute("viewBox"), h: el.getBoundingClientRect().height,
    hasUnderline: !!el.querySelector(".hl-underline"),
  })));
  log("updated-var-highlight", JSON.stringify(updHl));
  if (updHl.length !== 3) throw new Error("expected 3 var-highlight underlines for `updated`, got " + updHl.length + ": " + JSON.stringify(updHl));
  if (!updHl.every((g) => g.hasUnderline)) throw new Error("var-highlight is not a dotted underline: " + JSON.stringify(updHl));
  const mUpd = await metrics();
  if (!updHl.every((g) => Math.abs(g.h - mUpd.rowH) < 1)) throw new Error("var-highlight underline spans more than one row: " + JSON.stringify(updHl));
  // The second `updated` (the destructuring RHS) is a plain variable
  // that *is* the definition: no selected-expanded ring at all (the
  // level ring would underline the whole line; the Let node would
  // underline everything after it).
  let seenUpd = 0;
  for (const shard of await page.$$( "#canvas .shard")) {
    if ((await shard.textContent()) === "updated" && ++seenUpd === 2) { await shard.click(); break; }
  }
  const updExp = await page.evaluate(() => [...document.querySelectorAll("#canvas svg.highlight-overlay.selected-expanded")].map((el) => ({
    viewBox: el.getAttribute("viewBox"), h: el.getBoundingClientRect().height,
  })));
  log("updated-expanded", JSON.stringify(updExp));
  if (updExp.length !== 0)
    throw new Error("destructuring `updated` drew a selected-expanded ring: " + JSON.stringify(updExp));
  // Restore the corpus program for the delete-then-retype checks.
  await page.selectOption("#corpus", "small/04_record");
  await page.click("#load-corpus");
  const allShards = await page.$$( "#canvas .shard");
  let seenPerson = 0;
  for (const shard of allShards) {
    if ((await shard.textContent()) === "person" && ++seenPerson === 2) { await shard.scrollIntoViewIfNeeded(); await shard.click(); break; }
  }
  await page.keyboard.press("Delete");
  const afterDelete = await page.$eval("#status", (el) => el.textContent.trim());
  log("person-delete", afterDelete);
  if (!/holes: 1/.test(afterDelete)) throw new Error("Delete did not clear the person use to a hole: " + afterDelete);
  await page.keyboard.type("person");
  const afterType = await page.$eval("#status", (el) => el.textContent.trim());
  log("person-retyped", afterType);
  if (!afterType.includes('token: "person" (Enter commits)')) throw new Error("retyped token not shown as uncommitted: " + afterType);
  // Ctrl+Z before Enter steps the in-progress token back one
  // grapheme instead of popping history recorded before it opened.
  await page.keyboard.press("Control+z");
  const afterUndoType = await page.$eval("#status", (el) => el.textContent.trim());
  log("token-undo", afterUndoType);
  if (!afterUndoType.includes('token: "perso" (Enter commits)')) throw new Error("Ctrl+Z mid-token did not step the token back: " + afterUndoType);
  await page.keyboard.type("n"); // restore the undone grapheme before committing
  const decoWhileTyping = await page.$$eval("#canvas .decoration", (els) => els.length);
  if (decoWhileTyping !== 0) throw new Error("hole decoration still shown over the in-progress token preview: " + decoWhileTyping);
  await page.keyboard.press("Enter");
  const afterCommit = await page.$eval("#status", (el) => el.textContent.trim());
  const canvasAfter = await page.$eval("#canvas", (el) => el.textContent.trim());
  log("person-committed", afterCommit);
  if (!/holes: 0/.test(afterCommit) || !canvasAfter.includes("let name = person.name")) throw new Error("Enter did not commit the retyped person node: " + afterCommit + " / " + canvasAfter);

  // Hazel wrap_quote: shift+right across a whole word, then `"`,
  // wraps it in quotes (the re-add path after an unwrap). Start
  // from a fresh variable, walk the caret to its start, then
  // select the whole word with Shift+ArrowRight.
  await page.click("#new");
  await page.fill("#label", "Hazel");
  await page.click("#insert-variable");
  for (let i = 0; i < 5; i++) await page.keyboard.press("Shift+ArrowLeft");
  for (let i = 0; i < 5; i++) await page.keyboard.press("Shift+ArrowRight");
  await page.keyboard.type('"');
  const wrappedCanvas = await page.$eval("#canvas", (el) => el.textContent.trim());
  log("quote-wrap", wrappedCanvas);
  if (wrappedCanvas !== '"Hazel"') throw new Error("quote wrap did not produce \"Hazel\": " + wrappedCanvas);
  await page.keyboard.press("Control+z");
  const unwrappedCanvas = await page.$eval("#canvas", (el) => el.textContent.trim());
  if (unwrappedCanvas !== "Hazel") throw new Error("Ctrl+Z did not undo the quote wrap: " + unwrappedCanvas);

  // Edit modes: node mode moves between shards on plain arrows and
  // requires Enter to edit a leaf; text mode moves the caret.
  await page.click("#new");
  await page.fill("#label", "42");
  await page.click("#insert-integer");
  await page.click("#mode-node");
  const nodeStatus = await page.$eval("#status", (el) => el.textContent.trim());
  log("node-mode", nodeStatus);
  if (!nodeStatus.includes("mode: node")) throw new Error("node mode not shown in status: " + nodeStatus);
  await page.keyboard.press("Enter"); // EditNode seeds "42"
  await page.keyboard.type("3");
  await page.keyboard.press("Enter"); // commits 423
  const nodeEdited = await page.$eval("#canvas", (el) => el.textContent.trim());
  log("node-edit", nodeEdited);
  if (nodeEdited !== "423") throw new Error("node-mode Enter-edit did not commit 423: " + nodeEdited);
  await page.keyboard.press("F2"); // back to text mode
  const textStatus = await page.$eval("#status", (el) => el.textContent.trim());
  if (!textStatus.includes("mode: text")) throw new Error("F2 did not return to text mode: " + textStatus);

  // Chrome variations (host-only): default quiet = A panels collapsed
  // + B groups folded (status/result and palette stay visible); A and
  // B remain as pure variants; C hides groups/panels irrelevant to the
  // current scratch/exercise and text/node mode. Every action stays
  // reachable by toggling / switching.
  const hidden = (sel) => page.evaluate((s) => getComputedStyle(document.querySelector(s)).display === "none", sel);
  // The layout switcher is hidden in G/docs (editor-only view); drive
  // variation changes through the same change event it would fire.
  const setVariation = (v) => page.evaluate((v) => { const s = document.querySelector("#chrome-variation"); s.value = v; s.dispatchEvent(new Event("change", { bubbles: true })); }, v);
  const groups = () => page.$$eval("details.chrome-group", (els) => els.map((e) => [e.id, e.open]));
  const defaultVariation = await page.$eval("#chrome-variation", (el) => el.value);
  log("variation-default", defaultVariation);
  if (defaultVariation !== "g") throw new Error("default variation should be g (studio), got: " + defaultVariation);
  // The main flow unfolded groups for driving; re-selecting quiet
  // re-applies the fold (renderAll only re-folds on a variation change).
  await setVariation("all");
  await setVariation("quiet");
  if (!(await hidden("#holes")) || !(await hidden("#stepper"))) throw new Error("quiet should collapse secondary panels");
  if (await hidden("#status") || await hidden("#panel") || await hidden("#palette-open")) throw new Error("quiet must keep status, result and palette visible");
  // Quiet folds every button group; only the export/import field
  // stays open, exactly as the standalone textarea was before.
  if ((await groups()).some(([id, open]) => open && id !== "group-text-io")) throw new Error("quiet should fold all button groups (except export/import)");
  await page.click('button[data-panel-toggle="holes"]');
  if (await hidden("#holes")) throw new Error("quiet panel toggle did not open #holes");
  log("variation-quiet-holes", await page.$eval("#holes", (el) => el.textContent.trim()));
  await setVariation("a");
  if ((await groups()).some(([, open]) => !open)) throw new Error("variation A should open button groups (panels only)");
  await setVariation("b");
  const bGroups = await groups();
  log("variation-b-groups", JSON.stringify(bGroups));
  if (bGroups.length !== 8 || bGroups.some(([, open]) => open)) throw new Error("variation B should close all 8 button groups: " + JSON.stringify(bGroups));
  if (await hidden("#holes")) throw new Error("variation B should show panels (groups only)");
  await page.click('details#group-motion > summary');
  if (await hidden('button[data-motion="left"]')) throw new Error("opening B motion group did not reveal its buttons");
  await setVariation("a");
  await page.click("#mode-scratch"); // earlier sections left exercise mode loaded
  await setVariation("c");
  if (!(await hidden("#group-lessons")) || await hidden("#group-stepper") || await hidden("#group-inserts")) throw new Error("variation C scratch+text should hide lessons, show stepper/inserts");
  await page.click("#mode-node");
  if (await hidden("#group-motion") || !await hidden("#group-inserts")) throw new Error("variation C node mode should hide text-only inserts, keep motion");
  await page.click("#mode-text");
  if (await hidden("#group-inserts")) throw new Error("variation C text mode should show inserts again");
  await page.click("#mode-exercise");
  if (!await hidden("#group-stepper") || !await hidden("#group-probes") || await hidden("#group-lessons")) throw new Error("variation C exercise should hide stepper/probes, show lessons");
  await setVariation("quiet");
  await page.click('details#group-modes > summary'); // quiet folds groups; unfold modes to reach scratch
  await page.click("#mode-scratch");
  if (!(await hidden("#holes"))) throw new Error("returning to quiet should collapse panels again");

  // D embed: no intro, panels collapsed, groups folded. E Hazel-like:
  // result attached (margin-top 0), sticky bottom status. F tabbed:
  // exactly one secondary panel at a time. Compactness is measured:
  // each of D/E/F must be shorter than the quiet default on this
  // same document (D: intro+frame, E: attached result, F: textarea).
  const pageHeight = () => page.evaluate(() => document.body.scrollHeight);
  // Folded baseline: close every group first (the modes summary was
  // opened above to reach scratch), so D/E/F are compared against
  // a folded quiet, not an inflated one.
  await page.evaluate(() => document.querySelectorAll("details.chrome-group").forEach((d) => { d.open = false; }));
  await page.evaluate(() => { document.querySelector("#group-text-io").open = true; });
  const quietHeight = await pageHeight();
  await setVariation("d");
  const dHeight = await pageHeight();
  if (!(await hidden("h1")) || await hidden("#status") || !(await hidden("#holes"))) throw new Error("variation D should hide intro, collapse panels, keep status");
  if (!(dHeight < quietHeight)) throw new Error(`variation D should be shorter than quiet: ${dHeight} vs ${quietHeight}`);
  await setVariation("e");
  const eLayout = await page.evaluate(() => ({ panelMarginTop: getComputedStyle(document.querySelector("#panel")).marginTop, statusPosition: getComputedStyle(document.querySelector("#status")).position }));
  log("variation-e", JSON.stringify(eLayout));
  if (eLayout.panelMarginTop !== "0px" || eLayout.statusPosition !== "sticky") throw new Error("variation E should attach result and pin status: " + JSON.stringify(eLayout));
  if (!(await hidden("#holes"))) throw new Error("variation E should collapse secondary panels");
  const eHeight = await pageHeight();
  if (!(eHeight < quietHeight)) throw new Error(`variation E should be shorter than quiet: ${eHeight} vs ${quietHeight}`);
  await setVariation("f");
  const fHeight = await pageHeight();
  if (!(fHeight < quietHeight)) throw new Error(`variation F should be shorter than quiet: ${fHeight} vs ${quietHeight}`);
  const fTextIoOpen = await page.$eval("#group-text-io", (el) => el.open);
  if (!await hidden("#holes") || !await hidden("#membranes") || fTextIoOpen) throw new Error("variation F should start with no panel open and the export textarea folded");
  await page.click('button[data-panel-toggle="membranes"]');
  if (await hidden("#membranes") || !await hidden("#holes")) throw new Error("variation F should show exactly the membranes tab, one panel at a time");
  await page.click('button[data-panel-toggle="membranes"]');
  if (!await hidden("#membranes")) throw new Error("variation F re-clicking the active tab should close it");
  // Export/import must still work in F: unfold the motion and
  // text-io groups, export, then import the exported text back.
  await page.click('details#group-motion > summary');
  await page.click('details#group-text-io > summary');
  await page.click("#export");
  const fExported = await page.$eval("#saved-text", (el) => el.value);
  if (!fExported) throw new Error("variation F export produced no text");
  const fBefore = await page.$$eval("#canvas .shard", (els) => els.map((e) => e.textContent).join(""));
  await page.fill("#saved-text", fExported);
  await page.click("#import");
  const fAfter = await page.$$eval("#canvas .shard", (els) => els.map((e) => e.textContent).join(""));
  if (fAfter !== fBefore) throw new Error(`variation F import did not restore the document: ${fAfter} vs ${fBefore}`);
  // G (studio, the default): canvas + attached result + slim status
  // only — no h1/intro/switcher/toggle rows; groups and toggles sit
  // in the one drawer; Ctrl+K opens the palette (with host load/save).
  await setVariation("g");
  const gLayout = await page.evaluate(() => ({ variation: document.body.dataset.variation, panelMarginTop: getComputedStyle(document.querySelector("#panel")).marginTop, statusPosition: getComputedStyle(document.querySelector("#status")).position, drawerOpen: document.querySelector("#drawer").open }));
  log("variation-g", JSON.stringify(gLayout));
  if (gLayout.variation !== "g" || gLayout.panelMarginTop !== "0px" || gLayout.statusPosition !== "sticky" || gLayout.drawerOpen) throw new Error("variation G should attach result, pin status, start with drawer closed: " + JSON.stringify(gLayout));
  // isHidden, not hidden(): children of a closed <details>/drawer
  // keep their own computed display; Playwright sees the ancestor.
  if (!(await page.locator("h1").isHidden()) || !(await page.locator("#chrome-variation").isHidden()) || !(await page.locator("#palette-row").isHidden()) || !(await page.locator("#group-motion").isHidden())) throw new Error("variation G should hide h1, switcher, palette row and groups (in drawer)");
  if (await hidden("#drawer")) throw new Error("variation G should show the one drawer");
  await page.keyboard.press("Control+k");
  await page.fill("#palette-filter", "");
  const paletteText = await page.$eval("#palette", (el) => el.textContent);
  if (!paletteText.includes("Open file") || !paletteText.includes("Save file")) throw new Error("G palette should offer host load/save: " + paletteText.slice(0, 200));
  if (paletteText.includes("Lesson:")) throw new Error("G palette should not show docs-only lessons");
  await page.keyboard.press("Escape");
  await page.click("#drawer > summary");
  if (!(await page.$eval("#drawer", (el) => el.open))) throw new Error("G drawer should open");
  if (await hidden("#group-motion")) throw new Error("G drawer should expose the chrome groups");
  await page.click("#drawer > summary");
  // Docs preset: same G shell, plus the feature/lesson launcher in
  // the palette only — lessons appear there, not as visible rows.
  await setVariation("docs");
  if (!(await page.locator("h1").isHidden()) || !(await page.locator("#group-motion").isHidden())) throw new Error("docs preset should keep the G default view");
  await page.keyboard.press("Control+k");
  await page.fill("#palette-filter", "");
  const docsPalette = await page.$eval("#palette", (el) => el.textContent);
  if (!docsPalette.includes("Lesson: add one") || !docsPalette.includes("Lesson: greet") || !docsPalette.includes("Feature:")) throw new Error("docs palette should carry the lesson/feature launcher: " + docsPalette.slice(0, 200));
  await page.keyboard.press("Escape");
  await setVariation("quiet");
  if (!(await hidden("#holes"))) throw new Error("returning to quiet should collapse panels again");

  if (errors.length) throw new Error("page errors: " + errors.join("; "));
  log("errors", "none");
  await browser.close();
  console.log("UI SMOKE PASS");
}

main().catch((e) => { console.error("UI SMOKE FAIL:", e.message); process.exit(1); });
