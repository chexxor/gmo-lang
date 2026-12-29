# Decision log — Integrator persona run

Environment: `$CLI=/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr`, `HOME=/tmp/eyg-uat-integ-20261219-074844/home`, every command with `EYG_ORIGIN=http://127.0.0.1:1`. Exit codes captured without pipes.

## I1 — the host answer surface (externs)

- Verdict: **RESOLVED**. Axis: **FIRST-TRY** — first page consulted, `guides/build/extern.md`, contained the CLI surface (`eyg run --answer <name>=<source>`, repeats per extern), both production answers, expected output, and both refusal wordings.
- Doc verdicts: `guides/build/extern.md` — no DOC-WRONG / DOC-MISSING / NOT-FOUND. Minor: guide's unfilled example shows `→ in checkout.eyg:1`; actual fixture (with header comments) reported `:8`. Wording and exit behaviour matched.
- Both answers (exit 0):
  ```
  $ $CLI run --answer 'charge=(amount) -> { !string_append("AUTH-", !int_to_string(amount)) }' --answer 'send_receipt=(text) -> { !string_append("[sent] ", text) }' checkout.eyg
  [sent] Receipt for ada@example.com | AUTH-2500
  ```
  Matches guide's "Linking `checkout.eyg` with them prints: [sent] Receipt for ada@example.com | AUTH-2500".
- No answers (exit 1, first line `error: tried to run a todo`) — matches guide "Unfilled modules fail loudly" (`error: tried to run a todo`, hint `replace the todo with an expression before running the program`).
- One answer only, `charge` (exit 1, first line `link error: undefined symbol: send_receipt`) — matches guide's Coverage rule verbatim.
- Dead ends: none.

## I2 — compile to a target

- Verdict: **RESOLVED**. Axis: **FIRST-TRY** — first page consulted, `guides/build/ffi_overview.md`, stated the compile refusal (`error: StandardOut is not an effect this runtime compiles`, hint `compiled code has no host: the effects it can perform are Alert, Log`) and the `{Alert, Log}` handler map. `guides/use/cli.md` confirmed compile emits generated JavaScript on stdout (no output-file flag exists in `compile --help`/`help`; artifact = redirected stdout).
- Doc verdicts: `guides/build/ffi_overview.md` — OK. `guides/use/cli.md` — OK.
- Pure program (exit 0, artifact `/tmp/eyg-uat-integ-20261219-074844/work/pure.js`):
  ```eyg
  let dollars_to_cents = (dollars) -> { !int_multiply(dollars, 100) }
  dollars_to_cents(1350)
  ```
  Emitted guarded `int_multiply` JS. `bun pure.js` exit 0 (no output surface, exit code is the observable).
- Printing program `perform StandardOut("x")` (exit 1, first line `error: StandardOut is not an effect this runtime compiles`, stdout empty) — matches documented boundary exactly.
- Dead ends: none.

## I3 — the split probe (documentation trace, no builds)

- Verdict: **RESOLVED** (trace recorded). Axis: **AFTER-DEAD-END** — both readers hit dead ends before any complete path emerged.

### Reader E — Experimenter (embed in Gleam)

Path in order:
1. `guides/build/embedding_in_gleam.md` — install: `gleam add eyg_analysis eyg_interpreter eyg_parser touch_grass`.
2. Same page — pure program: `parser.all_from_string` + `eyg/interpreter/expression` `execute`/`loop` returning `Ok(value)` / `Error(#(reason, _meta, env, k))`.
3. Same page — first effect: `perform Log("Hello, world!")`, handled via `break.UnhandledEffect("Log", lift)`, `cast.as_string`, `io.println`, `resume(v.unit(), env, k)`.
4. Same page — more effects via `touch_grass/fetch` (`fetch.decode`/`fetch.encode`), then typing effects via `eyg/analysis/inference/levels_j/contextual` (`infer.pure() |> infer.with_effect(...)`).
5. Same page — "Externs and linking" delegates to `guides/build/extern.md`, whose Gleam example uses `loam/link` and `touch_grass/source`: `link.plan(checkout_source, source.Inline, answers)`.

Wall (quote): embedding guide's install list omits `loam` entirely, yet extern.md's example imports `loam/link`. And: "The host evaluates it in its own loop - effects and all - as the embedding guide describes" — no build-tier page shows that loop for a filled module; `source.Inline` is never defined. A library developer would have to fetch hex packages beyond the documented list and guess the `loam/link` API / filled-IR evaluation from source or internals. (Hex fetch not attempted, per operator constraints.)

### Reader I — Integrator (write a backend)

Path in order:
1. `guides/build/ir_backends.md` — backend definition, existing backends (CEK interpreter, JS transpiler), 10-point contract, three non-translating constructors (Perform/Handle, Reference, value model).
2. Same page immediately sends reader to `guides/internals/ir.md` (forbidden tier for this run) and to `languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam` / `spec/` for node shape.
3. `guides/build/implementing.md` — conformance bar: four suites (`spec/ir_suite.json`, `spec/evaluation/{core,effects,builtins}_suite.json`), steps 1–5; assumes "the IR semantics reference is open next to you".
4. `guides/build/ffi_overview.md` — compile boundary `{Alert, Log}` / StandardOut refusal (useful, but about the shipped JS backend, not a new one).

Wall (quote): "the language does not have a syntax (`guides/internals/ir.md`), so a backend never parses: it reads a DAG of nodes whose shape is fixed by `languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam`". The build tier states the contract but the IR definition itself sits behind the internals wall; the suites that define conformance sit in `spec/`, outside the tier. A toolchain developer cannot write a backend from build-tier pages alone.

### Recommendation: EXPERIMENTER-SPLIT

Evidence: divergent altitudes (Gleam host API vs. IR/CID/conformance), divergent walls (unlisted `loam` dependency and undefined filled-IR loop vs. internals/ir.md node taxonomy), and shared pages (`extern.md`, `ffi_overview.md`, `use/cli.md`) that are conceptual bridges only — neither reader's workflow runs through the other's pages. One unified surface would have to either leak internals into the build tier or strand one reader; split surfaces let the Experimenter get a runnable install + loop and the Integrator get a self-contained IR definition.
