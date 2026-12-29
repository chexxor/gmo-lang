---
name: From text to a running program
description: The stages a program passes through as implemented in the gmo peer's tree (languages/gmo/packages/), which package owns each stage, and where to look when one stage behaves surprisingly. Upstream EYG runs the same shape minus the opt-in stages (macro expansion, --classes, --policy), called out wherever they appear.
languages: EYG, GMO
---

# From text to a running program

**Why this document exists.** EYG is not one compiler; it is a chain of packages, and the thing
you type is only an adapter for the real program. When a program fails, the question is *which
stage failed* — the lexer, the elaboration pass, the type checker, the interpreter, the host
effect layer, or the hub that resolves a reference. This document names each stage and the file
that implements it, so an end user can read an error correctly and a maintainer can open the
right package before changing anything.

For the representation itself, read [`guides/internals/ir.md`](/guides/the-eyg-intermediate-representation) first. This document is about what
happens to it.

**Which compiler this describes.** The stages below are the gmo peer's implementation. Upstream EYG is a pinned, byte-identical copy of `origin/main` in `languages/eyg/packages/` — the same pipeline shape, minus macro expansion, `--classes` and `--policy`, which are marked as GMO stages wherever they appear. If you are unsure which binary you are running, read [The two binaries](#the-two-binaries) first.

---

## The short version

```
argv ─▶ read source ─▶ parse ─▶ (optional elaboration) ─▶ (optional type check) ─▶ run | compile
                         │
                         └── IR JSON is parsed *before* text: an IR document is a program
```

1. **There is no syntax to compile.** The parser is one of several *adapters* into the IR. A
   `.eyg.json` IR document is accepted by the same entry point as text.
2. **The pipeline is one function per stage**, all of them reachable from `languages/gmo/packages/`.
3. **Type checking is not part of running.** `eyg run` and `eyg eval` never type-check; `eyg check`
   does. A program with a type error can still run, and the builtins catch at runtime what
   inference would have caught statically.
4. **Effects are not calls.** `perform` produces a break out of the evaluator, and the CLI's host
   layer decides what to do with it. That is the seam between "the language" and "the machine".

---

## The pipeline end to end

```mermaid
flowchart TD
    A["argv: eyg run file.eyg -c ... --classes table.json"] --> B["args.parse<br/>cli/args.gleam"]
    B --> C["config.load + with_classes<br/>cli/internal/config.gleam"]
    C --> D["read_input: file, inline or stdin<br/>loam/source.gleam"]
    D --> E["parse_with<br/>touch_grass/source.gleam"]
    E --> F{"is the text valid dag-json?"}
    F -->|yes| G["Node(Location)<br/>IR is already the program"]
    F -->|no| H["lex -> tokens -> expression<br/>gleam_parser"]
    H --> G
    G --> M["macro expansion, always on in gmo<br/>cli/internal/macro_expand.gleam"]
    M --> I{"--classes table given?"}
    I -->|no| J["program: Node(Location)"]
    I -->|yes| K["decode table + elaborate pass<br/>analysis/class_/elaborate.gleam"]
    K -->|rewritten| J
    K -->|unsolvable hole| X["error: / hint: ... exit 1<br/>nothing is run"]
    J --> L{"command"}
    L -->|parse| M["print IR JSON"]
    L -->|elaborate| N["print selections + IR JSON"]
    L -->|check| O["type inference<br/>analysis/inference/levels_j/contextual.gleam"]
    L -->|eval| P["expression.execute - pure<br/>gleam_interpreter"]
    L -->|run, script, shell| Q["block.execute - effects<br/>loam/execute.gleam"]
    L -->|compile| R["compiler.to_js<br/>gleam_compiler"]
```

Every arrow is a function you can find in the repository; the file names in the labels are the
ones to open. The diagram is the gmo peer's pipeline (`gmo_cli` dispatching through `cli/internal/opt_in.gleam`); upstream `eyg` walks the same stages minus the macro-expansion node and the `--classes` branch — see [The two binaries](#the-two-binaries).

---

## Stage by stage

### 1. Arguments and config

The gmo peer's entry point is `languages/gmo/packages/gleam_cli/src/gmo_cli.gleam`: it parses argv, loads the
config, and dispatches to one module per subcommand. Each subcommand lives in
`languages/gmo/packages/gleam_cli/src/eyg/cli/<command>.gleam`. Upstream's entry point is the same-shaped
`eyg_cli.gleam`, but it exists only in the eyg peer's tree at
`languages/eyg/packages/gleam_cli` (see [The two binaries](#the-two-binaries)) — the gmo
peer's tree carries no copy.

The gmo peer's CLI carries four dialect switches, all pulled out of the argument list before the
command is read and stamped onto the config
(`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/config.gleam`): `--classes <table>` and
`--policy <module>`. Macro expansion is always on in gmo — no switch. Upstream has none of them;
its `args.gleam` reads the subcommand directly.

| subcommand | what it does | source |
| --- | --- | --- |
| `eyg parse` | text (or IR) → IR JSON, printed | `cli/parse.gleam` |
| `eyg elaborate` | run the class-dictionary pass and print every rewrite | `cli/elaborate.gleam` |
| `eyg check` | type inference only, prints the inferred type | `cli/check.gleam` |
| `eyg eval` | evaluate a **pure** expression and print the value | `cli/eval.gleam` |
| `eyg run` | evaluate an expression, running its effects | `cli/run.gleam` |
| `eyg script` | run a module exposing `script: (List(String)) -> Int`; the Int is the exit code | `cli/script.gleam` |
| `eyg compile` | IR → JavaScript text | `cli/compile.gleam` |
| `eyg shell` | REPL: keeps the scope between lines | `cli/shell.gleam` |
| `eyg share` | bundle local imports into content references | `cli/share.gleam` |
| `eyg fetch` | fetch a CID from the configured origin | `cli/fetch.gleam` |
| `eyg publish` | upload a module to the hub | `cli/publish.gleam` |
| `eyg overlay` | run a program under the overlay policy gate | `cli/overlay.gleam` |

### 2. Reading the source

`touch_grass/source.gleam` defines `Input = File | Code | Stdin`, normalizes a file input against
the working directory (`normalize_input`), and strips a `#!` shebang (`strip_shebang`) so a script can
be executable. `loam/source.gleam` adds the local reads on top: `read_input` turns an `Input` into
file text or stdin, and `resolve_filepath` resolves a source-relative path.

The origin is remembered, because it is what error messages are rendered against later. The
shipped type (`touch_grass/source.gleam:31-36`) has four variants, and the doc comment above it is
what each one means:

| origin | meaning |
| --- | --- |
| `Host(path)` | input provided as a path or a relative reference; relative imports resolve against its directory |
| `Inline` | code provided as input, either on stdin or as a code argument (`-c`) |
| `Content(cid)` / `Release(package, version, cid)` | a module pulled from the hub on demand — no text, so no code span |

The shipped type has no `Disk`, `Pipe` or `Repl` variant: stdin and `-c` are both `Inline`, and
there is no distinct shell/REPL origin in the type. `Input = File | Code | Stdin` above is the
shape before an origin is assigned.

### 3. Parsing: two parsers, one of which is not a parser

`touch_grass/source.gleam`'s `parse_with/3` is the whole of "how text becomes IR":

```
strip_shebang
   |
   +--> json.parse(code, dag_json.decoder(...))   # an IR document is a program
   |
   +--> parser.all_from_string_with(code, blocks) # lexer -> tokens -> expression
```

- Lexer: `languages/gmo/packages/gleam_parser/src/eyg/parser/lexer.gleam`
- Tokens, whitespace and comments dropped: `.../parser/token.gleam`
- Expression grammar: `.../parser/parser.gleam`
- Every node is annotated with `source.Location(origin, Text(code, span))`, so later stages can
  print a caret under the failing expression. A hand-written IR document carries
  `Location(origin, Json)` and therefore no span.

The output of both parsers is the same type, `ir.Node(source.Location)`. That single line is the
reason "EYG has no syntax" is true in code, not just in the manifesto.

### 4. The opt-in dialect, and the elaboration pass

`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam` is the *only* place the switch is read, so
every command that runs the pass runs the same code:

- `blocks = config.opt_in.classes != None` — the lexer accepts `"""` string blocks only then.
- If a table is given, `elaborate.elaborate` rewrites every unbound identifier whose label names a
  declared class into the dictionary chosen for the type at that use site.
- If any class hole cannot be filled, the pass emits `error:`/`hint:` pairs and the command exits 1
  **before** anything is run. A half-rewritten program is not a program.

```mermaid
flowchart LR
    A["--classes table.json"] --> B{"table present?"}
    B -->|no| C["plain dialect: triple quotes are three empty strings, a class name is an ordinary variable"]
    B -->|yes| D["lex with blocks on"] --> E["infer, pin the type at each class hole"] --> F["rewrite the hole to the chosen dictionary"]
    F --> G["the rewritten IR is what run/check/compile see"]
```

See [`guides/internals/class_dictionaries.md`](/guides/class-dictionaries) for the semantics and
[`notes/metatheory-class-dictionaries.md`](https://github.com/CrowdHailer/eyg-lang/blob/main/notes/metatheory-class-dictionaries.md) for the
normative rules.

### 5. Type inference (optional)

Inference lives in `languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam`
and works directly on the IR. It is contextual and level-based, and it returns a `Step` that may
ask for a reference:

```
infer.check(context, program)
   └─ infer.Lookup(reference:, resume:)   # "I need the type of #bafyrei... / @standard / ./fs/index.eyg"
```

`cli/check.gleam` answers those lookups: fetch from the hub, read the file for a relative import,
recurse into the dependency with its own directory, guard against import cycles, and pass each
path through a **gate** — for `overlay` this is the policy check that decides whether a program may
read a given file.

The effect types come from the harness itself:

```gleam
infer.pure() |> infer.with_effects(interface.types(computer.effects()))
```

so a program's inferred type records *which effects it can perform* — that is what makes effect
capabilities visible to the type checker without the language having effect declarations.

### 6. Running: the interpreter and the host loop

`eyg eval` and `eyg run` both end up in `languages/gmo/packages/loam/src/loam/execute.gleam`:

| command | entry | effect handling | prints value | exit code |
| --- | --- | --- | --- | --- |
| `eval` | `execute.pure_loop(expression.execute(program, []))` | references resolve, effects do **not** | yes | 0, or 1 on error |
| `run` | `execute.block(program, [], state)` | effects run through the harness | no | 0, or 1 on error |
| `script` | `execute.block(<source>.script(argv), [], state)` | effects run | no | the `Int` the script returns |
| `shell` | `execute.block(<source>.shell(...), scope, state)` | effects run, scope persists | yes, per line | 0 |

The interpreter stops whenever it needs something the language cannot provide: an effect that no
handler installed, or a module it has not fetched yet. Those are not crashes — they are
resumable breaks, and the loop in `loam/execute.gleam` is what answers them:

```mermaid
sequenceDiagram
    participant I as Interpreter
    participant L as HostLoop
    participant H as Harness
    participant C as HubCache
    I->>L: Error(UnhandledEffect("StandardOut", value), env, k)
    L->>H: computer.cast("StandardOut", value)
    H->>H: computer.extrinsic(effect, origin)
    L->>I: block.resume(result_value, env, k)
    Note over I: evaluation continues exactly where it stopped
    I->>L: Error(UndefinedReference(#bafy...), env, k)
    L->>C: cache.fetch(cid) -> Fetch + Hash effects
    L->>I: block.resume(module_value, env, k)
```

The same `resume` mechanism is what makes a reference transparent to a program: `@standard` looks
like a value, and the runtime quietly fetches it.

Errors are turned into the trace you see on the terminal by `execute.render_error`, which walks the
continuation stack for `Trace` frames and marks the deepest frame whose origin is your code.

### 7. Compiling to JavaScript

`eyg compile` never runs the program. `languages/gmo/packages/gleam_compiler/src/eyg/compiler.gleam` is:

```mermaid
flowchart LR
    A["IR"] --> B["infer purity<br/>annotation: Bool"]
    B --> C["alpha - unique variable names"]
    C --> D["k - lift impure applications into lets"]
    D --> E["unnest - flatten nested lets"]
    E --> F["monadic - effectful lets become bind"]
    F --> G["js.render - JavaScript text"]
```

The purity annotation is inferred with the same analysis `check` uses: an expression whose effect
set unifies to `Empty` is pure, and pure code is emitted as plain JS. Only when the program
contains `Perform`, `Handle`, `fix`, `list_fold` or `binary_fold` does the compiler emit the
`bind`/`handle` trampoline and an `extrinsic` handler you supply as a string.

`eyg compile -c 'perform StandardOut("hi\n")'` prints that trampoline;
`eyg compile -c 'let x = 5 !int_add(x, 2)'` prints three lines.

#### The compile cache

The emitted JavaScript is cached under the platform cache directory,
`.../eyg/compile` (`languages/gmo/packages/loam/src/loam/compile_cache.gleam`). A later
compile of the same program emits the stored bytes without running codegen
again.

The cache key is an address of everything the emission depends on: the CID of
the resolved program's canonical tree (so the root, every inlined dependency
and every relative import are covered by content, and positions are not -
they do not reach the output), the compiler and backend versions, the target,
the resolved contract's CID, and a canonical digest of the foreign set. A
differing requirement set is a differing key; entries are never shared across
it.

An entry is a frame: the CID the bytes hash to, a newline, the bytes. Every
read recomputes that CID before the bytes are handed over, so corruption or
poisoning is a miss and wrong bytes are never emitted; the next compile
overwrites the entry. The capability check still runs on every compile, hit
or miss - the cache skips codegen, never policy.

The cache is safe to delete at any time: every entry is regenerable, and a
deleted cache costs one codegen per program, not correctness. It lives under
the *cache* directory, not the block store's data directory, because the store
may hold the only copy of a fetched block (`eyg add`) while a cache entry never
does.

#### Output options: `--module` and `--uncurried`

`eyg compile --module` and `--uncurried` arrive as `js.Options` through
`compiler.to_js_with_options` (`languages/gmo/packages/gleam_compiler/src/eyg/compiler/js.gleam`).
With neither set, `render_with` uses the ordinary `do_render` path; with
either set it switches to `render_program`, which first peels the top-level
`let` chain (`peel_lets`) so the final expression can be shaped.

- `--module` makes the tail `export default <final>` — an ES module whose
  default export is the program's result. A program needing the effect
  runtime is first wrapped by `assign_to` as `let program = …; run(program)`,
  so the export is the `run()` result.
- `--uncurried` rewrites a final record built by `Extend` onto `Empty`
  (`uncurried_record` / `uncurried_field`): a field resolving through
  top-level `let` aliases to a lambda chain of arity ≥ 2 becomes
  `(...args) => f(args[0])(args[1])…`. Record-valued `let` bindings are
  uncurried too, so the façade survives the `run(program)` wrap. Anything
  else — single-argument fields, non-record finals — renders as written.

Neither option is part of the cache key (`fetch_cached` and the store step
skip it when either is set), so a module-shaped request can never be served
default bytes from the cache.

### 8. Publishing: IR becomes an address

A published module is the dag-json encoding of its IR, wrapped in a CAR archive
(`languages/gmo/packages/gleam_ir/src/eyg/ir/car.gleam`), addressed by a CIDv1 (sha256, base32). Two
consequences for anyone editing the language:

- the node codes in `dag_json.gleam` are part of the public interface;
- a change to a constructor's *meaning* changes every program that references it.

`eyg share` rewrites `import "relative/path"` into content references so a program can travel
without the local filesystem. See [`guides/use/publishing_modules.md`](/guides/publishing-and-maintaining-modules).

---

## The two binaries: upstream EYG and GMO

Everything above is the pipeline as the gmo peer implements it — the shared stages, plus the gmo-only stages marked inline. Two binaries are built from it by
`bin/agent/build-both.sh`, but from different source roots — deliberately:

- `dist/eyg` is built from the eyg peer's tree at `languages/eyg/packages/`: a
  byte-for-byte copy of `origin/main`'s `packages/` path-dependency closure at the
  pinned commit (currently tag `gleam_cli-v0.3.2`), pinned in `languages/eyg/VENDORED` and
  proven identical by `bin/agent/check-language-eyg.sh`. The tree is kept pristine;
  no gmo code is involved at any step. The eyg peer's `args.gleam` has no `--classes` or
  `--policy` flags and no macro expansion, so the GMO stages below cannot run through
  it, and `parse` JSON for macro-free modules is exactly the eyg peer's. It is the
  untouched
  reference point for IR backwards-compat testing.
- `dist/gmo` is built from this worktree (`languages/gmo/packages/gleam_cli/src/gmo_cli.gleam`, the
  gmo peer's full dispatcher): the same pipeline with the stages below switched on by flags.

Their agreement on macro-free programs is checked by `bin/agent/check-equivalence.sh`
(behavioral corpus plus a byte-identical `parse` section), and macro interop by
`examples/macros/interop.sh`.

### The dialect architecture

A dialect is a dispatcher plus opt-in stages over this one pipeline; it is never a
fork of the pipeline itself. `languages/eyg/` is the pristine base (pinned,
byte-identical); `languages/gmo/` is the dialect surface. GMO is the first dialect
built on the base: `gmo_cli.gleam` dispatches through the gmo peer's `args.gleam` and
`opt_in.gleam`, which compose the stages below before the shared command modules run:
expansion always on, then `--classes` / `--policy` by switch. A future dialect
follows the same shape: a new entrypoint (`<dialect>_cli.gleam`) and its own opt-in
module, reusing `languages/gmo/packages/*/src/eyg/*` as-is; the eyg peer stays pristine
and untouched, and a new eyg base is a re-archive at a new pinned commit, never an
in-place edit. The gmo peer's own packages are path dependencies of `gmo_cli.gleam`, so a dialect's
stages live only in modules reachable from its entrypoint — the same property that
keeps `dist/eyg` macro-free by construction.

### Macro expansion (always on in gmo)

Expansion is unconditional in the gmo binary — no flag reads it. The
phase is `with_macros` in
`cli/internal/opt_in.gleam`, composed as
`with_macros(tree) -> with_classes(tree) -> command`: expansion runs
*upstream* of the class-dictionary pass, so a macro-introduced binding is an
ordinary binding by the time the class pass sees the tree.

1. **Collect.** `eyg/analysis/macro_/expand.gleam` collects the top-level
   `{transformer: ..., effects: [...]}` records (and the helpers written
   above them) before rewriting any call.
2. **Expand.** `cli/internal/macro_expand.gleam` rewrites each call to a
   collected transformer: the argument trees are encoded as syntax-as-data,
   the transformer lambda is evaluated on them, and the returned `Ok(...)`
   encoding is decoded back into a tree. There is no hard-coded rewrite per
   macro; a transformer is ordinary code.
3. **Fail closed.** A call that cannot be expanded, or a transformer whose
   definition is malformed, prints `error:`/`hint:` and the command exits 1
   without running anything — a half-expanded program is not a program.

Well-formed transformer definitions are *stripped* from the expanded
tree (they are never runnable code). The shipped result is always
plain IR: `eyg bundle` (the `eyg/pkg/1` form) carries the unexpanded tree,
and a packaged block consumed by CID evaluates as plain IR, because
expansion runs on the home module's spine — see `examples/macros/interop.sh`.
Upstream `eyg` never expands: a transformer definition there is an
ordinary record value.

### Classes elaboration (`--classes`)

The `--classes <table>` pass described in stage 4 is the GMO fork's
class-dictionary elaboration (`eyg/analysis/class_/elaborate.gleam`): holes
are inferred, pinned to a type, and rewritten to the dictionary the table
selects for that use site. Upstream has no such pass and no `--classes` flag at all;
`dist/gmo` enables it when the flag is given, including for `elaborate`,
`bundle --classes` (elaborate before hashing, so the bundle carries the
resolved selection) and `parse`/`check`/`compile`.

---

## A worked example

```eyg
let x = 5
x
```

**parse** — `eyg parse -c 'let x = 5 x'` prints:

```json
{"0":"l","l":"x","t":{"0":"v","l":"x"},"v":{"0":"i","v":5}}
```

**parse again, from IR** — feeding that JSON back to `eyg parse` prints the same JSON. The text
parser is never reached, because the JSON decoder succeeded first.

**evaluate** — `eyg eval -c 'let x = 5 x'` prints `5`.

**check** — `eyg check -c 'let x = 5 x'` prints `Integer`.

**run** — `eyg run -c 'let x = 5 perform StandardOut(!int_to_string(x))'` writes `5` and exits 0.

The three things this shows: the IR is the program, the type checker is a separate pass, and
`perform` is a node in the tree rather than a call.

---

## Where to look when something is wrong

| symptom | first place to look |
| --- | --- |
| `error: unexpected ...` from the parser | `languages/gmo/packages/gleam_parser/src/eyg/parser/parser.gleam` (and `lexer.gleam` for tokens) |
| a `"""` block is rejected | the `--classes` flag: `cli/internal/opt_in.gleam` |
| class hole cannot be filled | `languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam` |
| type error, but the program ran anyway | inference is only run by `check` and by the elaboration pass |
| `error: unhandled effect Foo(...)` | no handler was installed, and the runtime's harness does not define `Foo` |
| `error: failed to load module #...` | `loam/execute.gleam` and `languages/gmo/packages/gleam_hub/src/eyg/hub/cache.gleam` |
| an integer silently breaks the run | `break.Unrepresentable` — integers must be exactly representable on the target |
| the JS output looks wrong | `languages/gmo/packages/gleam_compiler/src/eyg/compiler/ir.gleam` first, then `js.gleam` |

---

## Conformance: what "correct" means here

The behaviour of the language is fixed by suites, not by prose:

| suite | cases | what it fixes |
| --- | --- | --- |
| [`spec/ir_suite.json`](https://github.com/CrowdHailer/eyg-lang/blob/main/spec/ir_suite.json) | one per constructor | the dag-json encoding and the CID of each node |
| [`spec/evaluation/core_suite.json`](https://github.com/CrowdHailer/eyg-lang/blob/main/spec/evaluation/core_suite.json) | 27 | evaluation of the core constructors |
| [`spec/evaluation/builtins_suite.json`](https://github.com/CrowdHailer/eyg-lang/blob/main/spec/evaluation/builtins_suite.json) | 70 | every builtin, including edge cases |
| [`spec/evaluation/effects_suite.json`](https://github.com/CrowdHailer/eyg-lang/blob/main/spec/evaluation/effects_suite.json) | 10 | `perform` and `handle` semantics |

A change that passes these suites is a compatible change. `eyg script entry.eyg` from the
repository root runs every suite in `eyg_packages/`.

One stale spot to be aware of: `spec/README.md` still lists a `hs` "shallow" node. Neither
`tree.gleam` nor `dag_json.gleam` produces it, and the interpreter's shallow handler is commented
out (`languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/state.gleam:277-280`). The code is right; the spec text is a leftover.

---

## Related documents

- [`guides/internals/ir.md`](/guides/the-eyg-intermediate-representation) — the representation itself, and why it is the interface.
- [`guides/internals/ir_interpreter.md`](/guides/how-the-eyg-ir-interpreter-runs-a-program) — how the reference interpreter runs the IR.
- [`guides/build/ir_backends.md`](/guides/writing-a-backend-for-the-eyg-ir) — the contract a second runtime or compiler must keep.
- [`guides/learn/syntax.md`](/guides/eyg-syntax-guide) — the surface syntax the adapter accepts.
- [`guides/use/cli_effects_reference.md`](/guides/cli-effects-reference) — the effects the CLI can run.
