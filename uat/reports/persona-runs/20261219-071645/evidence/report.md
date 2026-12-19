# Integrator report

All three outcomes RESOLVED. No FAILED/BLOCKED outcomes. I3 recommendation: **EXPERIMENTER-SPLIT**.

## I1 — externs (CLI `--answer`) — RESOLVED / FIRST-TRY
Guide: `guides/build/extern.md` "From the command line". CLI: `$CLI=/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr`, `EYG_ORIGIN=http://127.0.0.1:1`, fixture `uat/harness/fixtures/checkout_extern.eyg`.
- Both answers: `$CLI run --answer 'charge=(amount) -> { !string_append("AUTH-", !int_to_string(amount)) }' --answer 'send_receipt=(text) -> { !string_append("[sent] ", text) }' checkout_extern.eyg` → exit 0, `[sent] Receipt for ada@example.com | AUTH-2500`
- No answers: `$CLI run checkout_extern.eyg` → exit 1, first line `error: tried to run a todo`
- One answer (charge only): `$CLI run --answer 'charge=...' checkout_extern.eyg` → exit 1, first line `link error: undefined symbol: send_receipt`
All three matched the guide.

## I2 — compile to JS — RESOLVED / FIRST-TRY
Guide: `guides/build/ffi_overview.md`. `compile` writes JS to stdout (no --out), so artifact was captured by redirection.
- Pure `let dollars_to_cents = (dollars) -> { !int_multiply(dollars, 100) }` + `dollars_to_cents(1350)`: `$CLI compile pure.eyg > work/pure.mjs` → exit 0; `bun pure.mjs` → exit 0, no output (no output surface).
- `$CLI compile -c 'perform StandardOut("x")'` → exit 1, first line `error: StandardOut is not an effect this runtime compiles`, hint: compiled surface is `Alert, Log` — exactly as documented.

## I3 — split probe — EXPERIMENTER-SPLIT
Experimenter walls at hex registry fetch and `loam/link` (never installed/defined). Integrator walls at `guides/internals/ir.md`, `spec/`, and source — no IR node taxonomy in the build tier. See decision-log.md for both traced paths, walls, shared pages and doc verdicts.
