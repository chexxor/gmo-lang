# Integrator decision log

## I1 — host answer surface (externs) — RESOLVED / FIRST-TRY
First doc: guides/build/extern.md ("From the command line", `eyg run --answer <name>=<source>`).
- Both answers: exit 0, `[sent] Receipt for ada@example.com | AUTH-2500` (matches guide).
- No answers: exit 1, first line `error: tried to run a todo` (matches guide; location :8 in fixture vs :1 in guide's shorter example).
- One answer: exit 1, first line `link error: undefined symbol: send_receipt` (matches guide).
Doc verdicts: none (all three behaviours matched). No dead ends.

## I2 — compile to a target — RESOLVED / FIRST-TRY
First doc: guides/build/ffi_overview.md (compile refusal example + `eyg compile -c` examples; CLI `--help` confirmed `compile <file>` emits JS).
- Pure program (dollars_to_cents = *100, final `dollars_to_cents(1350)`) compiled exit 0; `compile` writes JS to stdout (no --out flag), redirected to work/pure.mjs. `bun pure.mjs` exit 0, no output (no output surface, as brief expected).
- `compile -c 'perform StandardOut("x")'`: exit 1, first line `error: StandardOut is not an effect this runtime compiles`, hint names compiled surface `Alert, Log` — exactly as ffi_overview states. Doc verdicts: none.

## I3 — split probe (documentation trace) — RESOLVED / AFTER-DEAD-END
Recommendation: **EXPERIMENTER-SPLIT**.

### Reader E — Experimenter (embed in Gleam)
Path in order: `guides/build/embedding_in_gleam.md` — Getting started (`gleam add eyg_analysis eyg_interpreter eyg_parser touch_grass`) → A pure program (`parser.all_from_string`, `eyg/interpreter/expression` as `r`, `execute`/`loop`) → My first effect (`UnhandledEffect("Log")`, cast, `resume`) → collecting messages → Adding more effects (`touch_grass/fetch`) → Typing effects (`eyg/analysis` inference) → Externs and linking summary → `guides/build/extern.md` (`link.plan` Gleam snippet).
Wall: (1) the first step is a hex-registry fetch — uncheckable offline/dead origin, per brief this is a trace not a build; (2) the externs step uses `loam/link` and `touch_grass/source`, `link.plan(checkout_source, source.Inline, answers)` — `loam` is in neither page's install list, and `origin`/`Inline`/`checkout_source` are never defined. The embedding page says "The full account ... is in [Externs and link]" and extern.md delegates evaluation back: "the host evaluates it ... as the embedding guide describes" — a circular delegation, no self-contained linked host program.
Doc verdicts: embedding_in_gleam.md DOC-MISSING (loam never added); DOC-WRONG ("This is all the code required" — untyped snippets; Fetch runner uses `try`/`promise`/`result` without imports). extern.md DOC-MISSING (link.plan args undefined).

### Reader I — Integrator (write a backend)
Path in order: `guides/build/ir_backends.md` — 10 contract rules, plug-in diagram, staged design, spikes (Perform/Handle/Reference refused), what may change → `guides/build/implementing.md` — conformance bar (4 suites), steps get-IR/evaluate/declare-effects/run-suites/diagnostics, "Embedding instead of implementing" bridge.
Wall: the opening of ir_backends.md sends the reader out of the tier: node shape "is fixed by `languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam` and tested by `spec/`", and the language "does not have a syntax ([guides/internals/ir.md])". implementing.md "assumes the IR semantics reference is open next to you" (`/guides/ir-semantics-reference`) — no such page exists in guides/build/ (only 6 pages: embedding_in_erlang, embedding_in_gleam, extern, ffi_overview, implementing, ir_backends). Steps further point at source (`languages/gmo/packages/`, `languages/gmo/packages/loam/src/loam/platform/computer.gleam`) and `spec/*.json`. The build tier states WHAT a backend must satisfy, not the node definitions needed to write one — exactly the internals/ wall the brief predicted.
Dead end recorded: believing ir_backends.md's opening defined the IR.

### Shared pages
`implementing.md` (explicit embedding-vs-implementing bridge), `extern.md` (host linking + CLI --answer), `ffi_overview.md` (compile boundary Alert/Log, StandardOut refused — both readers' run-vs-compile choice).

### Evidence for split
Different first pages, different install/run steps (hex `gleam add` + host loop vs IR suites), different verification (host program vs spec JSON suites), divergent walls (registry/loam API vs internals/ir.md + spec + source), and only 3 bridge pages shared. One unified surface forces each reader through the other's altitude. => EXPERIMENTER-SPLIT.
