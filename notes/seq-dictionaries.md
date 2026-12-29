---
name: seq-dictionaries
description: Codata-dictionary ad-hoc polymorphism in seq - dispatch design, primitive instances, and the v1 limitations.
date: 2026-12-29
---

# seq dictionaries

`<>`, `+`, `*`, `-` are not builtins. The checker (`seq/check.gleam`)
rewrites each operator to a dictionary method call and returns the
rewritten expression, so elaboration and lowering only ever see
`Apply(Select(dict, method), args)`:

- `+`/`*` → `Semiring.add` / `Semiring.mul`
- `-` → `Ring.sub`
- `<>` → `Semigroup.append`

## Why codata dictionaries

PureScript-Prelude-shaped classes (Semigroup/Monoid/Semiring/Ring)
are compiler-baked codata declarations with one type parameter.
Dictionaries are plain codata values, so `Monoid` and `Ring`
carry superclass methods directly — no inheritance machinery. This
reuses the existing codata checking, the dummy-argument convention
for zero-arg methods, and the record lowering. No new IR nodes,
effects, or dependencies.

## Instance binding

A user `instance` is checked as a codata literal against the class
and bound by a generated `let __inst_<n>` wrapping the main
expression. All dict vars are pre-bound in the checker env while
bodies are checked (so bodies may dispatch through other
instances), then `order_instances` topologically sorts by which
dict vars each checked body mentions; cycles are check errors.

Primitive instances are `BuiltinDict` nodes, produced only by the
checker and lowered by `lower.builtin_dict` to a record of IR
functions: `ir.add`/`ir.subtract`/`ir.multiply`, the
`string_append` builtin, and nullary dummy-arg fns for
`zero`/`one`/`empty`. `BuiltinDict` carries the class and resolved
type args; `lower` panics on any combination the checker cannot
emit.

## Limitations (v1)

- Zero-argument class methods (`empty`, `zero`, `one`) exist in
  class shapes and instance bodies but are unreachable from user
  code: dictionary variables are generated names. Reaching them
  needs a way to name a class's dictionary (a `with` over a class
  or a term-level class reference) — deferred.
- Generics are shorthands, so dispatch requires a concrete operand
  type; `x + y` with `x: T` is a missing-instance check error.
- `Add`/`Mul` share a precedence level (left-associative), as
  before; `<>` sits between `<` and `-`.
