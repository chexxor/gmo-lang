---
id: flux.surface-syntax
type: entity
owner: delegate
status: current
verified_at: 2026-12-30
verify: "grep -q 'let answer = (_): Int ->' languages/flux/packages/flux_compiler/docs/learn/grammar.md && grep -q '\\\\ {Clock} ->' languages/flux/packages/flux_compiler/docs/learn/grammar.md && grep -q 'class ' languages/flux/packages/flux_compiler/docs/learn/grammar.md && ! grep -qE 'trait |:= ' languages/flux/packages/flux_compiler/docs/learn/grammar.md && cd languages/flux/packages/flux_compiler && gleam test 2>&1 | grep -q '89 passed'"
confidence: high
sources: [languages/flux/packages/flux_compiler/docs/learn/grammar.md, languages/flux/packages/flux_compiler/src/flux/parser.gleam, languages/flux/packages/flux_compiler/src/flux/ast.gleam, .ai-work/flux-syntax/STATE.md]
supersedes: null
superseded_by: null
---

# Flux surface syntax

Flux's surface syntax is aligned with EYG/GMO (Tier 1 + Tier 2,
2026-12-30). The forms a program is written in:

- Top-level definitions are `let name(params): Ret \ {Eff} -> { body }`,
  with the return type optional and placed before the effect row;
  `(_)` is the zero-parameter form. Infix declarations
  (`let infix N name = target`) desugar at parse time and have no
  AST node.
- Comments are `//` only; `--` was dropped outright, not aliased.
- Records use colon fields; match arms and handler clauses are
  `Pattern -> { body }` separated by `|` in source order (first
  matching case wins); bare capitalized words are constructors when
  a `data` declaration declares them.
- Classes are declared with `class` (AST: `ClassDecl`, previously
  `TraitDecl`); instances lower to dictionary records.

The constraint (datalog) syntax is untouched: `road_graph.flux` and
the `constraint` forms did not change.

Lowering identity after the realignment is pinned by
`test/flux/packet_test.gleam`: a golden dump of the IR for every
`pipeline.compile`-Ok source in the suite (49 unique fixtures),
plus a before/after diff in which the before-state is modelled by
reversing every Match's case list (the one documented
old-parser behavior; no pre-realignment parser survives on disk)
and re-running the same check/refine/lower stages. Non-match
fixtures lower byte-identically; match fixtures differ only by
Case-chain order - match cases are now source-ordered (first match
wins) where the old parser reversed them. `bin/agent/gate.sh
flux_compiler` passes with 89 tests.

## Not this

Not the EYG surface syntax itself (`guides/learn/syntax.md` is for
EYG text; Flux is a separate frontend), and not the IR
(`spec/README.md`: the IR is the stable interface). Lowering is
type-erased and unchanged in shape: refinements are checked then
erased, type parameters are erased, and multi-parameter defs curry
right-to-left uniformly.
