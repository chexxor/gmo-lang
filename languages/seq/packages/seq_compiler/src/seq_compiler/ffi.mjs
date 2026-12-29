// Host FFI for the JavaScript target: argv, file I/O, stdin, exit.
// Works under Node and Bun (process/fs builtins). Under QuickJS there
// is no process/fs; the std module covers read/write, and argv comes
// from the command line via std.args. Everything else degrades to an
// error value rather than throwing, matching the Erlang FFI shape.
import { List, List$Empty$const, Ok, Error } from "../../prelude.mjs";

const hasProcess =
  typeof process !== "undefined" && process !== null && typeof process.argv !== "undefined";

// Gleam List is a chain of List nodes built with List.fromArray.
function toList(items) {
  return List.fromArray(items, List$Empty$const);
}

export function argv() {
  if (hasProcess) return toList(process.argv.slice(2));
  // QuickJS exposes the command line as the global `scriptArgs`
  // (scriptArgs[0] is the script itself).
  if (typeof scriptArgs !== "undefined" && Array.isArray(scriptArgs)) {
    return toList(scriptArgs.slice(1));
  }
  return new Array();
}

// Sync access to node:fs without a static import, so the module
// still loads under QuickJS (which has no node:fs). Node >= 22.3 and
// Bun both expose process.getBuiltinModule.
function nodeFs() {
  if (hasProcess && typeof process.getBuiltinModule === "function") {
    return process.getBuiltinModule("node:fs");
  }
  return null;
}

export function readFile(path) {
  try {
    const f = nodeFs();
    if (f) return new Ok(f.readFileSync(path, "utf8"));
    // QuickJS std has no loadfile; std.open returns a file object.
    if (typeof std !== "undefined") {
      const handle = std.open(path, "r");
      try {
        return new Ok(handle.readAsString());
      } finally {
        handle.close();
      }
    }
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
  return new Error("no filesystem available on this runtime");
}

export function writeFile(path, contents) {
  try {
    const f = nodeFs();
    if (f) {
      f.writeFileSync(path, contents, "utf8");
      return new Ok(undefined);
    }
    if (typeof std !== "undefined") {
      const handle = std.open(path, "w");
      handle.write(contents);
      handle.close();
      return new Ok(undefined);
    }
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
  return new Error("no filesystem available on this runtime");
}

export function readStdin() {
  try {
    const f = nodeFs();
    if (f) return f.readFileSync(0, "utf8");
    // QuickJS std has no readline; fdopen(0) gives a file object.
    if (typeof std !== "undefined") {
      const handle = std.fdopen(0, "r");
      try {
        return handle.readAsString();
      } finally {
        handle.close();
      }
    }
  } catch {
    return "";
  }
  return "";
}

// Which JS engine is running this process: "bun" when the Bun
// global is present, "quickjs" when there is no process at all,
// otherwise "node".
export function currentRuntime() {
  if (typeof Bun !== "undefined" && Bun !== null) return "bun";
  if (!hasProcess) return "quickjs";
  return "node";
}

// Find an engine binary on PATH. Returns Ok(absolute path) or an
// Error naming what was searched. Only meaningful under Node/Bun;
// under QuickJS there is no PATH to search.
export function findRuntime(name) {
  try {
    const f = nodeFs();
    if (!f) return new Error("no PATH available on this runtime");
    const pathEnv = process.env.PATH ?? "";
    const dirs = pathEnv.split(":").filter(Boolean);
    for (const dir of dirs) {
      const candidate = dir + "/" + name;
      try {
        f.accessSync(candidate, f.constants.X_OK);
        return new Ok(candidate);
      } catch {}
    }
    return new Error(
      name + " not found on PATH (searched: " + pathEnv + ")",
    );
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
}

// Re-run this artifact under a different engine, inheriting stdio,
// and return its exit status. The child receives the same argv
// (including the flags that selected this engine), so it proceeds
// without re-selecting.
export function reexec(engine, args) {
  try {
    const child = process.getBuiltinModule("node:child_process");
    const result = child.spawnSync(engine, [process.argv[1], ...args], {
      stdio: "inherit",
    });
    if (result.error) return new Error(String(result.error?.message ?? result.error));
    return new Ok(result.status ?? 1);
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
}

// Absolute path of the sandbox host runner, relative to this
// artifact's build location (build/dev/javascript/seq_compiler).
export function sandboxRunner() {
  if (!hasProcess) return "";
  const path = process.getBuiltinModule("node:path");
  return path.join(path.dirname(process.argv[1]), "..", "..", "..", "..", "sandbox", "runner.mjs");
}

export function hostEngine() {
  if (hasProcess) return process.execPath ?? "";
  return "";
}

// Spawn a script under the host engine, feeding `input` on its stdin
// and inheriting stdout/stderr. Returns the child's exit status.
export function spawnInput(engine, script, args, input) {
  try {
    const child = process.getBuiltinModule("node:child_process");
    const result = child.spawnSync(engine, [script, ...args], {
      input,
      stdio: ["pipe", "inherit", "inherit"],
    });
    if (result.error) return new Error(String(result.error?.message ?? result.error));
    return new Ok(result.status ?? 1);
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
}

export function halt(code) {
  if (hasProcess) {
    process.exit(code);
  } else if (typeof std !== "undefined") {
    std.exit(code);
  }
  // QuickJS without std: there is no way to exit; return normally.
}
