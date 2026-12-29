---
id: cli.effect-surface
type: entity
owner: human
status: suspect
verified_at: 2026-12-29
verify: "grep -c '^  [A-Z][A-Za-z]*' languages/gmo/packages/touch_grass/src/touch_grass/harness/computer.gleam | grep -qx 23 && grep -oE '(languages/gmo/packages|guides)/[A-Za-z0-9_./-]+\\.(gleam|md)' docs/world/entities/cli.effect-surface.md | sort -u | xargs -r -I{} test -f {}"
confidence: high
sources: [languages/gmo/packages/touch_grass/src/touch_grass/harness/computer.gleam, languages/gmo/packages/loam/src/loam/platform/computer.gleam, guides/use/cli_effects_reference.md, languages/gmo/packages/touch_grass/src/touch_grass/policy.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/overlay.gleam]
supersedes: null
superseded_by: null
---

# cli.effect-surface

The effects available to a program run by the CLI: filesystem (including `Search`), `Fetch`,
`Env`, `Now`, `Random`, `Sleep`, `Exit`, the standard streams, crypto and `EygParse`. The
constructors live in `languages/gmo/packages/touch_grass/src/touch_grass/harness/computer.gleam`; the Loam harness in
`languages/gmo/packages/loam/src/loam/platform/computer.gleam` maps each one onto a host effect without
running it. `guides/use/cli_effects_reference.md` documents them for users.

Adding a feature normally means composing these, not adding an effect. When a new effect
is unavoidable, say why, keep it general, and change both files plus the user guide.

## Not this

Not the place to learn effect syntax or to find runtime-specific effects: the overlay
harnesses and each embedding host define their own. It does not carry the policy gate
either: the policy language is `languages/gmo/packages/touch_grass/src/touch_grass/policy.gleam` and the CLI
applies it in `languages/gmo/packages/gleam_cli/src/eyg/cli/overlay.gleam`, where `import_gate` and the
`policy.Perform` arm decide what a program may do.
