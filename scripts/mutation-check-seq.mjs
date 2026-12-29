#!/usr/bin/env node
// Necessity proof for one committed seq rule: linearity (use-once).
//
// The committed suite (test/seq/pipeline_test.gleam,
// linear_double_use_fails_test) rejects `let linear x = 1; x + x`.
// Loosening the check in a scratch copy must make the suite fail; if it
// does not, the rule is unguarded and this script exits 1.
//
//   exit 0 - the committed suite passes and the loosened rule fails it.
//   exit 1 - the baseline fails, or the mutation is undetected, or the
//            rule text was not found.
//
// Nothing tracked is modified: the scratch tree lives under the system
// temp dir.
import { spawnSync } from "node:child_process";
import {
  cpSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const root = new URL("..", import.meta.url).pathname;
const pkg = join(root, "languages/seq/packages/seq_compiler");
const scratch = mkdtempSync(join(tmpdir(), "seq-mutation-"));

function runTest(dir) {
  const r = spawnSync("gleam", ["test"], { cwd: dir, stdio: "pipe" });
  return r.status === 0;
}

try {
  cpSync(pkg, scratch, {
    recursive: true,
    filter: (p) => !p.includes(`${join("packages", "seq_compiler")}/build`),
  });

  // The eyg_ir path dependency is relative to the real tree; re-point it
  // at the original so the scratch copy can build.
  const toml = join(scratch, "gleam.toml");
  writeFileSync(
    toml,
    readFileSync(toml, "utf8")
      .replace(
        "../../../gmo/packages/gleam_ir",
        join(root, "languages/gmo/packages/gleam_ir"),
      )
      .replace(
        "../../../gmo/packages/gleam_interpreter",
        join(root, "languages/gmo/packages/gleam_interpreter"),
      ),
    "utf8",
  );
  // manifest.toml caches dependency paths from the original build.
  rmSync(join(scratch, "manifest.toml"), { force: true });

  // Baseline: the committed suite must pass before any mutation.
  if (!runTest(scratch)) {
    console.error("baseline seq_compiler suite does not pass");
    process.exitCode = 1;
  } else {
    const checkFile = join(scratch, "src/seq/check.gleam");
    const source = readFileSync(checkFile, "utf8");
    const from = "case used == 1 {";
    if (!source.includes(from)) {
      console.error(`rule text not found: ${from}`);
      process.exitCode = 1;
    } else {
      writeFileSync(
        checkFile,
        source.replace(from, "case True {"),
        "utf8",
      );
      if (runTest(scratch)) {
        console.error(
          "mutation undetected: linearity check loosened but suite still passes",
        );
        process.exitCode = 1;
      } else {
        console.log("mutation detected: loosening linearity fails the suite");
      }
    }
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
