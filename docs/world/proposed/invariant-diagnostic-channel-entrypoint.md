---
id: invariant-diagnostic-channel-entrypoint
type: adr
owner: delegate
status: draft
verified_at: 2026-12-28
verify: "grep -q 'report.write' languages/gmo/packages/gleam_cli/src/gmo_cli.gleam"
confidence: high
sources: [docs/world/invariants.md, languages/gmo/packages/gleam_cli/src/gmo_cli.gleam]
supersedes: null
superseded_by: null
---

# invariant.cli.diagnostic-channel: entrypoint moved from eyg_cli.gleam to gmo_cli.gleam

## Why

The human-owned invariant `invariant.cli.diagnostic-channel` in
`docs/world/invariants.md` is already `status: suspect`. Its `verify`
command greps for `report.write` in `languages/gmo/packages/gleam_cli/src/eyg_cli.gleam`,
the fork's dispatcher. That file was deleted 2026-12-28 when the upstream
binary was made a pristine reference built from `~/Git/eyg-upstream`
instead of an in-tree adapter; the dispatcher now lives at
`languages/gmo/packages/gleam_cli/src/gmo_cli.gleam`, where `report.write` is still
called (line 71, the InvalidArguments path).

The invariant's substance — diagnostics go through `report.write` to
stderr — is unchanged. Only the path in the verify command and the
`sources` list is stale. The page is owned by `human`, so the fix is
proposed here rather than applied: the owner should re-point the two
`eyg_cli.gleam` references at `gmo_cli.gleam` and re-promote the claim
from `suspect` to `current`. Until then `world_verify.mjs --all`
reports one failure beyond the six pre-existing ones, and
`world_lint.mjs` reports a `source-missing` for the same deleted path.

## Verification performed

2026-12-28: `node pi-simple-world-model/bin/world_verify.mjs --all` —
99 claims checked, 7 failed: the 6 pre-existing failures
(formal.audit-register, formal.lean-proof, formal.mirror-coverage,
formal.proof-guide, doc-why-convention, surface-ir-bridge) plus
`invariant.cli.diagnostic-channel` failing on
`grep: languages/gmo/packages/gleam_cli/src/eyg_cli.gleam: No such file or directory`.
`node pi-simple-world-model/bin/world_lint.mjs` — exit 1, one problem:
`docs/world/invariants.md:53: source-missing`. The proposed replacement
command `grep -q 'report.write' languages/gmo/packages/gleam_cli/src/gmo_cli.gleam`
exits 0.
