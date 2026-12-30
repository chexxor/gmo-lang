# flux_compiler

The flux compiler: a Flix-inspired pure/effectual surface language
that compiles to EYG-IR. flux is a peer language alongside `eyg/`,
`gmo/` and `seq/` (`languages/flux/PURPOSE`); the design record is
[`notes/flux-feature-mapping.md`](../../../../notes/flux-feature-mapping.md).

## Pipeline

```
source text -> lexer + parser (flux/parser) -> check (flux/check)
             -> lowering (flux/lower) -> EYG-IR
```

Every construct lowers to nodes that already exist in `spec/README.md`;
refinements and type parameters are erased before the IR, because IR
has no type nodes.

## Run

```sh
gleam run -m flux_compiler/main -- check path/to/program.flux
```

## Test

```sh
gleam format --check src test
gleam build --warnings-as-errors
gleam test
gleam test --target javascript --runtime bun
```
