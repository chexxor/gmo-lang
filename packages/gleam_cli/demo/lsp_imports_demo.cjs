// End-to-end weave M3 file-tier demo (W3.9, docs/plan/structured-editors/
// weave.md): the adapter's OWN modules - LspClient, offsets,
// SelectionController - driving the real `eyg lsp` server over stdio
// through the file tier, exactly as extension.js does at runtime:
//
//   Fixture - a target file on disk (/tmp/eyg_demo_import_target.eyg),
//     written before the run and removed after: the file tier's one
//     question is "is the target on disk", and the demo answers it with
//     the disk itself.
//   Doc A - the happy path:
//     1. didOpen of a document importing the fixture: NO import diagnostic
//        - D3 fires on the failure, not on the import.
//     2. eyg/definition at the import's string: the server resolves the
//        relative reference against the document's directory and answers
//        the target's file uri (kind "file").
//     3. eyg/addImport above the selected line: `let _ = import
//        "util.eyg"` inserted, byte-exact; the stale path is cleared.
//   Doc B - the missing target:
//     4. didOpen of a document importing a file that is not there: D3's
//        missing-target advisory (severity 2) at the import expression.
//     5. eyg/definition at the same import: refused - the refusal names
//        the missing file, and a definition the disk cannot confirm is not
//        offered (the controller reports it, applies nothing).
//   Doc C - the published module:
//     6. didOpen of a document on a non-file uri importing relatively:
//        D3's published-module advisory - the relative import has no
//        directory to resolve against.
//     7. eyg/definition at the same import: refused, "the document is not
//        a file".
//
// Every didChange the controller triggers is sent to the server as the
// extension's change listener would (full sync). Every check prints one
// PASS/FAIL line; the script exits 0 only when all pass. Record the output
// in the weave.md Review as W3.9 evidence.
//
// Run from packages/gleam_cli:
//   node demo/lsp_imports_demo.cjs

"use strict";

const { spawn } = require("node:child_process");
const { readFileSync, writeFileSync, rmSync } = require("node:fs");
const { join } = require("node:path");

const here = __dirname;
const pkgRoot = join(here, "..");

const { LspClient } = require("../../vscode-eyg/src/client");
const { offsetAt } = require("../../vscode-eyg/src/offsets");
const { SelectionController } = require("../../vscode-eyg/src/selection");

const TARGET = "/tmp/eyg_demo_import_target.eyg";
const MISSING = "/tmp/eyg_demo_import_missing_xyz.eyg";

// The fixture: the target file the happy path resolves to. The missing
// target is guaranteed absent. Written before the server starts, removed
// after it exits - the demo leaves nothing behind.
writeFileSync(TARGET, "0\n");
try {
  rmSync(MISSING, { force: true });
} catch {
  // nothing to remove
}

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
    readFileSync(appModule);
    return [process.execPath, [join(here, "lsp_server_entry.mjs"), "lsp"]];
  } catch {
    // fall through to gleam run
  }
  return ["gleam", ["run", "--target", "javascript", "--runtime", "bun", "--", "lsp"]];
}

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
// controller needs. (No corpus file is used: the file tier needs imports
// and a fixture target, which the corpus does not carry.)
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

const [command, args] = serverCommand();
const server = spawn(command, args, { stdio: ["pipe", "pipe", "inherit"] });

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

async function syncChange(doc, text) {
  doc.state.version += 1;
  client.notify("textDocument/didChange", {
    textDocument: { uri: doc.uri, version: doc.state.version },
    contentChanges: [{ text }],
  });
  const expected = diagnostics.get(doc.uri).length;
  await waitForDiagnostics(doc.uri, expected + 1);
}

async function selectAt(doc, needle, tail) {
  const cursor = position_of(doc.state.doc.text, needle, tail);
  doc.state.cursor = cursor;
  await doc.controller.selectNode();
  return doc.controller.paths.get(doc.uri);
}

// The byte offset of the `tail`-th character after `needle` - what the
// definition request carries.
function offset_of(text, needle, tail) {
  const cursor = position_of(text, needle, tail);
  return offsetAt(text, cursor.line, cursor.character);
}

async function main() {
  await client.initialize();

  // ---------------------------------------------------------------- Doc A
  const docA = makeDoc(
    "A",
    "file:///tmp/eyg_demo_imports_main.eyg",
    `let _ = import "eyg_demo_import_target.eyg"\n0`,
  );
  await openDoc(docA);

  // 1. The import resolves: no diagnostic.
  const diagsA = (diagnostics.get(docA.uri) || [])[0] || [];
  check(
    "A1 an import whose target is on disk carries no diagnostic",
    diagsA.length === 0,
    JSON.stringify(diagsA),
  );

  // 2. definition at the import's string: the target's file uri.
  const target_answer = await docA.controller.definition(
    offset_of(docA.state.doc.text, "eyg_demo_import_target.eyg", 3),
  );
  check(
    "A2 definition resolves the relative import to the target's uri",
    target_answer && target_answer.target === `file://${TARGET}` &&
      target_answer.kind === "file",
    JSON.stringify(target_answer),
  );

  // 3. addImport above the selected line.
  await selectAt(docA, "let _ = import", 2);
  await docA.controller.addImport("util.eyg");
  const afterA =
    'let _ = import "util.eyg"\nlet _ = import "eyg_demo_import_target.eyg"\n0';
  check(
    "A3 addImport inserts the import line above the selected line",
    docA.state.doc.text === afterA && docA.state.replacements.length === 1,
    JSON.stringify(docA.state.doc.text),
  );
  check("A3 addImport clears the stale path", !docA.controller.paths.has(docA.uri));
  await syncChange(docA, afterA);

  // ---------------------------------------------------------------- Doc B
  const docB = makeDoc(
    "B",
    "file:///tmp/eyg_demo_imports_missing.eyg",
    `let _ = import "eyg_demo_import_missing_xyz.eyg"\n0`,
  );
  await openDoc(docB);

  // 4. D3's missing-target case: the advisory at the import.
  const diagsB = (diagnostics.get(docB.uri) || [])[0] || [];
  check(
    "B4 D3 fires on the missing target as an advisory",
    diagsB.some(
      (d) =>
        d.severity === 2 &&
        /does not exist on disk/.test(d.message) &&
        /eyg_demo_import_missing_xyz\.eyg/.test(d.message),
    ),
    JSON.stringify(diagsB),
  );

  // 5. definition at the same import: refused, reported, nothing applied.
  const errors_before = docB.state.errors.length;
  const refused = await docB.controller.definition(
    offset_of(docB.state.doc.text, "eyg_demo_import_missing_xyz.eyg", 3),
  );
  check(
    "B5 definition refuses the missing target and reports the reason",
    refused === null && docB.state.errors.length === errors_before + 1 &&
      /does not exist on disk/.test(docB.state.errors.at(-1)) &&
      docB.state.replacements.length === 0,
    JSON.stringify({
      refused,
      errors: docB.state.errors,
      replacements: docB.state.replacements.length,
    }),
  );

  // ---------------------------------------------------------------- Doc C
  const docC = makeDoc(
    "C",
    "virtual://demo/published.eyg",
    `let _ = import "util.eyg"\n0`,
  );
  await openDoc(docC);

  // 6. D3's published-module case: the relative import has no directory.
  const diagsC = (diagnostics.get(docC.uri) || [])[0] || [];
  check(
    "C6 D3 fires on the published module's relative import",
    diagsC.some(
      (d) => d.severity === 2 && /not a file/.test(d.message),
    ),
    JSON.stringify(diagsC),
  );

  // 7. definition at the same import: refused, "not a file".
  const errors_c = docC.state.errors.length;
  const refused_c = await docC.controller.definition(
    offset_of(docC.state.doc.text, "util.eyg", 2),
  );
  check(
    "C7 definition refuses the non-file document",
    refused_c === null && docC.state.errors.length === errors_c + 1 &&
      /not a file/.test(docC.state.errors.at(-1)),
    JSON.stringify({ refused_c, errors: docC.state.errors }),
  );

  await client.shutdown();
  client.notify("exit", null);
  const code = await new Promise((resolve) => server.on("close", resolve));
  check("server exits after shutdown and exit", code === 0, `exit code ${code}`);

  // The fixture is the demo's own: it leaves nothing behind.
  rmSync(TARGET, { force: true });

  console.log(
    failures === 0
      ? "weave M3 file-tier demo: PASS"
      : `weave M3 file-tier demo: FAIL (${failures})`,
  );
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((error) => {
  console.log(`FAIL  ${error.message}`);
  server.kill();
  try {
    rmSync(TARGET, { force: true });
  } catch {
    // nothing to remove
  }
  process.exit(1);
});