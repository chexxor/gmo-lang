---
name: typed-macros
description: Docpage for the typed macro spike — expand first, then existing analysis over the expanded core.
date: 2026-12-25
---

# Typed macros

## End-user experience

A macro is a function you can bind, pass, and call like
any other:

```eyg
let my_add = add_macro
let result = my_add(add, 1, 2)  // expands, then analyses
```

You never write a macro in a special syntax. Expansion
happens first; the ordinary type checker then analyses
the fully expanded core, so errors point at the
expanded form with the invocation's span attached.

## How it works

`src/spike/typed_macro.gleam` models the Turnstile
shape (Chang, Knauth & Greenman, POPL 2017) adapted to
EYG:

1. **Expand.** The macro is a `syntax -> syntax`
   function, checked by the same inference as any
   function. `(add x y)` expands to core `CoreAdd`.
2. **Analyse.** The existing analysis runs over the
   expanded core. A non-`Int` leaf is rejected after
   expansion, with the invocation span.
3. **Hygiene is term binders only.** EYG has no surface
   type annotations, so no type variable can escape a
   macro into generalisation — the hardest interaction
   in typed macro systems simply does not arise.

## Pitfalls

- No type-directed macros. The macro never sees an
  inferred type; it expands on shape alone. A macro
  that needs the type must wait for a second analysis
  pass — do not build that until the dictionary style
  is proven insufficient.
- A macro that produces a non-core form is rejected at
  expansion time, not analysis time. Keep the core
  small and fixed; everything else is a macro.
- Expansion is an effect (roadmap:
  `docs/world/proposed/hygienic-macro-layer.md`).
  Untrusted guest macros need a capability set; do not
  let expansion run unhandled in guest code.
- Do not confuse "the macro is a typed function" with
  "the macro is type-checked after expansion". Both
  checks matter, in that order.

## Validated

`gleam test` in `spike/implicits/` (53 passed,
2026-12-25) exercises expand-then-analyse of literal
`add` calls, expansion-time rejection of non-`add`
forms, span-carrying analysis errors for unknown
variables, and a macro bound and passed as a plain
function value.
