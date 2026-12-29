---
name: Running name-resolution services
description: The services EYG name resolution requires and how to run them - directories (DNS TXT, well-known, git track, gateways) on the publisher side, the built-in resolver and trust pin on the consumer side, and the external-evidence services that are pointers, not operations.
languages: EYG, GMO
group: Integrations
order: 560
---

# Running name-resolution services

## Why this page exists

A name in EYG exists only where someone runs a service. The model - what a
directory is, what the ladder does, what trust refuses - lives in
[`guides/use/name_resolution.md`](/guides/name-resolution); this page is the operator's
half: every service name resolution requires, what to create for it, how to
verify it, and where the provider-specific how-to lives. To have a name, you
run at least one directory. The name belongs to a **packet** -
EYG's word for the named, published unit other systems call a package - and
the publisher commands below are `eyg packet`. There is no service to run for
resolution itself - the resolver is built into the CLI (section 2).

One naming note: the record format spec (`spec/ns_format.md`) is held for
sign-off and still says "anchor" for what these guides call a directory. The
rename lands with the spec's sign-off.

Status discipline, as on the model page: **wired** means a CLI path calls it
today; **mechanism only** means the code exists and tests cover it but the
external client is not built; **operator-gated** means the first real act is
the operator's to authorise.

## 1. The publisher-side services

Each entry: what to create, how to verify it, where the provider how-to lives.
The pointer every track carries is the same frozen document - the record's
content identifier and the signing key, nothing else (the record format spec,
`spec/ns_format.md`, fixes those two fields):

```json
{"rec": "<record CID>", "key": "<keyid>"}
```

### 1.1 DNS TXT directory

**What to create.** A TXT record at `_eyg.<name>` carrying the pointer JSON,
in a zone you control. A TXT record is a plain text record in the domain name
system. The TXT serves the pointer only; the record bytes come from the HTTP
tracks. DNSSEC (DNS security extensions) stays optional, off by default, with
a per-zone require flag.

**How to verify.** Read every TXT entry at `_eyg.<name>` - the ladder reads
every entry, never the first alone, because "that is how a second record gets
planted invisibly". Entries that parse to the same binding collapse; two
distinct bindings claiming the name refuse with both shown. A CNAME (an alias
to another name) is refused; answers whose name is not the queried name are
refused; non-ASCII is refused; the time-to-live is clamped to a 300-3600
second window. The ladder reads the zone through DNS-over-HTTPS - one https
request, like any other.

**Provider how-to.** Edit the zone with your DNS provider's own tooling - no
provider guide in this repo documents TXT editing. If you want to manage the
zone programmatically from an EYG program, the `DNSimple` effect calls the
DNSimple API with a managed token in the eyg.run web workspace
([`guides/use/dnsimple.md`](/guides/dnsimple)); from a script on your computer, call
the API with `Fetch` and your own token instead
([`guides/use/cli_effects_reference.md`](/guides/cli-effects-reference), "Authenticated
services").

### 1.2 Well-known directory

**What to create.** Files on any static host, under the well-known prefix:

- `/.well-known/eyg/<name>` - the binding document: the frozen pointer JSON;
- `/.well-known/eyg/records/<cid>` - the record bytes themselves;
- `/.well-known/eyg/keys/<keyid>` - the publisher's public key (PEM - the
  standard key-file format - or the hex of the raw ed25519 key bytes), which
  `eyg packet resolve` fetches and hash-checks against the fingerprint the
  consumer was told;
- `/.well-known/eyg/modules/<cid>` - each release's module bytes, which the
  resolve ceremony fetches by CID so first contact lands the module too.

The first two are what resolution needs; the last two are what first contact
(`eyg packet resolve`, see `guides/use/publishing_modules.md`, "Serving the key:
the publisher's duty") needs. This is the only directory a plain static host
can serve: it changes the directory from "must know how to edit TXT" to
"upload a file".

**How to verify.** Fetch `/.well-known/eyg/<name>` and check the response the
way the track does: JSON content-type required, no sniffing; a body over the
64 KB pre-parse cap is refused as corrupt; redirects are walked at most 3
hops, every hop https and within the same registrable domain, anything else
is corrupt; the cache holds the pointer - the hint - only, never the record
bytes.

**Provider how-to.** Any static host works. To deploy the two files with the
Netlify API from an EYG script, see [`guides/use/netlify.md`](/guides/netlify) (the
examples there run on the CLI with `Fetch` and a personal access token).

### 1.3 Git-track directory

**What to create.** The pointer at `/_eyg/<name>` and the record bytes at
`/records/<cid>` - URL conventions owned by the directory module
(`loam/anchor.gleam`), not the spec.
Version A is signed records over raw https: the record's own chain of previous
record identifiers, monotonic sequence numbers and ed25519 signatures carry
the descent proof, so the host is transport - a compromised host can freeze or
withhold a record but cannot forge a transition. (Version B, the full git
protocol with descent checking, stays behind its trigger: it becomes worth
building only if directory hosts cannot serve raw record bytes.) The spec
names the track as "a blob or ref in the anchor repository", with config pins
for immutability and `git bundle` for an air-gap.

**How to verify.** GET the pointer, GET the record bytes, re-hash the bytes to
the CID the pointer names. A CID mismatch is never fixed by trying another
directory.

**Provider how-to.** None exists in this repo, and that is the point: version
A needs any host that serves two paths. [`guides/use/github.md`](/guides/github) is a
GitHub API integration guide (calling the GitHub API from an EYG program), not
a directory-placement guide - it does not document this track.

### 1.4 Gateway

**What to create.** Nothing, strictly: a gateway is any origin that serves
CID-verified bytes at `/records/<cid>`, the path `eyg packet publish` POSTs
to. A record's `gateways` field is an ordered list of such origins - origins,
not URLs with paths - and the CLI validates every entry at publish: strict
https origins, a reachability probe per entry. The hub is gateway zero by
convention; the shipped CLI does not add a default list - `--gateway` is
explicit (see the model page's sign-off-pending note).

**How to verify.** Fetch `/records/<cid>` from the origin and re-hash the
bytes to the CID: the ladder verifies the CID on arrival at every gateway, and
a gateway serving bytes whose CID does not match is skipped, not trusted - "a
locator is never an authority". Gateway types with a different spelling
(container registries with digest-addressed blobs, IPFS pinning) are
derivations that land with the first gateway of that type; a registry digest
is derived from the CID's own hash at fetch time, never a schema field.

## 2. Consumer-side services: the resolver is not one

The resolver is built into the CLI - there is no standalone resolver daemon and
no service to deploy for it (`eyg packet resolve` is the first-contact pin
ceremony, not a daemon). The ladder is a library the CLI calls;
what a consumer configures is narrow:

- **The trust pin.** `eyg trust <name> <pubkey> --from <origin> [--directory
  dns-txt|well-known|git]` is the consumer's one deliberate act: the pin is
  the only key. Trust-on-first-use is refused - a name with no pin does not
  resolve.
- **The wired path.** `eyg upgrade <name> <src>` upgrades one pinned name and
  re-resolves it through the trust path; `eyg upgrade <src>` upgrades every
  lockfile pin. This is the CLI caller of the directory ladder - the one that
  exists today (`@name` references in `eyg run`/`eval`/`check` still ride the
  lockfile -> record registry -> hub ladder; the model page says where the
  wiring stands).
- **Reachability.** The ladder's DNS-over-HTTPS and https fetches ride the
  CLI's `Fetch` effect like any other https traffic
  ([`guides/use/cli_effects_reference.md`](/guides/cli-effects-reference)); there is no
  resolver endpoint to stand up, only directories to reach.
- **The store.** The cache and the hint store are the CLI's own files; wiping
  the config dir must never break protection - the sequence high-water rides
  the pin, not the cache.

## 3. External-evidence services: pointers, not operations

Two external services attach evidence beside a record. Neither is a resolution
requirement, and neither has a client to run today.

- **OpenTimestamps calendars.** The `--witness <file>` mechanism is wired on
  `eyg packet init|publish`: the proof file is read before anything is signed
  and attached after the record lands, bound to the record CID. Verification
  against a calendar is NOT implemented - the submission wire format is
  unverified and the first real submission is operator-gated. A record is a
  record with or without an external witness.
- **Software Heritage archival.** Design only: the ecosystem-discovery
  artifacts (local scratch) name it as a direction; the storage pick and the
  Package URL approval are operator decisions. Nothing here submits, verifies
  or refuses for archival.

## 4. Verifying your own directory: the self-check

The procedure composes commands that exist today; there is no dedicated resolve
command. With a test name and a throwaway key:

1. **Sign the record.** `eyg packet init <name> --key <alias> --release
   <token>=<cid>`; publish later releases with `eyg packet publish <name>`.
   Gateways (`--gateway`), domain (`--domain`) and witness (`--witness`) are
   validated before anything is signed.
2. **Place the pointer.** Write `{"rec": <record CID>, "key": <keyid>}` at
   your chosen directory - the TXT at `_eyg.<name>`, the well-known files, or
   the git-track paths (sections 1.1-1.3). Both values are what the ceremony
   printed: the `cid:` and `key:` lines of its summary; `eyg packet show
   <name>` re-renders the chain with every signature re-verified.
3. **Pin it.** `eyg trust <name> <pubkey> --from <origin> [--directory ...]`.
   This is the trust-on-first-use refusal's answer: first use is a deliberate
   act.
4. **Resolve.** `eyg upgrade <name> <src>` walks the ladder through the pin.
   On success the record resolves through the directory; on failure the refusal
   says what happened (section 5) - read it before touching the service.

## 5. Failure taxonomy: which service to fix

The rule that shapes the table: authority failures never fall through;
transport failures always do. The refusal column is what the CLI prints, in
prose - the internal class names are an implementation detail.

| what the refusal says | fall-through? | the service to fix |
| --- | --- | --- |
| "the directory could not be reached" | yes - next directory, then the witness tier | the host's health, not its content |
| "the directory carries no record for this name" | yes - next tier if discovery, else fail | the pointer is not placed, or is at the wrong name |
| "the directory's record did not verify: a signature, a name, or a threshold it did not meet" | no - hard fail | the directory's pointer vs the record: wrong `rec`/`key`, or two distinct TXT bindings claiming the name (both shown); a zone or file that moved where the track will not vouch for |
| "key mismatch: the directory's record names a key other than the pinned one" | no - hard fail, named | the pin: run the `eyg trust` ceremony for this key |
| "the record is stale: expired, rolled back, or forked against what was seen before" | no - hard fail | the record, not a service: a rollback against the trust file, or a fork pair persisted under `eyg/forks/` - the user chooses |
| "the directory's bytes are not a sound record for this name" | yes - next directory, then hard fail | the bytes: re-hash the served bytes to the CID; well-known content-type and size discipline |

Two refusals the taxonomy does not soften: a CID mismatch is never fixed by
trying another directory, and verification is not optional anywhere - there is
no skip-verification flag.

## 6. Where the detail lives

- [`guides/use/name_resolution.md`](/guides/name-resolution) - the model: the directory
  ladder, the taxonomy, the trust rules, the fediverse lineage. This page never
  restates it.
- `spec/ns_format.md` - the pointer format, the resolver taxonomy, the ns/2
  `gateways` and `domain` fields (the spec is held for sign-off and still says
  "anchor").
- Module headers (each is the authoritative account of its track), under
  `languages/gmo/packages/loam/src/loam/`: the directory tracks (`anchor`, `dns_anchor`,
  `well_known`), carriage (`gateway`), the error taxonomy (`ns_errors`), the
  sidecar (`witness`).
- Tests (the behaviour, pinned): one test file per module above, under
  `languages/gmo/packages/loam/test/`; the trust and record ceremonies in
  `languages/gmo/packages/gleam_cli/test/eyg/cli/`.
- Provider API guides (call the API from an EYG program; they are not
  directory-placement guides): [`guides/use/github.md`](/guides/github),
  [`guides/use/dnsimple.md`](/guides/dnsimple), [`guides/use/netlify.md`](/guides/netlify).