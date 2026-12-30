---
name: compiling seq to JavaScript
description: Building seq_compiler for JavaScript, the bin/seq.mjs launcher, and the QuickJS tier.
group: Use
order: 110
languages: SEQ
---
# Compiling seq to JavaScript

Why this document exists: `run`/`eval` cannot work on the BEAM
build — the interpreter (`eyg_interpreter`) is JavaScript-target
only. This page is the one place that says how seq gets onto
JavaScript engines.

## Build

```sh
gleam build --target javascript --warnings-as-errors
```

This produces `build/dev/javascript/seq_compiler/gleam@@private_main_*.mjs`
(the `seq_compiler/js_main.gleam` entry point, sharing the command
surface in `src/seq_compiler/cli.gleam` with the BEAM entry point).
Run it directly under Node or Bun:

```sh
node build/dev/javascript/seq_compiler/gleam@@private_main_v1.19.2.mjs run todos.seq
```

## The launcher

`seq.mjs` is the canonical route. It scans PATH in the order
**bun, then node, then quickjs** and execs the artifact under the
first engine found; an explicit `--runtime node|bun` beats the
scan, while `--runtime quickjs` is left to the artifact (sandboxed
runner under a node/bun host). Missing engines and missing builds
are exit-2 errors naming what was searched:

```sh
node seq.mjs run todos.seq
```

## The QuickJS tier

A `qjs`/`quickjs` binary on PATH runs the artifact directly, but
QuickJS has no module resolution for `node:*` bare specifiers. So
first build the transformed tree once (needs node):

```sh
node build-quickjs.mjs
```

`build-quickjs.mjs` copies the JavaScript build tree to
`build/quickjs`, rewriting every `node:*` import to a generated
stub (real string implementations for `node:path`, a throwing
`createRequire` for `node:module`, throw-on-use for everything
else — pure evaluation never calls them), and prepends the
shared UTF-8 codecs (`sandbox/quickjs-polyfills.js`) to the entry.
The launcher then execs `qjs --std build/quickjs/.../gleam@@private_main_*.mjs`.

Under direct QuickJS the FFI uses `scriptArgs`, `std.open(...)`,
`std.fdopen(0, ...)` and `std.exit` — no `process`, no
`getBuiltinModule`. QuickJS is itself a sandboxed engine, so
stdin/`-c` input runs directly there (no sandbox runner to spawn).

`SEQ_QJS=/path/to/qjs scripts/seq-cli-check.sh` exercises the real
QuickJS tier end-to-end; without a binary the check falls back to
a recording fake engine proving the launcher reaches the tier.

## Bindings for hosts

`seq js --bindings <file>` writes an ESM module beside the
program: one exported object per declared codata/data type, with
accessors derived from the declarations. Methods are uncurried,
zero-argument methods drop the dummy `{}` argument the emitted
core passes, `Bool` results and arguments cross as JavaScript
booleans, codata types shaped as `{ head, tail, is_nil }` gain a
`toArray` walker, and all-zero-argument codata types gain a `make`
that builds a value from plain fields. List-shaped codata types
also gain a `nil` — the self-referential empty list, built lazily
and memoized because its tail refers to itself — and a `fromArray`
that rebuilds a chain from plain items. Zero-argument codata types
whose methods cross JSON (`Int`, `Str`, `Bool`, no-argument data
types as names, and lists as arrays) gain a `toJson`/`fromJson`
codec that validates the plain-data shape field by field and
returns `null` on any mismatch. No-argument data types gain
`fromName`/`toName` helpers (the tag with its first letter
lowercased). A host imports the bindings and the compiled program
separately; when a declaration changes, regenerate instead of
patching the generated file by hand.

```sh
seq js --out rules.js --bindings js/bindings.js todos.seq
```

`--bindings` also writes a TypeScript declaration file for the
host record beside the bindings module — `js/bindings.js` becomes
`js/bindings.d.ts`. It declares every `host` method on
`globalThis.__seq_host`, flattened onto the one record (names are
unique across hosts), curried exactly as the compiled code calls
them, with zero-argument methods taking the dummy `void` argument.
Named types, foreign handles included, are opaque branded
interfaces: the host produces and consumes them only through the
declared methods. TypeScript hosts check their hand-written
`__seq_host` record against the file, so a renamed or re-typed
method fails the host's build instead of drifting silently.

## Sandboxed runs under node/bun

Stdin and `-c` input under Node/Bun run sandboxed by default:
`sandbox/runner.mjs` (vercel-labs/run, QuickJS) loads the guest
(`sandbox/guest.mjs`) with an allowlist module loader over the
build tree and two host functions, `seq.source()` and
`seq.log(message)`. Per-run caps: 30 s wall / 10 s CPU / 64 MiB /
16 MiB stack. `--probe` asserts `process`/`fetch`/`require`/`Bun`/
timers are invisible. `--trusted` opts into direct execution.
