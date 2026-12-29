---
name: seq pipeline
description: The staged seq compiler pipeline: lex, parse, expand, check, elaborate, lower to EYG-IR.
group: Semantics
order: 600
languages: SEQ
---
# seq pipeline

the stages run in a traditional order and
each consumes only the previous stage's output, so a stage can be
tested, snapshotted and mutated independently. Driver:
`src/seq/pipeline.gleam`.

```
source ─▶ lex/parse ─▶ macro expansion ─▶ type check ─▶ elaborate ─▶ lower ─▶ EYG-IR
         seq/parser    seq/check          seq/check      seq/elaborate  seq/lower
```

1. **Lex/parse** (`seq/lexer`, `seq/parser`) - surface AST with spans.
2. **Macro expansion** (`seq/check`) - hygienic: binders and their
   references are alpha-renamed at expansion time. Later stages never
   see macro syntax.
3. **Type checking** (`seq/check`) - bidirectional checking plus the
   linearity (use-once) check. Generics are shorthands: `TVar`
   unifies with anything. Checking also *rewrites*: `+`, `*`, `-`
   and `<>` become dictionary method calls, and user instances are
   checked as codata literals and bound by generated `let`s around
   the main expression, in dependency order. Host names (`host`
   declarations) rewrite to the `__seq_host` record constant, so
   host methods lower to ordinary field accesses.
4. **Elaboration** (`seq/elaborate`) - desugars `with` to `let`,
   `if` to a case on the Bool tag, and adds the dummy `Unit`
   parameter to zero-argument codata methods.
5. **Lowering** (`seq/lower`) - emits EYG-IR only; no new IR nodes.

The pipeline lowers `check_program`'s *returned* (macro-expanded)
main expression, not the original text.
