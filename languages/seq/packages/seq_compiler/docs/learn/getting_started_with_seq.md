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
you from zero to a compiled program. No installation: you need only
`gleam` (and `erl`) on your PATH.

## 1. Compile your first program

Create a file `hello.seq`:

```seq
let greeting: Str = "hello, seq"
greeting
```

From the seq project root:

```sh
gleam run -m seq_compiler/main -- hello.seq
```

You get back the program as EYG-IR in DAG-JSON: a `Let` node binding
`greeting`, whose body is the string.

To check without printing IR, use `check`; to try code without a
file, use `-c` or pipe on stdin:

```sh
gleam run -m seq_compiler/main -- check hello.seq
gleam run -m seq_compiler/main -- check -c 'let greeting: Str = "hello, seq"
greeting'
```

`--help` lists every command and flag, `--version` prints the
version, and `--format json` renders diagnostics as JSON.

## 2. The language in brief

`seq` has the usual building blocks: typed `let` bindings and
`(params) -> { body }` lambdas, `data` types with `match`, record
literals, codata interfaces with `with` capabilities, and hygienic
macros.
This guide does not teach each one here — that is the
[syntax guide](syntax.md)'s job. The three ideas that matter for
everything that follows:

- Effects are ordinary values: a capability installed with `with`
cannot escape its scope.
- Macros expand before translation, hygienically, so they cannot
capture your bindings.
- Every construct lowers to EYG-IR; there is no second runtime.

## 7. Running programs

`compile` and `check` only produce IR. To execute a program, use
`run` or `eval`, which compile first and then evaluate the IR with
`eyg_interpreter` and print the resulting value. `run`/`eval` need the
JavaScript build of `seq_compiler`; the Erlang entry point above
reports that evaluation is unavailable there instead of guessing.

From the seq project root:

```sh
gleam run --target javascript -m seq_compiler/js_main -- run hello.seq
gleam run --target javascript -m seq_compiler/js_main -- run -c '!int_add(1, !int_multiply(2, 3))'
```

### Which engine runs it

`--runtime <node|bun|quickjs>` picks the JavaScript engine.
Without it, the engine that invoked the artifact runs the program;
the `seq.mjs` launcher instead picks the first of bun, then
node, then quickjs found on PATH:

```sh
gleam build --target javascript
node seq.mjs run --trusted -c '!int_add(1, !int_multiply(2, 3))'
```

The quickjs tier runs the artifact directly under a `qjs` binary:
build the QuickJS-transformed tree once (needs node), then the
launcher execs `qjs --std` on it:

```sh
node build-quickjs.mjs
node seq.mjs run todos.seq
```

Direct QuickJS is itself a sandboxed engine — no network, no
`process`, no host filesystem beyond `std` — so stdin/`-c` input
runs directly there instead of going through the sandbox runner.
Naming a runtime that is not installed is a clear exit-2 usage
error, not a silent fallback.

```sh
gleam run --target javascript -m seq_compiler/js_main -- run --runtime bun todos.seq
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
gleam run --target javascript -m seq_compiler/js_main -- run --trusted -c '!int_add(1, !int_multiply(2, 3))'
```

## Next

Learn the language properly in the [syntax guide](syntax.md) —
lambdas, data and match, records, codata and capabilities, macros
and effects. Then build something real: the
[real-world app guide](next_real_world.md) builds a to-do core out
of data, codata, capability effects and macros, and finishes with
the full to-do app in the bundled `todos.seq` example.
