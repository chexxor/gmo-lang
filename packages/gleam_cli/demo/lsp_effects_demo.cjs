// End-to-end weave M3 effects demo (W3.8, docs/plan/structured-editors/
// weave.md): the adapter's OWN modules - LspClient, offsets,
// SelectionController - driving the real `eyg lsp` server over stdio
// through the effect surface, exactly as extension.js does at runtime:
//
//   Doc A - the install-handler surgery:
//     1. eyg/installHandler on the `5` of `let x = 5`: the selection is
//        wrapped in `handle StandardOut(todo, (_) -> { 5 })` - the install
//        pattern of eyg_packages/aok/source/expect.eyg, handler slot a
//        hole, continuation evaluating the selection. Byte-exact.
//   Doc B - the perform surgery:
//     2. eyg/performCall on the `5`: -> `perform Log(5)`. Byte-exact.
//   Doc C - the picker's semantic source:
//     3. eyg/unhandledEffects inside a lambda that performs StandardOut:
//        the enclosing function's effect row names StandardOut.
//   Doc D - the picker's fallback source:
//     4. eyg/effectLabels: the harness inventory, StandardOut and ReadFile
//        among the labels.
//   Doc E - D1, the top-level perform:
//     5. didOpen of a program performing at the module's top level: an
//        advisory (severity 2) at the perform says modules are pure.
//   Doc F - D2, the handler that does not cover:
//     6. didOpen of a program with a covered and a stray perform of the
//        same label: an advisory (severity 2) names the handler that does
//        not cover the stray.
//
// The effect-row shrinkage itself (install_handler removes the label from
// the enclosing function's row) is the checker assertion in
// test/eyg/cli/install_handler_test.gleam - the demo proves the wire, the
// Gleam test proves the type. Every check prints one PASS/FAIL line; the
// script exits 0 only when all pass. Record the output in the weave.md
// Review as W3.8 evidence.
//
// Run from packages/gleam_cli:
//   node demo/lsp_effects_demo.cjs

"use strict";

const { spawn } = require("node:child_process");
const { join } = require("node:path");

const here = __dirname;
const pkgRoot = join(here, "..");

const { LspClient } = require("../../vscode-eyg/src/client");
const { offsetAt } = require("../../vscode-eyg/src/offsets");
const { SelectionController } = require("../../vscode-eyg/src/selection");

function serverCommand() {
  const appModule = join(
    pkgRoot,
    "build",
    "dev",
    "javascript",
    "eyg_cli",
    "eyg_cli.mjs",
  );
  try {
    require("node:fs").readFileSync(appModule);
    return [process.execPath, [join(here, "lsp_server_entry.mjs"), "lsp"]];
  } catch {
    // fall through to gleam run
  }
  return ["gleam", ["run", "--target", "javascript", "--runtime", "bun", "--", "lsp"]];
}

const [command, args] = serverCommand();
const server = spawn(command, args, { stdio: ["pipe", "pipe", "inherit"] });

let failures = 0;
function check(name, ok, detail) {
  const line = `${ok ? "PASS" : "FAIL"}  ${name}`;
  console.log(line);
  if (!ok) {
    failures += 1;
    if (detail) console.log(`      ${detail}`);
  }
}

// The (line, character) of the `tail`-th character after `needle` in
// `text`. The demo documents are ASCII, so character and byte arithmetic
// agree; the positions still go through offsets.offsetAt on the way to the
// server.
function position_of(text, needle, tail) {
  const idx = text.indexOf(needle);
  if (idx < 0) throw new Error(`needle not found: ${needle}`);
  const before = text.slice(0, idx);
  const line = before.split("\n").length - 1;
  const lineStart = before.lastIndexOf("\n") + 1;
  return { line, character: idx - lineStart + tail };
}

// One hand-built document: its uri, its text, the editor surface the
// controller needs. (No corpus file is used: the effect surface needs
// performs and handlers, which the corpus does not carry.)
function makeDoc(name, uri, text) {
  const state = {
    doc: { uri, text },
    cursor: { line: 0, character: 0 },
    selection: null,
    replacements: [],
    errors: [],
    version: 1,
  };
  const editor = {
    state,
    activeDocument: () => state.doc,
    cursor: () => state.cursor,
    selection: () => state.selection,
    setSelection: () => {},
    replaceDocumentText: (next) => {
      state.replacements.push(next);
      state.doc = { uri, text: next };
    },
    reportError: (message) => state.errors.push(message),
  };
  return { name, uri, text, state, editor };
}

// Diagnostics the server publishes, per uri, in order.
const diagnostics = new Map();
const diagWaiters = [];
const client = new LspClient({
  input: server.stdout,
  output: server.stdin,
  onNotification: (method, params) => {
    if (method === "textDocument/publishDiagnostics") {
      const list = diagnostics.get(params.uri) || [];
      list.push(params.diagnostics);
      diagnostics.set(params.uri, list);
      for (const wake of diagWaiters.splice(0)) wake();
    }
  },
});

function waitForDiagnostics(uri, count) {
  const arrived = () => (diagnostics.get(uri) || []).length >= count;
  if (arrived()) return Promise.resolve();
  return new Promise((resolve, reject) => {
    const timeout = setTimeout(
      () => reject(new Error(`timeout waiting for diagnostics for ${uri}`)),
      15000,
    );
    const rearm = () => {
      if (arrived()) {
        clearTimeout(timeout);
        resolve();
      } else {
        diagWaiters.push(rearm);
      }
    };
    diagWaiters.push(rearm);
  });
}

// Open a document and wait for its first diagnostics round.
async function openDoc(doc) {
  client.notify("textDocument/didOpen", {
    textDocument: { uri: doc.uri, languageId: "eyg", version: 1, text: doc.text },
  });
  await waitForDiagnostics(doc.uri, 1);
  doc.controller = new SelectionController({
    client,
    editor: doc.editor,
  });
}

// The extension's change listener, by hand.
async function syncChange(doc, text) {
  doc.state.version += 1;
  client.notify("textDocument/didChange", {
    textDocument: { uri: doc.uri, version: doc.state.version },
    contentChanges: [{ text }],
  });
  const expected = diagnostics.get(doc.uri).length;
  await waitForDiagnostics(doc.uri, expected + 1);
}

// Move the cursor and select; return the path the server answered with.
async function selectAt(doc, needle, tail) {
  const cursor = position_of(doc.state.doc.text, needle, tail);
  doc.state.cursor = cursor;
  await doc.controller.selectNode();
  return doc.controller.paths.get(doc.uri);
}

async function main() {
  await client.initialize();

  // ---------------------------------------------------------------- Doc A
  const docA = makeDoc("A", "file:///tmp/w38_demo_a.eyg", "let x = 5\nx");
  await openDoc(docA);

  // 1. installHandler on the `5`.
  await selectAt(docA, "let x = 5", 8);
  await docA.controller.installHandler("StandardOut");
  const afterA = "let x = handle StandardOut(todo, (_) -> { 5 })\nx";
  check(
    "A1 installHandler wraps the selection in the install pattern",
    docA.state.doc.text === afterA && docA.state.replacements.length === 1,
    JSON.stringify(docA.state.doc.text),
  );
  check("A1 installHandler clears the stale path", !docA.controller.paths.has(docA.uri));
  await syncChange(docA, afterA);

  // ---------------------------------------------------------------- Doc B
  const docB = makeDoc("B", "file:///tmp/w38_demo_b.eyg", "let x = 5\nx");
  await openDoc(docB);

  // 2. performCall on the `5`.
  await selectAt(docB, "let x = 5", 8);
  await docB.controller.performCall("Log");
  const afterB = "let x = perform Log(5)\nx";
  check(
    "B2 performCall wraps the selection in perform Log",
    docB.state.doc.text === afterB && docB.state.replacements.length === 1,
    JSON.stringify(docB.state.doc.text),
  );
  await syncChange(docB, afterB);

  // ---------------------------------------------------------------- Doc C
  const docC = makeDoc(
    "C",
    "file:///tmp/w38_demo_c.eyg",
    "let f = (_) -> { perform StandardOut(\"x\") }\nf",
  );
  await openDoc(docC);

  // 3. unhandledEffects inside the lambda: the row names StandardOut.
  await selectAt(docC, "perform StandardOut", 2);
  const unhandled = await docC.controller.unhandledEffects();
  check(
    "C3 unhandledEffects names the enclosing function's effect",
    unhandled && Array.isArray(unhandled.labels) && unhandled.labels.includes("StandardOut"),
    JSON.stringify(unhandled),
  );

  // ---------------------------------------------------------------- Doc D
  const docD = makeDoc("D", "file:///tmp/w38_demo_d.eyg", "let x = 5\nx");
  await openDoc(docD);

  // 4. effectLabels: the harness inventory, no selection needed.
  const inventory = await docD.controller.effectLabels();
  check(
    "D4 effectLabels carries the harness inventory",
    inventory && Array.isArray(inventory.labels) &&
      inventory.labels.includes("StandardOut") &&
      inventory.labels.includes("ReadFile") &&
      inventory.labels.includes("WriteFile"),
    JSON.stringify(inventory && inventory.labels.slice(0, 5)),
  );

  // ---------------------------------------------------------------- Doc E
  const docE = makeDoc(
    "E",
    "file:///tmp/w38_demo_e.eyg",
    "let greeting = perform StandardOut(\"hi\")\ngreeting",
  );
  await openDoc(docE);

  // 5. D1: the top-level perform, an advisory at the perform.
  const diagsE = (diagnostics.get(docE.uri) || [])[0] || [];
  check(
    "E5 D1 fires on the top-level perform as an advisory",
    diagsE.some(
      (d) =>
        d.severity === 2 &&
        /module's top level/.test(d.message) &&
        /StandardOut/.test(d.message),
    ),
    JSON.stringify(diagsE),
  );

  // ---------------------------------------------------------------- Doc F
  const docF = makeDoc(
    "F",
    "file:///tmp/w38_demo_f.eyg",
    "let f = (_) -> {\n" +
      "  let covered = handle StandardOut(todo, (_) -> { 1 })\n" +
      "  let stray = perform StandardOut(\"y\")\n" +
      "  covered\n" +
      "}\nf",
  );
  await openDoc(docF);

  // 6. D2: the handler that does not cover the stray perform.
  const diagsF = (diagnostics.get(docF.uri) || [])[0] || [];
  check(
    "F6 D2 fires on the uncovered perform as an advisory",
    diagsF.some(
      (d) => d.severity === 2 && /does not cover/.test(d.message),
    ),
    JSON.stringify(diagsF),
  );

  await client.shutdown();
  client.notify("exit", null);
  const code = await new Promise((resolve) => server.on("close", resolve));
  check("server exits after shutdown and exit", code === 0, `exit code ${code}`);

  console.log(
    failures === 0
      ? "weave M3 effects demo: PASS"
      : `weave M3 effects demo: FAIL (${failures})`,
  );
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((error) => {
  console.log(`FAIL  ${error.message}`);
  server.kill();
  process.exit(1);
});