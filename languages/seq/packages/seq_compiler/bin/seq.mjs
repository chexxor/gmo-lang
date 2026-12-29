#!/usr/bin/env node
// seq launcher: the PATH-order default for run/eval.
//
//     seq run examples/todos.seq            (same args as the CLI)
//
// Scans PATH in the order bun, then node, then quickjs and runs
// the JavaScript build of seq_compiler under the first engine
// found. An explicit `--runtime node|bun` wins over the scan;
// `--runtime quickjs` is left to the artifact itself, which
// routes through the sandboxed runner under a node/bun host.
// A clear exit-2 error names what was searched when no engine can
// run the artifact.
//
// The quickjs tier runs the artifact directly under qjs with the
// QuickJS-transformed build tree (build/quickjs, produced by
// `node bin/build-quickjs.mjs`). Direct QuickJS is itself a
// sandboxed engine (no FS beyond std, no network, no process),
// so stdin/`-c` input runs directly there instead of going
// through sandbox/runner.mjs.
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

// An explicit --runtime node|bun beats the PATH scan; the artifact
// would re-exec anyway, but choosing here keeps quickjs out of
// the way when the user asked for a host engine.
const runtimeFlag = args.indexOf("--runtime");
let selected = null;
if (
  runtimeFlag >= 0 &&
  (args[runtimeFlag + 1] === "node" || args[runtimeFlag + 1] === "bun")
) {
  const engine = findOnPath([args[runtimeFlag + 1]]);
  if (!engine) {
    fail(
      "seq: --runtime " +
        args[runtimeFlag + 1] +
        " requested but not found on PATH (searched: " +
        (process.env.PATH ?? "") +
        ")",
    );
  }
  selected = { name: args[runtimeFlag + 1], engine };
}
if (!selected) {
  for (const tier of TIERS) {
    const engine = findOnPath(tier.candidates);
    if (engine) {
      selected = { ...tier, engine };
      break;
    }
  }
}
if (!selected) {
  fail(
    "seq: no JS runtime found on PATH (searched: " +
      (process.env.PATH ?? "") +
      "). Install bun, node, or a QuickJS (qjs) binary.",
  );
}

let engineArgs;
if (selected.name === "quickjs") {
  // Direct QuickJS needs the transformed tree; build it once with
  // node, then run it with qjs --std (std provides FS/stdin/exit).
  const quickjsDir = join(pkgDir, "build", "quickjs", "seq_compiler");
  let quickjsEntry = null;
  try {
    quickjsEntry =
      readdirSync(quickjsDir).find((name) => /^gleam@@private_main_.*\.mjs$/.test(name)) ?? null;
  } catch {}
  if (!quickjsEntry) {
    fail(
      "seq: found " +
        selected.engine +
        " but no QuickJS build tree. Build it once (needs node):\n" +
        "  gleam build --target javascript\n" +
        "  node bin/build-quickjs.mjs",
    );
  }
  engineArgs = ["--std", join(quickjsDir, quickjsEntry), ...args];
} else {
  engineArgs = [artifact, ...args];
}

const result = spawnSync(selected.engine, engineArgs, {
  stdio: "inherit",
});
if (result.error) {
  console.error("seq: failed to exec " + selected.engine + ": " + result.error.message);
  process.exit(2);
}
process.exit(result.status ?? 1);
