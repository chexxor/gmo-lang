// End-to-end weave M3 HUD demo (W3.7, docs/plan/structured-editors/
// weave.md): the HUD's data path over the real `eyg lsp` server - the
// adapter's OWN modules (LspClient, offsets, SelectionController, the three
// renderers in src/codeactions.js) driving the server's eyg/selectNode,
// eyg/applicable and eyg/nodeMode on sampled nodes of EVERY corpus
// program, exactly as extension.js does at runtime:
//
//   For every corpus program (small, medium, large, realistic) and a
//   sample of positions in it:
//     1. eyg/applicable answers the transform table: fourteen rows, the
//        ids in the shared order, the baseline always enabled, every
//        disabled row carrying its reason and every enabled row none.
//     2. The three renderers offer the SAME set: the lightbulb's code
//        actions map the table one-to-one; the affordance strip is a
//        subset of the enabled rows; the keybinding mirror against the
//        REAL package.json holds in both directions for every table.
//     3. eyg/nodeMode answers the anchored contract: the range is node
//        mode exactly when select_at(start) answers that very span (at a
//        shadowed anchor - the M0 finding - the answer is the anchored
//        one), and a span one byte short is never node mode. The flag the
//        structural keybindings and the strip are gated on.
//
// The sample caps bound the cost (every applicable answer dry-runs the
// table's surgeries, each re-parsing), not the coverage: every corpus
// program is visited, and the Gleam suites (corpus_m3_test, the W3.7/W3.8
// sampling suites) carry the full per-node measurement. Every check prints
// one PASS/FAIL line; the script exits 0 only when all pass. Record the
// output in the weave.md Review as W3.7 evidence.
//
// Run from packages/gleam_cli:
//   node demo/lsp_hud_demo.cjs

"use strict";

const { spawn } = require("node:child_process");
const { readFileSync } = require("node:fs");
const { join } = require("node:path");

const here = __dirname;
const pkgRoot = join(here, "..");
const repoRoot = join(pkgRoot, "..", "..");
const corpusRoot = join(repoRoot, "editors", "corpus");

const { LspClient } = require("../../vscode-eyg/src/client");
const { SelectionController } = require("../../vscode-eyg/src/selection");
const {
  codeActions,
  affordanceStrip,
  keybindingMismatches,
} = require("../../vscode-eyg/src/codeactions");

// The command ids, in table order - the shared vocabulary the three
// renderers consume. The Gleam suites pin the same list; the demo pins it
// against the REAL server's answers.
const HUD_IDS = [
  "selectNode",
  "selectParent",
  "selectChild",
  "wrap",
  "abstract",
  "clear",
  "insertSibling",
  "addImport",
  "insertMember",
  "removeMember",
  "moveUp",
  "moveDown",
  "installHandler",
  "performCall",
];

// The sample positions per tier, as fractions of the document size.
const SAMPLES = {
  small: [0.15, 0.4, 0.65, 0.9],
  medium: [0.2, 0.5, 0.8],
  realistic: [0.25, 0.7],
  large: [0.3, 0.7],
};

const adapter_package = JSON.parse(
  readFileSync(join(repoRoot, "packages", "vscode-eyg", "package.json"), "utf8"),
);
const keybindings = adapter_package.contributes.keybindings;

// The recorded boundary this demo carries: the CST build's token claim is
// recursive, and node's default stack overflows on the corpus's deepest
// program (large/01_chain, a 500-deep let chain) - a JS-target limit the
// BEAM test runs never see (weave.md Review, W3.7). The demo spawns the
// server with a 16 MB stack; the fix that belongs in the parser (an
// iterative claim/build) is a recorded future work item, not this demo's.
const STACK_SIZE = "--stack-size=16000";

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
    return [
      process.execPath,
      [STACK_SIZE, join(here, "lsp_server_entry.mjs"), "lsp"],
    ];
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

async function openDoc(uri, text) {
  client.notify("textDocument/didOpen", {
    textDocument: { uri, languageId: "eyg", version: 1, text },
  });
  await waitForDiagnostics(uri, 1);
  const state = {
    doc: { uri, text },
    cursor: { line: 0, character: 0 },
    selection: null,
    replacements: [],
    errors: [],
  };
  const editor = {
    state,
    activeDocument: () => state.doc,
    cursor: () => state.cursor,
    selection: () => state.selection,
    setSelection: () => {},
    replaceDocumentText: () => {},
    reportError: (message) => state.errors.push(message),
  };
  return new SelectionController({ client, editor });
}

// One sampled node of one program: the table, the three renderers, the
// node-mode flag. The path comes through the adapter's `pathAt` - the
// lightbulb's own flow (remember the node, move nothing) - and the span
// through the server's selectNode, which the node-mode flag needs.
async function sampleNode(uri, text, controller, byte, label) {
  const path = await controller.pathAt(byte);
  if (!path) {
    check(`${label} pathAt lands on a node`, false, `byte ${byte}`);
    return;
  }
  const select = await client.sendRequest("eyg/selectNode", {
    textDocument: { uri },
    offset: byte,
  });
  const table_answer = await client.sendRequest("eyg/applicable", {
    textDocument: { uri },
    path,
  });
  const table = table_answer.actions;

  // 1. The table's shape: fourteen rows, the shared order.
  check(
    `${label} the table carries the fourteen ids in order`,
    JSON.stringify(table.map((row) => row.id)) === JSON.stringify(HUD_IDS),
    JSON.stringify(table.map((row) => row.id)),
  );
  // The baseline never disappears.
  check(
    `${label} the baseline is always enabled`,
    table.slice(0, 3).every((row) => row.enabled),
  );
  // Enabled rows carry no reason; disabled rows carry one.
  check(
    `${label} enabled-implies-no-reason and disabled-implies-a-reason`,
    table.every((row) => (row.enabled ? row.reason === "" : row.reason !== "")),
    JSON.stringify(table.filter((row) => !row.enabled && row.reason === "")),
  );

  // 2. The three renderers offer the same set.
  const rendered = codeActions(table);
  check(
    `${label} the lightbulb maps the table one-to-one`,
    JSON.stringify(rendered.map((action) => action.id)) ===
      JSON.stringify(table.map((row) => row.id)),
  );
  const strip = affordanceStrip(table, 3);
  const ids = new Set(table.map((row) => row.id));
  check(
    `${label} the affordance strip is a subset of enabled rows`,
    strip.every((action) => ids.has(action.id) && action.enabled),
    JSON.stringify(strip.map((action) => action.id)),
  );
  const mismatches = keybindingMismatches(table, keybindings);
  check(
    `${label} the keybinding mirror holds against package.json`,
    mismatches.length === 0,
    JSON.stringify(mismatches),
  );

  // 3. The node-mode flag, against its own contract: the range is node
  // mode exactly when select_at(start) answers that very span. The anchor
  // rule (the M0 finding, selection.gleam): at a shadowed anchor - a
  // deeper sibling whose span starts at the same byte - the answer is the
  // anchored one, not a naive round trip of the node's own span. The
  // cross-check is against the server's selectNode, so the two requests
  // cannot disagree without a test failing. One byte short is never node
  // mode.
  const [start, end] = select.span;
  const reselected = await client.sendRequest("eyg/selectNode", {
    textDocument: { uri },
    offset: start,
  });
  const anchored = reselected.span[0] === start && reselected.span[1] === end;
  const mode = await client.sendRequest("eyg/nodeMode", {
    textDocument: { uri },
    start,
    end,
  });
  check(
    `${label} nodeMode answers the anchored contract`,
    mode.node === anchored,
    JSON.stringify({ span: select.span, reselected: reselected.span, mode }),
  );
  if (end > start) {
    const mode_short = await client.sendRequest("eyg/nodeMode", {
      textDocument: { uri },
      start,
      end: end - 1,
    });
    check(
      `${label} nodeMode refuses a span one byte short`,
      mode_short.node === false,
    );
  }
}

function programs(tier) {
  const dir = join(corpusRoot, tier);
  return readFileSync(join(dir, "..", "manifest.tsv"), "utf8")
    .split("\n")
    .filter((line) => line.split("\t")[1] === tier)
    .map((line) => line.split("\t")[0]);
}

async function main() {
  await client.initialize();

  let programs_seen = 0;
  let nodes_seen = 0;
  for (const tier of ["small", "medium", "realistic", "large"]) {
    for (const name of programs(tier)) {
      const path = join(corpusRoot, tier, `${name}.eyg`);
      const text = readFileSync(path, "utf8");
      const uri = `file://${path}`;
      const controller = await openDoc(uri, text);
      programs_seen += 1;
      const fractions = SAMPLES[tier];
      for (const fraction of fractions) {
        const byte = Math.min(
          Math.floor(text.length * fraction),
          Math.max(text.length - 1, 0),
        );
        await sampleNode(uri, text, controller, byte, `${tier}/${name}@${byte}`);
        nodes_seen += 1;
      }
    }
  }

  await client.shutdown();
  client.notify("exit", null);
  const code = await new Promise((resolve) => server.on("close", resolve));
  check("server exits after shutdown and exit", code === 0, `exit code ${code}`);

  console.log(
    `weave W3.7 HUD: ${programs_seen} programs, ${nodes_seen} sampled nodes, ` +
      `${failures} failures`,
  );
  console.log(
    failures === 0
      ? "weave M3 HUD demo: PASS"
      : `weave M3 HUD demo: FAIL (${failures})`,
  );
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((error) => {
  console.log(`FAIL  ${error.message}`);
  server.kill();
  process.exit(1);
});