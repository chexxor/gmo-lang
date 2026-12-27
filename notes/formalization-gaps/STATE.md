# Formalization gaps — state (updated 2026-12-27)

Goal: my59o2ib-pjkhk7. FUEL-GENERAL is closed (see "Landed since" below):
`doUnifyF_ne_outOfFuel` and `unifyWithBindingsF_ne_outOfFuel` prove no
`.outOfFuel` under `StrongAcyclic` at 446 theorems, both gates exit 0.
The remaining named blocker is P9-APPLY (see below).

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
   `unifyWithBindingsF`/`doUnifyF` stayed blocker FUEL-GENERAL at this
   rework — superseded by the `Ppot` assembly in eb45c82c (see Blockers).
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
- All stale count prose re-derived: 6278 lines, 231 theorems, 146 defs,
  31 inductives; axiom distribution 8 none / 48 `[propext]` / 45
  `[propext, Quot.sound]` / 129 all three / 1 `[Quot.sound]` (223 named).

## Landed since (2026-12-27, Option B funded)
- `Ppot` fuel-bound assembly (eb45c82c): `step_cont_shape`, `step_cont_ws_le`,
  `growM` bounds, `BoundsM_mono_M`, `step_cont_P_lt` (strict `Ppot` decrease
  across a `.cont` step) and `doUnifyF_ne_outOfFuel` /
  `unifyWithBindingsF_ne_outOfFuel` — no `.outOfFuel` under `StrongAcyclic`.
  Counts re-derived everywhere: 446 theorems, 22319 lines, last block 261,
  axiom distribution 8/66/131/241. Both gates exit 0.
- `rankF` stability + `stratified_via_rankF` (cd42a296): the deduplicated
  reach-set length bound, rank stability at fuel `>= dictSize s + 1`, and
  `StratifiedStore (fun i => rankF (dictSize s + 1) s i) s`. Tech-debt item 1 closed.
- `step_pot_lt` (8cc209f4): `pairPot`/`RewriteHead`, `pot_pos`,
  `pairPot_cons_drop`/`replace_left`/`replace_right`, `mem_of_dictGet_bound`,
  `step_unbound_nonvar` - 7 theorems, 260 -> 267, axiom-clean. Under `1 <= B`,
  `StratifiedStore rho s`, `maxBoundTySize s < B`, a `.cont` step either
  strictly decreases `pairPot rho B` or rewrites a row/effect head
  (`RewriteHead` right disjunct - the rewrite fresh-extend case genuinely
  increases `pot`, so a single pot-decrease claim is false). Tech-debt item 2 closed.

## Blockers (named)
- FUEL-GENERAL: CLOSED 2026-12-27 (commit eb45c82c). The general bound is
  proved via a decreasing `Ppot` potential (per-step rank
  `rankF (dictSize s + 1) s`, re-derived per store, with a `psi` store term
  and a `C * (D - boundCount s)` slack term), `step_cont_P_lt` decreasing it
  across a `.cont` step, and induction on fuel with `growM` type-size
  bounds: `doUnifyF_ne_outOfFuel` and `unifyWithBindingsF_ne_outOfFuel`.
  The `(pairPot, extCount)` impossibility below was circumvented, not
  refuted: `Ppot` charges rewrite growth against the `boundCount` slack
  (a binding step increments `boundCount`) and the `psi` term, instead of
  trading `pairPot` against `extCount`.
- P9-APPLY: restricted P9 `apply` case needs the closure's body typing and
  captured env consistency, which `ValTy` does not record.
- Pre-existing concurrent WIP in the working tree (guides, packages) is not part of
  this goal's changes.

## Tech debt (Option C probe, 2026-12-27)

Bounded attempt outcome: `pot_bound_expansion` landed (231 theorems, 6278
lines) — the bound-expansion case of a `pot`-based step lemma, proved against
the existing `StratifiedStore`/`pot` machinery. The fuelled-rank route was
tried first and abandoned: `rankF k j < rankF (k+1) i` holds trivially from
membership, but stability of the rank under store growth is the hard part,
and the existing `StratifiedStore` + `pot` already handles the count problem
via `B ^ (ρ k + 1)` weights. Remaining debt, in dependency order:

1. **StratifiedStore preservation under binding steps (the real blocker).**
   `occursF` success only rules out self-occurrence; it does not show the new
   edge `i ↦ t` satisfies `ρ k < ρ i` for all `k ∈ varsOf t` under a fixed `ρ`.
   Needs either a `ρ` derived from the final store (with a stability lemma:
   ranks at fuel ≥ store size do not change when unbound entries are added)
   or a stronger invariant carried through `step`. Trigger: any attempt at
   the general bound; owner: whoever funds the rank formalization.
   Landed 2026-12-27 (239 theorems, 6455 lines, both gates exit 0):
   `rankF` (fuelled binding-graph rank), `rankF_mono`, `rankF_edge`, `maxList`,
   `reachList`, `reachList_mono`, `reachList_child_subset` (needs the +1 fuel
   gap), `Reach`/`cycle`/`StrongAcyclic`, `reachList_mem_reach_or_eq`, and
   `not_mem_reachList_of_acyclic` — all `#print axioms [propext, Quot.sound]`.
   Remaining for this item: a deduplicated reach-set length bound
   (`unique (reachList (dictSize s + 2) s i)` length ≤ `dictSize s + 1`,
   needs a distinct-keys invariant on the store plus a subset-length lemma for
   the file's custom `unique` — probed 2026-12-27, no `List.unique` in core,
   so it must be proved from `uniqueFrom`/`elemB`), then `rankF` stability
   at fuel ≥ `dictSize s + 1` via child reach-set strictness, then
   `StratifiedStore (fun i => rankF (dictSize s + 2) s i) s`. The stability
   step is the named blocker; a `Nat.le_induction` attempt fails because the
   base case needs the child equality at fuel `dictSize s - 1`, one step
   below the induction hypothesis.
2. **`step_pot_lt` for the unify `step`.** Structural splits follow from the
   existing `pot_arrow`/`pot_list`/… lemmas; bound expansion is now
   `pot_bound_expansion`; binding (`dictInsert` of `bound t2`) needs (1);
   `rewriteRowF`/`rewriteEffectF` cases need `maxBoundTySize` preservation
   under `mono` fresh `unbound` inserts plus a potential statement for the
   rebuilt tails. Trigger: after (1).
3. **Fuel-bound assembly (DONE 2026-12-27, commit eb45c82c).** Induction
   on fuel from `step_pot_lt` (the `occursF_fuel_bound_stratified` pattern,
   `pairPot < k` hypothesis), then `unifyWithBindingsF` via `doUnifyF` on a
   singleton worklist. Sub-problem (a) - fuel-bounded rewrites - is closed
   by `rewriteRowF_ne_outOfFuel` / `rewriteEffectF_ne_outOfFuel` (b0bca8b3):
   fuel `> pot rho B ty` suffices under a stratified store, by induction on
   fuel (bound edges decrease `pot` via `pot_bound_expansion`; tail descent
   via `pot_rowExtend`/`pot_effectExtend`). Remaining: (b) rank stability
   under *bound* inserts: `step` binds `dictInsert s' i (Binding.bound t2)`
   only after `occursF` succeeds, and `occursF` success does not give
   `rho k < rho i` for `k in varsOf t2` under a fixed `rho`, so the `pairPot`
   comparison across a binding step needs either a stronger invariant
   carried through `step` (e.g. a bound on `rho` of unbound indices that
   may be bound) or a `rho` re-derived from the new store with a stability
   lemma for the indices that matter; plus the `RewriteHead` output bound:
   `pairPot` of the worklist a successful rewrite emits, in terms of the
   input worklist. Trigger: fund a new milestone for (b) + the output
   bound, or `/goal-tweak` criterion 4 (only the user can amend the
   objective). Status after b0bca8b3: both gates exit 0 in a clean worktree
   at cd42a296 plus the change (first `check_citations.sh` run in a fresh
   worktree fails on the corpus build cache; a re-run passes); this task was
   then closed by the `Ppot`/`growM` assembly in eb45c82c. The checkpoint
   attempt below was rejected with a
   reason, so the next milestone starts from the failure: a `DomUnbound`
   invariant - every unbound index `i` dominates (`rho k < rho i` for) every
   index occurring in a bound type or in the worklist - is exactly what
   binding steps need (`stratified_dictInsert_bound` already exists under
   that hypothesis), and it is preserved by bound expansion and structural
   splits, but it is broken by `mono` fresh inserts in rewrite extends: a
   fresh index has `rankF` 0 (no bound edges yet), the *lowest* rank, while
   binding it later needs it to be the *highest* relative to the type bound
   to it. Re-deriving `rho` as `rankF` of the new store repairs
   stratification for the new store but breaks the cross-step `pairPot`
   comparison, since `rankF` is monotone non-decreasing under bound inserts,
   so `pot rho' t >= pot rho t`. The assembly therefore needs a measure
   that is not a single fixed-`rho` `pairPot` - e.g. a lexicographic measure
   over (rewrite fuel, unbound count, `pairPot`) or a `rho` with a separate
   dominance bound for fresh indices.
4. **P9-APPLY.** Needs closure body typing and captured-env consistency
   recorded in `ValTy` (currently absent); a mirror change, not just a
   theorem. Trigger: a session willing to extend `ValTy` and its
   `doInfer`/`eval` constructors. Until then P9 is stated with `apply`
   excluded as a named blocker.

## Assembly obstruction — potential in `(pairPot, extCount)` alone cannot work (2026-12-27, verified against HEAD 8c2cec25)

`step_pot_lt` gives a `.cont` step either `pairPot` strictly down, or a
`RewriteHead`. The two rewrite sub-cases trade the two resources against
each other, with worst-case deltas that do not compose into any decreasing
potential `f(pairPot, extCount)`:

- **Bound expansion** (rewrite recurses on a `Bound ty'`): `pot_bound_expansion`
  gives only `pot ty' < pot (Ty.var false j)` — a drop of ≥ 1 — while
  `tySize ty' ≤ maxBoundTySize s < B` (`tySize_le_maxBoundTySize`) and
  `extCount ty' ≤ tySize ty'`, so `extCount` can rise by up to `B - 1`
  (and one more from the rewrite's own recursion, ≤ `2(B - 1)` total).
  Trade: `pairPot −1`, `extCount +2B`.
- **Fresh extend** (unbound var): `rewriteRowF_ok_pot_bound` /
  `rewriteEffectF_ok_pot_bound` give output `pot ≤ 2·(1 + B^(M+1))`
  (resp. `3·`) against an input `pot ≥ 1`, while the head constructor
  is consumed: `pairPot +2C`, `extCount −1`, with `C = 1 + B^(M+1)`.

For a decreasing `f` one would need both `f(p + 2C, e − 1) ≤ f(p, e) − 1`
and `f(p − 1, e + 2B) ≤ f(p, e) − 1`. Alternating one fresh and one bound
step (both legal while `p ≥ 1`) gives `p` and `e` both `→∞` while `f`
drops by ≥ 2 per cycle — impossible for `f ≥ 0`. The same argument kills
every linear `α·pairPot + β·extCount`. What is needed is a third resource
that fresh steps consume and bound expansions do not replenish (e.g. a
count of bound entries / var occurrences that a bound expansion removes
from the worklist), or a `ρ` re-derived per step via `rankF` stability
plus an accounting that charges rewrite fuel separately from `doUnifyF`
fuel. Neither was built; `fuel-bound-assembly` was closed instead by the
`Ppot` potential of commit eb45c82c (per-step `rankF` re-derivation plus
`psi` and `boundCount` slack), not on the rewrite bounds (landed,
`8c2cec25`).
