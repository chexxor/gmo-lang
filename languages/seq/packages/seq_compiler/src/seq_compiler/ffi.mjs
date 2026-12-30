// Host FFI for the JavaScript target: argv, file I/O, stdin, exit.
// Works under Node and Bun (process/fs builtins). Under QuickJS there
// is no process/fs; the std module covers read/write, and argv comes
// from the command line via std.args. Everything else degrades to an
// error value rather than throwing, matching the Erlang FFI shape.
import { List, List$Empty$const, Ok, Error, BitArray } from "../../prelude.mjs";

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

// Read raw bytes from a file. The result is a Uint8Array, which is
// Gleam's JavaScript representation of BitArray; Buffer is a
// Uint8Array subclass, so it passes straight through.
export function readFileBytes(path) {
  try {
    const f = nodeFs();
    if (f) return new Ok(new BitArray(f.readFileSync(path)));
    if (typeof std !== "undefined") {
      const handle = std.open(path, "rb");
      try {
        return new Ok(new BitArray(handle.readAsBytes()));
      } finally {
        handle.close();
      }
    }
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
  return new Error("no filesystem available on this runtime");
}

// Create a directory and any missing parents. Used to seed a block
// store in tests.
export function makeDir(path) {
  try {
    const f = nodeFs();
    if (f) {
      f.mkdirSync(path, { recursive: true });
      return new Ok(undefined);
    }
    if (typeof std !== "undefined") {
      std.mkdir(path, 0o755);
      return new Ok(undefined);
    }
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
  return new Error("no filesystem available on this runtime");
}

// Write raw bytes to a file. The mirror of readFileBytes, used to
// seed a block store in tests.
export function writeFileBytes(path, bytes) {
  try {
    const f = nodeFs();
    if (f) {
      f.writeFileSync(path, Buffer.from(bytes.rawBuffer));
      return new Ok(undefined);
    }
    if (typeof std !== "undefined") {
      const handle = std.open(path, "wb");
      try {
        handle.write(bytes.rawBuffer);
      } finally {
        handle.close();
      }
      return new Ok(undefined);
    }
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
  return new Error("no filesystem available on this runtime");
}

// Compute the CIDv1 string form for `bytes` under codec `code`
// (e.g. 0x0129 for dag-json), sha2-256 multihash - the recompute-on-read
// check `eyg` applies to block-store blocks before trusting them. Only
// Node/Bun have node:crypto; under QuickJS there is no hash, so the
// caller reports the reference as unresolvable.
export function cidOfBytes(code, bytes) {
  try {
    if (!hasProcess || typeof process.getBuiltinModule !== "function") {
      return new Error("no crypto available on this runtime");
    }
    const crypto = process.getBuiltinModule("node:crypto");
    const digest = crypto
      .createHash("sha256")
      .update(Buffer.from(bytes.rawBuffer))
      .digest();
    const raw = Buffer.concat([
      encodeVarint(1),
      encodeVarint(code),
      Buffer.from([0x12, 0x20]),
      digest,
    ]);
    return new Ok("b" + base32Lower(raw));
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
}

function encodeVarint(n) {
  const out = [];
  do {
    let b = n & 0x7f;
    n >>>= 7;
    if (n > 0) b |= 0x80;
    out.push(b);
  } while (n > 0);
  return Buffer.from(out);
}

const BASE32 = "abcdefghijklmnopqrstuvwxyz234567";
function base32Lower(buf) {
  let bits = "";
  let out = "";
  for (const byte of buf) bits += byte.toString(2).padStart(8, "0");
  while (bits.length >= 5) {
    out += BASE32[parseInt(bits.slice(0, 5), 2)];
    bits = bits.slice(5);
  }
  if (bits.length) out += BASE32[parseInt(bits.padEnd(5, "0"), 2)];
  return out;
}

// Read one environment variable. Ok(value) when set, Error otherwise.
export function env(name) {
  try {
    if (hasProcess) {
      const value = process.env[name];
      return value === undefined
        ? new Error(name + " is not set")
        : new Ok(value);
    }
    if (typeof std !== "undefined") {
      const value = std.getenv(name);
      return value === null || value === undefined
        ? new Error(name + " is not set")
        : new Ok(value);
    }
  } catch (error) {
    return new Error(String(error?.message ?? error));
  }
  return new Error("no environment available on this runtime");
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

// Incremental stdio for the JS `seq lsp` shell: read up to `size`
// bytes from fd 0 without waiting for EOF. Ok(chunk) when at least
// one byte arrived; Error("eof") at end of stream; Error(reason)
// when there is no stdio to read from (e.g. QuickJS).
export function readChunk(size) {
  try {
    const f = nodeFs();
    if (f) {
      const buffer = Buffer.alloc(size);
      const read = f.readSync(0, buffer, 0, size, null);
      if (read === 0) return new Error("eof");
      return new Ok(buffer.toString("utf8", 0, read));
    }
    if (typeof std !== "undefined") {
      const handle = std.fdopen(0, "r");
      try {
        const line = handle.readline();
        if (line === null || line === undefined) return new Error("eof");
        return new Ok(line + "\n");
      } finally {
        handle.close();
      }
    }
  } catch (error) {
    const message = String(error?.message ?? error);
    if (message.includes("EOF")) return new Error("eof");
    return new Error(message);
  }
  return new Error("no stdio available on this runtime");
}

export function writeStdout(text) {
  if (hasProcess) {
    // Synchronous on purpose: the LSP shell halts immediately after
    // answering (exit, EOF), and process.stdout.write is async - an
    // exit would truncate the framed reply before it flushes.
    const f = nodeFs();
    if (f) {
      f.writeSync(1, text);
      return;
    }
    process.stdout.write(text);
  } else if (typeof std !== "undefined") {
    const handle = std.fdopen(1, "w");
    try {
      handle.write(text);
    } finally {
      handle.close();
    }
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
