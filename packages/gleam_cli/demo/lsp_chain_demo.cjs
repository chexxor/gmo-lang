// End-to-end weave M3 chain-tier demo (W3.5, W3.6,
// docs/plan/structured-editors/weave.md): the adapter's OWN modules -
// LspClient, offsets, SelectionController - driving the real `eyg lsp`
// server over stdio through the four chain commands on four corpus
// programs, exactly as extension.js does at runtime:
//
//   Doc A - small 01 (apply spine + move refusals):
//     1. eyg/insertMember on the `3` of !int_add(x, 3): a `, todo` member
//        after it -> !int_add(x, 3, todo).
//     2. eyg/removeMember on the inserted `todo`: the member goes with the
//        comma before it (it is the last argument) -> back to !int_add(x, 3),
//        byte-exact.
//     3. eyg/moveUp on the `let y = ...` value: refused - y references x,
//        which the move would place below it. Reported with its reason,
//        never applied.
//     4. eyg/moveDown on the `let x = ...` value: refused - the next
//        binding (y) references x, which the move would place below it.
//   Doc B - small 09 (the move that works):
//     5. eyg/moveUp on the `let value = 1` binding: value references
//        nothing, unfinished is jumped over -> the two bindings swap,
//        byte-exact; the hole inside the lambda survives the move.
//   Doc C - small 13 (cons chain):
//     6. eyg/insertMember on the `2` of [1, 2, 3]: -> [1, 2, todo, 3].
//     7. eyg/removeMember on the inserted `todo`: the member takes the
//        comma after it -> [1, 2,  3]; the double space stays, still
//        parsing - the hermetic test's recorded behavior, M0 decides.
//   Doc D - small 05 (case chain + the inherent refusal class):
//     8. eyg/insertMember on the first arm's value, tag "Error": the arm is
//        appended after the selected one -> two arms on one line, and the
//        server's checker confirms the document still parses.
//     9. eyg/removeMember on the `items` argument of !list_pop(items):
//        refused - removing a call's only argument leaves !list_pop(),
//        which EYG refuses ("unexpected `)`"). The inherent refusal class
//        the W3.5 measurement recorded: surgery cannot produce a valid
//        program here, and the refusal says why.
//
// Every didChange the controller triggers is sent to the server as the
// extension's change listener would (full sync) - the server's document
// store is what every request reads, so each transformation's output must
// be announced before the next request. Every check prints one PASS/FAIL
// line; the script exits 0 only when all pass. Record the output in the
// weave.md Review as W3.5/W3.6 evidence.
//
// Run from packages/gleam_cli:
//   node demo/lsp_chain_demo.cjs

"use strict";

const { spawn } = require("node:child_process");
const { readFileSync } = require("node:fs");
const { dirname, join } = require("node:path");

const here = __dirname;
const pkgRoot = join(here, "..");
const repoRoot = join(pkgRoot, "..", "..");
const corpus = (name) => join(repoRoot, "editors", "corpus", "small", name);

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
    readFileSync(appModule);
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
// `text`. The corpus is ASCII, so character and byte arithmetic agree; the
// positions still go through offsets.offsetAt on the way to the server.
function position_of(text, needle, tail) {
  const idx = text.indexOf(needle);
  if (idx < 0) throw new Error(`needle not found: ${needle}`);
  const before = text.slice(0, idx);
  const line = before.split("\n").length - 1;
  const lineStart = before.lastIndexOf("\n") + 1;
  return { line, character: idx - lineStart + tail };
}

// One open document: its uri, its text, the editor surface the controller
// needs, and the spy that records the exact params the controller sent.
function makeDoc(name, text) {
  const uri = `file://${corpus(name)}`;
  const state = {
    doc: { uri, text },
    cursor: { line: 0, character: 0 },
    selection: null,
    replacements: [],
    errors: [],
    version: 1,
  };
  const sent = [];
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
  return { name, uri, text, state, editor, sent };
}

// Diagnostics the server publishes, per uri, in order. Every didOpen and
// didChange publishes one; waitForDiagnostics(uri, n) resolves once n
// notifications for that uri have arrived.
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
    // Every notification wakes all waiters; this one resolves (and stops
    // re-arming) only when its own count is reached.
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
    client: {
      sendRequest: async (method, params) => {
        doc.sent.push({ method, params });
        return client.sendRequest(method, params);
      },
    },
    editor: doc.editor,
  });
}

// The extension's change listener, by hand: announce the transformation's
// output before the next request reads the server's store.
async function syncChange(doc, text) {
  doc.state.version += 1;
  client.notify("textDocument/didChange", {
    textDocument: { uri: doc.uri, version: doc.state.version },
    contentChanges: [{ text }],
  });
  const expected = diagnostics.get(doc.uri).length;
  await waitForDiagnostics(doc.uri, expected + 1);
}

// Move the cursor, select, and return the path the server answered with.
async function selectAt(doc, needle, tail, byteCheck) {
  const cursor = position_of(doc.state.doc.text, needle, tail);
  const byte = offsetAt(doc.state.doc.text, cursor.line, cursor.character);
  doc.state.cursor = cursor;
  await doc.controller.selectNode();
  const path = doc.controller.paths.get(doc.uri);
  check(
    `selectNode lands on ${JSON.stringify(needle.slice(0, 12))}... (byte ${byte} is ${JSON.stringify(doc.state.doc.text[byte])})`,
    byteCheck === undefined || doc.state.doc.text[byte] === byteCheck,
    `byte ${byte}`,
  );
  return path;
}

async function main() {
  await client.initialize();

  // ---------------------------------------------------------------- Doc A
  const docA = makeDoc(
    "01_arith.eyg",
    readFileSync(corpus("01_arith.eyg"), "utf8"),
  );
  await openDoc(docA);
  const commentA = "// small 01: integer arithmetic chain.\n";

  // 1. insertMember on the apply spine: a `, todo` after the `3`.
  const path3 = await selectAt(docA, "!int_add(x, 3)", 12, "3");
  await docA.controller.insertMember("");
  const afterA1 = commentA + "let x = 5\nlet y = !int_add(x, 3, todo)\nlet z = !int_multiply(y, 2)\nz";
  check(
    "A1 insertMember sends the path and the empty label",
    docA.sent.some(
      (entry) =>
        entry.method === "eyg/insertMember" &&
        JSON.stringify(entry.params.path) === JSON.stringify(path3) &&
        entry.params.label === "",
    ),
    JSON.stringify(docA.sent.slice(-1)),
  );
  check(
    "A1 insertMember appends the argument hole: !int_add(x, 3, todo)",
    docA.state.doc.text === afterA1 && docA.state.replacements.length === 1,
    JSON.stringify(docA.state.doc.text),
  );
  check("A1 insertMember clears the stale path", !docA.controller.paths.has(docA.uri));
  await syncChange(docA, afterA1);

  // 2. removeMember on the inserted `todo`: back to the original text.
  const pathTodoA = await selectAt(docA, "3, todo", 3, "t");
  await docA.controller.removeMember();
  check(
    "A2 removeMember sends the path",
    docA.sent.some(
      (entry) =>
        entry.method === "eyg/removeMember" &&
        JSON.stringify(entry.params.path) === JSON.stringify(pathTodoA),
    ),
    JSON.stringify(docA.sent.slice(-1)),
  );
  check(
    "A2 removeMember restores !int_add(x, 3) byte-exactly",
    docA.state.doc.text === docA.text && docA.state.replacements.length === 2,
    JSON.stringify(docA.state.doc.text),
  );
  check("A2 removeMember clears the stale path", !docA.controller.paths.has(docA.uri));
  await syncChange(docA, docA.text);

  // 3. moveUp on the `let y = ...` value: refused, y references x.
  const pathY = await selectAt(docA, "!int_add(x, 3)", 1);
  await docA.controller.moveUp();
  check(
    "A3 moveUp refusal is reported with its reason, not applied",
    docA.state.errors.length === 1 &&
      /references <x>/.test(docA.state.errors[0]) &&
      docA.state.doc.text === docA.text &&
      docA.state.replacements.length === 2,
    JSON.stringify({ errors: docA.state.errors, text: docA.state.doc.text }),
  );
  check(
    "A3 moveUp refusal leaves the selection usable",
    JSON.stringify(docA.controller.paths.get(docA.uri)) === JSON.stringify(pathY),
  );

  // 4. moveDown on the `let x = ...` value: refused, y references x.
  const pathX = await selectAt(docA, "let x = ", 8, "5");
  await docA.controller.moveDown();
  check(
    "A4 moveDown refusal names the next binding's reference",
    docA.state.errors.length === 2 &&
      /next binding references <x>/.test(docA.state.errors[1]) &&
      docA.state.doc.text === docA.text,
    JSON.stringify(docA.state.errors),
  );

  // ---------------------------------------------------------------- Doc B
  const docB = makeDoc(
    "09_hole.eyg",
    readFileSync(corpus("09_hole.eyg"), "utf8"),
  );
  await openDoc(docB);
  const commentB = "// small 09: vacant hole through a lambda.\n";

  // 5. moveUp on `let value = 1`: independent, the two bindings swap.
  const pathValue = await selectAt(docB, "let value = ", 12, "1");
  await docB.controller.moveUp();
  const afterB1 =
    commentB +
    "let value = 1\n" +
    "let unfinished = (x) -> { todo }\n" +
    "let result = unfinished(value)\n" +
    "result";
  check(
    "B1 moveUp sends the path",
    docB.sent.some(
      (entry) =>
        entry.method === "eyg/moveUp" &&
        JSON.stringify(entry.params.path) === JSON.stringify(pathValue),
    ),
    JSON.stringify(docB.sent.slice(-1)),
  );
  check(
    "B1 moveUp swaps the independent bindings, byte-exact",
    docB.state.doc.text === afterB1 && docB.state.replacements.length === 1,
    JSON.stringify(docB.state.doc.text),
  );
  check("B1 moveUp clears the stale path", !docB.controller.paths.has(docB.uri));
  await syncChange(docB, afterB1);

  // ---------------------------------------------------------------- Doc C
  const docC = makeDoc(
    "13_shared_list.eyg",
    readFileSync(corpus("13_shared_list.eyg"), "utf8"),
  );
  await openDoc(docC);
  const commentC =
    "// small 13: one let-bound list, two record fields - shared use (L2.3).\n";

  // 6. insertMember on the cons chain: a `, todo` after the `2`.
  const path2 = await selectAt(docC, "[1, 2", 4, "2");
  await docC.controller.insertMember("");
  const afterC1 =
    commentC + "let items = [1, 2, todo, 3]\nlet pair = {first: items, second: items}\npair";
  check(
    "C1 insertMember appends the list hole: [1, 2, todo, 3]",
    docC.state.doc.text === afterC1 && docC.state.replacements.length === 1,
    JSON.stringify(docC.state.doc.text),
  );
  check("C1 insertMember clears the stale path", !docC.controller.paths.has(docC.uri));
  await syncChange(docC, afterC1);

  // 7. removeMember on the inserted `todo`: the member takes the comma
  //    after it (the `3` follows), so the space before todo and the space
  //    after the comma both stay - [1, 2,  3]. The double space is the
  //    hermetic test's recorded behavior: still parses, M0 decides.
  const pathTodoC = await selectAt(docC, "2, todo", 3, "t");
  await docC.controller.removeMember();
  const afterC2 =
    commentC + "let items = [1, 2,  3]\nlet pair = {first: items, second: items}\npair";
  check(
    "C2 removeMember takes the comma after the member: [1, 2,  3]",
    docC.state.doc.text === afterC2 && docC.state.replacements.length === 2,
    JSON.stringify(docC.state.doc.text),
  );
  check("C2 removeMember clears the stale path", !docC.controller.paths.has(docC.uri));
  await syncChange(docC, afterC2);

  // ---------------------------------------------------------------- Doc D
  const docD = makeDoc(
    "05_list_pop.eyg",
    readFileSync(corpus("05_list_pop.eyg"), "utf8"),
  );
  await openDoc(docD);
  const commentD = "// small 05: list head via list_pop tag match.\n";

  // 8. insertMember on the case chain: the Error arm after the first arm.
  const pathArm = await selectAt(docD, "{ result.head }", 2, "r");
  await docD.controller.insertMember("Error");
  const afterD1 =
    commentD +
    "let items = [1, 2, 3]\n" +
    "match !list_pop(items) {\n" +
    "  Ok(result) -> { result.head } Error(_) -> { todo }\n" +
    "  Error(_) -> { 0 }\n" +
    "}";
  check(
    "D1 insertMember sends the path and the tag label",
    docD.sent.some(
      (entry) =>
        entry.method === "eyg/insertMember" &&
        JSON.stringify(entry.params.path) === JSON.stringify(pathArm) &&
        entry.params.label === "Error",
    ),
    JSON.stringify(docD.sent.slice(-1)),
  );
  check(
    "D1 insertMember appends the arm after the selected one",
    docD.state.doc.text === afterD1 && docD.state.replacements.length === 1,
    JSON.stringify(docD.state.doc.text),
  );
  check("D1 insertMember clears the stale path", !docD.controller.paths.has(docD.uri));
  await syncChange(docD, afterD1);
  const diagD = (diagnostics.get(docD.uri) || []).at(-1);
  check(
    "D1 the two-arms-on-one-line document parses: no parse error in the diagnostics",
    Array.isArray(diagD) &&
      !diagD.some((diagnostic) => /unexpected|parse/i.test(diagnostic.message)),
    JSON.stringify(diagD),
  );

  // 9. removeMember on the only argument of !list_pop(items): the inherent
  //    refusal class - removing it would leave !list_pop().
  const pathItems = await selectAt(docD, "!list_pop(", 10, "i");
  await docD.controller.removeMember();
  check(
    "D2 removeMember refusal is reported with its reason, not applied",
    docD.state.errors.length === 1 &&
      /unexpected `\)`/.test(docD.state.errors[0]) &&
      docD.state.doc.text === afterD1 &&
      docD.state.replacements.length === 1,
    JSON.stringify({ errors: docD.state.errors, text: docD.state.doc.text }),
  );
  check(
    "D2 removeMember refusal leaves the selection usable",
    JSON.stringify(docD.controller.paths.get(docD.uri)) === JSON.stringify(pathItems),
  );

  await client.shutdown();
  client.notify("exit", null);
  const code = await new Promise((resolve) => server.on("close", resolve));
  check("server exits after shutdown and exit", code === 0, `exit code ${code}`);

  console.log(
    failures === 0
      ? "weave M3 chain demo: PASS"
      : `weave M3 chain demo: FAIL (${failures})`,
  );
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((error) => {
  console.log(`FAIL  ${error.message}`);
  server.kill();
  process.exit(1);
});