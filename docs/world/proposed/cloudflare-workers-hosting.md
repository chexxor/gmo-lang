---
id: cloudflare-workers-hosting
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-22
verify: "grep -q 'is not https: the carriage ladder fetches over https only' packages/gleam_cli/src/eyg/cli/record.gleam && grep -q 'POST the record bytes first, PUT the pointer last' packages/gleam_cli/src/eyg/cli/record.gleam && grep -q 'fn pointer_path' packages/loam/src/loam/anchor.gleam && test -f examples/pantry_wordcount/repository/_eyg/pantry"
confidence: medium
sources: [packages/gleam_cli/src/eyg/cli/resolve.gleam, packages/gleam_cli/src/eyg/cli/record.gleam, packages/gleam_cli/src/eyg/cli/trust.gleam, packages/loam/src/loam/resolver.gleam, packages/loam/src/loam/anchor.gleam, packages/loam/src/loam/dns_anchor.gleam, packages/loam/src/loam/well_known.gleam, examples/pantry_wordcount/README.md]
supersedes: null
superseded_by: null
---

# cloudflare-workers-hosting

Roadmap item: host the cultivar anchor services publicly on Cloudflare Workers
on the free plan, if the free plan's limits admit it. No code in this tree
depends on a hosting provider; the services are four file shapes under one
HTTPS origin (`/_eyg/<name>`, `/records/<cid>`, `/.well-known/eyg/keys/<keyid>`,
`/.well-known/eyg/modules/<cid>`), as `examples/pantry_wordcount/repository/`
already proves with a local static server.

## Why

A public anchor origin is what turns `@pantry` from a demo into something a
stranger can resolve: first contact is `eyg cultivar resolve pantry
--directory <origin> --fingerprint <fp>`, and the origin is supplied by the
user, never defaulted. Until one origin is public and stable, every consumer
runs their own copy of the ceremony against their own checkout.

## What the code already requires of any host

- **HTTPS only.** The ladder refuses non-HTTPS directories
  (`record.gleam`: "the carriage ladder fetches over https only"). Workers
  serve HTTPS by default; no plain-HTTP fallback may be offered.
- **Pointer last, always.** Record bytes are POSTed before the pointer is
  PUT (`record.gleam`); a pointer naming absent bytes is a broken resolution.
  The Worker must preserve this ordering and refuse a pointer write whose
  `rec` is not yet stored.
- **Reads are the hot path, writes are publish events.** Resolution is GETs;
  only `eyg cultivar publish`/`init` writes. Writes need a token
  (`EYG_ANCHOR_TOKEN` in `record.gleam`); reads are unauthenticated - the
  record's ed25519 signature, not the host, carries trust, and the
  fingerprint is distributed out of band.
- **Cache discipline.** CID-addressed content is immutable and cacheable
  forever; the pointer is mutable and must not be cached past a short TTL,
  or a release is invisible to consumers.
- **One origin per anchor.** `--directory` takes a single origin; mirrors
  are added only through the trust pin's ladder (`trust.gleam`), not by a
  default list. A second public mirror is a separate pin, not a fallback
  this page may invent.

## Feasibility check before building (free plan)

The free plan's request and storage limits are provider facts, not repo
facts, and they change: measure them at build time, do not quote them from
memory. The shape to validate against a live Worker: sustained GETs for
`/_eyg/*` and `/records/*` within the daily request budget for expected
consumer counts; storage (Workers KV vs R2 vs static assets) holding
signed CBOR records and dag-JSON modules; and a write path that accepts
`POST /records/<cid>` + `PUT /_eyg/<name>` with token auth without
exceeding write limits. If the free plan cannot carry the write path,
keep reads public on the free plan and publish by hand-placed files (the
`pantry_wordcount` README flow), which needs no writable endpoint at all.

## Done when

A public HTTPS origin serves the `pantry` pointer, record and module; a
fresh profile resolves `@pantry` from it with only the out-of-band
fingerprint; a publish through the Worker lands record-then-pointer and
re-resolution picks it up; and `bin/agent/gate.sh` still passes for
`gleam_cli` and `loam`.

## Verification performed

Run on 2026-12-21 from the repository root, worktree `/tmp/eyg-land-consol`,
HEAD `26a128b5`:

```sh
grep -q 'is not https: the carriage ladder fetches over https only' packages/gleam_cli/src/eyg/cli/record.gleam && grep -q 'POST the record bytes first, PUT the pointer last' packages/gleam_cli/src/eyg/cli/record.gleam && grep -q 'fn pointer_path' packages/loam/src/loam/anchor.gleam && test -f examples/pantry_wordcount/repository/_eyg/pantry  # exit 0
```

This verifies the preconditions the proposal depends on (HTTPS-only
ladder, pointer-last publish order, the `/_eyg/<name>` pointer path, and
the static file layout). It does not verify Cloudflare free-plan limits -
no Worker exists yet; that check is the first build step.
