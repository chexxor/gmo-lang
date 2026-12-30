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
expected type (annotations, function bodies, `match` arms).
`check_program` returns the macro-expanded main expression; the
pipeline lowers the returned text, not the original source.

## Rules

1. **`let` annotations are optional.** A binding with an annotation
   is checked against it; without one, the checker infers the
   type from the value. Recursive `let`s still need an annotation,
   because the lowering encodes self-reference through a Z
   combinator, which needs the type to build.
2. **Generics are shorthands.** `TVar` unifies with anything at
   each use site; there is no constraint solving and no inference
   of type arguments.
3. **Codata types resolve method names.** A call `c.m()` on a
   known codata type `T` checks the method against `T`'s declared
   signature; unknown methods are check errors.
4. **Data constructors take at most one argument.** A `match`
   without an `| (_) -> { ... }` else arm must cover every
   constructor of the scrutinee's data type; exhaustiveness is
   checked, not assumed.
5. **Linearity (use-once).** A `let linear x = ...` binding must
   be used exactly once; zero or two uses are check errors.
   Linearity is checked after macro expansion, so a macro that
   duplicates a linear argument fails at the call site.
6. **Record fields are closed.** Selecting a field that the
   record does not have is a check error.
7. **Classes are checked codata literals, not dispatch tables.**
   Prelude classes (`Semigroup`, `Monoid`, `Semiring`, `Ring`)
   are compiler-baked codata declarations with one type
   parameter; `Monoid`/`Ring` carry their superclass methods
   directly, since dictionaries are plain codata values. Each
   user `instance` is checked as a codata literal against its
   class and bound by a generated `let` wrapping the main
   expression, independently of declaration order; a cycle between
   instances is a check error. There is no operator dispatch: an
   infix operator is an ordinary user-land function declared with
   `let infixl|infixr|infix N name = ...`, and `!name(args)`
   applies an EYG builtin directly. Zero-argument class methods
   (`empty`, `zero`, `one`) exist in class shapes and instance
   bodies but are not reachable from user code — dictionary
   variables are generated names.
8. **Foreign handles are opaque.** A `foreign` type has no
   constructors and no fields: selecting a field on a handle is a
   check error, and only `host` methods produce or consume
   values of the type. A host name is a constant for the
   `__seq_host` record, so `Host.method` lowers to an ordinary
   field access. Host method names must be unique across all
   `host` declarations (they share one record), and foreign/host
   names may not collide with `data`/`codata` types.

## Pitfalls

- A bare-variable `match` needs parentheses — `match (todos) { ... }`
  — because `name {` starts a codata literal. (The parser only
  treats a capitalized name followed by `{` as a codata literal,
  so this is belt and braces, not a requirement.)
- Recursive `let` requires an annotation (see rule 1).

Tests pin each rule in `test/seq/pipeline_test.gleam` and
`test/seq/golden_test.gleam`; the linearity rule has a mutation
proof in `scripts/mutation-check-seq.mjs`.
