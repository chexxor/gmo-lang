// Host runner for sandboxed seq evaluation.
//
//     node sandbox/runner.mjs <file.seq>          evaluate a file
//     node sandbox/runner.mjs --source-stdin     evaluate stdin as seq source
//     node sandbox/runner.mjs --probe            isolation self-check
//
// The untrusted seq source is compiled and evaluated by a guest
// (guest.mjs) inside a hardened QuickJS sandbox via vercel-labs/run.
// The host's only capabilities are:
//   * seq.source()          - hands the program text to the guest
//   * a moduleLoader         - serves .mjs files from the Gleam build
//                              tree (build/dev/javascript) and nothing
//                              else; the guest cannot name any path
//                              outside that tree
// Everything else the guest might reach for - process, fetch, require,
// Bun, the filesystem, environment variables - does not exist inside
// the sandbox. Resource caps are set per run (see LIMITS).
//
// Requires `npm install` in this package (the `run` dependency) and a
// JavaScript build (`gleam build --target javascript`).
import { readFileSync, readdirSync } from "node:fs";
import { dirname, join, relative, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { run } from "run";

const here = dirname(fileURLToPath(import.meta.url));
const buildRoot = join(here, "..", "build", "dev", "javascript");
const guestPath = join(here, "guest.mjs");

// Per-run caps for untrusted input: wall time, guest CPU time,
// memory, and result size. maxSourceBytes is raised above the 256 KiB
// default because the Gleam build tree is larger than that.
const LIMITS = {
  timeoutMs: 30_000,
  cpuTimeoutMs: 10_000,
  memoryLimitBytes: 64 * 1024 * 1024,
  // The lexer's per-byte recursion needs more than the 2 MiB default
  // for multi-KB sources.
  maxStackSizeBytes: 64 * 1024 * 1024,
  maxSourceBytes: 32 * 1024 * 1024,
  maxResultBytes: 4 * 1024 * 1024,
  // The guest imports the whole Gleam build tree through the host
  // loader; each module load is a bridge request.
  maxBridgeRequests: 4096,
  maxInFlightBridgeRequests: 64,
};

// Load every .mjs file in the build tree into an allowlist map keyed
// by path relative to buildRoot. The loader serves only these.
function loadBuildTree() {
  const modules = new Map();
  const walk = (dir) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const path = join(dir, entry.name);
      if (entry.isDirectory()) walk(path);
      else if (entry.isFile() && entry.name.endsWith(".mjs")) {
        modules.set(relative(buildRoot, path).split(sep).join("/"), readFileSync(path, "utf8"));
      }
    }
  };
  walk(buildRoot);
  return modules;
}

function resolveKey(specifier, importer) {
  if (!specifier.startsWith("./") && !specifier.startsWith("../")) {
    return specifier;
  }
  const parts = importer.split("/").slice(0, -1);
  for (const segment of specifier.split("/")) {
    if (segment === ".") continue;
    else if (segment === "..") parts.pop();
    else parts.push(segment);
  }
  return parts.join("/");
}

// Inert stubs for the Node builtins that Gleam-generated FFI code
// imports at module top level (eyg_interpreter's ffi_ffi.mjs). Pure
// evaluation never calls into them; any call throws, so the guest
// gets a module shape, not a capability. Every other `node:`
// specifier is refused.
const BUILTIN_STUBS = {
  "node:path": `export default new Proxy({}, { get: () => () => { throw new Error("node:path is not available in the sandbox"); } });`,
  "node:module": `export function createRequire() { return () => { throw new Error("node:module is not available in the sandbox"); }; }`,
};

function makeModuleLoader(modules) {
  return {
    normalize: (specifier, importer) => resolveKey(specifier, importer ?? ""),
    load: (specifier) => {
      if (BUILTIN_STUBS[specifier] !== undefined) return BUILTIN_STUBS[specifier];
      if (specifier.startsWith("node:")) {
        throw new Error("node builtin not served by host loader: " + specifier);
      }
      const source = modules.get(specifier);
      if (source === undefined) {
        throw new Error("module not served by host loader: " + specifier);
      }
      return source;
    },
  };
}

function readStdin() {
  return readFileSync(0, "utf8");
}

async function main() {
  const args = process.argv.slice(2);

  if (args.includes("--probe")) {
    // Isolation self-check: guest code reports what it can see.
    // Everything here must be undefined; only the host functions
    // (seq) may exist.
    const probe = await run({
      source: `
        return {
          process: typeof process,
          fetch: typeof fetch,
          require: typeof require,
          Bun: typeof Bun,
          setTimeout: typeof setTimeout,
          seq: typeof seq,
        };
      `,
      hostFunctions: { seq: { source: () => "" } },
      limits: LIMITS,
    });
    if (probe.status !== "completed") {
      console.error("probe failed: " + JSON.stringify(probe));
      process.exit(1);
    }
    console.log(JSON.stringify(probe.value));
    return;
  }

  const source = args.includes("--source-stdin")
    ? readStdin()
    : readFileSync(args[0], "utf8");
  const modules = loadBuildTree();
  const guest =
    // QuickJS guests have no TextEncoder/TextDecoder, which the
    // Gleam prelude and stdlib use for string<->bytes conversions.
    // Pure-JS UTF-8 codecs, prepended to the guest source by the
    // host, supply them (fatal errors throw, like the real ones).
    `globalThis.TextEncoder = class { encode(s) { const out = []; for (let i = 0; i < s.length; i++) { let cp = s.charCodeAt(i); if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < s.length) { const lo = s.charCodeAt(i + 1); if (lo >= 0xdc00 && lo <= 0xdfff) { cp = 0x10000 + ((cp - 0xd800) << 10) + (lo - 0xdc00); i++; } } if (cp < 0x80) out.push(cp); else if (cp < 0x800) out.push(0xc0 | (cp >> 6), 0x80 | (cp & 0x3f)); else if (cp < 0x10000) out.push(0xe0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3f), 0x80 | (cp & 0x3f)); else out.push(0xf0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3f), 0x80 | ((cp >> 6) & 0x3f), 0x80 | (cp & 0x3f)); } return new Uint8Array(out); } };\n` +
    `globalThis.TextDecoder = class { constructor() {} decode(bytes) { let out = ""; let i = 0; while (i < bytes.length) { const b = bytes[i++]; if (b < 0x80) { out += String.fromCharCode(b); } else if (b >= 0xc2 && b < 0xe0) { if (i + 1 > bytes.length) throw new Error("unexpected end of UTF-8 sequence"); const b2 = bytes[i++]; if (b2 < 0x80 || b2 > 0xbf) throw new Error("invalid UTF-8 continuation byte"); out += String.fromCharCode(((b & 0x1f) << 6) | (b2 & 0x3f)); } else if (b >= 0xe0 && b < 0xf0) { if (i + 2 > bytes.length) throw new Error("unexpected end of UTF-8 sequence"); const b2 = bytes[i++], b3 = bytes[i++]; if (b2 < 0x80 || b2 > 0xbf || b3 < 0x80 || b3 > 0xbf) throw new Error("invalid UTF-8 continuation byte"); out += String.fromCharCode(((b & 0x0f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f)); } else if (b >= 0xf0 && b < 0xf5) { if (i + 3 > bytes.length) throw new Error("unexpected end of UTF-8 sequence"); const b2 = bytes[i++], b3 = bytes[i++], b4 = bytes[i++]; if (b2 < 0x80 || b2 > 0xbf || b3 < 0x80 || b3 > 0xbf || b4 < 0x80 || b4 > 0xbf) throw new Error("invalid UTF-8 continuation byte"); const cp = ((b & 0x07) << 18) | ((b2 & 0x3f) << 12) | ((b3 & 0x3f) << 6) | (b4 & 0x3f); out += cp > 0xffff ? String.fromCharCode(0xd800 + ((cp - 0x10000) >> 10), 0xdc00 + ((cp - 0x10000) & 0x3ff)) : String.fromCharCode(cp); } else { throw new Error("invalid UTF-8 start byte"); } } return out; } };\n` +
    readFileSync(guestPath, "utf8");

  const result = await run({
    source: guest,
    sourceType: "function-body",
    hostFunctions: { seq: { source: () => source } },
    moduleLoader: makeModuleLoader(modules),
    limits: LIMITS,
  });

  if (result.status !== "completed") {
    console.error("sandbox run did not complete: " + JSON.stringify(result));
    process.exit(1);
  }
  const { ok, value, message } = result.value;
  if (!ok) {
    console.error(message);
    process.exit(1);
  }
  console.log(value);
}

main().catch((error) => {
  console.error("sandbox runner error:", error);
  process.exit(1);
});
