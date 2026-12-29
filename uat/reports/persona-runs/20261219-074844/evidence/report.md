# Report — Integrator persona run

CLI: `/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr` (`$CLI`), `EYG_ORIGIN=http://127.0.0.1:1` on every command, HOME=`/tmp/eyg-uat-integ-20261219-074844/home`. Work dir: `/tmp/eyg-uat-integ-20261219-074844/work`.

## Summary

| Outcome | Verdict | Axis |
|---|---|---|
| I1 host answer surface (externs) | RESOLVED | FIRST-TRY |
| I2 compile to a target | RESOLVED | FIRST-TRY |
| I3 split probe | RESOLVED (trace recorded; recommendation EXPERIMENTER-SPLIT) | AFTER-DEAD-END |

No FAILED or BLOCKED outcomes. No breach of the non-reading rule is known (only `guides/learn/**`, `guides/use/**`, `guides/build/**` and the fixture were read).

## I1 — RESOLVED

First doc: `guides/build/extern.md`. Both answers printed `[sent] Receipt for ada@example.com | AUTH-2500`, exit 0. No answers: exit 1, first line `error: tried to run a todo`. One answer (`charge` only): exit 1, first line `link error: undefined symbol: send_receipt`. All match the guide.

## I2 — RESOLVED

First doc: `guides/build/ffi_overview.md`. Pure `dollars_to_cents` (×100, called with 1350) compiled exit 0 to redirected stdout (`work/pure.js`); `bun work/pure.js` exit 0. `perform StandardOut("x")` refused: exit 1, first line `error: StandardOut is not an effect this runtime compiles`, stdout empty — matches documented `{Alert, Log}` boundary.

## I3 — trace and recommendation

Experimenter path: `embedding_in_gleam.md` (install → pure program via `interpreter/expression` → first effect `Log` → `touch_grass/fetch` → type inference) → `extern.md` `loam/link`. Wall: install list omits `loam`; `link.plan(..., source.Inline, ...)` and filled-IR evaluation never defined in build tier.

Integrator path: `ir_backends.md` (contract, existing backends) → `guides/internals/ir.md` wall / `languages/gmo/packages/gleam_ir/.../tree.gleam` + `spec/` → `implementing.md` (four conformance suites). Wall: node taxonomy is behind the internals tier.

Recommendation: **EXPERIMENTER-SPLIT** (see decision-log.md for evidence).
