---
name: seq CLI
description: Commands, flags, runtimes and exit codes of the standalone seq entry point.
group: Use
order: 100
languages: SEQ
---
# seq CLI

Why this document exists: `seq` ships as a standalone compiler entry
point, not as an `eyg` subcommand. This page is the reference for
its command surface; `--help` prints the same list.

From the seq project root:

```sh
gleam run -m seq_compiler/main -- hello.seq
```

## Commands

| Command | What it does |
| --- | --- |
| `compile` (default) | Compile to EYG-IR (DAG-JSON) on stdout or `--out` |
| `check` | Compile without printing IR; exit 1 on any error |
| `parse` | Dump the parsed surface AST |
| `elaborate` | Dump the elaborated core (post check + macros) |
| `run` / `eval` | Evaluate the IR with `eyg_interpreter` and print the value (JavaScript build only) |

## Flags

| Flag | Meaning |
| --- | --- |
| `-c <code>` | Compile code instead of a file |
| `-` | Read the program from stdin |
| `--runtime <node\|bun\|quickjs>` | JS engine for `run`/`eval` |
| `--trusted` | Run stdin/`-c` input directly instead of sandboxed |
| `--format text\|json` | Diagnostics format (default text) |
| `--out <file>` | Write compile output here (single input only) |
| `--bindings <file>` | With `js`: also write the generated bindings module here, plus the `__seq_host` TypeScript declarations alongside it (`.js` -> `.d.ts`) |
| `-h`, `--help` | Show help |
| `-V`, `--version` | Print the version |

## Exit codes

`0` ok, `1` read/compile error, `2` usage error (including a
`--runtime` naming an engine that is not installed — a clear
error, never a silent fallback).

## Runtimes

`run`/`eval` need the JavaScript build. Without `--runtime`, the
engine that invoked the artifact runs it; the `seq.mjs` launcher
picks the first of bun, then node, then quickjs on PATH. See [compiling-to-javascript.md](compiling-to-javascript.md)
for the launcher and the QuickJS tier.

## Trusted vs sandboxed

Files run directly. Stdin and `-c` input are untrusted by default
and run in a QuickJS sandbox via `sandbox/runner.mjs`, with only
two host functions (`seq.source()`, `seq.log(message)`); pass
`--trusted` to opt into direct execution. Under direct QuickJS
(`qjs`) there is no host to spawn a sandbox runner, and QuickJS
itself is a sandboxed engine, so input runs directly there.

## Diagnostics

Parse and check errors print a source excerpt (parse errors carry
byte spans); rendering lives in `seq/diagnostics.gleam` with
golden tests. See [errors.md](errors.md).
