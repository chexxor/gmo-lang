# Formalization gaps — state (updated 2026-12-27)

Goal: my59o2ib-pjkhk7. Second auditor rejection reworked: stale count prose
fixed everywhere and a fragment `doUnifyF`/`unifyWithBindingsF` bound proved;
both gates pass at 230 theorems. The general `unifyWithBindingsF`/`doUnifyF`
bound remains blocker FUEL-GENERAL (see below).

## Done (committed)
- 7c81c0f9: rebuilt 10 theorems (195 total, 4901 lines), counts re-derived.
- e565d672: check_citations.sh resolves bracket-style `name` [`NNN`] citations; mutation-proved.
- 2ae18f48: 10 new theorems (205 total, 5097 lines, 30 inductives, 138 defs) —
  flattening (`annotateInferE_head`, `firstPassInferE_map`), `AcyclicStore` preservation,
  `occursF_fuel_bound_empty` (strict `sizeList < k`; the `≤` form was false at `k=0`),
  `RestrictedTyping` and `p9_restricted_lambda`. Blob shas re-cited for a0ae3830's
  Remove-node changes (all in catch-all / unmirrored `prim`-arm parts). `check.sh` and
  `check_citations.sh` exit 0.

## Auditor rejection — reworked (2026-12-27, uncommitted at time of writing)
1. Blocker file cited at a path that did not exist — this file now exists and is tracked.
2. Fuel bound only the empty-store case — now `occursF_fuel_bound_stratified`:
   a `StratifiedStore ρ` rank invariant (strictly decreasing along bound edges),
   preserved by `dictInsert` unbound and bound inserts, and a `B ^ (ρ k + 1)`
   potential (`pot`/`potList`) that every `occursStep` strictly decreases
   (`occursStep_pot_lt`). The empty-store bound remains as the special case.
   `unifyWithBindingsF`/`doUnifyF` stay blocker FUEL-GENERAL.
3. `p9_restricted_lambda` ignored its hypothesis — superseded by
   `p9_restricted_lambda_derivation` (derivation's body type is the arrow's
   result type, via `ValTy.closureTyGen`, and the lambda derivation is also a
   conclusion), plus `p9_restricted_core_sound`: soundness for the core
   fragment (`CoreTyping`: var/lambda/let_) by induction on the derivation.
4. Flattening evidence only head/expr-projection — now
   `annotateInferE_head_fields`: the head node's outcome/type are `inferE`'s
   own output fields, effect and scope the pass arguments.
- Also fixed a dead pattern in `check_citations.sh`: the bracket-citation
  extraction grep never matched the `` `name` [`NNN`] `` form in use; it now
  does (116 name citations checked, planted stale citation exits non-zero).
- Counts re-derived everywhere: 5642 lines, 227 theorems, 144 defs, 31
  inductives; axiom distribution 8/48/44/126/1.

## Proved since (2026-12-27, second rework)
- `doUnifyF_fuel_bound_empty_noTail` / `unifyWithBindingsF_fuel_bound_empty_noTail`:
  fuel `> pairSize` suffices on the empty store for worklists with no
  `var`/`rowExtend`/`effectExtend` types (every step is a structural split
  or a failure; `step_empty_noTail` rules out `stuck`).
- All stale count prose re-derived: 6220 lines, 230 theorems, 146 defs,
  31 inductives; axiom distribution 8 none / 48 `[propext]` / 44
  `[propext, Quot.sound]` / 129 all three / 1 `[Quot.sound]` (222 named).

## Blockers (named)
- FUEL-GENERAL: fuel bound for `unifyWithBindingsF`/`doUnifyF` under a general
  acyclic store. Proved slices: `occursF` (stratified-store bound above) and
  `doUnifyF`/`unifyWithBindingsF` on the empty store with no tail/var types.
  Remaining obstruction: binding/expanding store entries needs a chain-rank
  potential through `rewriteRowF`/`rewriteEffectF`, whose `mono` fresh
  bindings are not rank-preserving for a fixed rank function; not attempted
  beyond the fragment above. Re-examined 2026-12-27 (commit 53c89afe): the
  general proof reduces to a well-founded rank on the binding graph — bound
  expansion replaces a var by its binding, whose bound vars must have
  strictly smaller rank under acyclicity; structural splits decrease the
  sum of resolved type sizes. Needs an inductive acyclicity predicate plus
  a rank function defined by well-founded recursion, then a lexicographic
  measure on (unbound vars, resolved-size sum, rank multiset). Not a
  local fix; scoped as its own milestone or out of scope by /goal-tweak.
- P9-APPLY: restricted P9 `apply` case needs the closure's body typing and
  captured env consistency, which `ValTy` does not record.
- Pre-existing concurrent WIP in the working tree (guides, packages) is not part of
  this goal's changes.
