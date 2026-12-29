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
(or accepts). Guides live in `docs/` (`learn/syntax.md`,
`learn/getting_started_with_seq.md`, `learn/next_real_world.md`,
`use/effects.md`, `internals/pipeline.md`, `internals/ir-mapping.md`);
the getting-started path is docs-only and every `seq` fence in the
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

## Build and test

```sh
gleam format --check src test
gleam build --warnings-as-errors
gleam test
```
