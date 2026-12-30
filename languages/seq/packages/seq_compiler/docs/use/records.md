---
name: seq records
description: Record literals, field selection, and how records lower to EYG-IR.
group: Use
order: 140
languages: SEQ
---
# seq records

Why this document exists: records look like data but behave like
functions of labels. This page states what a record is in seq
and what it compiles to.

```seq
{ x: 1, y: 2 }.y
```

## Semantics

- A record literal is a closed, ordered set of labelled fields.
  Field order is part of the value: `{ x: 1, y: 2 }` and
  `{ y: 2, x: 1 }` are different records.
- Field selection `r.f` requires `f` to be present; selecting a
  missing field is a check error.
- Records are values: they can be bound, passed, and returned
  like anything else.

## Codata literals are records

A codata literal is a record of functions:

```seq
codata Counter { get(): Int, inc(): Int }
with c: Counter = Counter { get = (_): Int -> { !int_add(41, 1) }, inc = (_): Int -> { 42 } } do c.inc()
```

Zero-argument methods are elaborated to one-argument functions
with a dummy `Unit` parameter, so they stay lazy (call-by-name
codata); call sites on a known codata type pass the dummy
automatically.

## Codata values are not plain records in JavaScript

A codata value compiles to a record of functions — an object of
thunks — not a record of fields. The distinction is laziness, and
it is load-bearing: a recursive value such as the empty list

```seq
codata Todo { id(): Int, title(): Str, completed(): Bool }
codata Todos { head(): Todo, tail(): Todos, is_nil(): Bool }
let nil: Todos = Todos {
  head = (_): Todo -> { Todo { id = (_): Int -> { 0 }, title = (_): Str -> { "" }, completed = (_): Bool -> { false } } },
  tail = (_): Todos -> { nil },
  is_nil = (_): Bool -> { true },
}
nil
```

cannot be written with an eager `tail` field: the value would be
read before it exists (a temporal dead zone) or evaluated forever.
The thunk defers the reference until a call site asks for it.

The dummy argument is what keeps that uniformity at the IR level:
every function takes one argument, and the backend cannot tell a
codata method from an ordinary function. Hosts do not pay for it —
`seq js --bindings <file>` generates an accessor module that drops
the dummy, uncurries multi-argument methods and unboxes `Bool`
results, derived from the codata declarations (see
[compiling-to-javascript.md](compiling-to-javascript.md)).

## Lowering

Records become `Empty` / `Extend` / `Select` in EYG-IR — see
[internals/ir-mapping.md](../internals/ir-mapping.md). Codata
values use the same three nodes.
