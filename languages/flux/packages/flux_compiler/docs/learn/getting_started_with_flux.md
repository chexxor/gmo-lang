---
name: Getting started with flux
description: Compile your first flux constraint packet through the pipeline, from zero to EYG-IR.
group: Start here
order: 12
languages: FLUX
---
# Getting started with flux

flux is a Flix-inspired surface language that compiles to EYG-IR.
It is a peer of `eyg/`, `gmo/` and `seq/` - a frontend only; packets
it produces are ordinary IR modules, importable from any ecosystem
language. Design record: `notes/flux-feature-mapping.md`.

## The pipeline

```
source -> flux/parser -> flux/check -> flux/refine -> flux/lower -> EYG-IR
```

Each stage consumes only the previous stage's output and is tested
independently. Refinements are checked between check and lowering
and erased before IR exists.

## A first program

```flux
let inc = (x: {Int | x >= 0}): {Int | v > 0} -> { !int_add(x, 1) }
!int_add(41, 1)
```

The return refinement `v > 0` is proved at build time from the
parameter bound and the affine form of the body; nothing of it
survives into the packet. The return type may be omitted
(`let inc = (x: {Int | x >= 0}) -> { !int_add(x, 1) }`), in which
case inference derives and generalises it.

## Where to look next

- [grammar.md](grammar.md) - the surface syntax.
- [../use/refinements.md](../use/refinements.md) - the decidable
  refinement fragment.
- [../use/constraints.md](../use/constraints.md) - first-class
  Datalog constraint modules and packet interop.
- [../internals/pipeline.md](../internals/pipeline.md) - stage by
  stage.
