---
name: seeded-spike
description: Seeded pure Now/Random handler libraries - deterministic answers from a seed, no host call; fixed-clock limitation documented
date: 2026-12-21
---

# Seeded Now/Random handler spike

`spike/seeded/seeded.eyg` answers `perform Now({})` and
`perform Random(max)` from a seed, in pure EYG. Host semantics
(`touch_grass/now.gleam`, `touch_grass/random.gleam`): Now returns
epoch millis, Random returns an integer in [0, max). The handlers
preserve both shapes; `seeded_random` uses the Park-Miller
multiplier 48271 modulo 2147483647 (product stays inside the
JavaScript backend's exact-integer range, unlike the 1103515245
LCG, whose product overflows 2^53).

## The design, and its limit

A handler in this machine is one function re-entered by
`do_handle` for every perform, with no mutation channel, so it
cannot carry state from one perform to the next. These handlers
are therefore deterministic *functions of the seed*, not a stream:
`with_now(seed)` always answers `seed`; `with_random(seed)`
always answers the same integer for the same `(seed, max)`. A
stateful stream would need the state threaded through the
program's own bindings, not through the effect.

Nesting two handles also needs care: `handle` runs its
computation eagerly, so `with_now(seed, with_random(seed, comp))`
runs the program before the outer handle exists. Each layer
re-wraps the computation in a lambda (the `aok` pattern) and
`with_seeded` applies the composed function at once.

## Verified (@measured 2026-12-21)

- `eyg eval spike/seeded/eval_check.eyg` returns
  `{hundred: 83, now: 42, six: 1}` with no host call; two runs
  are byte-identical.
- `eyg script spike/seeded/handler_conformance.eyg` prints
  `now: 42`, `random-6: 1`, `random-100: 83`, `random-1: 0`,
  `random-0: 0`, `random-neg: 0`, and both range checks pass.
- `eyg compile --target node` on `eval_check.eyg` succeeds
  (Now/Random are handled in-program, so the capability scan
  does not refuse) and the emitted JavaScript parses under
  `node --check`.

## Tried and rejected

- A stateful PRNG stream through the effect: rejected - no
  mutation channel across performs in this machine model.
- The 1103515245 LCG: rejected - its product exceeds 2^53 and
  would lose exactness in the JavaScript backend.
- A single eager `handle` per wrapper: rejected - nesting
  installs the outer handle too late; lambda re-wrapping is
  required.
