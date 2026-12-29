---
id: package-manager-improvement
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "grep -q 'pub type Anchor' languages/gmo/packages/loam/src/loam/resolver.gleam && grep -q 'HttpsAnchor(origin.Origin)' languages/gmo/packages/loam/src/loam/resolver.gleam && grep -q 'version B' languages/gmo/packages/loam/src/loam/anchor.gleam && grep -q 'pub fn route' languages/gmo/packages/hub/src/hub/router.gleam && test -f languages/gmo/packages/gleam_hub/src/eyg/hub/publisher.gleam"
confidence: medium
sources: [languages/gmo/packages/loam/src/loam/resolver.gleam, languages/gmo/packages/loam/src/loam/anchor.gleam, languages/gmo/packages/loam/src/loam/dns_anchor.gleam, languages/gmo/packages/loam/src/loam/well_known.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/resolve.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/trust.gleam, languages/gmo/packages/hub/src/hub/router.gleam, languages/gmo/packages/gleam_hub/src/eyg/hub/publisher.gleam, docs/world/proposed/cloudflare-workers-hosting.md]
supersedes: null
superseded_by: null
---

# package-manager-improvement

Assessment only: whether improving the package manager (cultivar
resolution, anchors, and the hub) is worth the next goal. No code in
this page changes any of it.

## Why

The CLI goal made the config layer, but the package manager is where
the remaining friction lives: a new user still needs a directory origin
and an out-of-band fingerprint before `@pantry` resolves, and the hub
and the cultivar ladder fetch the same CIDs through different paths.
Whether that friction is worth removing, and in what order, is a
decision that should be made on evidence, not by momentum - hence an
assessment before any code.

## Where it stands

- **One resolver, three tracks.** `loam/resolver.lookup` climbs a ladder
  of `HttpsAnchor`, `DohAnchor` (DNS TXT pointer over DoH, bytes over
  HTTPS mirrors) and `WellKnownAnchor`, then falls through to the local
  witness/cache tier. Authority failures stop the ladder; transport
  failures fall through. First contact (`eyg cultivar resolve`) is
  deliberately ceremony-shaped: `--directory` plus an out-of-band
  fingerprint or key, no defaults.
- **The security unit is the signed record**, not the host. The anchor
  is transport; the record's ed25519 signatures, `prev` chain and
  monotonic `seq` carry descent and rollback proof. A compromised host
  can withhold, not forge.
- **Deferred by design, behind named triggers:** git-protocol version B
  (descent checking over real git objects) and the native DNS resolver,
  both parked until anchor hosts cannot serve raw record bytes or a
  deployment forbids DoH.
- **The hub is a separate path.** `EYG_ORIGIN` defaults to
  `https://eyg.run`; `languages/gmo/packages/` + `languages/gmo/packages/` publish and
  serve modules by CID. Nothing in the cultivar ladder depends on it,
  and nothing in the hub depends on the ladder.

## Benefits of improving it

1. **Discovery is the bottleneck.** Today a stranger needs a directory
   origin and a fingerprint told out of band. A public, stable anchor
   origin (the Cloudflare Workers proposal) plus a published fingerprint
   registry would make `@pantry` work like `@npm`-style imports do -
   the single biggest adoption lever, and it needs no protocol change.
2. **Mirrors and fallbacks are already modelled** (the ladder, the
   witness tier) but only reachable through trust pins. Surfacing
   multi-anchor ladders in `eyg config` would make resilience a
   configuration choice instead of ceremony knowledge.
3. **The hub and the ladder are two ways to fetch the same CIDs.**
   Converging their error surfaces and caching would cut duplicate
   fetch logic in `procure`/`upgrade`/`lock`.

## Costs and risks

1. **The ceremony is a security feature.** Every convenience added
   here (defaults, auto-pinning, silent fallbacks) risks reintroducing
   the exact failure the ladder was built to refuse. The config-file
   work in this goal deliberately kept trust flags out of the file.
2. **Version B and native DNS are new-effect territory.** Both were
   parked because they need effects the CLI does not have; reviving
   either is an effect-change decision, not a package-manager feature.
3. **Hub and ladder have different trust models** (account/signatory
   publishing vs signed records). Unifying them carelessly would blur
   the line that makes the ladder auditable.

## Recommendation

Next goal: **public anchor hosting first** (Cloudflare Workers, already
filed), then a small follow-up that lets `eyg config` carry a mirror
ladder for the hub and documents the fingerprint-distribution story.
Leave git version B and native DNS parked until their triggers fire,
and keep hub/ladder convergence as a separate decision. Do not
revisit trust defaults: any future convenience that touches
`--fingerprint`, `--key`, `--force` or tokens needs its own proposal
and its own security review.

## Verification performed

Run on 2026-12-21 from the repository root, worktree `/tmp/eyg-land-consol`,
HEAD `07c9d6a7`:

```sh
grep -q 'pub type Anchor' languages/gmo/packages/loam/src/loam/resolver.gleam && grep -q 'HttpsAnchor(origin.Origin)' languages/gmo/packages/loam/src/loam/resolver.gleam && grep -q 'version B' languages/gmo/packages/loam/src/loam/anchor.gleam && grep -q 'pub fn route' languages/gmo/packages/hub/src/hub/router.gleam && test -f languages/gmo/packages/gleam_hub/src/eyg/hub/publisher.gleam  # exit 0
```

This verifies the code facts the assessment rests on (three-anchor
ladder, version B deferred, hub router/publisher present). It does not
verify any hosting or UX claim - those are the next goal's work.
