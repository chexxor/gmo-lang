---
id: flux.compiler
type: entity
owner: delegate
status: current
verified_at: 2026-12-30
verify: "cd languages/flux/packages/flux_compiler && gleam test 2>&1 | grep -q 'passed, no failures' && grep -q 'pub fn refine' src/flux/refine.gleam && grep -q 'pub fn lower_constraint' src/flux/datalog.gleam"
confidence: high
sources: [languages/flux/PURPOSE, languages/flux/packages/flux_compiler/src/flux/pipeline.gleam, languages/flux/packages/flux_compiler/src/flux/refine.gleam, languages/flux/packages/flux_compiler/src/flux/datalog.gleam, notes/flux-feature-mapping.md]
supersedes: null
superseded_by: null
---

# flux: a Flix-inspired sibling language compiling to EYG-IR

`languages/flux/` is a peer of `languages/eyg/`, `languages/gmo/` and
`languages/seq/` - a frontend only, not a package inside any of them.
The pipeline is parser -> `flux/check` (names, effect rows, Datalog
range-restriction) -> `flux/refine` (decidable-fragment refinements,
erased afterwards) -> `flux/lower` to existing EYG-IR nodes.
Constraint declarations elaborate to an ordinary IR record
`{facts, query}` with a `!fix` fixpoint evaluator, so a constraint
packet is importable by EYG, GMO and SEQ programs with no flux-specific
machinery. The feature-mapping note records every Flix feature
adopted, transformed or rejected with the IR limitation that decided
it.

## Not this

Not a Flix port: the name is `flux` precisely to avoid claiming
compatibility with https://flix.dev. Not a home for new effects or IR
nodes - every construct lowers onto existing nodes or is erased.
Refinement checking is a frontend pass over affine forms; it makes
no solver call and cannot hang (structural recursion only).
