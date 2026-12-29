# Blind CLI UAT — packet cooperation (§8 steps 2–4)

A re-runnable, CLI-only UAT. The persona side uses only the CLI and
the fixture sources in `fixtures/`; fixtures are landed with local
`bundle` + `add` only — no hub contact, no implementation code read,
no docpage answers.

## Fixtures

- `stock.eyg` — class-declaring packet: plain `add_int` / `add_string`
  functions in an export record.
- `ledger.eyg` — class-using packet: local `monoid_int` /
  `monoid_string` instances, holes only at concrete call sites
  (`combine(monoid, 3, 4)`, `combine(monoid, "pantry ", "ledger")`).
  Packed with `--classes tables.json`, so the bundle carries the
  resolved selection.
- `tables.json` — the `monoid` class table handed to the persona as a
  fixture (a packet would ship its table; there is no surface syntax
  for classes).
- `main.eyg`, `ledger_main.eyg` — the persona's programs using
  `@stock` / `@ledger`.
- `own.eyg` — the persona's hole-using program: fails naming `monoid`
  without `--classes`, prints with it.

## Run

```sh
bash uat/packet-cooperation/run_uat.sh
```

The script builds `languages/gmo/packages/` fresh, uses an isolated fresh
`HOME`, packs and adds the fixtures, then runs the persona steps,
capturing every command, its output and its exit code into
`transcript.txt` (rewritten on each run). Steps that expect a failure
(the hole without `--classes`; re-adding `stock`) assert a non-zero
exit and fail the script if they unexpectedly succeed.

`transcript.txt` is the evidence artifact for
`notes/blind-cli-uat-packet-cooperation.md`; regenerate it by
re-running the script rather than editing it by hand.
