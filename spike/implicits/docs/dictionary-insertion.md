---
name: dictionary-insertion
description: Docpage for the dictionary-insertion spike — automatic dictionary insertion from context, validated.
date: 2026-12-25
---

# Automatic dictionary insertion

## End-user experience

Dictionaries are records of functions, taken as the first
argument. The dictionary's field type specialises the
generic function through ordinary unification:

```eyg
let add_int   = {op: (x, y) -> { !int_add(x, y) }}
let add_float = {op: (x, y) -> { !float_add(x, y) }}

let add = (d, x, y) -> { d.op(x, y) }

add(add_int, 1, 2)        // 3 — validated: `eyg eval` returns 3
add(add_float, 1.5, 2.5) // 4.0
add(add_float, 1, 2)      // type error: Int vs Float
```

The automatic form, `add(1, 2)`, is a parser/expansion
rewrite keyed on *literal types only*: the expander sees
`Int` literals and desugars to `add(add_int, 1, 2)`.
Anything it cannot determine syntactically stays an
error telling you to write the dictionary explicitly.

## How it works

`src/spike/dict_insert.gleam` models the mechanism:

- `insert(ctx, head)` looks up the instance name by head
  (`"int"`, `"float"`, …) in local scope first, then in
  imported packages' scope. No search, no overlap, no
  coherence obligation.
- An effect-carrying instance returns the value plus a
  log marker; the generic function propagates it (the
  effect-row analogue).
- Composite dictionaries are built by ordinary functions
  (`pair`), because there is no record-extension syntax.
- `narrow` projects a wider record (`{op, zero}`) to the
  shape a generic function expects. Whether EYG row
  unification already accepts the wider record directly
  is **unverified** — that is the one inference question
  this spike pins but does not answer.

## Pitfalls

- Insertion keys on literals, not inferred types. `add(x, y)`
  with variables stays an error by design — write the
  dictionary.
- Local scope wins over imported scope. Two packages
  exporting `add_string` is resolved by scope order, not
  by specificity; document the precedence in the import.
- An effect-carrying instance changes the caller's effect
  row. The second inference pass catches it, but a
  dictionary that *looks* pure can surprise.
- Do not pass dictionaries into effects as payloads: a
  host boundary can only decode schema'd data. Let the
  host supply the operation; keep the dictionary in EYG.

## Validated

`gleam test` in `spike/implicits/` (38 passed, 2026-12-25)
exercises insertion, imported-package fallback, effect
propagation, pair composition, and narrowing; the EYG
example above was run with `eyg eval` and returns `3`.
