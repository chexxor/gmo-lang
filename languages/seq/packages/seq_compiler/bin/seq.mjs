#!/usr/bin/env node
// seq launcher: the PATH-order default for run/eval.
//
//     seq run examples/todos.seq            (same args as the CLI)
//
// Scans PATH in the order bun, then node, then quickjs and runs
// the JavaScript build of seq_compiler under the first engine
// found. `--runtime <name>` is left to the artifact itself, which
// re-execs under the named engine. A clear exit-2 error names what
// was searched when no engine can run the artifact.
//
// quickjs is the sandboxed guest engine: it is served by
// sandbox/runner.mjs, which needs node or bun as host. When only a
// quickjs binary is on PATH the launcher says so instead of
// pretending it can host run/eval.
//
// Requires a JavaScript build: gleam build --target javascript
import { spawnSync } from "node:child_process";
import { accessSync, readdirSync, constants } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const pkgDir = join(here, "..");

// Engine tiers in default order. quickjs accepts the `qjs` alias.
const TIERS = [
  { name: "bun", candidates: ["bun"] },
  { name: "node", candidates: ["node"] },
  { name: "quickjs", candidates: ["quickjs", "qjs"] },
];

function findOnPath(candidates) {
  const pathEnv = process.env.PATH ?? "";
  for (const dir of pathEnv.split(":").filter(Boolean)) {
    for (const candidate of candidates) {
      const path = join(dir, candidate);
      try {
        accessSync(path, constants.X_OK);
        return path;
      } catch {}
    }
  }
  return null;
}

function findArtifact() {
  const buildDir = join(pkgDir, "build", "dev", "javascript", "seq_compiler");
  try {
    const entry = readdirSync(buildDir).find((name) =>
      /^gleam@@private_main_.*\.mjs$/.test(name),
    );
    if (entry) return join(buildDir, entry);
  } catch {}
  return null;
}

function fail(message) {
  console.error(message);
  process.exit(2);
}

const args = process.argv.slice(2);
const artifact = findArtifact();
if (!artifact) {
  fail(
    "seq: no JavaScript build found (looked in " +
      join(pkgDir, "build", "dev", "javascript", "seq_compiler") +
      "). Build it first: gleam build --target javascript",
  );
}

let selected = null;
for (const tier of TIERS) {
  const engine = findOnPath(tier.candidates);
  if (engine) {
    selected = { ...tier, engine };
    break;
  }
}
if (!selected) {
  fail(
    "seq: no JS runtime found on PATH (searched: " +
      (process.env.PATH ?? "") +
      "). Install bun or node (quickjs alone cannot host run/eval).",
  );
}
if (selected.name === "quickjs") {
  fail(
    "seq: found " +
      selected.name +
      " (" +
      selected.engine +
      ") but no node or bun on PATH. quickjs runs as the " +
      "sandboxed guest engine inside sandbox/runner.mjs and needs " +
      "node or bun as host; install one of those.",
  );
}

const result = spawnSync(selected.engine, [artifact, ...args], {
  stdio: "inherit",
});
if (result.error) {
  console.error("seq: failed to exec " + selected.engine + ": " + result.error.message);
  process.exit(2);
}
process.exit(result.status ?? 1);
