---
name: flux grammar
description: The surface syntax implemented by src/flux/parser.gleam: declarations, types, refinements and constraints.
group: Language
order: 25
languages: FLUX
---
# flux grammar (summary)

Surface syntax implemented by `src/flux/parser.gleam`, aligned with
EYG/GMO forms. Types are erased before lowering; only the shapes
below reach the AST. Line comments are `//`.

## Declarations

```flux
data List[T] { Nil, Cons(T, List[T]) }
eff Clock { def now(): Int }
class Show[T] { def show(x: T): String }
instance Show[Int] { show = (x) -> { !int_to_string(x) } }
constraint RoadGraph { ... }          // see ../use/constraints.md
let name[T] = (p: T, q: {Int | q >= 0}): {Int | v >= 0} \ {Clock} -> { body }
let answer = (_): Int -> { 42 }     // zero parameters: EYG's `_`
let infix 5 plus = int_add          // GMO-style infix declaration
```

- `let` declarations are top-level functions. The effect row
  `\ {Eff, ...}` sits between the parameters and the arrow. The
  return type is optional - omit it and `flux/infer` infers and
  generalises it. Type parameters are surface-only and dropped at
  parse time.
- The signature-only `def` inside `eff` and `class` declarations is
  a declaration, not a binding, so it keeps its form.
- `let infix <prec> <name> = <target>` declares a binary operator
  (higher precedence binds tighter, same precedence associates
  left). It desugars in the parser: `a plus b` becomes
  `!int_add(a, b)`, so lowering never sees infix operators. In
  refinements only arithmetic targets (`int_add`, `int_subtract`,
  `int_multiply`, `int_div`, `int_mod`) are usable.
- Classes and instances lower to dictionary records; there is no
  class machinery in IR.

## Expressions

Nested `let x = e; body`, `if c then a else b`,
`match s { P -> { e } | (_) -> { .. } }` (first matching case wins),
arrow functions `(x, y) -> { e }` and `(_) -> { e }` (zero
parameters), `perform Eff.op(args)`,
`handle body with { op(x, k) -> { h } }` (clause arrows only; handler
semantics are not unified with EYG's `handle`), records
`{f: e, ..base}`, selects `r.f`, lists `[e, ...]`, constructors
`Ctor(e, ...)` or bare `Nil`, built-ins `!int_add(a, b)`, and infix
operators declared with `let infix`. No other infix operators:
comparisons live inside refinements.

## Refinements

```flux
{Int | v >= x + 1 && len(xs) < 10}
```

Grammar (loosest first): `||`, `&&`, comparisons
(`< <= > >= == !=`), `+ -`, `* / %`, `!`, atoms (literals,
variables, measures `len(x)`, parenthesised, `forall`/`exists`).
Declared infix operators join the same precedence table at their
declared precedence. The parser accepts the operators outside the
decidable fragment on purpose, so `flux/refine` can reject them by
name. See [../use/refinements.md](../use/refinements.md).
