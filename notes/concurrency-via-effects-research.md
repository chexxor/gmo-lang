---
name: Concurrency via effects - research
description: Does EYG-IR or the effect surface have concurrency, and how could it be added? Research mapping the literature on concurrency through algebraic effects (Ahman et al., lambda-æ, lambda^p, OCaml handlers) onto EYG's Perform/Handle IR and policy-gated effect surface. No code change yet; the roadmap entry is "concurrency-via-effects" in the website roadmap route.
date: 2026-12-29
---

**Status:** research only. Nothing here changes the language. Adding a `Spawn`-like
effect or an IR node is an escalation-level decision (new effect, see the
`effect-change` skill); this note exists so that decision, when it comes, starts from
the literature rather than from scratch.

## What EYG has today (grounded)

- **IR** (`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam`, `Expression(m)`):
  variables, lambdas, application, `let`, literals, list/record constructors, and
  exactly two effect constructs:

  ```gleam
  Perform(label: String)
  Handle(label: String)
  ```

  No `spawn`, `fork`, `join`, `async`/`await`, threads, channels, or actors anywhere
  in `gleam_ir` or `gleam_interpreter`.
- **Effects** (`languages/gmo/packages/loam/src/loam/system.gleam`, `Effect(a)`):
  a closed, continuation-passing ADT — `ReadFile`, `WriteFile`, `Fetch`, `Now`,
  `Wait`, `Random`, `Env`, `Stdout`/`Stdin`, `Exit`, key generation, and similar.
  `Wait(Int)` is a sleep, not scheduling. The only concurrency-adjacent hint is a
  comment in `guides/use/cli_effects_reference.md`: file append is "safe for
  concurrent appends" — host atomicity, not program-level parallelism.

  So: sequential evaluation; effects are the only escape hatch; concurrency exists
  on neither axis yet.

## The literature: concurrency *through* effects

The consensus is that concurrency is best added as handlers over a small core,
not as new primitive syntax.

- **Asynchronous Effects** (Ahman, Møgelvang, Birkedal et al., POPL 2021).
  Decouples an operation call into three phases: a *signal* (issue the request),
  execution of the implementation, and an *interrupt* (resume with the result).
  Formalised in λæ, with Agda type-safety proofs and an OCaml prototype. This is
  the closest formal model for turning EYG's synchronous `Perform`/`Handle` into
  an asynchronous one.
- **Higher-Order Asynchronous Effects** (Ahman et al., 2023). Extends λæ with
  dynamic thread creation — `spawn`/`run` — with a typing rule that composes the
  spawned process's effect row in parallel with the ambient one.
- **Parallel Algebraic Effect Handlers** (PACMPL, 2024). λ^p: `for` expressions
  for parallelizable computations combined with handlers, so effects execute in
  parallel rather than sequentially.
- **An Equational Axiomatization of Dynamic Threads via Algebraic Effects**
  (2026). Dynamic thread creation as an algebraic effect, with an equational
  theory — concurrency as handler-managed state.
- **Structured Asynchrony with Algebraic Effects** (2017). Full asynchronous
  programming as a *library* using only effect handlers: block-scoped interleaving
  without language changes. The most conservative entry point for EYG.
- **Effective Concurrency through Algebraic Effects** (Yallop et al.). `spawn`
  as handler evaluation in a new thread of control — the canonical demonstration.
- **Retrofitting Effect Handlers onto OCaml** (2021). How OCaml's effect handlers
  enable concurrency in a real language — a practical precedent for what an EYG
  host runtime could do.

## Mapping onto EYG

- **Policy gate for free.** Every effect in a CLI run is mediated by the host
  policy module (`policy.Rule` / `policy.Policy`). A `Spawn` or `Signal` effect
  would inherit gating and refusal semantics (`denied by policy: ...`) without new
  machinery — the gate is the natural place for concurrency policy (which code may
  spawn what, with what effect row).
- **Signal/interrupt split.** λæ's split fits EYG's existing shape: `Perform`
  issues a signal (fire-and-forget request), and the host resumes the computation
  with an interrupt carrying the result. The `Handle` construct already exists;
  only the runtime's delivery model changes from synchronous to asynchronous.
- **Effect rows as the type discipline.** Higher-Order Asynchronous Effects'
  parallel row composition is the rule to copy when deciding whether a spawned
  computation's effects must be a subset of the parent's row.
- **Library-first option.** Structured Asynchrony shows handlers alone can give
  block-scoped interleaving. If the IR stays untouched, this is a userland
  handler library over a single new `Spawn` (or none at all, if the host's
  `Fetch`/`Wait` can be made interruptible).

## Open questions (for the eventual design)

1. Synchronous `Perform` semantics stay the default; asynchrony is opt-in per
   effect or per handler? (λæ says: make it a property of the operation.)
2. Does `Spawn` carry an effect row, and must it be a subset of the spawner's?
3. Cancellation: interrupts that never arrive, timeouts, structured lifetimes?
4. Determinism: EYG values are content-addressed; nondeterministic scheduling
   must not leak into pure-looking results.
5. Which runtime first — BEAM (native processes) or the JS/bun host (promises)?

## Sources

- https://arxiv.org/abs/2003.02110 (Asynchronous Effects)
- https://arxiv.org/pdf/2307.13795 (Higher-Order Asynchronous Effects)
- https://dl.acm.org/doi/10.1145/3674651 (Parallel Algebraic Effect Handlers)
- https://arxiv.org/html/2602.05850 (Dynamic Threads via Algebraic Effects)
- https://dl.acm.org/doi/10.1145/3122975.3122977 (Structured Asynchrony)
- https://www.cl.cam.ac.uk/~jdy22/papers/effective-concurrency-through-algebraic-effects.pdf
- https://arxiv.org/html/2104.00250v1 (Retrofitting Effect Handlers onto OCaml)
