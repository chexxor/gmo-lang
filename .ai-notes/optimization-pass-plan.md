# Plan: Compiler Optimization Passes for `gleam_compiler`

Date: 2026-12-10
Context: `.ai-work/compiler-architecture-analysis.md` (findings A2, A4, A8, A9,
A12) and `.ai-work/compilation-pipeline-map.md` (stage map).

Goal: give `eyg compile` a real optimisation mid-end instead of going straight
from lowering to string rendering, without breaking the properties the compiler
already guarantees (effect sequencing, capability checks, spec-suite conformance).

---

## 0. Ground rules

1. **Measure before and after every pass.** No pass lands without benchmark
   numbers for both `eyg compile` output and (where relevant) `eyg run`.
2. **The purity annotation is the safety currency.** `infer_purity` marks each
   node `Bool`: `True` = inference proved it pure. An optimisation may only
   remove/reorder/fold work when the annotation says pure. Impure applications
   keep their `k`-pass `let` bindings and their order.
3. **Spec conformance is the correctness gate.** `packages/gleam_compiler/test/
   eyg/compile/spec_test.gleam` runs the evaluation suite through compiled
   output; every pass must keep it green.
4. **Golden JS output is the review gate.** Emitted JS is reviewed as a diff
   per pass (`js_test.gleam`), not just "tests pass" — the emitted code is the
   product.

## 1. Phase 0 — measurement harness (prerequisite, analysis item A12)

Deliverable: `packages/gleam_compiler/bench/` (or a dedicated `bench` package
if dependencies demand it).

- Benchmark programs (pure and effectful):
  - `fib` recursion (integer arithmetic, closure calls)
  - list fold over 1e5 elements (`list_fold`, cons-heavy literals)
  - string building loop (`string_append`)
  - record construction + field selection (object spread vs literal)
  - effect loop: `perform Log` in a fold (measures monadic overhead)
  - parse/compile of a large module (measures the compiler itself)
- Harness: run each under (a) Bun directly on emitted JS, (b) `eyg run`
  interpreter, (c) node for cross-check. Record median of N runs as TSV.
- Exit criterion: a baseline TSV checked into the repo; every later phase
  attaches before/after numbers.

## 2. Phase 1 — IR-level passes (analysis item A9)

Insertion point: in `compiler.to_js` after `ir.alpha` (unique names make
liveness trivial) and **before** `ir.k`, operating on the `Node(Bool)` purity
annotation produced by `infer_purity`.

New module: `packages/gleam_compiler/src/eyg/compiler/optimize.gleam`.

### 2.1 Dead-binding elimination (DCE)

- After alpha, every binder name is unique (`x$3`), so "is `x` used?" is a
  single traversal collecting free variables.
- Remove `Let(x, v, t)` only when **all** hold:
  - `x` unused in `t`;
  - `v` is annotated pure (`True`);
  - `v` is not `Vacant` ( Vacant is an error node, keep it);
  - `v` contains no `Reference` (references may carry load-once semantics
    and diagnostics — do not elide them in this phase).
- Never remove an impure binding: effects and `UndefinedReference`/`Vacant`
  breaks are observable.

### 2.2 Constant folding

- Fold saturated builtin applications of pure arithmetic/string builtins when
  all arguments are literals: `Apply(Apply(Builtin("int_add"), Integer(a)),
  Integer(b))` → `Integer(a+b)` (guarded by the same `is_safe` rule the
  interpreter uses — a fold that would exceed 2^53 must **not** fold, or must
  fold to the same error the interpreter produces; decide once, document, and
  pin with a test).
- Requires a small shape-recognition table for the application-only IR
  (records/lists are nested `Extend`/`Cons` applications). Keep the table in
  one place and share it with `js.gleam`'s gather functions if practical.
- Fold `Apply(Lambda(...), literal)` only in Phase 3 (inlining); not here.

### 2.3 Bind-peeling (cleanup after `k`)

- After `ir.k`, impure applications are wrapped as
  `Let($kN, Apply(f, a), Variable($kN))`. If the wrapper's use set is exactly
  one occurrence, the `Let` is redundant — but **keep it**: it is the sequencing
  guarantee and the JS engine benefits from a named binding. Instead, peel the
  mirror case: `Let(x, pure_value, Apply(...))` where `pure_value` is a literal
  → inline the literal (cheap, safe, improves JIT constant propagation).

### Verification for Phase 1

- Unit tests per rule in a new `optimize_test.gleam`: each rule has a program
  it rewrites and a program it must not touch (impure bindings, Vacant,
  References, used bindings).
- `spec_test` green; `capability_test` green.
- Golden-output diffs for the benchmark corpus reviewed by hand.
- Benchmarks: expect small wins here; the value is enabling Phase 2/3.

## 3. Phase 2 — arity-specialised builtin emission (analysis item A2)

The biggest cheap win. Two coordinated changes:

1. **Emit flat definitions.** For every builtin with a known max arity `n`,
   emit `let int_add__2 = (x, y) => x + y` alongside (or instead of) the
   curried form. Curried form remains only where partial application is
   possible.
2. **Call-site rewriting.** In `js.do_render`, recognise the saturated shape
   `Apply(Apply(Builtin(name), a), b)` (the pass already recognises
   `Cons`/`Extend`/`Case` shapes) and emit `int_add__2(a, b)` directly,
   dropping two closure allocations per call.
3. Decide the fallback: when a builtin is partially applied (stored, passed as
   a value), keep the curried definition. The `k`/`unnest` passes make most
   saturated calls visible statically, so the fallback should be rare.

Risk: builtins used as first-class values (`capture.gleam` reifies them; the
editor/overlay path). Mitigation: only rewrite *call sites*, never the
definition site; add a capability-style test that every builtin referenced
non-applied still resolves.

Verification: benchmark `fib` + list fold before/after; golden diff review;
spec_test green.

## 4. Phase 3 — integer guard consistency (analysis item A4, correctness)

Not a performance pass, but it must be scheduled with them because it changes
emitted arithmetic.

- Options:
  - (a) emit `Number.isSafeInteger` guards on every compiled arithmetic op;
  - (b) document compiled output as unchecked and make the interpreter match.
- Recommendation: (a) for `int_add`/`int_subtract`/`int_multiply` (the ops the
  interpreter guards), measured in Phase 1 benchmarks; V8 optimises the branch
  well. Pin the chosen semantics with a spec-level test in both runtimes.

## 5. Phase 4 — inlining and effect direct-styling (stretch, analysis A3)

Only after Phases 1–3 land and are measured.

- Small-lambda inlining using the purity annotation (inline `Lambda` bodies
  below a size threshold into saturated applications).
- Then the architectural item: compile effects to JS **generators** (or
  direct style) instead of the `Eff` ADT when handler structure is lexically
  static — the Lean 4 monad-specialiser pattern. This is a design spike of
  its own; do not bundle it with the passes above. Write the spike in
  `.ai-work/` first, benchmark against Phase 1 baseline, then decide.

## 6. Explicit non-goals

- No changes to the IR (`gleam_ir`) or the spec — optimisations must preserve
  observable semantics of the existing IR.
- No new effects (per AGENTS.md).
- No native/WASM backend work here — tracked by the "Native runtime" roadmap
  item and the `spike/` experiments.
- Interpreter-path optimisations (A5, A6, A7, A10 in the analysis) are
  separate work; this plan is compiler-only.

## 7. Suggested ordering and done criteria

| step | done when |
|---|---|
| 0. benchmark harness | baseline TSV committed, reproducible with one command |
| 1. DCE + constant folding + bind-peeling | `optimize_test` green, spec_test green, numbers attached |
| 2. arity-specialised emission | builtin-heavy benchmarks improved measurably, golden diffs reviewed |
| 3. integer guards | both runtimes agree on overflow semantics, test pins it |
| 4. inlining / generator spike | decided with evidence, spike doc in `.ai-work/` |

Each step is independently landable; each attaches before/after benchmark
numbers to its change description.