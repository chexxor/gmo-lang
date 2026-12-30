---
name: flux pipeline
description: The staged flux compiler pipeline: parse, check, refine, lower to EYG-IR.
group: Semantics
order: 610
languages: FLUX
---
# flux pipeline

```
source text
  -> flux/parser    lexer + parser, surface AST
  -> flux/check    names, effect rows, constraint range-restriction
  -> flux/refine   decidable-fragment refinement checking (erased)
  -> flux/lower     EYG-IR; constraint decls via flux/datalog
```

`src/flux/pipeline.gleam` is the driver. Each stage is tested
independently (`test/flux/`), and the interpreter round-trip tests
run lowered IR through `eyg/interpreter/expression` to prove the
lowering is executable, not just well-formed.

## Stage notes

- **parser** - `//` line comments; multi-character symbols
  `..` and `->`. Top-level `let infix`
  declarations are stripped into an operator table by a pre-pass;
  infix operators and match/clause arrows desugar to builtins and
  nested lambdas, so no later stage sees them. A bare capitalized
  word is a constructor when a `data` decl declares it, otherwise
  a variable.
- **check** - name resolution, declared-effect sanity, Datalog
  range-restriction, plus Hindley-Milner inference (`flux/infer`)
  and structural-recursion checking (`flux/terminate`).
  A let-def may omit its return type (`ret: None` in the AST):
  `build_env` then installs a placeholder scheme (a fresh type
  variable, not yet generalised) so the def can call itself while
  its type is derived, and `check_defs` infers the body freely,
  unifies the placeholder with the inferred function type, and
  generalises afterwards. Two limits follow from that order:
  generalisation is whole-def and post-hoc, so polymorphic
  recursion - a def calling itself at different types within one
  body - is rejected by the occurs/unify check on the shared
  placeholder, and unannotated parameters get fresh variables
  with no "ambiguous type" diagnostic if no use site pins them
  down (lowering is type-erased, so the def still compiles).
  Annotated defs instead have their body checked against the
  declared signature.
- **refine** - see `../use/refinements.md`. Affine-form abstract
  interpretation; structural recursion only.
- **lower** - records, match, if, arrow functions, let, perform /
  handle, builtins; classes become dictionary records; `TRefined`
  unwraps to its base.
- **datalog** - facts/rules to `{facts, query}` via `!fix`;
  derivation is monotone, so length-equality is a sound stop test.
