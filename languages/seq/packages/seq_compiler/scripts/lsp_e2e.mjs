// End-to-end probe for `seq lsp`: drives the real server over
// stdio (Content-Length framing), the way the VS Code extension
// does. `node scripts/lsp_e2e.mjs js` drives the JavaScript build
// instead of the BEAM build.
//
//   initialize -> corpus didOpen (diagnostics) -> edit flow ->
//   didChange full sync -> inlay hints -> refusal -> shutdown/exit
//
// The corpus is every examples/*.seq: each must open with zero
// diagnostics, proving the diagnostics pipeline the extension shows
// is the CLI's own. The edit flow selects a node, wraps it, feeds the
// returned text back as a full-sync didChange (the server re-checks
// its own edit), then asks for hints and a refusal.
//
// Run via scripts/check-lsp.sh (builds first) or directly:
//   node scripts/lsp_e2e.mjs

import { spawn } from "node:child_process";
import { readFileSync, readdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");

let failures = 0;
function check(condition, label, extra = "") {
  if (condition) {
    console.log(`ok   ${label}`);
  } else {
    failures += 1;
    console.error(`FAIL ${label}${extra ? ` - ${extra}` : ""}`);
  }
}

function frame(message) {
  const body = JSON.stringify(message);
  return `Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`;
}

class Client {
  constructor(proc) {
    this.proc = proc;
    this.buffer = "";
    this.waiters = [];
    proc.stdout.setEncoding("utf8");
    proc.stdout.on("data", (chunk) => this.onData(chunk));
  }

  onData(chunk) {
    this.buffer += chunk;
    for (;;) {
      const headEnd = this.buffer.indexOf("\r\n\r\n");
      if (headEnd === -1) return;
      const lengthMatch = /content-length:\s*(\d+)/i.exec(
        this.buffer.slice(0, headEnd),
      );
      if (!lengthMatch) throw new Error("frame without Content-Length");
      const length = Number(lengthMatch[1]);
      const start = headEnd + 4;
      if (this.buffer.length < start + length) return;
      const message = JSON.parse(this.buffer.slice(start, start + length));
      this.buffer = this.buffer.slice(start + length);
      const waiter = this.waiters.shift();
      if (!waiter) throw new Error(`unsolicited message: ${JSON.stringify(message)}`);
      waiter(message);
    }
  }

  next() {
    return new Promise((resolve) => this.waiters.push(resolve));
  }

  send(message) {
    this.proc.stdin.write(frame(message));
  }

  /** Send a request, return the next message (must be its response). */
  async request(id, method, params) {
    const pending = this.next();
    this.send({ jsonrpc: "2.0", id, method, params });
    const message = await pending;
    if (message.id !== id) {
      throw new Error(`expected response id ${id}, got ${JSON.stringify(message)}`);
    }
    return message;
  }

  /** Send a notification, return the next message (a server publish). */
  async notify(method, params) {
    const pending = this.next();
    this.send({ jsonrpc: "2.0", method, params });
    return pending;
  }
}

const engine = process.argv[2] ?? "beam";
if (engine !== "beam" && engine !== "js") {
  console.error("usage: node scripts/lsp_e2e.mjs [beam|js]");
  process.exit(2);
}
const spawnArgs =
  engine === "js"
    ? ["run", "-m", "seq_compiler/js_main", "--target", "javascript", "--", "lsp"]
    : ["run", "-m", "seq_compiler/main", "--", "lsp"];
const proc = spawn("gleam", spawnArgs, {
  cwd: root,
  stdio: ["pipe", "pipe", "inherit"],
});
const client = new Client(proc);

let id = 0;
const nextId = () => ++id;

const init = await client.request(nextId(), "initialize", {});
check(
  init.result?.capabilities?.textDocumentSync === 1,
  "initialize advertises full sync",
  JSON.stringify(init),
);
check(
  Boolean(init.result?.capabilities?.inlayHintProvider),
  "initialize advertises inlay hints",
);

// Corpus: every example opens clean.
const examplesDir = join(root, "examples");
for (const name of readdirSync(examplesDir)
  .filter((n) => n.endsWith(".seq"))
  .sort()) {
  const uri = `file:///corpus/${name}`;
  const text = readFileSync(join(examplesDir, name), "utf8");
  const publish = await client.notify("textDocument/didOpen", {
    textDocument: { uri, languageId: "seq", version: 1, text },
  });
  check(
    publish.method === "textDocument/publishDiagnostics" &&
      publish.params.uri === uri &&
      Array.isArray(publish.params.diagnostics) &&
      publish.params.diagnostics.length === 0,
    `corpus ${name} opens with no diagnostics`,
    JSON.stringify(publish),
  );
  await client.notify("textDocument/didClose", {
    textDocument: { uri },
  });
}

// Edit flow: select -> wrap -> full-sync recheck -> hints -> refusal.
const uri = "file:///flow.seq";
// The infix declaration wraps main as a let, so `1` of `x add 1`
// sits at [1, 1, 1, 2] and occupies bytes 85..86.
const original =
  "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1";
const opened = await client.notify("textDocument/didOpen", {
  textDocument: { uri, languageId: "seq", version: 1, text: original },
});
check(
  Array.isArray(opened.params.diagnostics) && opened.params.diagnostics.length === 0,
  "edit-flow document opens clean",
  JSON.stringify(opened),
);

const selected = await client.request(nextId(), "seq/selectNode", {
  textDocument: { uri },
  offset: 85,
});
check(
  JSON.stringify(selected.result?.path) === "[1,1,1,2]" &&
    JSON.stringify(selected.result?.span) === "[85,86]",
  "seq/selectNode finds the innermost node at the offset",
  JSON.stringify(selected),
);

// Selection navigation on the pre-edit document.
const parent = await client.request(nextId(), "seq/selectParent", {
  textDocument: { uri },
  path: [1, 1, 1, 2],
});
check(
  JSON.stringify(parent.result?.path) === "[1,1,1]",
  "seq/selectParent widens one level",
  JSON.stringify(parent),
);

// Wrap the root: a record at program top has no expected type, so the
// server's own edit re-checks clean (wrapping an operand would be a
// genuine type mismatch the diagnostics must report).
const wrapped = await client.request(nextId(), "seq/wrap", {
  textDocument: { uri },
  path: [1],
  kind: "record",
  label: "total",
});
// Rendering drops the infix declaration into an ordinary let and
// the infix application into a call; the result must still parse and
// check clean, which the didChange below proves.
check(
  wrapped.result?.text ===
    "{ total: let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\nx add 1 }",
  "seq/wrap returns the re-rendered document",
  JSON.stringify(wrapped),
);

const rechecked = await client.notify("textDocument/didChange", {
  textDocument: { uri },
  contentChanges: [{ text: wrapped.result.text }],
});
check(
  Array.isArray(rechecked.params.diagnostics) && rechecked.params.diagnostics.length === 0,
  "didChange re-checks the server's own edit clean",
  JSON.stringify(rechecked),
);

const hints = await client.request(nextId(), "textDocument/inlayHint", {
  textDocument: { uri },
  range: {
    start: { line: 0, character: 0 },
    end: { line: 0, character: 0 },
  },
});
check(
  Array.isArray(hints.result) &&
    hints.result.some((h) => typeof h.label === "string" && h.label.includes(": Int")),
  "inlay hints carry the binding annotation",
  JSON.stringify(hints),
);

await client.notify("textDocument/didChange", {
  textDocument: { uri },
  contentChanges: [{ text: "f(1)" }],
});
const refusal = await client.request(nextId(), "seq/removeMember", {
  textDocument: { uri },
  path: [1, 1],
});
check(
  refusal.error?.code === -32602 &&
    String(refusal.error?.message).includes("at least one argument"),
  "only-argument removal is refused as -32602",
  JSON.stringify(refusal),
);

const shutdown = await client.request(nextId(), "shutdown", null);
check(
  "result" in shutdown && shutdown.result === null,
  "shutdown answers null",
  JSON.stringify(shutdown),
);

client.send({ jsonrpc: "2.0", method: "exit" });
proc.stdin.end();
const exitCode = await new Promise((resolve) => proc.on("exit", resolve));
check(exitCode === 0, "server exits 0 on exit", `exit code ${exitCode}`);

if (failures > 0) {
  console.error(`lsp_e2e: ${failures} check(s) failed`);
  process.exit(1);
}
console.log("lsp_e2e: all checks passed");
