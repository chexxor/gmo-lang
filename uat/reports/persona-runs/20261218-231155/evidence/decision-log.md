# Integrator persona — decision log

Run: `/tmp/eyg-uat-integ-20261218-231155`. CLI: `/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr` (branch feat/package-manager). All CLI calls with `EYG_ORIGIN=http://127.0.0.1:1`, HOME=/tmp/eyg-uat-integ-20261218-231155/home.

## I1 — the host answer surface (externs)
(in progress)

## I2 — compile to a target
(pending)

## I3 — the split probe
(pending)

### I1 attempt log
- **Attempt 1 (answers for both externs) — PASS.** Command:
  `$CLI run --answer 'charge=(amount) -> { !string_append("AUTH-", !int_to_string(amount)) }' --answer 'send_receipt=(text) -> { !string_append("[sent] ", text) }' /home/chexxor/Git/eyg-pkg-mgr/uat/harness/fixtures/checkout_extern.eyg`
  (HOME=/tmp/eyg-uat-integ-20261218-231155/home, EYG_ORIGIN=http://127.0.0.1:1).
  Output line: `[sent] Receipt for ada@example.com | AUTH-2500`. Exit 0.
  Guide claim matched: extern.md "From the command line" pins exactly this output for these production answers. FIRST-TRY so far — extern.md was the first page and contained the CLI surface (`eyg run --answer <name>=<source>`, repeat per extern).
- **Attempt 2 (no answers) — PASS.** Command: `$CLI run <fixture>` (env as above).
  First line: `error: tried to run a todo`. Exit 1. Full output: hint line, then
  `→ in .../checkout_extern.eyg:8` with the caret under `charge`.
  Guide claim matched: extern.md "Unfilled modules fail loudly" pins this exact
  wording (`error: tried to run a todo` + hint + caret on the extern). Position
  is line 8 not 1 only because the fixture carries a comment header the guide's
  bare example lacks; the guide's own example shows the extern at line 1.
- **Attempt 3 (one answer, `charge` only) — PASS.** Command:
  `$CLI run --answer 'charge=...' <fixture>` (env as above).
  First line: `link error: undefined symbol: send_receipt`. Exit 1.
  Guide claim matched verbatim: extern.md "Linking: coverage" pins
  `link error: undefined symbol: send_receipt`, and "From the command line"
  promises refusals "on standard error with exit 1".

### I1 verdict
- **RESOLVED / FIRST-TRY.** First page consulted: `guides/build/extern.md`.
  It contained the entire CLI answer surface (`eyg run --answer <name>=<source>`,
  repeat per extern), the pinned success output, the unfilled-module refusal
  (`error: tried to run a todo`) and the coverage refusal
  (`link error: undefined symbol: ...`) with exit codes. All three runs matched
  the documented behaviour exactly. No dead ends. Doc verdicts: none —
  extern.md verified on every claim exercised (one cosmetic note: the guide's
  unfilled-module example shows the caret at line 1; the fixture's comment
  header puts the extern at line 8 — fixture artifact, not a doc error).

## I2 — compile to a target (in progress)
- Documented surface: build tier page `guides/build/ffi_overview.md` shows `eyg compile`
  emitting JavaScript and the emitted runner (`compile ./demo.eyg | bun -e "$(cat)"`);
  `guides/use/cli.md` carries the stream rule (stdout = generated JavaScript; a refused
  program gives empty stdout + report on stderr, exit 1).
- **Attempt 1 (compile pure program) — PASS.** Programs:
  `pure.eyg` = `let dollars_to_cents = (amount) -> { !int_multiply(amount, 100) }` +
  final expression `dollars_to_cents(1350)`.
  Command: `$CLI compile pure.eyg > pure.js 2> pure.compile.err`.
  Exit 0; artifact written to stdout per cli.md, redirected to
  `/tmp/eyg-uat-integ-20261218-231155/work/pure.js`; stderr empty. Emitted JS defines
  `int_multiply` with the safe-integer guard (matching ffi_overview's discharged/guarded
  description) and ends with `dollars_to_cents$0(1350)`.
- **Attempt 2 (run artifact with bun) — PASS.** Command: `bun pure.js`.
  Exit 0, no output. The pure compiled program has no output surface; the exit code
  (0) is the observable. Matches the mission's stated boundary for a pure program.
- **Attempt 3 (compile a printing program) — refusal observed.** Program:
  `perform StandardOut("x")`. Command: `$CLI compile printing.eyg`.
  Exit 1; stdout empty; stderr first line:
  `error: StandardOut is not an effect this runtime compiles`
  Hint: `compiled code has no host: the effects it can perform are Alert, Log - run
  this program with `eyg run` to use the effects your runtime has`; caret on the perform.
  This matches use/cli.md (refused compile => empty stdout + report on stderr, exit 1)
  and matches the wording pinned in use/reading_error_messages.md (UnsupportedEffect)
  and use/errors.md (E2).
- **Doc comparison (step 4):** the build tier's boundary description does NOT match.
  guides/build/ffi_overview.md says: "`compile` does not check at all and emits the
  JavaScript backend's own handler (a map of `Alert`, `Ask`, `Log`, `StandardOut`)"
  and demonstrates a compiled program printing via StandardOut
  (`compile ./demo.eyg | bun -e "$(cat)"` -> "9 words / most frequent: the").
  This branch's CLI does the opposite: compile statically refuses StandardOut and
  names Alert and Log as the only compilable effects. **DOC-WRONG on ffi_overview.md**
  for this build. The true boundary is documented only in the use tier
  (reading_error_messages.md `UnsupportedEffect`, errors.md E2) - the build tier sent
  me to a wall it described backwards.
- **Boundary verification:** `$CLI compile -c 'perform Log("x")'` exit 0; the emitted
  runtime's handler map contains exactly `Alert` and `Log`
  (`{Alert: ..., Log: ...}`), confirming the refusal hint's claim and refuting
  ffi_overview.md's `Alert, Ask, Log, StandardOut` handler map.

### I2 verdict
- **RESOLVED / MIS-MAPPED.** The compile workflow itself ran end to end exactly as
  the mission's observables expect (pure compile exit 0 + artifact; bun exit 0 silent;
  printing program refused exit 1, empty stdout, report on stderr). But the build tier
  page that owns the compile surface misdescribes the boundary.
  MIS-MAPPED claim, quoted from guides/build/ffi_overview.md:
  "`compile` does not check at all and emits the JavaScript backend's own handler
  (a map of `Alert`, `Ask`, `Log`, `StandardOut`)" — plus its demo where the same
  program through the backend prints "9 words / most frequent: the". This branch's
  CLI refuses StandardOut at compile time and emits only Alert and Log. The true
  boundary is pinned in the use tier (reading_error_messages.md `UnsupportedEffect`,
  errors.md E2), not the build tier.
- Doc verdicts: ffi_overview.md **DOC-WRONG** (boundary claims); use/cli.md,
  use/reading_error_messages.md, use/errors.md verified.

## I3 — the split probe (in progress)

### Reader E — the Experimenter (library developer embedding EYG in a Gleam app)
Path traced (build tier start, per the mission):
1. `guides/build/embedding_in_gleam.md` — the build tier's embedding guide.
2. `guides/build/extern.md` — extern.md's "Linking" section cross-references the
   embedding guide ("/guides/embedding-eyg-in-gleam-programs") for the host side of
   externs; a reader embedding a module with externs must pass through both.
3. `guides/use/builtins_reference.md` — implied stop: the guide's first program uses
   `!int_multiply(15, 60)` and the tier never introduces the builtin surface.

What the guide promises, in order:
- **Install:** `gleam add eyg_analysis eyg_interpreter eyg_parser touch_grass`.
- **First program:** a pure config script (`let name = "Angelos"` ... `{name: name,
  timeout: timeout}`) run by a minimal Gleam runner: `parser.all_from_string`,
  `r.execute(source, scope)`, a `loop` over `Ok(value)` / `Error(#(reason, _meta,
  env, k))`.
- **First effect:** `perform Log("Hello, world!")` handled by matching
  `break.UnhandledEffect("Log", lift)`, casting the value, doing the effect, and
  `r.resume(v.unit(), env, k)`. Then: collecting effects into state, `touch_grass/fetch`
  for the Fetch effect, and type checking via `eyg/analysis/inference/levels_j/contextual`.

Walls (where the path stops being checkable from the build tier alone):
- **W1 — registry fetch + unintroduced host API.** The guide's claim:
  `gleam add eyg_analysis eyg_interpreter eyg_parser touch_grass`, and every runner
  snippet imports `eyg/parser`, `eyg/interpreter/expression`, `eyg/interpreter/cast`,
  `eyg/interpreter/break`, `eyg/interpreter/value`, `eyg/analysis/...`. None of these
  package APIs is introduced or pinned anywhere in learn/use/build; the signatures
  (`parser.all_from_string`, `r.execute`, `r.resume`, `break.UnhandledEffect`,
  `v.unit`, `cast.as_string`, `infer.pure/with_effect/check/all_errors/type_`) are
  checkable only by installing the packages from the registry or reading package
  source - both outside the tiers (and the registry is off-limits for this run).
- **W2 — the externs path dead-ends in a package the tier never names.** extern.md's
  embedding example claims: `import loam/link` / `import touch_grass/source` /
  `case link.plan(checkout_source, source.Inline, answers)`. `loam` is not in the
  embedding guide's install list, and the embedding guide (which extern.md sends the
  reader to) never mentions `loam`, `link`, or linking. A library developer embedding
  a module that declares externs cannot complete the path inside the tiers.
- Note: the cross-reference is one-way - embedding_in_gleam.md never points back to
  extern.md or to linking; the two halves of the embedding story (effects runner vs
  extern linker) are only stitched by a link in extern.md.

### Reader I — the Integrator (toolchain developer writing a backend)
Path traced (build tier start, per the mission):
1. `guides/build/implementing.md` — the backend guide (`learn/overview.md` routes
   "Implementers" here: "implementers should read Implementing EYG"). Content: the
   conformance bar (four suites: ir_suite, core/effects/builtins evaluation suites,
   "no subset: the suites are the contract"), then five steps.
2. `guides/build/ir_backends.md` — the companion page: the 10-point contract a backend
   must keep (one root expression; single-argument application; metadata as channel;
   delimited effects; `Vacant` storable and unrunnable; immutable record chains; safe
   integers; division as Result; structural equality; references resolve to content),
   the plug-in point diagram, the staged design, and the two spike measurements.
   NOTE: neither backend page links the other — an orphaned pair within one tier.
3. `guides/use/cli.md` + `guides/use/reading_error_messages.md` — step 5 (diagnostics
   for tools), the one leg that stays inside learn/use/build.

Walls:
- **W1 — the semantics reference is outside the tier.** implementing.md, first
  paragraph, quoted: "It assumes the [IR semantics reference]
  (/guides/ir-semantics-reference) is open next to you; this page does not repeat
  the evaluation rules." Step 1 sends node taxonomy + dag-json encoding rules there;
  step 2 sends the evaluation rules and effect algebra there; step 3 sends the
  guarantees table there. The only page carrying that name is
  `guides/internals/ir-semantics.md` — the internals tier, outside this audience's
  documentation (learn/use/build) and off-limits for this run; recorded, not climbed.
  (Tier attribution is by name/URL-slug from the directory listing; internals was
  not read.)
- **W2 — source/spec pointers, not tier docs.** Step 1: `languages/gmo/packages/`,
  `languages/gmo/packages/`. Step 3: `languages/gmo/packages/`, and "a complete computer
  implementation to copy from is `languages/gmo/packages/loam/src/loam/platform/computer.gleam`".
  Step 4: precedents are test files inside `packages/`. ir_backends.md: node shape
  "fixed by `languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam`", `spec/README.md`,
  `formal/lean/Theorems.lean`, and `docs/world/runbooks/adding-an-ir-node.md`
  (docs/world is outside the tiers entirely). The four conformance suites are spec/
  JSON files the tier describes but does not carry.

### The split question
- **Shared pages:** exactly one — `guides/learn/overview.md`, the routing hub that
  names both audiences ("Embedders", "Implementers"). No shared build-tier page:
  the Embedding-group page and the Semantics-group page serve different readers and
  do not cross-link; the two backend pages do not link each other either.
- **Divergent walls:** E walls at registry fetch + unintroduced host APIs (and the
  externs/loam seam); I walls at internals/ semantics + source/spec pointers.
  Different kinds of exit from the tiers.
- **Altitude:** E works above the IR (effects as breaks and resumptions, host code);
  I works at/below it (dag-json, evaluation rules, the node contract). ir_backends.md:
  "The language does not have a syntax ... so a backend never parses", while the
  embedding guide teaches syntax-level effects.
- **The seam:** externs is the one place both readers meet — E links answers (host
  view, extern.md), I keeps `Vacant` storable-and-unrunnable (IR view, ir_backends
  point 5) — and no complete path serves the seam today (loam introduced nowhere).

### I3 verdict
- **RESOLVED / FIRST-TRY** — the mission-prescribed first pages were exactly where
  each reader's path begins, and each path's walls were visible from within the tier
  (no wrong turns needed). **Recommendation: `EXPERIMENTER-SPLIT`** — the two
  audiences need separate documentation surfaces: one shared routing page, zero
  shared build-tier pages, structurally different walls, and different altitudes.
  A split must deliberately place host-side extern linking on the Experimenter
  surface (loader package introduced and installable) and the IR-level Vacant
  contract on the Integrator surface.
