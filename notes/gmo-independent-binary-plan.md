---
name: gmo-independent-binary-plan
description: Roadmap item — an independent `gmo` binary/CLI, separate from the upstream `eyg` CLI, as part of reframing the chexxor fork as a distinct language in the EYG ecosystem.
date: 2026-12-21
---

# Independent binary / CLI for GMO

Status: roadmap item only; no work started. Recorded 2026-12-21.

## Why

The rename sweep left the binary, install assets and CLI as `eyg` on purpose
(`notes/plan-gmo-lang-rename.md` C1/C3). A distinct project needs a
distinct executable identity: `gmo` should be installable, versioned and
released independently of upstream `eyg`, while still targeting the
upstream EYG-IR spec (no IR fork).

## Open design questions (decide before implementing)

- Wrapper over `gleam_cli` with a dialect flag, or a separate CLI package
  sharing `gleam_parser`/`gleam_interpreter`/`gleam_compiler`?
- Binary name and install asset naming (`gmo-<os>-<arch>`); install script
  and release workflow for the new repo.
- GMO versioning independent of EYG's; how the EYG-IR version it targets
  is pinned (published `gleam_ir` hex package vs vendored copy).
- Default package resolution: decentralized `procure`/`resolve` path
  (`spec/ns_format.md`, `loam/ns*`) as default, hub as optional transport.
  The decentralized path is "implementation half-there" as of this note.

## Gates this unlocks

A `gmo` binary with decentralized resolution by default is the threshold
for making a whole-new GitHub repository/project a good idea (see the
2026-12-21 discussion): without it, a new repo is a duplicate of the
fork with the fork link cut and nothing new to ship.
