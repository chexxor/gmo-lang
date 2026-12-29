---
name: packet-cooperation-q1-evidence
description: Q1 evidence — the checker generalises module exports and instantiates imported schemes per application; file/line evidence for both facts, from code read 2026-12-24.
date: 2026-12-24
---

# Q1 evidence — re-generalization at the module boundary

Verdict: **both facts hold in the checker as written.**
An imported polymorphic binding (including one whose
dictionary parameter type has a free variable, e.g.
`{add: (a, a) -> a}`) is exported as a quantified
scheme and re-instantiated with fresh variables at
each use site. The F1-A fallback
(monomorphisation-on-import) is not needed on the
current evidence; the two-type test task verifies it
end-to-end.

## Fact 1 — generalisation at the definition

- `languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/
  levels_j/contextual.gleam:535-539` — `poly_type`
  resolves the checked type and calls
  `binding.gen(mono, 0, bindings)`.
- `languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/
  binding.gleam:67-76` — `gen` at `level 0` marks every
  unbound variable whose binding level is `> 0` as
  `t.Var(#(True, i))` — quantified. Bound variables
  are followed through.
- Export paths use `poly_type`: `languages/gmo/packages/gleam_cli/`
  src/eyg/cli/internal/resolve.gleam:55` (`check_loop`
  `Done`), and the same function in `check.gleam`,
  `hub/src/hub/modules/controller.gleam`,
  `overlay_web/src/overlay/web/context.gleam`. So an
  imported module's type travels as a `binding.Poly`
  scheme, not a monotype frozen at module-check time.

## Fact 2 — instantiation at the use site

- `contextual.gleam:1010-1033` — `lookup_ref` raises a
  `Lookup`; on `Ok(poly)` the resume calls `prim`
  (`contextual.gleam:1036-1043`), which calls
  `binding.instantiate(scheme, level, bindings)`.
- `binding.gleam:110-126` — `instantiate`/`do_inst`
  replaces each quantified `Var(#(True, i))` with a
  fresh `mono(level, bindings)` variable, memoised
  per application (same `i` → same fresh variable
  within one instantiation), and leaves
  `Var(#(False, i))` alone. Every application gets a
  new substitution, so one imported scheme serves at
  `int` and at `string` independently.
- The local-variable path is identical:
  `contextual.gleam:727-728` (`ir.Variable` →
  `binding.instantiate(scheme, level, bindings)`).
- `resolve.gleam` `reference_fact`/`check_loop`
  (`resolve.gleam:55, 147-160`) answer imports with
  the dependency's `poly_type`, so imported and local
  bindings go through the same instantiate-per-use
  path.

## Caveat

## Running tests (2026-12-24)

Both forms pass end-to-end in
`languages/gmo/packages/gleam_analysis/test/eyg/analysis/class_/
elaborate_test.gleam`:

- `imported_dictionary_function_serves_int_and_string_test`
  — explicit form: imported `total` called at `int` and
  at `string` in the same importer, `j.all_errors == []`.
- `a_bare_class_hole_serves_int_and_string_test` —
  sugared (hole) form: selections are
  `add add_int int` and `add add_string string`.

Full `gleam test` in `languages/gmo/packages/`: 158
passed, no failures, exit 0. F1-A fallback not
needed.
