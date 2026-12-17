---
name: Running name-resolution services
description: The services EYG name resolution requires and how to run them - anchors (DNS TXT, well-known, git track, gateways) on the publisher side, the built-in resolver and trust pin on the consumer side, and the external-evidence services that are pointers, not operations.
group: Integrations
order: 560
---

# Running name-resolution services

## Why this page exists

A name in EYG exists only where someone runs a service. The model - what an
anchor is, what the ladder does, what trust refuses - lives in
[`guides/name_resolution.md`](name_resolution.md); this page is the operator's
half: every service name resolution requires, what to create for it, how to
verify it, and where the provider-specific how-to lives. To have a name, you
run at least one anchor. There is no service to run for resolution itself -
the resolver is built into the CLI (section 2).

Status discipline, as on the model page: **wired** means a CLI path calls it
today; **mechanism only** means the code exists and tests cover it but the
external client is not built; **operator-gated** means the first real act is
the operator's to authorise. Citations are `path:line` into this tree,
verified 2026-12-17.

## 1. The publisher-side services

Each entry: what to create, how to verify it, where the provider how-to lives.
The pointer every track carries is the same frozen document -
`{rec=<record CID>, key=<keyid>}`, nothing else (`spec/ns_format.md`, "The
anchor pointer", `:231`; wire encoding `anchor.gleam:82-86`, a strict
`{rec, key}` JSON decode that refuses anything else, `anchor.gleam:96-107`).
The test fixtures build it as `anchor.Pointer(rec: <cid>, key: "key-a")`
(`packages/loam/test/well_known_test.gleam:171`) - the shape below is that
shape, not an invention:

```json
{"rec": "<record CID>", "key": "<keyid>"}
```

### 1.1 DNS TXT anchor

**What to create.** A TXT record at `_eyg.<name>` carrying the pointer JSON,
in a zone you control. The TXT serves the pointer only; the record bytes come
from the HTTP tracks (`packages/loam/src/loam/dns_anchor.gleam`, header). DNSSEC
stays optional, off by default, with a per-zone require flag
(`spec/ns_format.md:236-237`).

**How to verify.** Read every TXT entry at `_eyg.<name>` - the ladder reads
every entry, never the first alone, because "that is how a second record gets
planted invisibly" (`dns_anchor.gleam`, header, T17, 2026-12-16). Entries that
parse to the same binding collapse; two distinct bindings claiming the name
refuse with both shown (`dns_anchor_test.gleam`, the multiplicity tests).
CNAMEs are refused at v1, answers whose name is not the queried name are
refused, non-ASCII is refused, TTL is clamped to the 300-3600 window
(`dns_anchor.gleam`, header; `:83-89`). Version A reads the zone through
DNS-over-HTTPS - one HTTPS GET, decided 2026-12-15, measured 0.03-0.43 s per
query (`dns_anchor.gleam`, header `:3-5`).

**Provider how-to.** Edit the zone with your DNS provider's own tooling - no
provider guide in this repo documents TXT editing. If you want to manage the
zone programmatically from an EYG program, the `DNSimple` effect calls the
DNSimple API with a managed token in the eyg.run web workspace
([`guides/dnsimple.md`](dnsimple.md)); from a script on your computer, call
the API with `Fetch` and your own token instead
([`guides/cli_effects_reference.md`](cli_effects_reference.md), "Authenticated
services").

### 1.2 Well-known anchor

**What to create.** Two files on any static host, under the well-known prefix
(`packages/loam/src/loam/well_known.gleam`, header, T15, 2026-12-16):

- `/.well-known/eyg/<name>` - the binding document: the frozen pointer JSON;
- `/.well-known/eyg/records/<cid>` - the record bytes themselves.

This is the only anchor a plain static host can serve: it changes the anchor
from "must know how to edit TXT" to "upload a file" (`well_known.gleam`,
header).

**How to verify.** Fetch `/.well-known/eyg/<name>` and check the response the
way the track does: JSON content-type required, no sniffing; a body over the
64 KB pre-parse cap is Corrupt; redirects are walked at most 3 hops, every hop
https and within the same registrable domain, anything else is Corrupt; the
cache holds the pointer - the hint - only, never the record bytes
(`well_known.gleam`, header `:24-42`; the rules are pinned in
`packages/loam/test/well_known_test.gleam`).

**Provider how-to.** Any static host works. To deploy the two files with the
Netlify API from an EYG script, see [`guides/netlify.md`](netlify.md) (the
examples there run on the CLI with `Fetch` and a personal access token).

### 1.3 Git-track anchor

**What to create.** The pointer at `/_eyg/<name>` and the record bytes at
`/records/<cid>` - the URL conventions are the anchor module's, not the spec's
(`packages/loam/src/loam/anchor.gleam`, header). Version A is signed records
over raw HTTPS: the record's `prev` CID chain, monotonic `seq` and ed25519
signature carry the descent proof, so the host is transport - a compromised
host can freeze or withhold a record but cannot forge a transition
(`anchor.gleam`, header, version A decided 2026-12-15; version B, the full git
protocol with descent checking, stays behind its trigger - `anchor.gleam`,
header `:3-8`). The spec names the track as "a blob or ref in the anchor
repository", with config pins for immutability and `git bundle` for an air-gap
(`spec/ns_format.md:238-240`).

**How to verify.** GET the pointer, GET the record bytes, re-hash the bytes to
the CID the pointer names (`anchor.gleam`, the resolve contract). A CID
mismatch is never fixed by trying another anchor
(`spec/ns_format.md`, anchor-pointer section).

**Provider how-to.** None exists in this repo, and that is the point: version
A needs any host that serves two paths. [`guides/github.md`](github.md) is a
GitHub API integration guide (calling the GitHub API from an EYG program), not
an anchor-placement guide - it does not document this track.

### 1.4 Gateway

**What to create.** Nothing, strictly: a gateway is any origin that serves
CID-verified bytes at `/records/<cid>`, the path `eyg record publish` POSTs
to (`packages/loam/src/loam/gateway.gleam`, header `:15-20`). A record's
`gateways` field is an ordered list of such origins - origins, not URLs with
paths (`spec/ns_format.md`, ns/2 `gateways`; validation is
`record.gleam:494` `validate_gateways`, strict https origins, a reachability
probe per entry). The hub is gateway zero by convention
(`spec/ns_format.md:81`); the shipped CLI does not add a default list -
`--gateway` is explicit (see the model page's sign-off-pending note).

**How to verify.** Fetch `/records/<cid>` from the origin and re-hash the
bytes to the CID: the ladder verifies the CID on arrival at every gateway, and
a gateway serving bytes whose CID does not match is skipped, not trusted
("a locator is never an authority", `gateway.gleam`, header `:9`, T14).
Gateway types with a different spelling (GHCR/OCI digest-addressed blobs, IPFS
pinning) are derivations that land with the first gateway of that type; the
OCI digest is derived from the CID's multihash at fetch time, never a schema
field (`gateway.gleam`, header `:20-25`).

## 2. Consumer-side services: the resolver is not one

The resolver is built into the CLI - there is no standalone resolver daemon and
no `eyg resolve` command to deploy. The ladder (`packages/loam/src/loam/
resolver.gleam`) is a library the CLI calls; what a consumer configures is
narrow:

- **The trust pin.** `eyg trust <name> <pubkey> --from <origin> [--anchor
  dns-txt|well-known|git]` (`packages/gleam_cli/src/eyg/cli/args.gleam:1077`)
  is the consumer's one deliberate act: the pin is the only key
  (`packages/gleam_cli/src/eyg/cli/trust.gleam:64` `Pin`). TOFU is refused -
  a name with no pin does not resolve (`trust.gleam:431`, `:450`).
- **The wired path.** `eyg upgrade <name> <src>` upgrades one pinned name and
  re-resolves it through `trust.resolve`
  (`packages/gleam_cli/src/eyg/cli/upgrade.gleam:292` -> `trust.gleam:434`,
  `resolver.lookup` at `trust.gleam:464`); `eyg upgrade <src>` upgrades every
  lockfile pin (`args.gleam:1178-1181`). This is the CLI caller of the anchor
  ladder - the one that exists today (`@name` references in `eyg run`/`eval`/
  `check` still ride the lockfile -> record registry -> hub ladder; the model
  page says where the wiring stands).
- **Reachability.** The ladder's DoH and HTTPS fetches ride the CLI's `Fetch`
  effect like any other HTTPS traffic
  ([`guides/cli_effects_reference.md`](cli_effects_reference.md)); there is no
  resolver endpoint to stand up, only anchors to reach.
- **The store.** The cache and the hint store are the CLI's own files; wiping
  the config dir must never break protection - the seq high-water rides the
  pin, not the cache (`packages/loam/src/loam/witness.gleam`, header item 3;
  `trust.gleam:567` `raise_high_water`).

## 3. External-evidence services: pointers, not operations

Two external services attach evidence beside a record. Neither is a resolution
requirement, and neither has a client to run today.

- **OpenTimestamps calendars.** The `--witness <file>` mechanism is wired on
  `eyg record init|publish`: the proof file is read before anything is signed
  (`record.gleam:402` `read_witness`) and attached after the record lands,
  bound to the record CID (`record.gleam:438` `attach_sidecar`;
  `witness.gleam:66` `Sidecar`). Verification against a calendar is NOT
  implemented - the submission wire format is unverified and the first real
  submission is operator-gated; the trigger is named in `witness.gleam`'s
  header (`:16-18`). A record is a record with or without an external witness.
- **SWH archival.** Design only: the T19 discovery artifacts
  (`.ai-work/package-manager/t19-discovery/artifact-3-swh-archival.md`, local
  scratch) name it as a direction; the storage pick and the `pkg:eyg` PURL
  approval are operator decisions
  (`.ai-work/package-manager/REMAINING-TASKS.md`, the T19 row). Nothing here
  submits, verifies or refuses for archival.

## 4. Verifying your own anchor: the self-check

The procedure composes commands that exist today; there is no dedicated resolve
command. From the repository root, with a test name and a throwaway key:

1. **Sign the record.** `eyg record init <name> --key <alias> --release
   <token>=<cid>` (usage `args.gleam:904`); publish later releases with
   `eyg record publish <name>` (`args.gleam:905`). Gateways (`--gateway`),
   domain (`--domain`) and witness (`--witness`) are validated before anything
   is signed (`record.gleam:106-113`).
2. **Place the pointer.** Write `{"rec": <record CID>, "key": <keyid>}` at
   your chosen anchor - the TXT at `_eyg.<name>`, the well-known files, or the
   git-track paths (sections 1.1-1.3). Both values are what the ceremony
   printed: the `cid:` and `key:` lines of its summary
   (`record.gleam:204-211`); `eyg record show <name>` re-renders the chain
   with every signature re-verified (`args.gleam:932`).
3. **Pin it.** `eyg trust <name> <pubkey> --from <origin> [--anchor ...]`
   (`args.gleam:1077`). This is the TOFU refusal's answer: first use is a
   deliberate act.
4. **Resolve.** `eyg upgrade <name> <src>` (`args.gleam:1178`) walks the ladder
   through the pin. On success the record resolves through the anchor; on
   failure the refusal names its class (section 5) - read it before touching
   the service.

## 5. Failure taxonomy: which service to fix

The classes are `loam/ns_errors.gleam:17-37`; the record-side mapping is
`spec/ns_format.md`, "The resolver taxonomy". The rule that shapes the table:
authority failures never fall through; transport failures always do.

| class | what it means | fall-through? | the service to fix |
| --- | --- | --- | --- |
| `Unauthorized` | name mismatch; unannounced key change; hostile name; a well-known path that walks out of the URL path | no - hard fail | the anchor's pointer vs the record: wrong `rec`/`key`, or two distinct TXT bindings claiming the name (both shown, `dns_anchor.gleam` header T17); a zone or file that moved where the track will not vouch for |
| `KeyMismatch` | the record is signed by a key this client has not pinned | no - hard fail, named | the pin: run the `eyg trust` ceremony for this key (`ns_errors.gleam:25-29`; `trust.gleam` refuses it by name) |
| `Stale` | expired; seq regression; token fork; fork | no - hard fail | the record, not a service: rollback against the trust file (`witness.gleam:180`), or a fork pair persisted under `eyg/forks/` - the user chooses (`witness.gleam:144`, `:213`) |
| `Corrupt` | CID mismatch; wrong spec; `latest` unknown; no releases; body over the 64 KB cap; a redirect the track will not vouch for | yes - next mirror, then hard fail | the bytes: re-hash the served bytes to the CID (`gateway.gleam` header); well-known content-type and size discipline (`well_known.gleam` header) |
| `Transient` | timeout, 5xx, SERVFAIL | yes - next mirror, then tier | the host's health, not its content |
| `Absent` | NXDOMAIN, 404 - no record exists | yes - next tier if discovery, else fail | the pointer is not placed, or is at the wrong name |

Two refusals the taxonomy does not soften: a CID mismatch is never fixed by
trying another anchor (`spec/ns_format.md`, anchor-pointer section), and
verification is not optional anywhere - there is no skip-verification flag
(`witness.gleam`, header, "what this module deliberately does NOT do").

## 6. Where the detail lives

- [`guides/name_resolution.md`](name_resolution.md) - the model: the anchor
  ladder, the taxonomy, the trust rules, the fediverse lineage. This page never
  restates it.
- `spec/ns_format.md` - the anchor pointer (`:231`), the resolver taxonomy,
  the ns/2 `gateways` and `domain` fields.
- Module headers (each is the authoritative account of its track):
  `packages/loam/src/loam/` - `anchor.gleam`, `dns_anchor.gleam`,
  `well_known.gleam`, `gateway.gleam`, `ns_errors.gleam`, `witness.gleam`.
- Tests (the behaviour, pinned): `packages/loam/test/` - `anchor_test.gleam`,
  `dns_anchor_test.gleam`, `well_known_test.gleam`, `gateway_test.gleam`;
  `packages/gleam_cli/test/eyg/cli/` - `trust_test.gleam`, `record_test.gleam`.
- Provider API guides (call the API from an EYG program; they are not
  anchor-placement guides): [`guides/github.md`](github.md),
  [`guides/dnsimple.md`](dnsimple.md), [`guides/netlify.md`](netlify.md).