// The SEQ VS Code adapter.
//
// Thin by design: it spawns the `seq lsp` server, routes diagnostics
// and inlay hints to the editor, keeps the server's document store
// in sync, and binds the structural-selection and transformation
// commands to the server's custom requests. Selection and
// transformations are never reimplemented here - the logic lives in
// src/ and in packages/seq_compiler's seq/surface.gleam, and the
// headless adapter test (test/) proves the wire discipline without
// VS Code.
//
// SEQ differences from the EYG adapter, by design: no go-to-definition
// (the SEQ compiler resolves nothing across files), and no
// install-handler / perform-call commands (SEQ surfaces effects as
// capability bindings - `with cap: T = handler do body` - not as
// perform calls against an effect inventory). The commands that
// remain are the structural ones.

"use strict";

const vscode = require("vscode");
const { spawn } = require("child_process");
const { LspClient } = require("./src/client");
const { SelectionController } = require("./src/selection");
const { offsetAt, positionAt } = require("./src/offsets");
const { codeActions, affordanceStrip } = require("./src/codeactions");

/** @type {LspClient | null} */
let client = null;
/** @type {SelectionController | null} */
let controller = null;
/** @type {import("child_process").ChildProcess | null} */
let server_process = null;

function activate(context) {
  const config = vscode.workspace.getConfiguration("seq");
  const server_path = config.get("serverPath") || "seq";
  const server_args = config.get("serverArgs") || ["lsp"];

  server_process = spawn(server_path, server_args, {
    stdio: ["pipe", "pipe", "inherit"],
  });

  const diagnostics = vscode.languages.createDiagnosticCollection("seq");

  client = new LspClient({
    input: server_process.stdout,
    output: server_process.stdin,
    onNotification: (method, params) => {
      if (method === "textDocument/publishDiagnostics") {
        publish_diagnostics(diagnostics, params);
      }
    },
  });

  controller = new SelectionController({ client, editor: vscode_editor() });

  // Document sync: the server's structural requests need the
  // document text it holds, and the server advertises full sync
  // (textDocumentSync: 1) - one contentChange carrying the whole
  // document. Without these notifications every request would answer
  // "document is not open" in real use.
  context.subscriptions.push(
    vscode.commands.registerCommand("seq.selectNode", () =>
      controller.selectNode(),
    ),
    vscode.commands.registerCommand("seq.selectParent", () =>
      controller.selectParent(),
    ),
    vscode.commands.registerCommand("seq.selectChild", () =>
      controller.selectChild(),
    ),
    vscode.commands.registerCommand("seq.wrap", () => prompt_wrap()),
    vscode.commands.registerCommand("seq.clear", () => controller.clear()),
    vscode.commands.registerCommand("seq.insertSibling", () =>
      controller.insertSibling(),
    ),
    vscode.commands.registerCommand("seq.abstract", () => prompt_abstract()),
    vscode.commands.registerCommand("seq.insertMember", () =>
      prompt_insert_member(),
    ),
    vscode.commands.registerCommand("seq.removeMember", () =>
      controller.removeMember(),
    ),
    vscode.commands.registerCommand("seq.moveUp", () => controller.moveUp()),
    vscode.commands.registerCommand("seq.moveDown", () =>
      controller.moveDown(),
    ),
    // Documents already open when the extension activates: the server
    // starts empty, so every open .seq document is announced once.
    ...vscode.workspace.textDocuments.map((document) => {
      if (document.languageId === "seq" && client) {
        client.notify("textDocument/didOpen", {
          textDocument: {
            uri: document.uri.toString(),
            languageId: document.languageId,
            version: document.version,
            text: document.getText(),
          },
        });
      }
      return { dispose: () => {} };
    }),
    vscode.workspace.onDidOpenTextDocument((document) => {
      if (document.languageId === "seq" && client) {
        client.notify("textDocument/didOpen", {
          textDocument: {
            uri: document.uri.toString(),
            languageId: document.languageId,
            version: document.version,
            text: document.getText(),
          },
        });
      }
    }),
    vscode.workspace.onDidChangeTextDocument((event) => {
      if (event.document.languageId === "seq" && client) {
        client.notify("textDocument/didChange", {
          textDocument: {
            uri: event.document.uri.toString(),
            version: event.document.version,
          },
          // Full sync: one change, the whole document.
          contentChanges: [{ text: event.document.getText() }],
        });
      }
    }),
    vscode.workspace.onDidCloseTextDocument((document) => {
      if (document.languageId === "seq" && client) {
        client.notify("textDocument/didClose", {
          textDocument: { uri: document.uri.toString() },
        });
      }
    }),
    vscode.languages.registerInlayHintsProvider({ language: "seq" }, {
      provideInlayHints: (document) => request_hints(document),
    }),
    // Expand-selection is VS Code's built-in smart-select, fed by the
    // server's selection chain - the adapter never walks the tree
    // itself.
    vscode.languages.registerSelectionRangeProvider({ language: "seq" }, {
      provideSelectionRanges: (document, positions) =>
        provide_selection_ranges(document, positions),
    }),
    // The lightbulb. One table (seq/applicable at the lightbulb's
    // node), rendered as Refactor code actions; refusals show their
    // reason and stay unselectable. The baseline is always offered:
    // the table's selection rows are enabled everywhere, so the
    // lightbulb never disappears.
    vscode.languages.registerCodeActionsProvider(
      { language: "seq" },
      {
        provideCodeActions: (document, range) =>
          provide_code_actions(document, range),
      },
      { providedCodeActionKinds: [vscode.CodeActionKind.Refactor] },
    ),
    // The node-mode flag. The selection-change listener is debounced
    // 100 ms, so a drag answers with nothing until it pauses - a HUD
    // that flashes on every mouse-up is worse than none.
    vscode.window.onDidChangeTextEditorSelection((event) => {
      schedule_node_mode(event);
    }),
    diagnostics,
    { dispose: () => stop_server() },
  );

  client.initialize().catch(() => {
    // The server refused or died: diagnostics stay empty, the commands
    // report their own errors through the editor.
  });
}

function deactivate() {
  stop_server();
}

async function request_hints(document) {
  if (!client) return [];
  let hints = [];
  try {
    const server_hints = await client.sendRequest("textDocument/inlayHint", {
      textDocument: { uri: document.uri.toString() },
    });
    hints = (server_hints || []).map(to_vscode_hint);
  } catch {
    // An unparseable document answers with no hints, not an error; a
    // dead server answers with nothing. Either way: no hints.
    return [];
  }
  // The affordance strip: the top enabled actions at the selected
  // node, at the END of the node's span - never stacked on the type
  // shadows' line. Empty unless the selection is exactly a node and
  // the table has enabled rows.
  const strip = await affordance_hints(document);
  return hints.concat(strip);
}

// The node-mode flag, debounced. A selection change schedules one
// request; a drag that keeps moving keeps pushing the request back,
// so nothing fires until the drag pauses. The context key gates the
// structural keybindings and the affordance strip; the lightbulb is
// never gated (the baseline never disappears).
let node_mode_timer = null;
function schedule_node_mode(event) {
  if (node_mode_timer) clearTimeout(node_mode_timer);
  node_mode_timer = setTimeout(() => publish_node_mode(event), 100);
}

async function publish_node_mode(event) {
  if (!client) return;
  const document = event.textEditor.document;
  if (document.languageId !== "seq") return;
  const selection = event.textEditor.selection;
  if (selection.isEmpty) {
    // The cursor is not a node: the flag goes off.
    vscode.commands.executeCommand("setContext", "seq.nodeMode", false);
    return;
  }
  const text = document.getText();
  const start = offsetAt(text, selection.start.line, selection.start.character);
  // The server's spans are half-open ([start, end)), and VS Code's
  // selection end is exclusive too - the two encodings agree, so the
  // range rides through unchanged.
  const end = offsetAt(text, selection.end.line, selection.end.character);
  let result = null;
  try {
    result = await client.sendRequest("seq/nodeMode", {
      textDocument: { uri: document.uri.toString() },
      start,
      end,
    });
  } catch {
    result = null;
  }
  vscode.commands.executeCommand(
    "setContext",
    "seq.nodeMode",
    Boolean(result && result.node),
  );
}

// The lightbulb. The table comes from the server at the lightbulb's
// position (the range start's node - asking it also remembers it as
// the selection, so the commands the code action runs have a path).
// Every row becomes a Refactor code action; a refused row is disabled
// with the surgery's own reason.
async function provide_code_actions(document, range) {
  if (!client || !controller) return [];
  const uri = document.uri.toString();
  const text = document.getText();
  const offset = offsetAt(text, range.start.line, range.start.character);
  const path = await controller.pathAt(offset);
  if (!path) return [];
  let result = null;
  try {
    result = await client.sendRequest("seq/applicable", {
      textDocument: { uri },
      path,
    });
  } catch {
    return [];
  }
  if (!result || !Array.isArray(result.actions)) return [];
  return codeActions(result.actions).map((action) => {
    const code_action = new vscode.CodeAction(
      action.title,
      vscode.CodeActionKind.Refactor,
    );
    code_action.command = new vscode.Command(action.title, `seq.${action.id}`);
    if (!action.enabled) {
      code_action.disabled = action.reason || "not applicable here";
    }
    return code_action;
  });
}

// The affordance strip as inlay hints: the top three enabled actions
// at the selected node, trailing the selection's end, each carrying
// the command it runs. The strip is a subset of the code action set -
// one table, two renderers.
async function affordance_hints(document) {
  if (!client || !controller) return [];
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document.uri.toString() !== document.uri.toString()) {
    return [];
  }
  const selection = editor.selection;
  if (selection.isEmpty) return [];
  const text = document.getText();
  const start = offsetAt(text, selection.start.line, selection.start.character);
  // Half-open spans, exclusive selection ends: the same identity
  // conversion the node-mode flag uses.
  const end = offsetAt(text, selection.end.line, selection.end.character);
  const path = await controller.pathAt(start);
  if (!path) return [];
  let result = null;
  try {
    result = await client.sendRequest("seq/applicable", {
      textDocument: { uri: document.uri.toString() },
      path,
    });
  } catch {
    return [];
  }
  if (!result || !Array.isArray(result.actions)) return [];
  const position = positionAt(text, end);
  return affordanceStrip(result.actions, 3).map((action) => {
    const hint = new vscode.InlayHint(
      new vscode.Position(position.line, position.character),
      ` ${action.title}`,
      false,
    );
    hint.command = new vscode.Command(action.title, `seq.${action.id}`);
    return hint;
  });
}

// VS Code's expand-selection (smart-select) asks for the selection
// ranges at each cursor position; the chain they grow through is the
// server's seq/selectionChain answer, linked innermost-to-outermost:
// each range's parent is the range one step out. A position the
// server cannot answer (broken document, dead server) gets the
// position itself - the fixed point, no dead end.
async function provide_selection_ranges(document, positions) {
  if (!client) return [];
  const uri = document.uri.toString();
  const text = document.getText();
  const ranges = [];
  for (const position of positions) {
    const offset = offsetAt(text, position.line, position.character);
    let result = null;
    try {
      result = await client.sendRequest("seq/selectionChain", {
        textDocument: { uri },
        offset,
      });
    } catch {
      result = null;
    }
    if (!result || !Array.isArray(result.chain) || result.chain.length === 0) {
      ranges.push(new vscode.SelectionRange(new vscode.Range(position, position)));
      continue;
    }
    // The server's list is innermost first; VS Code's chain is built by
    // giving each range the range above it as its parent, so the
    // ranges are created first and linked innermost-to-outermost
    // afterwards. The server's spans are half-open ([start, end)) and
    // VS Code's range end is exclusive too, so each span's end IS the
    // range's end - no +1.
    const built = result.chain.map((entry) => {
      const start = positionAt(text, entry.span[0]);
      const end = positionAt(text, entry.span[1]);
      return new vscode.SelectionRange(new vscode.Range(start, end));
    });
    for (let i = 0; i + 1 < built.length; i++) {
      built[i].parent = built[i + 1];
    }
    ranges.push(built[0]);
  }
  return ranges;
}

// The wrap kind picker: one command instead of per-kind commands.
// The server answers which kinds are applicable at the selection; the
// quick pick shows them in the server's order - refusals last, with
// their reason - and both kinds ask for a name afterwards (a field
// for record, a binding for let).
async function prompt_wrap() {
  const result = await controller.wrapKinds();
  if (!result || !Array.isArray(result.kinds) || result.kinds.length === 0) {
    // The request reported its own error (no selection, dead server).
    return;
  }
  const picks = result.kinds.map((kind) => ({
    label: kind.name,
    detail: kind.applicable ? "" : `not applicable: ${kind.reason}`,
    kind,
  }));
  const picked = await vscode.window.showQuickPick(picks, {
    title: "Wrap selection in",
    placeHolder: "the kinds the server accepts, in its order",
  });
  if (!picked) return;
  if (!picked.kind.applicable) {
    vscode.window.showWarningMessage(
      `${picked.kind.name} is not applicable here: ${picked.kind.reason}`,
    );
    return;
  }
  return prompt_wrap_label(picked.kind.name);
}

async function prompt_wrap_label(kind) {
  const prompt =
    kind === "record" ? "Field name" : "Binding name";
  const label = await vscode.window.showInputBox({
    title: `Wrap in ${kind}`,
    prompt,
    validateInput: (value) =>
      value.trim() === "" ? "a name is required" : null,
  });
  if (label === undefined) return;
  await controller.wrap(kind, label);
}

async function prompt_abstract() {
  const name = await vscode.window.showInputBox({
    title: "Abstract to let",
    prompt: "Name for the extracted binding",
    validateInput: (value) =>
      value.trim() === "" ? "a name is required" : null,
  });
  if (name === undefined) return;
  await controller.abstract(name);
}

// The chain tier's one prompt: insertMember names the new binding,
// field, arm or method. The prompt always appears - the server
// decides which chains use the label - and an empty answer is
// allowed: argument inserts take a hole and ignore the label. Cancel
// means no request; the server's refusal (a call's only argument,
// say) is reported by the controller with its reason, never applied.
async function prompt_insert_member() {
  const label = await vscode.window.showInputBox({
    title: "Insert chain member",
    prompt:
      "Name for the new binding, field, arm or method (leave empty for argument inserts)",
  });
  if (label === undefined) return;
  await controller.insertMember(label);
}

function to_vscode_hint(hint) {
  return new vscode.InlayHint(
    new vscode.Position(hint.position.line, hint.position.character),
    hint.label,
    hint.paddingLeft !== false,
  );
}

function publish_diagnostics(collection, params) {
  if (!params) return;
  const uri = vscode.Uri.parse(params.uri);
  collection.set(uri, (params.diagnostics || []).map(to_vscode_diagnostic));
}

function to_vscode_diagnostic(diagnostic) {
  const range = new vscode.Range(
    diagnostic.range.start.line,
    diagnostic.range.start.character,
    diagnostic.range.end.line,
    diagnostic.range.end.character,
  );
  const severities = {
    1: vscode.DiagnosticSeverity.Error,
    2: vscode.DiagnosticSeverity.Warning,
    3: vscode.DiagnosticSeverity.Information,
  };
  const result = new vscode.Diagnostic(
    range,
    diagnostic.message,
    severities[diagnostic.severity] || vscode.DiagnosticSeverity.Error,
  );
  result.source = diagnostic.source;
  return result;
}

// The editor surface the selection controller needs. Kept in one
// place so the headless test can swap in a fake with the same shape.
function vscode_editor() {
  return {
    activeDocument() {
      const editor = vscode.window.activeTextEditor;
      if (!editor || editor.document.languageId !== "seq") return null;
      return {
        uri: editor.document.uri.toString(),
        text: editor.document.getText(),
      };
    },
    cursor() {
      const active = vscode.window.activeTextEditor.selection.active;
      return { line: active.line, character: active.character };
    },
    selection() {
      const selection = vscode.window.activeTextEditor.selection;
      return {
        start: { line: selection.start.line, character: selection.start.character },
        end: { line: selection.end.line, character: selection.end.character },
      };
    },
    setSelection(start, end) {
      vscode.window.activeTextEditor.selection = new vscode.Selection(
        start.line,
        start.character,
        end.line,
        end.character,
      );
    },
    // A transformation answer: replace the whole document and collapse
    // the selection to the start - the old path is stale, and the
    // didChange listener keeps the server's copy in sync.
    async replaceDocumentText(text) {
      const editor = vscode.window.activeTextEditor;
      if (!editor) return;
      const document = editor.document;
      const whole = new vscode.Range(
        document.positionAt(0),
        document.positionAt(document.getText().length),
      );
      await editor.edit((builder) => builder.replace(whole, text));
      editor.selection = new vscode.Selection(0, 0, 0, 0);
    },
    reportError(message) {
      vscode.window.showWarningMessage(message);
    },
  };
}

function stop_server() {
  if (client) {
    client.shutdown().catch(() => {});
  }
  if (server_process) {
    // The exit handshake races the kill; the server also ends on stdin
    // EOF, so a kill after the handshake is the belt to its braces.
    setTimeout(() => server_process && server_process.kill(), 500).unref?.();
    server_process.kill();
  }
}

module.exports = { activate, deactivate };
