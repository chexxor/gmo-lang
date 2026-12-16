// End-to-end weave M3 floor demo (W3.1-W3.4,
// docs/plan/structured-editors/weave.md): the adapter's OWN modules -
// LspClient, offsets, SelectionController - driving the real `eyg lsp`
// server over stdio through the four new command families on a corpus
// program, exactly as extension.js does at runtime:
//
//   1. eyg/selectionChain (W3.1): the chain VS Code's expand-selection
//      grows through - innermost first, spans nesting outward, ending at
//      the root. The adapter's SelectionRange provider assembles from
//      this; the demo proves the wire shape the provider consumes.
//   2. eyg/wrapKinds (W3.3): the kind picker's input - every kind, its
//      applicability and its type-check answer, in the server's class
//      order (0/1/2/3, recorded in lsp.gleam).
//   3. wrap through the picker's answer: the `3` of {x: 3, y: 4} wrapped
//      in a list -> {x: [3], y: 4}.
//   4. eyg/clear (W3.2): the `3` inside the list cleared to a hole ->
//      {x: [todo], y: 4}; the server's diagnostics then say the hole is
//      real ("this expression is not yet implemented").
//   5. eyg/insertSibling (W3.4): a `let _ = todo` above the selected
//      node's line.
//
// Every didChange the controller triggers is sent to the server as the
// extension's change listener would (full sync) - the server's document
// store is what every request reads, so each transformation's output must
// be announced before the next request. Every check prints one PASS/FAIL
// line; the script exits 0 only when all pass. Record the output in the
// weave.md Review as W3 evidence.
//
// Run from packages/gleam_cli:
//   node demo/lsp_floor_demo.cjs

"use strict";

const { spawn } = require("node:child_process");
const { readFileSync } = require("node:fs");
const { dirname, join } = require("node:path");

const here = __dirname;
const pkgRoot = join(here, "..");
const repoRoot = join(pkgRoot, "..", "..");
const corpusProgram = join(
  repoRoot,
  "editors",
  "corpus",
  "small",
  "14_numeric_record.eyg",
);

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

const uri = `file://${corpusProgram}`;
const originalText = readFileSync(corpusProgram, "utf8");

// The expected texts, derived from the transform module's surgery (the
// selected node's span is replaced; insertSibling inserts at the selected
// node's line start). Hardcoded here so the demo asserts exact output, not
// just shape - the same discipline as the W2.3 transform demo.
const comment_line =
  "// small 14: numeric record fields - constant lens targets (L2.2).\n";
const expected_after_list_wrap =
  comment_line + "let point = {x: [3], y: 4}\npoint";
const expected_after_clear =
  comment_line + "let point = {x: [todo], y: 4}\npoint";
const expected_after_sibling =
  comment_line +
  "let _ = todo\n" +
  "let point = {x: [todo], y: 4}\n" +
  "point";

// Diagnostics the server publishes, as the extension collects them: one
// per didOpen/didChange, in order. The waiters all wake on every
// notification; waitForDiagnostics(n) resolves once n have arrived.
const diagnostics = [];
const diagWaiters = [];
const client = new LspClient({
  input: server.stdout,
  output: server.stdin,
  onNotification: (method, params) => {
    if (method === "textDocument/publishDiagnostics" && params.uri === uri) {
      diagnostics.push(params.diagnostics);
      for (const wake of diagWaiters.splice(0)) wake();
    }
  },
});

function waitForDiagnostics(count) {
  if (diagnostics.length >= count) return Promise.resolve();
  return new Promise((resolve, reject) => {
    const timeout = setTimeout(
      () => reject(new Error("timeout waiting for diagnostics")),
      15000,
    );
    diagWaiters.push(() => {
      clearTimeout(timeout);
      resolve();
    });
  });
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

// The editor surface the controller needs, stateful: a transformation
// replaces the document, exactly as the vscode wiring's edit does (the
// didChange that follows is sent by hand below, as the extension's
// listener would).
function makeEditor(text) {
  const state = {
    doc: { uri, text },
    cursor: { line: 0, character: 0 },
    selection: null,
    selections: [],
    replacements: [],
    errors: [],
  };
  return {
    state,
    activeDocument: () => state.doc,
    cursor: () => state.cursor,
    selection: () => state.selection,
    setSelection: (start, end) => state.selections.push({ start, end }),
    replaceDocumentText: (text) => {
      state.replacements.push(text);
      state.doc = { uri, text };
      state.selection = {
        start: { line: 0, character: 0 },
        end: { line: 0, character: 0 },
      };
    },
    reportError: (message) => state.errors.push(message),
  };
}

// The client with a spy: the demo asserts on the exact params the
// controller sent, not just on what came back.
function spyClient(inner, sent) {
  return {
    sendRequest: async (method, params) => {
      sent.push({ method, params });
      return inner.sendRequest(method, params);
    },
  };
}

// The picker class of one wire entry, recomputed here: the rule the server
// orders by (applicable-and-type-checking, applicable-no-question,
// applicable-hole-fails, refused).
function class_of(kind) {
  if (!kind.applicable) return 3;
  if (kind.type_checks === true) return 0;
  if (kind.type_checks === null) return 1;
  return 2;
}

async function main() {
  await client.initialize();
  client.notify("textDocument/didOpen", {
    textDocument: { uri, languageId: "eyg", version: 1, text: originalText },
  });
  await waitForDiagnostics(1);
  check(
    "clean corpus program publishes an empty diagnostics list",
    diagnostics[0].length === 0,
    JSON.stringify(diagnostics[0]),
  );

  const sent = [];
  const editor = makeEditor(originalText);
  const controller = new SelectionController({
    client: spyClient(client, sent),
    editor,
  });

  // 1. select the `3` of `{x: 3, y: 4}` - position computed from the text.
  const cursor_on_three = position_of(originalText, "{x: 3", 4);
  const byte_of_three = offsetAt(
    originalText,
    cursor_on_three.line,
    cursor_on_three.character,
  );
  check(
    "the cursor computed for `3` really sits on `3`",
    originalText[byte_of_three] === "3",
    `byte ${byte_of_three} is ${JSON.stringify(originalText[byte_of_three])}`,
  );
  editor.state.cursor = cursor_on_three;
  await controller.selectNode();
  const landing = controller.paths.get(uri);
  const landing_selection = editor.state.selections.at(-1);

  // 2. eyg/selectionChain (W3.1): the chain the SelectionRange provider
  //    grows through. The wire shape the provider consumes: innermost
  //    first, every entry the {path, span} shape, spans nesting outward,
  //    ending at the root.
  const chain_result = await client.sendRequest("eyg/selectionChain", {
    textDocument: { uri },
    offset: byte_of_three,
  });
  const chain = chain_result && chain_result.chain;
  check(
    "selectionChain starts at the landing the selectNode returned",
    Array.isArray(chain) &&
      chain.length >= 2 &&
      JSON.stringify(chain[0].path) === JSON.stringify(landing),
    JSON.stringify(chain && chain[0]),
  );
  check(
    "selectionChain ends at the root",
    Array.isArray(chain) &&
      JSON.stringify(chain[chain.length - 1].path) === "[]",
    JSON.stringify(chain && chain[chain.length - 1]),
  );
  check(
    "selectionChain spans nest outward, each enclosing the next",
    Array.isArray(chain) &&
      chain.every((entry, i) => {
        if (i + 1 >= chain.length) return true;
        const next = chain[i + 1];
        // The list is innermost first: the next entry encloses this one.
        return (
          next.span[0] <= entry.span[0] && entry.span[1] <= next.span[1]
        );
      }),
    JSON.stringify(chain),
  );
  check(
    "selectionChain's landing span is the selection the controller applied",
    Array.isArray(chain) &&
      landing_selection !== undefined &&
      offsetAt(
        originalText,
        landing_selection.start.line,
        landing_selection.start.character,
      ) === chain[0].span[0],
    JSON.stringify({ chain0: chain && chain[0], landing_selection }),
  );

  // 3. eyg/wrapKinds (W3.3): the picker's input. Every kind, the server's
  //    class order, and `list` applicable at this position.
  const kinds_result = await controller.wrapKinds();
  const kinds = kinds_result && kinds_result.kinds;
  check(
    "wrapKinds returns every kind exactly once",
    Array.isArray(kinds) &&
      kinds.length === 7 &&
      new Set(kinds.map((kind) => kind.name)).size === 7 &&
      [
        "lambda",
        "list",
        "record",
        "let",
        "apply_fun",
        "apply_arg",
        "match",
      ].every((name) => kinds.some((kind) => kind.name === name)),
    JSON.stringify(kinds),
  );
  check(
    "wrapKinds orders by class: 0, 1, 2, 3 never decrease",
    Array.isArray(kinds) &&
      JSON.stringify(
        kinds.map(class_of).sort((a, b) => a - b),
      ) === JSON.stringify(kinds.map(class_of)),
    JSON.stringify(kinds && kinds.map(class_of)),
  );
  const list_kind = Array.isArray(kinds)
    ? kinds.find((kind) => kind.name === "list")
    : null;
  check("list is applicable at the `3`", list_kind && list_kind.applicable);

  // 4. wrap through the picker's answer: the list kind, no label.
  await controller.wrap("list", "");
  check(
    "wrap sends the remembered path, the kind and the empty label",
    sent.some(
      (entry) =>
        entry.method === "eyg/wrap" &&
        JSON.stringify(entry.params.path) === JSON.stringify(landing) &&
        entry.params.kind === "list" &&
        entry.params.label === "",
    ),
    JSON.stringify(sent),
  );
  check(
    "wrap replaces the document with {x: [3], y: 4}",
    editor.state.doc.text === expected_after_list_wrap &&
      editor.state.replacements.length === 1,
    JSON.stringify(editor.state.doc.text),
  );
  check("wrap clears the stale path", !controller.paths.has(uri));

  // The extension's change listener sends this automatically; the demo
  // sends it by hand - the server's store is what the next request reads.
  client.notify("textDocument/didChange", {
    textDocument: { uri, version: 2 },
    contentChanges: [{ text: expected_after_list_wrap }],
  });
  await waitForDiagnostics(2);
  check(
    "the wrapped document publishes empty diagnostics (it parses)",
    diagnostics[1].length === 0,
    JSON.stringify(diagnostics[1]),
  );

  // 5. eyg/clear (W3.2): the `3` inside the list cleared to a hole.
  const cursor_in_list = position_of(expected_after_list_wrap, "[3", 1);
  const byte_in_list = offsetAt(
    expected_after_list_wrap,
    cursor_in_list.line,
    cursor_in_list.character,
  );
  check(
    "the re-select cursor sits on the `3` inside the list",
    expected_after_list_wrap[byte_in_list] === "3",
    `byte ${byte_in_list}`,
  );
  editor.state.cursor = cursor_in_list;
  await controller.selectNode();
  const hole_path = controller.paths.get(uri);
  await controller.clear();
  check(
    "clear sends the re-selected path",
    sent.some(
      (entry) =>
        entry.method === "eyg/clear" &&
        JSON.stringify(entry.params.path) === JSON.stringify(hole_path),
    ),
    JSON.stringify(sent.slice(-2)),
  );
  check(
    "clear replaces the `3` with a hole: {x: [todo], y: 4}",
    editor.state.doc.text === expected_after_clear &&
      editor.state.replacements.length === 2,
    JSON.stringify(editor.state.doc.text),
  );
  check("clear clears the stale path", !controller.paths.has(uri));

  client.notify("textDocument/didChange", {
    textDocument: { uri, version: 3 },
    contentChanges: [{ text: expected_after_clear }],
  });
  await waitForDiagnostics(3);
  check(
    "the hole is real: the checker reports it is not yet implemented",
    diagnostics[2].some((diagnostic) =>
      /not yet implemented|incomplete/.test(diagnostic.message),
    ),
    JSON.stringify(diagnostics[2]),
  );

  // 6. eyg/insertSibling (W3.4): a `let _ = todo` above the selected
  //    node's line - the hole's line.
  const cursor_on_hole = position_of(expected_after_clear, "[todo", 1);
  const byte_on_hole = offsetAt(
    expected_after_clear,
    cursor_on_hole.line,
    cursor_on_hole.character,
  );
  check(
    "the sibling cursor sits on the hole",
    expected_after_clear[byte_on_hole] === "t",
    `byte ${byte_on_hole} is ${JSON.stringify(expected_after_clear[byte_on_hole])}`,
  );
  editor.state.cursor = cursor_on_hole;
  await controller.selectNode();
  const sibling_path = controller.paths.get(uri);
  await controller.insertSibling();
  check(
    "insertSibling sends the re-selected path",
    sent.some(
      (entry) =>
        entry.method === "eyg/insertSibling" &&
        JSON.stringify(entry.params.path) === JSON.stringify(sibling_path),
    ),
    JSON.stringify(sent.slice(-2)),
  );
  check(
    "insertSibling holes a statement above the hole's line",
    editor.state.doc.text === expected_after_sibling &&
      editor.state.replacements.length === 3,
    JSON.stringify(editor.state.doc.text),
  );
  check(
    "the inserted statement appears exactly once",
    editor.state.doc.text.split("let _ = todo").length - 1 === 1,
  );

  client.notify("textDocument/didChange", {
    textDocument: { uri, version: 4 },
    contentChanges: [{ text: expected_after_sibling }],
  });
  await waitForDiagnostics(4);
  check(
    "the document with the sibling hole still reports the hole, not a parse error",
    diagnostics[3].some((diagnostic) =>
      /not yet implemented|incomplete/.test(diagnostic.message),
    ) && !diagnostics[3].some((diagnostic) => /unexpected|parse/i.test(diagnostic.message)),
    JSON.stringify(diagnostics[3]),
  );

  await client.shutdown();
  client.notify("exit", null);
  const code = await new Promise((resolve) => server.on("close", resolve));
  check("server exits after shutdown and exit", code === 0, `exit code ${code}`);

  console.log(
    failures === 0
      ? "weave M3 floor demo: PASS"
      : `weave M3 floor demo: FAIL (${failures})`,
  );
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((error) => {
  console.log(`FAIL  ${error.message}`);
  server.kill();
  process.exit(1);
});