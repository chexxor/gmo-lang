# seq_compiler — the `seq` language

`seq` is a third sibling language in this project, alongside `eyg` and
`gmo`. It is a sequent-calculus-inspired surface language that compiles
to EYG-IR, following a traditional staged compiler pipeline:

```
source ─▶ lex/parse ─▶ macro expansion ─▶ type check ─▶ elaborate ─▶ lower ─▶ EYG-IR
         seq/parser    seq/check          seq/check      seq/elaborate  seq/lower
```

The pipeline driver is `seq/pipeline.compile`. Each stage consumes only
the previous stage's output, so each can be tested and snapshotted on
its own.

## Feature order and fit

1. **Data and records** — native. Data becomes tags and case; records
   become empty/extend/select.
2. **Codata** — native. A codata value is a record of functions;
   zero-argument methods get a dummy argument so they stay lazy
   (call-by-name codata).
3. **Generics** — standard but extra work. Type parameters are a
   shorthand only, substituted with fresh variables at each use site.
4. **Effects** — good, with a catch. Handlers are capability objects
   (codata values) passed lexically; never-resume and resume-as-last-step
   work, multi-shot resume needs delimited continuations (not in v1).
5. **Macros** — independent. Expanded before translation, with hygiene
   for binders (and, by construction, for labels, which are never
   macro-internal).

Linear types are supported for `let` bindings (`linear x`, exactly one
use). Dependent types are deliberately excluded from v1.

See `notes/seq-design.md` for the gaps and pitfalls this design avoids
(or accepts). Guides live in `docs/`:

- learn: `overview.md`, `syntax.md`, `grammar.md`,
  `getting_started_with_seq.md`, `next_real_world.md`
- use: `cli.md`, `compiling-to-javascript.md`, `effects.md`,
  `errors.md`, `macros.md`, `records.md`
- internals: `pipeline.md`, `ir-mapping.md`, `type-checker.md`

The getting-started path is docs-only and every `seq` fence in the
guides is compiled by `scripts/docs-fence-check.mjs`. Runnable examples
live in `examples/*.seq` (7 programs, incl. the `todos.seq` to-do
app); each is compiled and dag_json round-tripped by
`test/seq/examples_test.gleam`.

## Compile from the shell

```sh
gleam run -m seq_compiler/main -- <file.seq>
```

Prints the compiled EYG-IR as DAG-JSON. The standalone entry point
(`src/seq_compiler/main.gleam`, FFI in `seq_compiler_ffi.erl`) does not
touch `gleam_cli`; `scripts/seq-cli-check.sh` exercises it.

Commands: `compile` (default), `check`, `parse`, `elaborate`, plus
`run`/`eval`, which evaluate the IR with `eyg_interpreter` and print
the value. `run`/`eval` need the JavaScript build
(`src/seq_compiler/js_main.gleam`): `--runtime <node|bun|quickjs>`
picks the engine (default: the invoking one; launchers prefer bun,
then node, then quickjs), and stdin/`-c` input runs sandboxed in
QuickJS via `sandbox/runner.mjs` unless `--trusted` opts into direct
execution. The sandbox exposes only a `seq.source()` host capability —
no filesystem, network, or environment. See
`docs/learn/getting_started_with_seq.md` section 7.

## Build and test

```sh
gleam format --check src test
gleam build --warnings-as-errors
gleam test
```

The `seq lsp` stdio shells (`src/seq_compiler/lsp_main.gleam`,
`src/seq_compiler/js_lsp_main.gleam`) are not reachable from the
in-process tests, so they have their own end-to-end checks alongside
the gleam gates:

```sh
scripts/check.sh        # both shells
scripts/check-lsp.sh     # BEAM shell only
scripts/check-lsp-js.sh # JavaScript shell only
```

`gate.sh` runs `scripts/check.sh` automatically after this package's
gleam loops. Each check builds its target, then drives the real
server over Content-Length framed stdio (`scripts/lsp_e2e.mjs`):
initialize, open every `examples/*.seq` corpus file with zero
diagnostics, select and wrap a node, feed the server's own
re-rendered text back as a full-sync didChange, check inlay hints
and a `-32602` refusal, and shut down cleanly.
