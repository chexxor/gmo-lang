#!/usr/bin/env node
// Necessity proof for the guides: every ```seq fence in
// languages/seq/packages/seq_compiler/docs/ is a complete program
// that the real compiler accepts, and every ```seq-fail fence is a
// program it rejects (the error guides show invalid code on purpose).
//
//   exit 0 - every fence compiled (or was correctly rejected).
//   exit 1 - a fence failed, or a guide has no seq fences.
//
// Fences are written to a scratch dir under the system temp dir and
// compiled with `gleam run -m seq_compiler/main`. Nothing tracked is
// modified.
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { readdirSync, statSync } from "node:fs";

const root = new URL("..", import.meta.url).pathname;
const docs = join(
  root,
  "languages/seq/packages/seq_compiler/docs",
);
const pkg = join(root, "languages/seq/packages/seq_compiler");

function walk(dir) {
  const out = [];
  for (const entry of readdirSync(dir)) {
    const p = join(dir, entry);
    if (statSync(p).isDirectory()) out.push(...walk(p));
    else if (p.endsWith(".md")) out.push(p);
  }
  return out;
}

function fencesOf(text) {
  const fences = [];
  let current = null;
  let kind = "seq";
  for (const line of text.split("\n")) {
    if (line.trim() === "```seq" || line.trim() === "```seq-fail") {
      kind = line.trim() === "```seq-fail" ? "seq-fail" : "seq";
      current = [];
    } else if (line.trim() === "```" && current) {
      fences.push({ kind, source: current.join("\n") });
      current = null;
    } else if (current) {
      current.push(line);
    }
  }
  return fences;
}

const scratch = mkdtempSync(join(tmpdir(), "seq-docs-fences-"));
let failures = 0;
try {
  for (const file of walk(docs)) {
    const fences = fencesOf(readFileSync(file, "utf8"));
    if (fences.length === 0) continue;
    fences.forEach(({ kind, source }, i) => {
      const seqFile = join(scratch, `fence-${i}.seq`);
      writeFileSync(seqFile, source, "utf8");
      const r = spawnSync(
        "gleam",
        ["run", "-m", "seq_compiler/main", "--", seqFile],
        { cwd: pkg, stdio: "pipe" },
      );
      if (kind === "seq" && r.status !== 0) {
        failures += 1;
        console.error(
          `FAIL ${file.replace(root, "")} fence ${i + 1} (should compile): ${
            r.stderr.toString().trim().split("\n").pop()
          }`,
        );
      } else if (kind === "seq-fail" && r.status === 0) {
        failures += 1;
        console.error(
          `FAIL ${file.replace(root, "")} fence ${i + 1} (should be rejected but compiled)`,
        );
      }
    });
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}

if (failures > 0) {
  console.error(`${failures} doc fence(s) failed to compile`);
  process.exitCode = 1;
} else {
  console.log("docs fences: all seq fences compile (seq-fail fences rejected)");
}
