---
name: implicits-qa-checklist
description: QA checklist for the dictionary-first / macro-layer spike set. Run before claiming any spike or docpage complete.
date: 2026-12-25
---

# QA checklist — implicits / macro-layer spikes

Run all of these from the repository root. A gate that
has not been run is UNVERIFIED, never PASS.

## Gates

- [ ] `cd spike/implicits && gleam format --check src test`
      — exit 0.
- [ ] `cd spike/implicits && gleam build --warnings-as-errors`
      — exit 0.
- [ ] `cd spike/implicits && gleam test` — all pass
      (53 on 2026-12-25).
- [ ] `bin/agent/audit.sh` — exit 0.
- [ ] `node pi-simple-world-model/bin/world_lint.mjs` —
      exit 0 (required: `docs/world/proposed/` changed).

## Docpage honesty

- [ ] Every docpage in `spike/implicits/docs/` has
      `## End-user experience`, `## How it works`,
      `## Pitfalls`, and `## Validated`.
- [ ] Every EYG snippet claimed as validated was run
      with `eyg eval`/`eyg run` and the output recorded.
      Proposed-but-unrunnable syntax is marked as such.
- [ ] Every spike module header states its verdict;
      the docpage verdict matches the tests.

## Invariants the spikes must keep proving

- [ ] Insertion falls back local → imported, never
      searches or overlaps (dict_insert).
- [ ] Effect-carrying instances propagate their log
      marker through the generic function (dict_insert).
- [ ] Quantified classes (Functor/Applicative/Monad)
      are shown as per-`(a, b)` workarounds or explicit
      functions — never claimed as true classes (prelude).
- [ ] Canonicalisation erases scope tokens: two
      expansions with different tokens hash identically
      (hygiene).
- [ ] Typed macros expand first, analyse second; errors
      carry the invocation span (typed_macro).

## Not in scope for this checklist

- Phase 1 implementation in `packages/`; source-syntax
  class declarations; a phase tower; type-directed
  macros; merging `feat/structured-editors`.
