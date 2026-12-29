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
with c: Counter = Counter { get = fn(): Int { 41 + 1 }, inc = fn(): Int { 42 } } do c.inc()
```

Zero-argument methods are elaborated to one-argument functions
with a dummy `Unit` parameter, so they stay lazy (call-by-name
codata); call sites on a known codata type pass the dummy
automatically.

## Lowering

Records become `Empty` / `Extend` / `Select` in EYG-IR — see
[internals/ir-mapping.md](../internals/ir-mapping.md). Codata
values use the same three nodes.
