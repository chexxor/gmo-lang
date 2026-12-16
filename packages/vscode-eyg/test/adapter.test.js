// The headless adapter test (weave W1.5, docs/plan/structured-editors/
// weave.md): VS Code/VSCodium is not installed on this host, so the adapter
// is demonstrated where it can be proven without one - its logic, against
// the same protocol the server speaks.
//
// What is proven here:
// - framing: encode/decode round trips, partial chunks, byte-exact bodies;
// - offsets: (line, character) <-> UTF-8 byte offsets, including a
//   surrogate-pair case where the UTF-16 and UTF-8 counts diverge;
// - client: request/response correlation, notifications, error rejection;
// - selection: the four structural commands send the requests the server
//   defines, carry the right params, and apply the returned span as the
//   editor selection - with a fake client and a fake editor, no vscode.
// - transformations (W2.3): wrap and abstract send eyg/wrap and
//   eyg/abstract with the remembered path, replace the document with the
//   returned text, and clear the stale path; without a selection they say
//   so instead of guessing.
// - the M3 floor (W3.2-W3.4): wrapKinds reads the server's picker input,
//   clear and insertSibling replace the document like wrap does, and all
//   three say "select first" without a selection.
// - the chain tier (W3.5, W3.6): insertMember, removeMember, moveUp and
//   moveDown carry the remembered path (insertMember also the label),
//   replace the document like wrap does, report a refusal with its reason
//   instead of applying it, and say "select first" without a selection.
// - the W3.7 HUD: the three renderers' pure halves over one table - the
//   code action mapping, the affordance strip (a subset of it) and the
//   keybinding mirror, checked against the REAL package.json in both
//   directions; plus pathAt, the silent node-remembering the lightbulb
//   uses.
// - the W3.8 effect surface: installHandler and performCall carry the
//   remembered path and the picked label, replace the document like wrap
//   does, and say "select first" without a selection; the picker's two
//   sources (unhandledEffects, effectLabels) relay the server's answers.
// - the W3.9 file tier: addImport carries the remembered path and the
//   prompted location and says "select first" without a selection;
//   definition relays the server's target answer and reports a refusal
//   instead of guessing a path.
//
// Run: node --test test/  (from packages/vscode-eyg)

"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const { EventEmitter } = require("node:events");

const { encodeMessage, createParser } = require("../src/framing");
const { offsetAt, positionAt } = require("../src/offsets");
const { LspClient } = require("../src/client");
const { SelectionController } = require("../src/selection");
const {
  codeActions,
  affordanceStrip,
  keybindingMismatches,
} = require("../src/codeactions");
const adapter_package = require("../package.json");

test("framing: a message round-trips through encode and parse", () => {
  const body = { jsonrpc: "2.0", id: 1, method: "eyg/selectNode", params: {} };
  const parser_messages = [];
  const parser = createParser((message) => parser_messages.push(message));
  parser.feed(encodeMessage(body));
  assert.deepEqual(parser_messages, [body]);
});

test("framing: a partial chunk is held until the rest arrives", () => {
  const body = { jsonrpc: "2.0", method: "textDocument/publishDiagnostics" };
  const wire = encodeMessage(body);
  const seen = [];
  const parser = createParser((message) => seen.push(message));
  parser.feed(wire.subarray(0, wire.length - 3));
  assert.deepEqual(seen, []);
  parser.feed(wire.subarray(wire.length - 3));
  assert.deepEqual(seen, [body]);
});

test("framing: two bodies in one chunk come out earliest first", () => {
  const first = { jsonrpc: "2.0", id: 1, result: "a" };
  const second = { jsonrpc: "2.0", method: "window/logMessage" };
  const seen = [];
  const parser = createParser((message) => seen.push(message));
  parser.feed(Buffer.concat([encodeMessage(first), encodeMessage(second)]));
  assert.deepEqual(seen, [first, second]);
});

test("framing: a body with multi-byte utf8 keeps byte-exact lengths", () => {
  const body = { jsonrpc: "2.0", result: "label: \u{1F331} \u00e9" };
  const seen = [];
  const parser = createParser((message) => seen.push(message));
  parser.feed(encodeMessage(body));
  assert.deepEqual(seen, [body]);
});

const text = "let x = 5\nlet y = \"a\u{1F331}b\"\ny";

test("offsets: ascii positions convert both ways", () => {
  assert.equal(offsetAt(text, 0, 8), 8); // the `5` on line 0
  // Byte 9 is the newline itself: positionAt snaps to the character that
  // starts there, which is still on line 0.
  assert.deepEqual(positionAt(text, 9), { line: 0, character: 9 });
  // A character past a line's end clamps to the line end: line 2 holds a
  // single `y` at byte 27, so character 4 clamps to byte 28, the position
  // just after it.
  assert.equal(offsetAt(text, 2, 4), 28);
  assert.deepEqual(positionAt(text, offsetAt(text, 2, 4)), {
    line: 2,
    character: 1,
  });
});

test("offsets: utf-8 byte counts survive a surrogate pair", () => {
  // Line 1 holds a\u{1F331}b: the emoji is 4 utf-8 bytes, 2 code units.
  // Line 1 characters: l e t ' ' y ' ' = ' ' " a <emoji 2 units> b " -
  // so `b` is character 12, at byte 24 (line start 10 + 10 + 4).
  const byte_of_b = offsetAt(text, 1, 12);
  assert.equal(byte_of_b, 10 + 10 + 4);
  assert.deepEqual(positionAt(text, byte_of_b), { line: 1, character: 12 });
  // A byte offset inside the emoji (bytes 20-23) snaps to the emoji's
  // start, not a cut.
  assert.deepEqual(positionAt(text, 21), { line: 1, character: 10 });
});

test("client: requests correlate by id, notifications dispatch", async () => {
  const input = new EventEmitter();
  const written = [];
  const output = { write: (chunk) => written.push(chunk) };
  const notifications = [];
  const client = new LspClient({
    input,
    output,
    onNotification: (method, params) => notifications.push([method, params]),
  });

  const pending = client.sendRequest("eyg/selectNode", { offset: 8 });
  // The server answers out of band: feed a framed response.
  const request = JSON.parse(
    Buffer.concat(written)
      .toString("utf8")
      .split("\r\n\r\n")[1],
  );
  input.emit(
    "data",
    encodeMessage({ jsonrpc: "2.0", id: request.id, result: { path: [0], span: [8, 9] } }),
  );
  assert.deepEqual(await pending, { path: [0], span: [8, 9] });

  input.emit(
    "data",
    encodeMessage({
      jsonrpc: "2.0",
      method: "textDocument/publishDiagnostics",
      params: { uri: "file:///tmp/x.eyg", diagnostics: [] },
    }),
  );
  assert.equal(notifications.length, 1);
  assert.equal(notifications[0][0], "textDocument/publishDiagnostics");
});

test("client: an error response rejects the request", async () => {
  const input = new EventEmitter();
  const written = [];
  const client = new LspClient({
    input,
    output: { write: (chunk) => written.push(chunk) },
  });
  const pending = client.sendRequest("eyg/selectNode", {});
  const request = JSON.parse(
    Buffer.concat(written)
      .toString("utf8")
      .split("\r\n\r\n")[1],
  );
  input.emit(
    "data",
    encodeMessage({
      jsonrpc: "2.0",
      id: request.id,
      error: { code: -32603, message: "document does not parse" },
    }),
  );
  await assert.rejects(pending, /document does not parse/);
});

// A fake editor with the same shape the vscode wiring provides.
function fakeEditor(initial) {
  const state = {
    doc: initial.doc,
    cursor: initial.cursor || { line: 0, character: 0 },
    selection: initial.selection || null,
    set_selections: [],
    replacements: [],
    errors: [],
  };
  return {
    state,
    activeDocument: () => state.doc,
    cursor: () => state.cursor,
    selection: () => state.selection,
    setSelection: (start, end) => state.set_selections.push({ start, end }),
    replaceDocumentText: (text) => {
      state.replacements.push(text);
      state.doc = { ...state.doc, text };
      state.selection = { start: { line: 0, character: 0 }, end: { line: 0, character: 0 } };
    },
    reportError: (message) => state.errors.push(message),
  };
}

function fakeClient(responses) {
  const state = { requests: [] };
  return {
    state,
    sendRequest: async (method, params) => {
      state.requests.push({ method, params });
      const response = responses[method];
      if (response instanceof Error) throw response;
      return response;
    },
  };
}

const doc = { uri: "file:///tmp/sel.eyg", text };

test("selection: selectNode sends the cursor offset and applies the span", async () => {
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3, 0], span: [8, 9] },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  assert.deepEqual(client.state.requests, [
    {
      method: "eyg/selectNode",
      params: { textDocument: { uri: doc.uri }, offset: 8 },
    },
  ]);
  assert.deepEqual(editor.state.set_selections, [
    { start: { line: 0, character: 8 }, end: { line: 0, character: 9 } },
  ]);
});

test("selection: selectParent grows from the remembered path", async () => {
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3, 0], span: [8, 9] },
    "eyg/selectParent": { path: [3], span: [4, 9] },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.selectParent();
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3, 0],
  });
  assert.deepEqual(editor.state.set_selections.at(-1), {
    start: { line: 0, character: 4 },
    end: { line: 0, character: 9 },
  });
});

test("selection: selectChild carries the path and the cursor anchor", async () => {
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/selectChild": { path: [3, 0], span: [8, 9] },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.selectChild();
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3],
    offset: 8,
  });
  assert.deepEqual(editor.state.set_selections.at(-1).start, {
    line: 0,
    character: 8,
  });
});

test("selection: expandSelection sends an inclusive byte range", async () => {
  const editor = fakeEditor({
    doc,
    selection: {
      start: { line: 0, character: 4 },
      end: { line: 0, character: 9 },
    },
  });
  const client = fakeClient({
    "eyg/expandSelection": { path: [], span: [0, text.length - 1] },
  });
  const controller = new SelectionController({ client, editor });
  await controller.expandSelection();
  // VS Code's end is exclusive; the server's is inclusive: end - 1.
  assert.deepEqual(client.state.requests[0].params, {
    textDocument: { uri: doc.uri },
    start: 4,
    end: 8,
  });
});

test("selection: without a selection, parent and child say so", async () => {
  const editor = fakeEditor({ doc });
  const client = fakeClient({});
  const controller = new SelectionController({ client, editor });
  await controller.selectParent();
  await controller.selectChild();
  assert.equal(client.state.requests.length, 0);
  assert.equal(editor.state.errors.length, 2);
  assert.match(editor.state.errors[0], /Select Node first/);
});

test("selection: a server error is reported, not thrown", async () => {
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": new Error("document does not parse"),
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  assert.equal(editor.state.set_selections.length, 0);
  assert.match(editor.state.errors[0], /document does not parse/);
});

// Transformations (W2.3): wrap and abstract over the remembered path.

test("transformations: wrap carries path, kind and label, then replaces", async () => {
  const wrapped = `${text}\nlet wrapped = 1`;
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3, 0], span: [8, 9] },
    "eyg/wrap": { text: wrapped },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.wrap("lambda", "n");
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3, 0],
    kind: "lambda",
    label: "n",
  });
  // The returned text becomes the document, through the editor.
  assert.deepEqual(editor.state.replacements, [wrapped]);
  assert.equal(editor.state.doc.text, wrapped);
  // The transformation replaced the document: the old path is stale, so
  // the next grow says "select first" instead of growing into new text.
  await controller.selectParent();
  assert.equal(client.state.requests.length, 2);
  assert.match(editor.state.errors.at(-1), /Select Node first/);
});

test("transformations: abstract carries the name and replaces", async () => {
  const extracted = `${text}\nlet z = 5`;
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/abstract": { text: extracted },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.abstract("z");
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3],
    name: "z",
  });
  assert.deepEqual(editor.state.replacements, [extracted]);
  assert.equal(editor.state.doc.text, extracted);
  assert.equal(controller.paths.has(doc.uri), false);
});

test("transformations: without a selection, wrap and abstract say so", async () => {
  const editor = fakeEditor({ doc });
  const client = fakeClient({});
  const controller = new SelectionController({ client, editor });
  await controller.wrap("list", "");
  await controller.abstract("z");
  assert.equal(client.state.requests.length, 0);
  assert.equal(editor.state.replacements.length, 0);
  assert.equal(editor.state.errors.length, 2);
  assert.match(editor.state.errors[0], /Select Node first/);
});

test("transformations: a server refusal is reported, not applied", async () => {
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/wrap": new Error("<handle> is reserved: effect-handler vocabulary cannot be a binding name"),
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.wrap("lambda", "handle");
  assert.equal(editor.state.replacements.length, 0);
  assert.match(editor.state.errors.at(-1), /reserved/);
  // The refusal left the selection alone: the path is still usable.
  assert.deepEqual(controller.paths.get(doc.uri), [3]);
});

// The M3 floor (W3.2-W3.4): the kind picker's input and the two hole
// commands, over the same remembered path and the same discipline.

test("transformations: wrapKinds carries the path and returns the picker", async () => {
  const kinds = {
    kinds: [
      { name: "lambda", applicable: true, reason: "", type_checks: null },
      { name: "let", applicable: true, reason: "", type_checks: true },
      { name: "match", applicable: false, reason: "not a statement", type_checks: null },
    ],
  };
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/wrapKinds": kinds,
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  const result = await controller.wrapKinds();
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3],
  });
  // The picker's input comes back for the command to show; the document
  // and the path are untouched.
  assert.deepEqual(result, kinds);
  assert.deepEqual(editor.state.replacements, []);
  assert.deepEqual(controller.paths.get(doc.uri), [3]);
});

test("transformations: clear replaces the document and clears the path", async () => {
  const cleared = text.replace("5", "todo");
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3, 0], span: [8, 9] },
    "eyg/clear": { text: cleared },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.clear();
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3, 0],
  });
  assert.deepEqual(editor.state.replacements, [cleared]);
  assert.equal(editor.state.doc.text, cleared);
  assert.equal(controller.paths.has(doc.uri), false);
});

test("transformations: insertSibling replaces the document and clears the path", async () => {
  const sibling = `let _ = todo\n${text}`;
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/insertSibling": { text: sibling },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.insertSibling();
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3],
  });
  assert.deepEqual(editor.state.replacements, [sibling]);
  assert.equal(editor.state.doc.text, sibling);
  assert.equal(controller.paths.has(doc.uri), false);
});

test("transformations: without a selection, the floor commands say so", async () => {
  const editor = fakeEditor({ doc });
  const client = fakeClient({});
  const controller = new SelectionController({ client, editor });
  const kinds = await controller.wrapKinds();
  assert.equal(kinds, null);
  await controller.clear();
  await controller.insertSibling();
  assert.equal(client.state.requests.length, 0);
  assert.equal(editor.state.replacements.length, 0);
  assert.equal(editor.state.errors.length, 3);
  assert.match(editor.state.errors[0], /Select Node first/);
});

// The chain tier (W3.5, W3.6): insertMember, removeMember, moveUp and
// moveDown over the same remembered path and the same discipline.

test("chain: insertMember carries path and label, then replaces", async () => {
  const inserted = `${text}\nlet z = todo`;
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/insertMember": { text: inserted },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.insertMember("z");
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3],
    label: "z",
  });
  assert.deepEqual(editor.state.replacements, [inserted]);
  assert.equal(editor.state.doc.text, inserted);
  assert.equal(controller.paths.has(doc.uri), false);
});

test("chain: removeMember replaces the document and clears the path", async () => {
  const removed = text.replace("let y = ", "");
  const editor = fakeEditor({ doc, cursor: { line: 1, character: 4 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [5], span: [10, 20] },
    "eyg/removeMember": { text: removed },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.removeMember();
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [5],
  });
  assert.deepEqual(editor.state.replacements, [removed]);
  assert.equal(editor.state.doc.text, removed);
  assert.equal(controller.paths.has(doc.uri), false);
});

test("chain: moveUp and moveDown carry only the path", async () => {
  const moved = `let y = "a\u{1F331}b"\nlet x = 5\ny`;
  const editor = fakeEditor({ doc, cursor: { line: 1, character: 4 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [5], span: [10, 20] },
    "eyg/moveUp": { text: moved },
    "eyg/moveDown": { text: moved },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.moveUp();
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [5],
  });
  assert.deepEqual(editor.state.replacements, [moved]);
  // The move replaced the document: the path is stale, so select again.
  await controller.selectNode();
  await controller.moveDown();
  assert.deepEqual(client.state.requests[3].params, {
    textDocument: { uri: doc.uri },
    path: [5],
  });
  assert.equal(editor.state.replacements.length, 2);
});

test("chain: a removal refusal is reported, not applied", async () => {
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3, 0], span: [8, 9] },
    "eyg/removeMember": new Error(
      "removeMember: removing the only argument of a call would leave `f()` - unexpected `)`",
    ),
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.removeMember();
  assert.equal(editor.state.replacements.length, 0);
  assert.match(editor.state.errors.at(-1), /unexpected `\)`/);
  // The refusal left the selection alone: the path is still usable.
  assert.deepEqual(controller.paths.get(doc.uri), [3, 0]);
});

test("chain: without a selection, the chain commands say so", async () => {
  const editor = fakeEditor({ doc });
  const client = fakeClient({});
  const controller = new SelectionController({ client, editor });
  await controller.insertMember("z");
  await controller.removeMember();
  await controller.moveUp();
  await controller.moveDown();
  assert.equal(client.state.requests.length, 0);
  assert.equal(editor.state.replacements.length, 0);
  assert.equal(editor.state.errors.length, 4);
  assert.match(editor.state.errors[0], /Select Node first/);
});

// The W3.8 effect surface: the two semantic surgeries carry the remembered
// path and the picked label; the pickers' two sources (the enclosing
// function's unhandled effects, the harness inventory) are the server's
// answers, relayed unmodified.

test("effects: installHandler carries path and label, then replaces", async () => {
  const handled = `let x = handle StandardOut(todo, (_) -> { 5 })\nx`;
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/installHandler": { text: handled },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.installHandler("StandardOut");
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3],
    label: "StandardOut",
  });
  assert.deepEqual(editor.state.replacements, [handled]);
  assert.equal(editor.state.doc.text, handled);
  assert.equal(controller.paths.has(doc.uri), false);
});

test("effects: performCall carries path and label, then replaces", async () => {
  const performed = `let x = perform Log(5)\nx`;
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/performCall": { text: performed },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.performCall("Log");
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3],
    label: "Log",
  });
  assert.deepEqual(editor.state.replacements, [performed]);
  assert.equal(controller.paths.has(doc.uri), false);
});

test("effects: the picker sources relay the server's answers", async () => {
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/unhandledEffects": { labels: ["StandardOut"] },
    "eyg/effectLabels": { labels: ["StandardOut", "ReadFile", "WriteFile"] },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  const unhandled = await controller.unhandledEffects();
  assert.deepEqual(unhandled, { labels: ["StandardOut"] });
  const inventory = await controller.effectLabels();
  assert.deepEqual(inventory.labels.length, 3);
  // The inventory needs no selection - it is the harness's own surface.
  const controller2 = new SelectionController({ client, editor: fakeEditor({ doc }) });
  assert.ok((await controller2.effectLabels()).labels.length > 0);
});

test("effects: without a selection, the effect surgeries say so", async () => {
  const editor = fakeEditor({ doc });
  const client = fakeClient({});
  const controller = new SelectionController({ client, editor });
  await controller.installHandler("StandardOut");
  await controller.performCall("Log");
  await controller.unhandledEffects();
  assert.equal(client.state.requests.length, 0);
  assert.equal(editor.state.replacements.length, 0);
  assert.equal(editor.state.errors.length, 3);
  assert.match(editor.state.errors[0], /Select Node first/);
});

// The W3.9 file tier: addImport carries the remembered path and the
// prompted location; definition is cursor-driven and relays the server's
// target answer - a refusal is reported, never guessed into a path.

test("file tier: addImport carries path and importPath, then replaces", async () => {
  const imported = `let _ = import "util.eyg"\nlet x = 5\nx`;
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3], span: [4, 9] },
    "eyg/addImport": { text: imported },
  });
  const controller = new SelectionController({ client, editor });
  await controller.selectNode();
  await controller.addImport("util.eyg");
  assert.deepEqual(client.state.requests[1].params, {
    textDocument: { uri: doc.uri },
    path: [3],
    importPath: "util.eyg",
  });
  assert.deepEqual(editor.state.replacements, [imported]);
  assert.equal(editor.state.doc.text, imported);
  assert.equal(controller.paths.has(doc.uri), false);
});

test("file tier: without a selection, addImport says so", async () => {
  const editor = fakeEditor({ doc });
  const client = fakeClient({});
  const controller = new SelectionController({ client, editor });
  await controller.addImport("util.eyg");
  assert.equal(client.state.requests.length, 0);
  assert.equal(editor.state.replacements.length, 0);
  assert.match(editor.state.errors[0], /Select Node first/);
});

test("file tier: definition relays the server's target", async () => {
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/definition": { target: "file:///tmp/util.eyg", kind: "file" },
  });
  const controller = new SelectionController({ client, editor });
  const answer = await controller.definition(8);
  assert.deepEqual(answer, { target: "file:///tmp/util.eyg", kind: "file" });
  assert.deepEqual(client.state.requests[0].params, {
    textDocument: { uri: doc.uri },
    offset: 8,
  });
});

test("file tier: a definition refusal is reported, not applied", async () => {
  const editor = fakeEditor({ doc });
  const client = fakeClient({
    "eyg/definition": new Error("the import target does not exist on disk"),
  });
  const controller = new SelectionController({ client, editor });
  const answer = await controller.definition(8);
  assert.equal(answer, null);
  assert.match(editor.state.errors.at(-1), /does not exist on disk/);
  // No document was touched: a refusal never replaces anything.
  assert.equal(editor.state.replacements.length, 0);
});

// The W3.7 HUD: one table, three renderers. The table's shape comes from
// the server (eyg/applicable); the renderers' pure halves are proven here,
// and the keybinding renderer is proven against the REAL package.json -
// the mirror must hold in both directions, or a command is undiscoverable
// or unaccelerated (the bug the plan names).

// The fixture table: the fourteen rows, with the presentation the server's
// applicable_presentation carries (title + keybinding per command).
const fixture_table = [
  { id: "selectNode", title: "Select Node", keybinding: "ctrl+alt+s", enabled: true, reason: "" },
  { id: "selectParent", title: "Select Parent", keybinding: "ctrl+alt+up", enabled: true, reason: "" },
  { id: "selectChild", title: "Select Child", keybinding: "ctrl+alt+down", enabled: true, reason: "" },
  { id: "wrap", title: "Wrap Selection...", keybinding: "ctrl+alt+w", enabled: true, reason: "" },
  { id: "abstract", title: "Abstract Selection to Let", keybinding: null, enabled: false, reason: "no binding around the selection" },
  { id: "clear", title: "Clear Selection", keybinding: "ctrl+alt+k", enabled: true, reason: "" },
  { id: "insertSibling", title: "Insert Sibling Hole", keybinding: "ctrl+alt+i", enabled: false, reason: "inside a record literal" },
  { id: "addImport", title: "Add Import...", keybinding: null, enabled: true, reason: "" },
  { id: "insertMember", title: "Insert Chain Member", keybinding: "ctrl+alt+m", enabled: true, reason: "" },
  { id: "removeMember", title: "Remove Chain Member", keybinding: "ctrl+alt+backspace", enabled: true, reason: "" },
  { id: "moveUp", title: "Move Binding Up", keybinding: "ctrl+alt+shift+up", enabled: false, reason: "no binding above to move past" },
  { id: "moveDown", title: "Move Binding Down", keybinding: "ctrl+alt+shift+down", enabled: true, reason: "" },
  { id: "installHandler", title: "Install Handler...", keybinding: "ctrl+alt+h", enabled: true, reason: "" },
  { id: "performCall", title: "Wrap in Perform...", keybinding: "ctrl+alt+p", enabled: true, reason: "" },
];

test("hud: the code action renderer maps every row one-to-one", () => {
  const rendered = codeActions(fixture_table);
  assert.deepEqual(
    rendered.map((action) => action.id),
    fixture_table.map((row) => row.id),
  );
  assert.deepEqual(rendered[0], {
    id: "selectNode",
    title: "Select Node",
    keybinding: "ctrl+alt+s",
    enabled: true,
    reason: "",
  });
  // A refused row keeps its reason; a null keybinding stays null.
  assert.equal(rendered[4].enabled, false);
  assert.equal(rendered[4].reason, "no binding around the selection");
  assert.equal(rendered[4].keybinding, null);
  // An empty table renders empty, not an error.
  assert.deepEqual(codeActions(null), []);
});

test("hud: the affordance strip is the top enabled rows, a subset", () => {
  const strip = affordanceStrip(fixture_table, 3);
  assert.deepEqual(
    strip.map((action) => action.id),
    ["selectNode", "selectParent", "selectChild"],
  );
  // A subset of the code action set - never a different set.
  const rendered = codeActions(fixture_table);
  for (const action of strip) {
    assert.ok(rendered.some((row) => row.id === action.id));
  }
  // Every strip row is enabled.
  assert.ok(strip.every((action) => action.enabled));
  // Fewer enabled rows than asked for: what there is.
  const one_enabled = [{ id: "selectNode", title: "Select Node", keybinding: "ctrl+alt+s", enabled: true, reason: "" }];
  assert.equal(affordanceStrip(one_enabled, 3).length, 1);
});

test("hud: the keybinding mirror holds against the real package.json", () => {
  // The mirror, in both directions: every table row with a keybinding is
  // bound in package.json, every bound eyg. command has a table row, and
  // the two agree on the key.
  const mismatches = keybindingMismatches(
    fixture_table,
    adapter_package.contributes.keybindings,
  );
  assert.deepEqual(mismatches, []);
});

test("hud: the mirror check catches drift in both directions", () => {
  // A table row whose key is not bound.
  const drifted = fixture_table.map((row) =>
    row.id === "clear" ? { ...row, keybinding: "ctrl+alt+x" } : row,
  );
  const mismatches = keybindingMismatches(
    drifted,
    adapter_package.contributes.keybindings,
  );
  assert.equal(mismatches.length, 1);
  assert.match(mismatches[0], /eyg\.clear: keybinding drift/);
  // A bound command with no table row.
  const orphan = [
    { command: "eyg.selectNode", key: "ctrl+alt+s" },
    { command: "eyg.orphanCommand", key: "ctrl+alt+z" },
  ];
  const rows = [{ id: "selectNode", title: "Select Node", keybinding: "ctrl+alt+s" }];
  const mismatches2 = keybindingMismatches(rows, orphan);
  assert.equal(mismatches2.length, 1);
  assert.match(mismatches2[0], /eyg\.orphanCommand: bound in package\.json but no table row/);
});

test("hud: pathAt remembers the node without moving the selection", async () => {
  const editor = fakeEditor({ doc, cursor: { line: 0, character: 8 } });
  const client = fakeClient({
    "eyg/selectNode": { path: [3, 0], span: [8, 9] },
  });
  const controller = new SelectionController({ client, editor });
  const path = await controller.pathAt(8);
  assert.deepEqual(path, [3, 0]);
  assert.deepEqual(controller.paths.get(doc.uri), [3, 0]);
  // No selection was set: the lightbulb's position is not the editor's
  // selection.
  assert.deepEqual(editor.state.set_selections, []);
  // A position with no node answers null, silently.
  const client2 = fakeClient({ "eyg/selectNode": new Error("outside the document") });
  const controller2 = new SelectionController({ client: client2, editor: fakeEditor({ doc }) });
  assert.equal(await controller2.pathAt(9999), null);
});