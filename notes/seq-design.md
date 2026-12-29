---
name: seq-design
description: Design decisions, gaps and pitfalls for the seq compiler - sequent-calculus surface language compiling to EYG-IR
date: 2026-12-28
---

# seq design

`seq` is a third sibling language in `languages/`, alongside `eyg` and
`gmo`, compiling through a traditional staged pipeline:

```
source ─▶ lex/parse ─▶ macro expansion ─▶ type check ─▶ elaborate ─▶ lower ─▶ EYG-IR
         seq/parser    seq/check          seq/check      seq/elaborate  seq/lower
```

Driver: `seq/pipeline.compile`. Each stage consumes only the previous
stage's output, so stages are tested, snapshotted and mutated
independently. The pipeline lowers `check_program`'s *returned*
(macro-expanded) main expression, not the original text - a bug caught
by the macro-hygiene test.

## Feature fit, effort, and ordering

1. **Data and records** - native. Data becomes IR tags and `case`;
   records become empty/extend/select. Cheapest, do first: everything
   else builds on these.
2. **Codata** - native but with a catch. A codata value is a record of
   functions. Zero-argument methods receive a dummy `Unit` parameter
   during elaboration so they stay lazy (call-by-name); without the
   dummy, EYG-IR's strict application would evaluate the method before
   the call.
3. **Generics** - standard but extra work, and only a shorthand:
   `TVar` unifies with anything (no inference, no substitution
   threading). This matches the Fun-language precedent. Real
   instantiation is deferred.
4. **Effects** - good, with a catch. Effects are capability objects
   (codata values) passed explicitly; `with cap: T = handler do body`
   desugars to a plain `let`, so capabilities cannot escape their scope
   and no new EYG effect is needed. Never-resume = ignore the
   continuation; resume-as-last-step = tail call. Multi-shot resume
   needs delimited continuations and is out of v1.
5. **Macros** - independent, expanded before translation. Hygiene is
   done by alpha-renaming binders *and* their references at expansion;
   renaming binders only is a capture bug (caught by test).

Linearity (use-once `linear let`) is checked in `seq/check` alongside
types; dependent types are deliberately excluded from v1.

## Pitfalls avoided / accepted

- **Stage leakage.** Macro expansion happens in `check`, before
  elaboration, so later stages never see macro syntax. Elaboration
  only sees checked terms.
- **Codata strictness.** EYG-IR application is strict; lazy methods
  need the dummy-argument trick (above). Accepted cost: one extra
  ignored argument per zero-arg method.
- **Capability escape.** Desugaring `with` to `let` makes the handler
  an ordinary lexical binding; there is no handler stack to escape
  through. Accepted cost: handlers are first-class values, so a
  capability can be stored in a record - by design, not by accident.
- **Generics as wildcard.** Unification treats `TVar` as "any type", so
  a generic function can be applied at mismatched types. Accepted for
  v1 as a shorthand; flagged here so it is not mistaken for
  parametricity.
- **Linearity is syntactic.** Use-once is counted on the elaborated
  term, not proven by a resource type system. Accepted; the check is
  conservative and easy to test.

## Parity with GMO (done 2026-12-29)

- Docs: `languages/seq/packages/seq_compiler/docs/` (learn/use/internals),
  including a docs-only getting-started path:
  `learn/getting_started_with_seq.md` followed by
  `learn/next_real_world.md`. Every `seq` fence in the guides is
  compiled by `scripts/docs-fence-check.mjs` — machine-checked, not
  review-caught.
- Examples: `examples/*.seq` (7 programs, incl. `todos.seq`), compiled
  and dag_json round-tripped by `test/seq/examples_test.gleam`, plus a
  structural IR test for the to-do app.
- Shell entry point: `gleam run -m seq_compiler/main -- <file.seq>`
  from the package directory prints the compiled EYG-IR as
  DAG-JSON (FFI in `seq_compiler_ffi.erl`; this OTP runtime lacks
  `os:getargv`, so it uses `init:get_plain_arguments`). No `eyg seq`
  subcommand and no changes to `gleam_cli`.
- QA: golden error tests (`test/seq/golden_test.gleam`), linearity
  mutation proof (`scripts/mutation-check-seq.mjs`), CLI check
  (`scripts/seq-cli-check.sh`), gate support
  (`bin/agent/gate.sh seq_compiler`).
- UAT: `uat/seq/` (parity persona) and `uat/seq/getting-started-uat/`
  (docs-only persona that compiles the getting-started program and
  `examples/todos.seq` through the shell entry point).

Remaining gap, honestly recorded in `uat/seq/report.md`: no `eyg seq`
CLI subcommand (the standalone entry point above is the shell route).
Evaluation shipped 2026-12-29 as the JavaScript build driving
`eyg_interpreter` (see the `run`/`eval` section below).

## CLI surface (done 2026-12-29)

The standalone entry point grew a command surface mirroring the
`eyg` CLI's usable subset: `compile` (default), `check`, `parse`,
`elaborate` stage dumps, `-c <code>`, stdin `-`, `--format text|json`,
`--out`, multiple files, `--help`, `--version`, exit codes 0/1/2.
Diagnostics render source excerpts (parse errors carry byte spans);
rendering lives in `seq/diagnostics.gleam` with golden tests.

**`run`/`eval` shipped 2026-12-29** via a JS-target build of
`seq_compiler` (`src/seq_compiler/js_main.gleam` + `ffi.mjs`, shared
surface in `src/seq_compiler/cli.gleam`, BEAM keeps
`cli.defer_evaluation`). The JS host drives `eyg_interpreter`
(`expression.execute` + `simple_debug.inspect`) and prints the value.
No new IR nodes: self-referential `let` is lowered through a
strict-evaluation Z combinator (see `src/seq/lower.gleam`); recursive
`let` still requires an annotation.

- **Runtimes**: `--runtime <node|bun|quickjs>`. The JS host re-execs
  under the named engine (PATH lookup, exit-2 usage error when
  absent); without `--runtime`, the invoking engine runs it. The
  launcher `bin/seq.mjs` implements the PATH-order default: first of
  bun, node, quickjs found on PATH wins. The quickjs tier runs the
  artifact directly under `qjs --std` on a transformed build tree
  (`bin/build-quickjs.mjs`: node:* imports rewritten to stubs, shared
  `sandbox/quickjs-polyfills.js` prepended; FFI uses `scriptArgs`,
  `std.open(...).readAsString()`, `std.fdopen(0, ...)`). Direct
  QuickJS is itself a sandboxed engine, so stdin/`-c` runs directly
  there; `--runtime quickjs` under node/bun still goes through
  `sandbox/runner.mjs`. `scripts/seq-cli-check.sh` asserts the order
  with recording fake engines and, when `SEQ_QJS` or a `qjs` binary
  is available, runs the artifact end-to-end under real QuickJS.
- **Two execution modes**: trusted direct execution, and sandboxed
  by default. Files run directly; stdin/`-c` input is sandboxed
  (QuickJS via `vercel-labs/run` in `sandbox/runner.mjs`) unless
  `--trusted` opts in. The guest compiles+evaluates inside the
  sandbox through a `seq.source()` host function and an allowlist
  moduleLoader of build-tree `.mjs` files; no ambient FS/network/env.
  Per-run caps: 30 s wall / 10 s CPU / 64 MiB / 16 MiB stack.
  `--probe` asserts process/fetch/require/Bun/timers are invisible.
  Gotchas: Gleam JS `Result` payload is at index `[0]`; QuickJS lacks
  `TextEncoder`/`TextDecoder` (host prepends pure-JS codecs); the
  lexer uses bounded native slices (rest-of-file copies were O(n²)).
- Checks: `scripts/seq-cli-check.sh` builds the JS artifact, asserts
  both re-exec directions, missing-runtime, sandbox isolation, and
  every example running in both modes.
