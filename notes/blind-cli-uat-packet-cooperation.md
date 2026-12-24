---
name: blind-cli-uat-packet-cooperation
description: Blind CLI UAT report for §8 steps 2-4 - pre-published local packets, persona using only the CLI
date: 2026-12-24
---

# Blind CLI UAT - packet cooperation

Isolated `HOME=/tmp/uat/home`, fresh build of the worktree CLI
(`packages/gleam_cli/dist/eyg-dev`, built from `goal/packet-cooperation`).
No hub contact; fixtures landed with local `bundle` + `add` only.

## Fixtures (pre-published by the operator side)

- `stock` - declaring packet: `add_int`, `add_string`, `show_int`,
  `show_string`, `show_list`. Packed plain, added as `stock`.
- `ledger` - using packet: instances local, holes only at concrete call
  sites (`total(add, 3, 4)`, ...), exports `pantry_total`, `banner`,
  `count_text`, `total`, `describe`. Packed with `--classes tables.json`,
  added as `ledger`.
- `tables.json` - the class table, handed to the persona as a fixture
  (a packet would ship its table; there is no surface syntax for classes).

## Persona phase (CLI only, fixture sources hidden)

1. `eyg eval @stock` - discovered the exports and their shape. Works.
2. Wrote `main.eyg` with `let stock = @stock`, `let ledger = @ledger`;
   `eyg run main.eyg` printed `pantry ledger / 7 / 42 / 42 /
   pantry ledger`, exit 0. `eyg check main.eyg` clean.
3. Wrote a hole-using `own.eyg`: without `--classes` it failed with
   `variable undefined: add` (named, with span); with
   `--classes tables.json` it printed `30done`, exit 0.
4. Re-adding `ledger` was refused: "a record for `ledger` already
   exists; an unkeyed add never overwrites a record", exit 1.

Goal accomplished via the CLI alone.

## Blockers found and fixed

- `eyg bundle` / `eyg add` had no CLI dispatch at all: `pack.gleam` and
  `add.gleam` existed as library functions with tests, but `Args` had no
  variants, so the words fell through to "no such file: .../bundle".
  Wired both into `args.gleam` + `eyg_cli.gleam` (with `--entry`/`--out`
  and `--as` parsing, help records, parse tests). This was the blocker
  that made the UAT impossible until fixed.
- Packing a class-using module that imports its instances locally fails
  at elaboration ("missing reference ./stock.eyg", then "the dictionary
  ... cannot be chosen yet" for polymorphic wrappers). Not a CLI bug:
  pack-time elaboration runs on the entry alone with an empty cache, and
  holes need concrete call sites. The fixture shape above (instances
  local, holes concrete) is what the docs must teach; the docpage does.

## Observations (not blockers)

- `eyg fetch <cid>` consults the hub only; a CID landed by local `add`
  reports "no origin served the module". `eyg eval @<name>` covers
  discovery offline, so the persona never needed `fetch`. Consider a
  local-store fallback for `fetch` in a later pass.
- The installed `~/.local/bin/eyg` (2026-12-21) predates `--classes`
  and `bundle`/`add`; all UAT runs used the fresh worktree build. The
  host binary lags the branch, as `docs/world/traps.md` already records.
