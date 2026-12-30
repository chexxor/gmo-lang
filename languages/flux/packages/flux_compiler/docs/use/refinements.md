---
name: flux refinements
description: Liquid-style decidable refinements on def signatures, checked at build time and erased before lowering.
group: Use
order: 56
languages: FLUX
---
# Refinements

Liquid-style refinements on `let` declarations:

```flux
let inc = (x: {Int | x >= 0}): {Int | v > 0} -> { !int_add(x, 1) }
```

Infix operators declared with `let infix` are usable in refinements
when their target is an arithmetic builtin:

```flux
let infix 4 plus = int_add
let inc = (x: Int): {Int | v >= x plus 1} -> { x plus 1 }
```

`v` is the return value; other names refer to parameters. They are
checked at build time by `src/flux/refine.gleam` and erased before
lowering - a packet contains no trace of them.

## The fragment

Decidable by construction; no SMT search, no fixpoint, no hang:

- **Linear integer arithmetic** - `+`, `-`, multiplication by a
  literal constant, comparisons. Variable-times-variable, division
  and modulo are rejected by name.
- **Structural measures** - `len(x)` / `size(x)` over plain
  variables only.
- **Uninterpreted-function equality** - `==` / `!=` over
  String/Bool values, proved from literal bindings only.

Quantified refinements (`forall`/`exists`), nonlinear terms and
non-structural measures are rejected with a diagnostic naming the
construct.

## How checking works

Every Int variable is tracked as an *affine form* over the def's
parameters, so correlations survive: `v >= x` proves for
`!int_add(x, 1)` because the result form is `x + 1`. Parameter
refinements contribute interval bounds; a linear form is decided by
evaluating its interval and testing the relevant endpoint. Branch
joins keep identical forms and widen anything else to "unknown".

Sound and total: an in-fragment refinement the abstraction cannot
prove is rejected with "cannot prove", never accepted by luck.
