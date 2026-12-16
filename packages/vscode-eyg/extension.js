// The weave VS Code adapter (docs/plan/structured-editors/weave.md).
//
// Thin by design: it spawns the `eyg lsp` server, routes diagnostics and
// inlay hints to the editor, keeps the server's document store in sync,
// and binds the structural-selection and transformation commands to the
// server's custom requests. Selection and transformations are never
// reimplemented here (weave pitfall 3) - the logic lives in src/, and the
// headless adapter test (test/) proves it without VS Code.

"use strict";

const vscode = require("vscode");
const { spawn } = require("child_process");
const { LspClient } = require("./src/client");
const { SelectionController } = require("./src/selection");
const { offsetAt, positionAt } = require("./src/offsets");
const {
  codeActions,
  affordanceStrip,
} = require("./src/codeactions");

/** @type {LspClient | null} */
let client = null;
/** @type {SelectionController | null} */
let controller = null;
/** @type {import("child_process").ChildProcess | null} */
let server_process = null;

function activate(context) {
  const config = vscode.workspace.getConfiguration("eyg");
  const server_path = config.get("serverPath") || "eyg";
  const server_args = config.get("serverArgs") || ["lsp"];

  server_process = spawn(server_path, server_args, {
    stdio: ["pipe", "pipe", "inherit"],
  });

  const diagnostics = vscode.languages.createDiagnosticCollection("eyg");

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

  // Document sync (weave W2.3): the server's structural requests need the
  // document text it holds, and the server advertises full sync
  // (textDocumentSync: 1) - one contentChange carrying the whole document.
  // Without these notifications every request would answer "document is not
  // open" in real use (the M1 demos sent didOpen by hand).
  context.subscriptions.push(
    vscode.commands.registerCommand("eyg.selectNode", () =>
      controller.selectNode(),
    ),
    vscode.commands.registerCommand("eyg.selectParent", () =>
      controller.selectParent(),
    ),
    vscode.commands.registerCommand("eyg.selectChild", () =>
      controller.selectChild(),
    ),
    // Weave W3.1: the duplicate expand command is gone - VS Code's own
    // smart-select uses the selectionRange provider below, which is built
    // from the server's chain, not from a custom command.
    // Weave W3.3: one wrap command with the server's kind picker replaces
    // the three per-kind commands.
    vscode.commands.registerCommand("eyg.wrap", () => prompt_wrap()),
    vscode.commands.registerCommand("eyg.clear", () =>
      controller.clear(),
    ),
    vscode.commands.registerCommand("eyg.insertSibling", () =>
      controller.insertSibling(),
    ),
    vscode.commands.registerCommand("eyg.abstract", () =>
      prompt_abstract(),
    ),
    // Weave M3 chain tier (W3.5, W3.6): insertMember asks for the label -
    // list and argument inserts take an empty one - while removeMember,
    // moveUp and moveDown need nothing but the remembered path.
    vscode.commands.registerCommand("eyg.insertMember", () =>
      prompt_insert_member(),
    ),
    vscode.commands.registerCommand("eyg.removeMember", () =>
      controller.removeMember(),
    ),
    vscode.commands.registerCommand("eyg.moveUp", () =>
      controller.moveUp(),
    ),
    vscode.commands.registerCommand("eyg.moveDown", () =>
      controller.moveDown(),
    ),
    // Weave M3 (W3.8): the effect surface - the two semantic surgeries.
    // Both ask the server for the label first: the enclosing function's
    // unhandled effects where it can say them, the harness inventory as
    // the fallback. The pickers never decide the labels themselves
    // (weave pitfall 3).
    vscode.commands.registerCommand("eyg.installHandler", () =>
      prompt_install_handler(),
    ),
    vscode.commands.registerCommand("eyg.performCall", () =>
      prompt_perform_call(),
    ),
    // Weave M3 (W3.9): the file tier - add an import above the selected
    // node. The path comes from the prompt; the server's refusal (a quote
    // in the path, a position that cannot take a statement) is reported by
    // the controller with its reason, never applied.
    vscode.commands.registerCommand("eyg.addImport", () =>
      prompt_add_import(),
    ),
    // Documents already open when the extension activates: the server
    // starts empty, so every open .eyg document is announced once.
    ...vscode.workspace.textDocuments.map((document) => {
      if (document.languageId === "eyg" && client) {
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
      if (document.languageId === "eyg" && client) {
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
      if (event.document.languageId === "eyg" && client) {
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
      if (document.languageId === "eyg" && client) {
        client.notify("textDocument/didClose", {
          textDocument: { uri: document.uri.toString() },
        });
      }
    }),
    vscode.languages.registerInlayHintsProvider(
      { language: "eyg" },
      {
        provideInlayHints: (document) => request_hints(document),
      },
    ),
    // Weave W3.1: expand-selection is VS Code's built-in smart-select, fed
    // by the server's selection chain - the adapter never walks the tree
    // itself (weave pitfall 3).
    vscode.languages.registerSelectionRangeProvider(
      { language: "eyg" },
      {
        provideSelectionRanges: (document, positions) =>
          provide_selection_ranges(document, positions),
      },
    ),
    // Weave W3.9: go to definition. The server resolves the reference
    // under the cursor (the file tier asks the disk whether the target
    // exists); a published reference or a missing target offers nothing
    // rather than a guessed path.
    vscode.languages.registerDefinitionProvider(
      { language: "eyg" },
      {
        provideDefinition: (document, position) =>
          provide_definition(document, position),
      },
    ),
    // Weave W3.7: the HUD's canonical renderer - the lightbulb. One table
    // (eyg/applicable at the lightbulb's node), rendered as Refactor code
    // actions; refusals show their reason and stay unselectable. The
    // baseline is always offered: the table's selection rows are enabled
    // everywhere, so the lightbulb never disappears.
    vscode.languages.registerCodeActionsProvider(
      { language: "eyg" },
      {
        provideCodeActions: (document, range) =>
          provide_code_actions(document, range),
      },
      { providedCodeActionKinds: [vscode.CodeActionKind.Refactor] },
    ),
    // Weave W3.7: the node-mode flag. The selection-change listener is
    // debounced 100 ms, so a drag answers with nothing until it pauses -
    // a HUD that flashes on every mouse-up is worse than none.
    vscode.workspace.onDidChangeTextEditorSelection((event) => {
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
    // An unparseable document answers with no hints, not an error; a dead
    // server answers with nothing. Either way: no hints.
    return [];
  }
  // Weave W3.7: the affordance strip - the top enabled actions at the
  // selected node, at the END of the node's span (the plan's collision rule:
  // never stack the HUD on the type shadows' line). Empty unless the
  // selection is exactly a node and the table has enabled rows.
  const strip = await affordance_hints(document);
  return hints.concat(strip);
}

// Weave W3.7: the node-mode flag, debounced. A selection change schedules
// one request; a drag that keeps moving keeps pushing the request back, so
// nothing fires until the drag pauses. The context key gates the structural
// keybindings and the affordance strip; the lightbulb is never gated (the
// baseline never disappears).
let node_mode_timer = null;
function schedule_node_mode(event) {
  if (node_mode_timer) clearTimeout(node_mode_timer);
  node_mode_timer = setTimeout(() => publish_node_mode(event), 100);
}

async function publish_node_mode(event) {
  if (!client) return;
  const document = event.textEditor.document;
  if (document.languageId !== "eyg") return;
  const selection = event.textEditor.selection;
  if (selection.isEmpty) {
    // The cursor is not a node: the flag goes off.
    vscode.commands.executeCommand("setContext", "eyg.nodeMode", false);
    return;
  }
  const text = document.getText();
  const start = offsetAt(
    text,
    selection.start.line,
    selection.start.character,
  );
  // The server's spans are half-open ([start, end): the M0 tiling's own
  // convention), and VS Code's selection end is exclusive too - the two
  // encodings agree, so the range rides through unchanged. An earlier
  // revision carried a -1 conversion that treated the server's end as
  // inclusive and made the flag never fire: the half-open span is the
  // authority (weave.md Review, W3.7).
  const end = offsetAt(text, selection.end.line, selection.end.character);
  let result = null;
  try {
    result = await client.sendRequest("eyg/nodeMode", {
      textDocument: { uri: document.uri.toString() },
      start,
      end,
    });
  } catch {
    result = null;
  }
  vscode.commands.executeCommand(
    "setContext",
    "eyg.nodeMode",
    Boolean(result && result.node),
  );
}

// Weave W3.7: the lightbulb. The table comes from the server at the
// lightbulb's position (the range start's node - asking it also remembers
// it as the selection, so the commands the code action runs have a path).
// Every row becomes a Refactor code action; a refused row is disabled with
// the surgery's own reason.
async function provide_code_actions(document, range) {
  if (!client || !controller) return [];
  const uri = document.uri.toString();
  const text = document.getText();
  const offset = offsetAt(text, range.start.line, range.start.character);
  const path = await controller.pathAt(offset);
  if (!path) return [];
  let result = null;
  try {
    result = await client.sendRequest("eyg/applicable", {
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
    code_action.command = new vscode.Command(action.title, `eyg.${action.id}`);
    if (!action.enabled) {
      code_action.disabled = action.reason || "not applicable here";
    }
    return code_action;
  });
}

// The affordance strip as inlay hints: the top three enabled actions at the
// selected node, trailing the selection's end, each carrying the command it
// runs. The strip is a subset of the code action set - one table, two
// renderers.
async function affordance_hints(document) {
  if (!client || !controller) return [];
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document.uri.toString() !== document.uri.toString()) {
    return [];
  }
  const selection = editor.selection;
  if (selection.isEmpty) return [];
  const text = document.getText();
  const start = offsetAt(
    text,
    selection.start.line,
    selection.start.character,
  );
  // Half-open spans, exclusive selection ends: the same identity conversion
  // the node-mode flag uses (weave.md Review, W3.7).
  const end = offsetAt(text, selection.end.line, selection.end.character);
  const path = await controller.pathAt(start);
  if (!path) return [];
  let result = null;
  try {
    result = await client.sendRequest("eyg/applicable", {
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
    hint.command = new vscode.Command(action.title, `eyg.${action.id}`);
    return hint;
  });
}

// Weave W3.1: VS Code's expand-selection (smart-select) asks for the
// selection ranges at each cursor position; the chain they grow through is
// the server's eyg/selectionChain answer, linked innermost-to-outermost:
// each range's parent is the range one step out. A position the server cannot
// answer (broken document, dead server) gets the position itself - the
// fixed point, no dead end.
async function provide_selection_ranges(document, positions) {
  if (!client) return [];
  const uri = document.uri.toString();
  const text = document.getText();
  const ranges = [];
  for (const position of positions) {
    const offset = offsetAt(text, position.line, position.character);
    let result = null;
    try {
      result = await client.sendRequest("eyg/selectionChain", {
        textDocument: { uri },
        offset,
      });
    } catch {
      result = null;
    }
    if (!result || !Array.isArray(result.chain) || result.chain.length === 0) {
      ranges.push(
        new vscode.SelectionRange(
          new vscode.Range(position, position),
        ),
      );
      continue;
    }
    // The server's list is innermost first; VS Code's chain is built by
    // giving each range the range above it as its parent, so the ranges are
    // created first and linked innermost-to-outermost afterwards. The
    // server's spans are half-open ([start, end)) and VS Code's range end
    // is exclusive too, so each span's end IS the range's end - no +1.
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

// The wrap kind picker (weave W3.3): one command instead of three. The
// server answers which kinds are applicable at the selection and whether
// the hole they leave type-checks; the quick pick shows them in the
// server's order - refusals last, with their reason - and only the lambda
// and record kinds ask for a name afterwards.
async function prompt_wrap() {
  const result = await controller.wrapKinds();
  if (!result || !Array.isArray(result.kinds) || result.kinds.length === 0) {
    // The request reported its own error (no selection, dead server).
    return;
  }
  const picks = result.kinds.map((kind) => ({
    label: kind.name,
    description:
      kind.type_checks === true ? "hole type-checks" : "", // the hole kinds only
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
  switch (picked.kind.name) {
    case "lambda":
      return prompt_wrap_label("lambda", "Wrap in lambda", "Parameter name");
    case "record":
      return prompt_wrap_label("record", "Wrap in record field", "Field name");
    default:
      // The kinds that leave a hole (let, apply_fun, apply_arg, match)
      // need no name.
      return controller.wrap(picked.kind.name, "");
  }
}

// The label prompt the lambda and record wraps share (weave W2.3):
// cancelled means no request; an empty answer never reaches the server.
async function prompt_wrap_label(kind, title, prompt) {
  const label = await vscode.window.showInputBox({
    title,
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

// The chain tier's one prompt (weave W3.5, W3.6): insertMember names the
// new binding or field. The prompt always appears - the server decides
// which chain kinds use the label - and an empty answer is allowed: list
// and argument inserts take a hole and ignore the label. Cancel means no
// request; the server's refusal (a call's only argument, say) is reported
// by the controller with its reason, never applied.
async function prompt_insert_member() {
  const label = await vscode.window.showInputBox({
    title: "Insert chain member",
    prompt:
      "Name for the new binding or field (leave empty for list/argument inserts)",
  });
  if (label === undefined) return;
  await controller.insertMember(label);
}

// The effect surface's two pickers (weave W3.8). The install-handler
// picker asks the server for the enclosing function's unhandled effects
// first - the labels the plan says the command sources them from - and
// falls back to the harness inventory when the pure checker cannot answer
// (an unresolvable import, the W1.2 boundary, or no enclosing function).
// The perform picker is the inventory alone: a perform names any effect
// the harness declares. Cancel means no request; the server's refusal is
// reported by the controller with its reason, never applied.
async function prompt_install_handler() {
  let labels = null;
  const unhandled = await controller.unhandledEffects();
  if (unhandled && Array.isArray(unhandled.labels) && unhandled.labels.length > 0) {
    labels = unhandled.labels;
  }
  if (!labels) {
    const inventory = await controller.effectLabels();
    if (!inventory || !Array.isArray(inventory.labels)) return;
    labels = inventory.labels;
  }
  if (labels.length === 0) return;
  const picked = await vscode.window.showQuickPick(labels, {
    title: "Install handler for",
    placeHolder: "the effect label the handler consumes",
  });
  if (picked === undefined) return;
  await controller.installHandler(picked);
}

async function prompt_perform_call() {
  const inventory = await controller.effectLabels();
  if (!inventory || !Array.isArray(inventory.labels)) return;
  if (inventory.labels.length === 0) return;
  const picked = await vscode.window.showQuickPick(inventory.labels, {
    title: "Wrap in perform",
    placeHolder: "the effect label the perform raises",
  });
  if (picked === undefined) return;
  await controller.performCall(picked);
}

// The file tier's one prompt (weave W3.9): the import path. Cancel means no
// request; an empty answer never reaches the server - the command's own
// rule ("the import needs a path") stays in the server, and this prompt
// only refuses the empty string.
async function prompt_add_import() {
  const import_path = await vscode.window.showInputBox({
    title: "Add Import",
    prompt: "The module's location, relative to this document",
    validateInput: (value) =>
      value.trim() === "" ? "a path is required" : null,
  });
  if (import_path === undefined) return;
  await controller.addImport(import_path);
}

// Go to definition (weave W3.9): the server resolves the reference under
// the cursor and answers the target's uri. Anything else - a published
// reference, a missing target, a node that names no module, a dead server -
// offers nothing: a definition the disk cannot confirm is not a definition.
async function provide_definition(document, position) {
  if (!client) return null;
  const uri = document.uri.toString();
  const text = document.getText();
  const offset = offsetAt(text, position.line, position.character);
  let result = null;
  try {
    result = await client.sendRequest("eyg/definition", {
      textDocument: { uri },
      offset,
    });
  } catch {
    return null;
  }
  if (!result || typeof result.target !== "string") return null;
  return [
    new vscode.Location(
      vscode.Uri.parse(result.target),
      new vscode.Range(position, position),
    ),
  ];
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

// The editor surface the selection controller needs. Kept in one place so
// the headless test can swap in a fake with the same shape.
function vscode_editor() {
  return {
    activeDocument() {
      const editor = vscode.window.activeTextEditor;
      if (!editor || editor.document.languageId !== "eyg") return null;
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
    // A transformation answer (weave W2.3): replace the whole document and
    // collapse the selection to the start - the old path is stale, and the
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
    // The exit handshake races the kill; the server also ends on stdin EOF,
    // so a kill after the handshake is the belt to its braces.
    setTimeout(() => server_process && server_process.kill(), 500).unref?.();
    server_process.kill();
  }
}

module.exports = { activate, deactivate };