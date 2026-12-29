---
id: cloudflare-workers-hosting
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "grep -q 'is not https: the carriage ladder fetches over https only' languages/gmo/packages/gleam_cli/src/eyg/cli/record.gleam && grep -q 'POST the record bytes first, PUT the pointer last' languages/gmo/packages/gleam_cli/src/eyg/cli/record.gleam && grep -q 'fn pointer_path' languages/gmo/packages/loam/src/loam/anchor.gleam && test -f examples/pantry_wordcount/repository/_eyg/pantry"
confidence: medium
sources: [languages/gmo/packages/gleam_cli/src/eyg/cli/resolve.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/record.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/trust.gleam, languages/gmo/packages/loam/src/loam/resolver.gleam, languages/gmo/packages/loam/src/loam/anchor.gleam, languages/gmo/packages/loam/src/loam/dns_anchor.gleam, languages/gmo/packages/loam/src/loam/well_known.gleam, examples/pantry_wordcount/README.md]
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

## Storage design (researched 2026-12-21)

Split persistence by mutability, because the two shapes have opposite
needs. Durable Objects are available on the Workers Free plan, but
only with the SQLite storage backend (Cloudflare Durable Objects
pricing docs, 2026-12-08).

- **Pointers (`/_eyg/<name>`) → one Durable Object per name.** The
  pointer is the only mutable thing in the system: a `{rec, key}`
  pair that flips on every release. A Durable Object is single-threaded
  and strongly consistent, so the pointer-last invariant can be
  enforced atomically inside it: on `PUT /_eyg/<name>`, first check
  the named `rec` exists in R2, then write the pointer row - a pointer
  can never name absent bytes, and two concurrent publishes to one
  name serialize instead of racing. Shard by `idFromName(name)` so one
  popular package cannot hotspot a single object.
- **Immutable objects → R2.** Record envelopes, module blocks and key
  hex are CID-addressed and never change. R2 is the natural home:
  free egress, no per-value size cap, and reads are Class B
  operations. Bytes in a Durable Object would burn row-write budget
  and cap at 8 MB per value for no benefit - the object only needs
  to know the CID.
- **Not Workers KV for pointers.** The free plan allows only 1,000
  writes/day and 1 write/second to the same key, and KV is eventually
  consistent - the wrong consistency for "the pointer must never name
  bytes that aren't there yet". KV is only a candidate for
  never-changing metadata, of which this service has none.

### Persistence flow

Publish (writes, token-authenticated, Worker stays thin): the Worker
checks the bearer token, `POST /records/<cid>` writes the envelope to
R2 (idempotent, CID-addressed; refuse an overwrite that does not
re-hash to the CID), then delegates to the name's Durable Object,
which verifies the record exists and flips the pointer - record
first, pointer last, as `record.gleam` already orders the CLI side.
Resolve (reads, unauthenticated): `GET /_eyg/<name>` reads the
pointer from the Durable Object (no long edge cache - a stale pointer
hides releases); `GET /records/<cid>` and `/.well-known/eyg/*` read
immutable bytes from R2, cacheable forever at the edge.

## Feasibility check before building (free plan)

Free-plan limits are provider facts and change; the numbers below were
read from Cloudflare's pricing/limits docs on 2026-12-21 (Workers
pricing 2026-12-08, Durable Objects pricing 2026-12-08, KV limits
2026-10-30, R2 pricing 2026-12-15) and must be re-read at build time.

| | Free plan |
|---|---|
| Workers | 100,000 requests/day; 10 ms CPU; 50 subrequests |
| Durable Objects (SQLite only) | 100,000 requests/day; 13,000 GB-s/day; 5M row reads/day; 100,000 row writes/day; 5 GB total storage |
| R2 | 10 GB-month; 1M Class A (writes) / 10M Class B (reads) per month; egress free |
| Workers KV (not used for pointers) | 100,000 reads/day; 1,000 writes/day; 1 write/sec per key; 1 GB |

These admit the design: publishes are rare (pointer writes are the
only Durable Object writes), and the client witness/cache tier
absorbs repeat resolutions. The binding ceiling is the shared
100,000 Workers requests/day - if it ever bites, the answer is a
second mirror through the trust pin's ladder (`trust.gleam`), not a
paid plan. Keep the Worker thin (auth, routing, delegation) and put
the ordering logic in the Durable Object: Worker CPU is 10 ms on the
free plan, Durable Object requests get up to 30 s. If a live Worker
shows any limit the table understates, fall back to the
`pantry_wordcount` README flow (hand-placed files) for writes.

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
grep -q 'is not https: the carriage ladder fetches over https only' languages/gmo/packages/gleam_cli/src/eyg/cli/record.gleam && grep -q 'POST the record bytes first, PUT the pointer last' languages/gmo/packages/gleam_cli/src/eyg/cli/record.gleam && grep -q 'fn pointer_path' languages/gmo/packages/loam/src/loam/anchor.gleam && test -f examples/pantry_wordcount/repository/_eyg/pantry  # exit 0
```

This verifies the preconditions the proposal depends on (HTTPS-only
ladder, pointer-last publish order, the `/_eyg/<name>` pointer path, and
the static file layout). The free-plan limits quoted in the storage
design section were read from Cloudflare's pricing/limits docs on
2026-12-21 (URLs in that section); no Worker exists yet, so their
currency at build time is still the first build step.
