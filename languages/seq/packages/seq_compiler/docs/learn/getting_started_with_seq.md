---
name: Getting started with seq
description: Compile your first seq program through the staged pipeline, from zero to EYG-IR.
group: Start here
order: 10
languages: SEQ
---
# Getting started with seq

`seq` is a sequent-calculus-inspired
surface language that compiles to EYG-IR through a staged compiler
pipeline (lex → parse → check → elaborate → lower). This guide takes
you from zero to a compiled program using only this directory's docs
and the examples. No installation: you need only `gleam` (and
`erl`) on your PATH.

## 1. Compile your first program

Create a file `hello.seq`:

```seq
let greeting: Str = "hello, seq";
greeting
```

From `languages/seq/packages/seq_compiler/`:

```sh
gleam run -m seq_compiler/main -- hello.seq
```

You get back the program as EYG-IR in DAG-JSON: a `Let` node binding
`greeting`, whose body is the string. Every `seq` fence in this guide
is checked by `scripts/docs-fence-check.mjs`; if this guide and the
compiler ever disagree, the script fails.

To check without printing IR, use `check`; to try code without a
file, use `-c` or pipe on stdin:

```sh
gleam run -m seq_compiler/main -- check hello.seq
gleam run -m seq_compiler/main -- check -c 'let greeting: Str = "hello, seq"; greeting'
```

`--help` lists every command and flag, `--version` prints the
version, and `--format json` renders diagnostics as JSON.

## 2. Functions and arithmetic

```seq
let double: Int -> Int = fn(x: Int): Int { x * 2 };
double(21)
```

Notes that matter:

- `let` bindings need a type annotation (`let name: Type = ...`).
- Binary operators are `== < <> - + *`, loosest to tightest. `<>`, `+`, `*` and `-` dispatch through codata dictionaries (see [classes](../use/classes.md)).
- `fn` is written `fn(params): Ret { body }`.

## 3. Data and case

```seq
data Option<T> { Some(T), None }
case Some(7) { Some(x) => x, None => 0 }
```

Constructors take at most one argument, and a `case` on a bare
variable needs parentheses — `case (todos) { ... }` — because
`name {` is how a codata literal begins.

## 4. Records

```seq
{ x: 1, y: 2 }.y
```

## 5. Codata and capabilities

A codata type is an interface of methods; a codata literal is a
record of functions. Zero-argument methods are lazy: they are
elaborated to one-argument functions with a dummy `Unit` parameter,
and call sites on a known codata type pass that dummy automatically.

```seq
codata Counter { get(): Int, inc(): Int }
with c: Counter = Counter { get = fn(): Int { 41 + 1 }, inc = fn(): Int { 42 } } do c.get()
```

`with` desugars to a plain `let`, so a capability cannot escape its
scope — effects in `seq` are ordinary values, never host effects.

## 6. Macros

Macros expand before translation, hygienically: binders *and*
references are renamed, so a macro's internal `let y` cannot capture
your `let y`.

```seq
macro twice(x) = let y: Int = x; y + y
let y: Int = 100; twice(21)
```

## 7. Running programs

`compile` and `check` only produce IR. To execute a program, use
`run` or `eval`, which compile first and then evaluate the IR with
`eyg_interpreter` and print the resulting value. `run`/`eval` need the
JavaScript build of `seq_compiler`; the Erlang entry point above
reports that evaluation is unavailable there instead of guessing.

From `languages/seq/packages/seq_compiler/`:

```sh
gleam run --target javascript -m seq_compiler/js_main -- run hello.seq
gleam run --target javascript -m seq_compiler/js_main -- run -c '1 + 2 * 3'
```

### Which engine runs it

`--runtime <node|bun|quickjs>` picks the JavaScript engine.
Without it, the engine that invoked the artifact runs the program;
the launcher `bin/seq.mjs` instead picks the first of bun, then
node, then quickjs found on PATH:

```sh
gleam build --target javascript
node bin/seq.mjs run --trusted -c '1 + 2 * 3'
```

The quickjs tier runs the artifact directly under a `qjs` binary:
build the QuickJS-transformed tree once (needs node), then the
launcher execs `qjs --std` on it:

```sh
node bin/build-quickjs.mjs
node bin/seq.mjs run examples/todos.seq
```

Direct QuickJS is itself a sandboxed engine — no network, no
`process`, no host filesystem beyond `std` — so stdin/`-c` input
runs directly there instead of going through the sandbox runner.
Naming a runtime that is not installed is a clear exit-2 usage
error, not a silent fallback.

```sh
gleam run --target javascript -m seq_compiler/js_main -- run --runtime bun examples/todos.seq
```

### Trusted vs sandboxed

Programs read from files run directly. Programs read from stdin or
`-c` are untrusted by default and run in a sandbox: QuickJS via
`vercel-labs/run`, with the compiler and interpreter loaded as
allowlisted modules and two host functions: `seq.source()`, which
hands source text to the guest, and `seq.log(message)`, which
carries diagnostics back to the host. Inside the sandbox there is
no filesystem, no network, no environment, and no `process`,
`fetch`, `require` or `Bun`; each run is capped at 30 s wall,
10 s CPU, 64 MiB of memory and 16 MiB of stack. `--trusted` opts
stdin/`-c` input into direct execution instead.

```sh
gleam run --target javascript -m seq_compiler/js_main -- run --trusted -c '1 + 2 * 3'
```

## Next

Build something real with these pieces: the
[real-world app guide](next_real_world.md) builds a to-do core out
of data, codata, capability effects and macros, and finishes with
the full to-do app in `examples/todos.seq`.
