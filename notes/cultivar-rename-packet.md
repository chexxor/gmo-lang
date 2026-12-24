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

This is a rename, not a new feature. Scope to decide when the goal is
drafted: whether the record-chain concepts (`cultivar` in guides,
`packages/gleam_cli/src/eyg/cli/*`, hub types, `eyg_packages`, docs and
world-model claims) rename with the CLI verb, or only the CLI verb
renames while the underlying concept keeps its name. Do not start this
work before the current goal completes.
