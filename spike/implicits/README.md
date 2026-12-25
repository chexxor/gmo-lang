# Spike: implicits — second research pass

Throwaway Gleam models for the open questions in
`notes/implicits-modular-plan.md` and
`notes/implicits-fomega-coherent-plan.md`. Nothing here is wired
into any shipped package; results are recorded in the plan notes'
"Second pass" sections. Inventory: `notes/implicits-open-questions-inventory.md`.

Run:

```sh
cd spike/implicits
gleam format --check src test
gleam build --warnings-as-errors --target javascript
gleam test --target javascript --runtime bun
```

(17 tests passed, 0 failures, 2026-12-25.)

## Models

- `src/spike/termination.gleam` (M3) — `Show_list` strips one
  `List` layer, `Show_it` strips none. Strictly-smaller accepts
  `Show_list(Show_list(Show_int))` and rejects `Show_it` as
  `Termination`; fuel accepts the former and reports the latter
  as `OutOfFuel` — exhaustion is a distinct outcome.
- `src/spike/order.gleam` (M2) — `sqrt` has one candidate,
  `double` two. Left-to-right (outer first) resolves
  `sqrt(double x)` and rejects `double(sqrt x)` as `Ambiguous`;
  the breadth-first variant falls back to arguments first and
  accepts both. The asymmetry is an ordering choice.
- `src/spike/scope.gleam` (M4/M6) — precedence
  `Local > Table > Published`; two `Published` entries under one
  name are `Ambiguous` (mirrors `Failure.Ambiguous`).
- `src/spike/kinds.gleam` (F1) — kinding for `*` and `κ → κ`
  over type operators with `Lam` binding; `List(Integer) : *`,
  bad application is an error.
- `src/spike/least_depth.gleam` (F5/F4) — least-depth `⊩ ↝`
  search: unique minimal derivation resolves, a tie is
  `Ambiguous`, a derivation deeper than the bound is
  `FuelExhausted` (distinct from `NoDerivation`).

## Answered by analysis, not spike

- M1 (class declarations): the table is already the published
  form — `opt_in.elaborate_tree` pins it by CID/lockfile.
- M5 (effects in instances): `elaborate`'s second inference pass
  re-checks the rewritten program; effect rows come from
  `unify.gleam#rewrite_effect`.
- F2 (effects × context functions), F3 (retire class pass):
  analysis of `handle` typing, `rewrite_effect`, and the two
  algorithms (hole naming vs `⊩ ↝`).
