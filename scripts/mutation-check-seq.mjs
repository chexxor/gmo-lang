#!/usr/bin/env node
// Necessity proof for committed seq rules: linearity (use-once),
// codata-dictionary dispatch (a missing instance is a check error),
// and foreign-handle opacity (foreign types must not stay wildcard
// TVars that unify with anything).
//
// The committed suite (test/seq/pipeline_test.gleam,
// linear_double_use_fails_test) rejects `let linear x = 1; x + x`,
// test/seq/runtime_test.gleam's missing_instance_error_test rejects
// `N(1) <> N(2)` with no Semigroup instance for Num, and its
// foreign_handle_*_tests reject field selection on a handle and
// passing the wrong foreign type. Loosening any check in a scratch
// copy must make the suite fail; if it does not, the rule is
// unguarded and this script exits 1.
//
//   exit 0 - the committed suite passes and each loosened rule fails it.
//   exit 1 - the baseline fails, or a mutation is undetected, or the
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

  // Path dependencies are relative to the real tree; re-point every
  // one of them at the original so the scratch copy can build.
  const toml = join(scratch, "gleam.toml");
  writeFileSync(
    toml,
    readFileSync(toml, "utf8").replace(
      /path = "(\.\.[^\"]+)"/g,
      (_match, rel) => 'path = "' + join(pkg, rel) + '"',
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
    // Each mutation loosens one committed rule; the suite must fail
    // under each of them. Restore the pristine file between runs.
    const mutations = [
      {
        name: "linearity",
        from: "case used == 1 {",
        to: "case True {",
        undetected:
          "mutation undetected: linearity check loosened but suite still passes",
        detected:
          "mutation detected: loosening linearity fails the suite",
      },
      {
        name: "dispatch missing instance",
        from: [
          '          err(',
          '            "no "',
          '              <> class',
          '              <> " instance for "',
          '              <> ty_text(operand)',
          '              <> ": declare `instance "',
          '              <> class',
          '              <> "<...>`",',
          '            span,',
          '          )',
        ].join("\n"),
        to: '          Ok(#(operand, state, call(ast.Var("__no_instance", span))))',
        undetected:
          "mutation undetected: missing-instance error removed but suite still passes",
        detected:
          "mutation detected: removing the missing-instance error fails the suite",
      },
      {
        name: "foreign handle opacity",
        from: "True -> ast.TForeign(name)",
        to: "True -> ty",
        undetected:
          "mutation undetected: foreign types left as wildcards but suite still passes",
        detected:
          "mutation detected: dropping TForeign resolution fails the suite",
      },
      {
        name: "dispatch subsumption",
        from: '"Semigroup" -> ["Monoid"]',
        to: '"Semigroup" -> []',
        undetected:
          "mutation undetected: subclass fallback dropped but suite still passes",
        detected:
          "mutation detected: dropping subclass fallback fails the suite",
      },
    ];
    for (const mutation of mutations) {
      if (!source.includes(mutation.from)) {
        console.error(`rule text not found (${mutation.name}): ${mutation.from.split("\n")[0]}`);
        process.exitCode = 1;
      } else {
        writeFileSync(checkFile, source.replace(mutation.from, mutation.to), "utf8");
        if (runTest(scratch)) {
          console.error(mutation.undetected);
          process.exitCode = 1;
        } else {
          console.log(mutation.detected);
        }
        writeFileSync(checkFile, source, "utf8");
      }
    }
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
