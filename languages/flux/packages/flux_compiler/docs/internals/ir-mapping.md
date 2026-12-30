---
name: flux IR mapping
description: How every flux construct lowers to existing EYG-IR nodes, or is erased before lowering.
group: Semantics
order: 611
languages: FLUX
---
# IR mapping

Every flux construct lowers to existing EYG-IR nodes, or is erased
before lowering. The full verdict table (adopt / transform / reject
with IR evidence) is `notes/flux-feature-mapping.md`.

| flux | EYG-IR |
| --- | --- |
| data constructors / match | `tagged` / match |
| records, `{f: e, ..base}` | record / extend |
| arrow functions, application, `let` | lambda, apply, let |
| infix operators (`let infix`) | builtin (desugared in the parser) |
| `if` | match on `True`/`False` |
| `perform Eff.op` | `perform "Eff.op"` |
| `handle ... with` | `Handle` + handler function |
| `!builtin` | builtin |
| classes / instances | dictionary records (transform) |
| type parameters, refinements, effect rows | erased (no type nodes in IR) |
| `constraint` | `{facts, query}` record + `!fix` fixpoint (transform) |
