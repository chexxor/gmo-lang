---
name: hygienic-macros
description: Docpage for the hygienic macro spike — sets of scopes, capture avoidance, content addressing.
date: 2026-12-25
---

# Hygienic macros (sets of scopes)

## End-user experience

Macros are ordinary applications, so parsing never needs
the expander:

```eyg
let result = add(1, 2)   // expands to op(1, 2)
```

A macro that introduces a helper binding cannot capture
(or be captured by) a user variable of the same name —
the introduced `tmp` lives in the macro's own scope.

## How it works

`src/spike/hygiene.gleam` models Flatt's sets of scopes
(POPL 2016): every binding form and every macro
expansion contributes a scope; a reference binds to the
nearest binding whose scope set is a **subset** of the
reference's. Binding resolution depends only on the
subset relation, never on a scope token's value, and
`canonicalise` erases all scope information before
hashing — so two expansions of the same macro, with
different scope tokens, hash identically. No `gensym`,
no mutable counter: expansion identity never depends
on expansion order, which is what content addressing
requires.

Spans and origin are carried on every node, so a
macro-introduced reference still reports the source
location of the macro *invocation*.

## Pitfalls

- Do not reintroduce fresh-name generation as the
  hygiene primitive: it puts time-stamping on the macro
  author and makes expansion order-dependent, breaking
  content addressing.
- A reference whose scope set is a superset of *two*
  bindings' sets is ambiguous. With a single expansion
  phase and no macros defining macros this should not
  arise; if it does, report it — never guess.
- Scope tokens are internal. If a token ever leaks into
  expanded syntax, canonicalisation stops being a
  function of the source alone.
- Macros cannot define new infix operators in this
  design (no enforestation). That is a deliberate
  trade: parsing stays expander-free.

## Validated

`gleam test` in `spike/implicits/` (49 passed,
2026-12-25) exercises capture avoidance in both
directions, invisibility of macro-introduced bindings
outside the macro, canonicalisation erasing scope
tokens, and pattern/template expansion preserving
argument scopes.
