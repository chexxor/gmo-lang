---
name: seq type checker
description: How seq/check checks types, generics and linearity - the rules and their pitfalls.
group: Semantics
order: 620
languages: SEQ
---
# seq type checker

Why this document exists: when the checker rejects a program, the
message names a rule. This page states those rules, in the order
the checker applies them, so a rejection is diagnosable without
reading `src/seq/check.gleam`.

## Checking strategy

The checker is bidirectional: some positions are *synthesized*
(the checker computes a type) and some are *checked* against an
expected type (annotations, function bodies, `case` arms).
`check_program` returns the macro-expanded main expression; the
pipeline lowers the returned text, not the original source.

## Rules

1. **`let` needs an annotation.** Every `let` binding carries a
   type, so checking is always against a known expected type.
2. **Generics are shorthands.** `TVar` unifies with anything at
   each use site; there is no constraint solving and no inference
   of type arguments.
3. **Codata types resolve method names.** A call `c.m()` on a
   known codata type `T` checks the method against `T`'s declared
   signature; unknown methods are check errors.
4. **Data constructors take at most one argument.** A `case`
   must cover every constructor of the scrutinee's data type.
5. **Linearity (use-once).** A `let linear x = ...` binding must
   be used exactly once; zero or two uses are check errors.
   Linearity is checked after macro expansion, so a macro that
   duplicates a linear argument fails at the call site.
6. **Record fields are closed.** Selecting a field that the
   record does not have is a check error.

## Pitfalls

- A bare-variable `case` needs parentheses — `case (todos) { ... }`
  — because `name {` starts a codata literal.
- Recursive `let` requires an annotation; the lowering encodes
  self-reference through a Z combinator, which needs the type to
  build.

Tests pin each rule in `test/seq/pipeline_test.gleam` and
`test/seq/golden_test.gleam`; the linearity rule has a mutation
proof in `scripts/mutation-check-seq.mjs`.
