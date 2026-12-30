---
name: seq macros
description: Hygienic macro expansion in seq - definition, expansion order, and what hygiene protects.
group: Use
order: 130
languages: SEQ
---
# seq macros

Why this document exists: macros are the one feature that runs
*before* type checking, so a macro bug looks like a type error.
This page states the expansion rules so you can reason about
them.

## Definition

```seq
let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }
macro twice(x) = let y: Int = x
 y add y
let y: Int = 100
twice(21)
```

Expansion happens in the check stage, before type checking, so
later stages never see macro syntax.

## Hygiene

Binders *and* their references are alpha-renamed at expansion
time, so a macro's internal `let y` cannot capture your `let y`
(and vice versa). Labels are hygienic by construction: they are
never macro-internal.

## What hygiene does not protect

- **Types and labels in the expansion** must be in scope at the
  call site; macros do not carry their own namespace.
- **Linearity** is checked after expansion, on the expanded text:
  a macro that duplicates a `linear` argument is rejected at the
  call site, not in the definition.

The hygiene regression test lives in `test/seq/pipeline_test.gleam`.
