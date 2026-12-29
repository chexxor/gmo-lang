---
name: cultivar-rename-packet
description: Next goal after cli-help-per-command Phases 3/4/4a: rename the `cultivar` CLI command to `packet` (operator decision, 2026-12-24).
date: 2026-12-24
---

# Rename `cultivar` to `packet`

Operator decision, 2026-12-24, for the goal after the
`cli-help-per-command` work: rename the `cultivar` command to `packet`.
`cultivar` is too difficult to mentally map to a package; `packet` is
similar in shape and maps better.

This is a rename, not a new feature.

## Decision (goal `my13ghc6-dtzsmd`, 2026-12-23)

CLI verb only. The internal record-chain concept keeps the name
`cultivar`: no hub type uses the term, no persisted format embeds a
`"cultivar"` key, and `eyg_packages` does not use it. Renaming the
concept would conflate the signed-name record chain with "package" and
churn ~287 live concept mentions for no user-facing gain.

Classification of the 262 live hits (`grep -rn -i cultivar` over
`packages/*/src`, `packages/*/test`, `guides`, `eyg_packages`, `examples`,
`scripts`, `docs/world`):

- **Rename to `packet`**: every `eyg cultivar` / bare `cultivar <action>`
  invocation, dispatch (`["cultivar", ..rest]`, top-level list, `--help`
  matching), `CultivarProcure` -> `PacketProcure`, help-record names/lines/
  examples/usage strings, completions, CLI error prose naming the verb,
  tests, the five generated guide pages, `commands.md`, and
  `examples/pantry_wordcount` command invocations.
- **Keep as `cultivar`**: concept noun — `cultivar (package)`, `cultivar
  name`, "a cultivar", record-chain prose in guides, lock output
  ("Locked 1 cultivar"), `comparing_package_systems.md` history, and the
  historical `docs/world/proposed/cli-help-per-command.md` record.
- **Out of scope**: uat transcripts/reports, `languages/gmo/packages/gleam_cli/dist/`
  (built artifact), no alias for the old verb.

Status: done (goal `my13ghc6-dtzsmd`, 2026-12-23), concept noun
included 2026-12-23 at operator request (unreleased, so no old-name
support). Verified after both passes: `bin/agent/gate.sh gleam_cli`
PASS (562 passed), `bin/agent/audit.sh` exits 0,
`node scripts/gen-commands.mjs --check` current,
`eyg script entry.eyg` 194 passed. Residual `cultivar` hits are only in
historical records: `guides/use/comparing_package_systems.md` (the
`package` -> `cultivar` migration history), `docs/world/proposed/` and
`notes/{docs-gap-register,naming-principles,cultivar-rename-packet}.md`
(this decision record).
