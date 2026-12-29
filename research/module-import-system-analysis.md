# EYG Module Import & Distribution: Research and Analysis

Audience: EYG maintainers and collaborators. This document is self-contained; it
summarises a user-driven research effort into how EYG modules should be imported,
named, versioned, and hosted, with a path away from the centralized-only package
repository.

Date: 2026-12-13
Codebase state: `origin/main` @ `619ecd59` (all file citations below were
verified against this commit unless noted).

Conventions used below: **[FACT]** = verified against the codebase or a cited
source. **[PROPOSAL]** = design suggestion, not current behaviour. **[OPEN]** =
question needing a decision or further investigation.

---

## 1. User concerns and feature requests

The concerns that motivated this research, in order:

1. **Stable content addressing for expressions.** The upstream roadmap
   ("Stable content address for expressions", delivered 2025-03-10) requires a
   stable hash format so the `#` hash can act as a checksum and enable signing of
   package publishing, using DAG-JSON as storage/hashing format for the IR,
   "enabling storing EYG code on IPFS and building towards a decentralised package
   management solution."
2. **Can I import by hash today?** Yes — content references (`#<cid>`) exist in
   source and as CLI arguments (`eyg run #<cid>`). But there is no first-class,
   offline way to *compute* a CID for a local module (`eyg share` computes and
   uploads; there is no `eyg cid`), which is a usability gap for adopting hash
   imports.
3. **A DNS-like system for names.** The user wants `@name` to auto-resolve to a
   hash via the compiler, without trusting a single server.
4. **A decentralized module registry.** Explicit preference stated: "I'd prefer to
   use a decentralized solution to a module registry."
5. **Pluggable protocols.** The user asked whether the import system could allow
   choosing the *name protocol* (IPNS, atproto), the *host protocol* (IPFS or
   something else), the name, and the version — and whether the *version system*
   should be choosable, or whether versions should be part of the name such that
   a versionless import is invalid.
6. **Concern about centralization.** The current hub (eyg.run) is a single point
   of failure for both name resolution and byte storage; this is raised here
   for the upstream roadmap.

Design conclusions reached during the conversation (carried into §7–§9 as
proposals):

- Put protocol choice in **configuration**, not import syntax; keep references
  protocol-neutral.
- Do **not** let importers choose a version *system*; versions are opaque tokens
  owned by the registry, except the CID which is the only universal version.
- Keep unpinned imports **legal in development, rejected at share/publish time**
  (which EYG already enforces), optionally hardened with a lockfile.

---

## 2. Current implementation

All facts below verified against `origin/main` @ `619ecd59`.

### 2.1 Storage and hashing format

- **[FACT]** The IR structure is a valid
  [dag-json](https://ipld.io/docs/codecs/known/dag-json/) structure; bytes are
  encoded per the DAG-JSON spec (`spec/README.md:40-41`).
- **[FACT]** A module's CID is CIDv1 of its dag-json block: fixed header
  `[1, 169, 2, 18, 32]` (version 1, codec 0x0129 dag-json, sha256-256, 32-byte
  digest), rendered with multibase `b` (base32)
  (`eyg_packages/eyg/cid.eyg`; Gleam equivalent in `eyg/ir/cid`).
- **[FACT]** Hashing is deterministic for a given expression: the roadmap's
  "done when" criterion is met — same IR ⇒ same dag-json block ⇒ same CID.
- **[FACT]** `eyg share <file>` bundles local imports, replaces relative
  references with content references, uploads the bundle to the hub, and prints
  the root CID (`languages/gmo/packages/gleam_cli/src/eyg/cli/share.gleam`,
  `do_load`/`upload`).

### 2.2 Reference forms

- **[FACT]** The IR has five reference kinds
  (`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam:53-60`):

  | Variant | Text form | Stability |
  |---|---|---|
  | `Content(cid)` | `#bafy…` | Stable, self-verifying |
  | `Package(name)` | `@name` | Unstable — needs live registry |
  | `Version(name, version: Int)` | `@name:3` | Unstable — needs live registry |
  | `Pinned(Release(name, version: Int, cid))` | `@name:3:bafy…` | Stable |
  | `Relative(location: String)` | `import "./path"` | Workspace-local |

- **[FACT]** Versions are typed `Int` in both `Version` and `Release`
  (`tree.gleam:56`, `tree.gleam:73-74`).
- **[FACT]** Publishing rule: "To publish an EYG module it must contain only
  content references and pinned releases"
  (`guides/workspace_modules.md`); the `share` pipeline halts on unresolvable
  package/version references (`share.gleam`, `pin_k`).
- **[FACT]** Docs: `guides/syntax.md` §References (~lines 399-440) documents
  `#cid`, the three `@` forms, and `import`; `guides/workspace_modules.md`
  documents the five kinds. There is no dedicated standalone page.

### 2.3 Hosting and resolution flow

- **[FACT]** Everything is served by one hub. Default origin `https://eyg.run`,
  overridable via `EYG_ORIGIN`
  (`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/config.gleam:14-19`).
- **[FACT]** Runtime resolution (`languages/gmo/packages/loam/src/loam/execute.gleam`):
  - `@name` → `lookup_package` → queue `PullPackages` → hub returns archived
    entries → the entry's module CID → `lookup_reference` fetches the module.
  - `@name:version` and `@name:version:cid` → `lookup_version` /
    `lookup_pinned` analogous.
  - `#cid` → `lookup_reference` directly.
  - `import "path"` → `lookup_relative`, resolved against the workspace.
- **[FACT]** Hub wire protocol (`languages/gmo/packages/gleam_hub/src/eyg/hub/client.gleam`):
  - `GET /modules/<cid>` returns the dag-json module (`fetch_module_operation`,
    lines 72-75).
  - `POST /packages/pull` returns package entries; entries are ledger records
    with `entity`, `sequence`, `previous`, `type_`
    (`untethered/ledger/schema.gleam`, re-exported via
    `languages/gmo/packages/gleam_hub/src/eyg/hub/schema.gleam`).
  - `POST /packages/submit`, `POST /signatories/submit` for publishing.
- **[FACT]** **CID verification already happens on module fetch**:
  `fetch_module` recomputes the CID from the decoded dag-json
  (`cid.from_tree`) and compares it to the requested CID before accepting the
  module (`languages/gmo/packages/gleam_hub/src/eyg/hub/client.gleam:98-113`). The IR doc
  comment states the same: "Content and Pinned are verifyable against a given
  module" (`tree.gleam:49`). *(Note: an earlier hypothesis in the originating
  conversation suspected verification was missing; it is present on this path.)*
- **[FACT]** Signatories use ed25519 keypairs (`kryptos/eddsa` imported in
  `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/store.gleam`; `untethered/keypair`).
  The hub grants a principal CID ownership of a package name before it can
  publish (`guides/managing_signatories.md:117`).
- **[FACT]** Fetching effects are generic: `system.Fetch` (HTTP) and
  `system.Hash(algorithm, bytes)` (`languages/gmo/packages/loam/src/loam/system.gleam:39-46`;
  documented in `guides/cli_effects_reference.md`). No IPFS-specific effect
  exists — nor is one needed for gateway fetching.
- **[FACT]** There is no persistent content-addressed local module cache. The
  runtime cache (`eyg/hub/cache`) is per-run in-memory state; the on-disk cache
  directory is used only for signatory metadata
  (`languages/gmo/packages/gleam_cli/src/eyg/cli/signatory.gleam:48`).
- **[FACT]** "IPFS" appears nowhere in the codebase except a link on the website
  roadmap page (`languages/gmo/packages/website/src/website/routes/roadmap.gleam:328`). It is
  purely aspirational.

### 2.4 Summary picture

```
@standard ──► POST /packages/pull (eyg.run) ──► entry{version, cid}
#cid      ──► GET /modules/<cid> (eyg.run) ──► dag-json ──► CID verified ──► eval
```

The hub plays two roles: **name→CID registry** and **byte storage**. The CID is
already a real checksum; it is currently an integrity identifier *against a
single server*.

---

## 3. Open problems with the current implementation

1. **Single point of failure.** One origin serves name resolution *and* bytes.
   Outage, deplatforming, or compromise of eyg.run stops all `@name` imports and
   all unpinned fetches. Content references (`#cid`) survive only if the bytes
   are obtainable elsewhere — which they currently are not.
2. **No multi-source fetching.** There is exactly one origin; no mirror,
   gateway, or fallback list. Because the wire format is already
   content-verified, adding sources is safe — but nothing supports it today.
3. **Centralized name authorization.** Package name ownership is granted by the
   hub (`managing_signatories.md:117`). The namespace itself — who may be
   "standard" — has no decentralized anchor.
4. **No persistent local store.** Modules are re-fetched every run into an
   in-memory cache. A content-addressed on-disk store would be trivially correct
   (CID-keyed) and is a prerequisite for offline/multi-source use.
5. **No way to compute a CID locally.** `eyg share` computes the CID only as a
   side effect of uploading. Users cannot inspect or pre-pin a module's CID
   offline; a local `eyg cid` (or `--dry-run`) is missing.
6. **Version type is `Int`.** `Version(package, version: Int)` and
   `Release(package, version: Int, cid)` hard-code the hub's integer versioning.
   Any registry using semver, dates, or TIDs cannot be represented
   (`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam:56`, `:73-74`).
7. **Ledger verification depth is an open question.** Package entries carry
   `entity/sequence/previous` fields from the untethered ledger schema, but
   **[OPEN]** how thoroughly the client verifies publisher signatures and ledger
   consistency on the pull path was not fully audited for this document. This
   matters before the hub is demoted to "one of many mirrors".
8. **Pinned references still require the hub to resolve *dependencies*.** Even
   fully pinned modules fetch their dependency modules by CID from the same hub.
   There is no notion of "fetch this CID from *anywhere*".

---

## 4. Research: state of the art

### 4.1 Academia

- **dPAN — Distributed Package Management Network** (Kumari & al., 2010): early
  academic proposal for P2P package distribution tackling integrity *and*
  availability without a central server.
  <https://www.researchgate.net/publication/277209822_dPAN_distributed_package_management_network>
- **Dagnat & Koumadji, "Toward a distributed package management system"** (2011,
  EPTCS): identifies the downsides of centralized registries and argues for
  distributed deployment; a good framing citation for the maintainer discussion.
  <https://www.researchgate.net/publication/29599445>
- **D'mello et al., "Distributed Software Dependency Management Using Blockchain"**
  (2019): the now-standard academic pattern — **blockchain/smart contract for
  metadata, IPFS for bytes**; hash-on-publish, DHT for retrieval.
  <https://trap.ncirl.ie/3300/1/gavindmello.pdf>
- **"Cryptographic Registry Provenance"** (arXiv 2605.03309, 2026): analyses
  dependency-confusion attacks and proposes three cryptographic barriers
  (registry identity, dual-signature distribution, namespace binding). Notably
  observes that Go's `sum.golang.org` provides *append-only checksum
  verification* but **not namespace binding** — exactly the gap EYG's hub
  currently fills with centralized name grants.
  <https://arxiv.org/abs/2605.03309>

Takeaway: academia converges on splitting the problem into (a) content integrity
(solved by CIDs — EYG has this), (b) name binding (the open part), and (c)
availability (mirrors/P2P). Blockchains appear in the literature but are not
necessary once content integrity is solved.

### 4.2 Industry

- **The Update Framework (TUF)** — the de-facto standard specification for
  secure software update/distribution: role-based delegation (root/targets/
  snapshot/timestamp), protection even against compromised repository or signing
  keys. Directly relevant to designing EYG's namespace metadata.
  <https://theupdateframework.io/> ·
  <https://theupdateframework.github.io/specification/latest/>
- **Go modules** — the cleanest industrial model for *semi*-decentralized
  distribution: `proxy.golang.org` (availability), module mirrors, and
  `sum.golang.org` (an append-only, publicly auditable **checksum database /
  transparency log**). Checksums make proxies untrusted.
  <https://sscsecurity.dev/appendices/appendix-g/> ·
  <https://blog.trailofbits.com/2026/10/14/package-managers-have-an-integrity-problem/>
- **Transparency logs (Sigstore Rekor, PyPI transparency-log PEP draft)** —
  append-only Merkle logs with inclusion proofs and signed checkpoints; used to
  catch malicious releases. A candidate for EYG's name-change auditing.
  <https://openssf.org/blog/2025/12/19/catching-malicious-package-releases-using-a-transparency-log/> ·
  <https://github.com/trailofbits/pypi-transparency>
- **OCI Distribution Spec** — content-agnostic registry protocol: blobs
  addressed by digest, manifests referencing blobs, pull-by-digest with client
  verification; registries are interchangeable. Proof that "digest-addressed
  bytes + dumb HTTP" industrializes cleanly.
  <https://specs.opencontainers.org/distribution-spec/>
- **Nix content-addressed store** — the closest working precedent for EYG's
  goal: with content addresses, "you no longer have to trust the cache that the
  output it sends you corresponds to the path you asked for"; substituters
  (mirrors) become optional and interchangeable.
  <https://www.tweag.io/blog/2020-09-10-nix-cas/> ·
  <https://discourse.nixos.org/t/content-addressed-nix-call-for-testers/12881>
- **IPFS/IPLD ecosystem** — dag-json is an IPLD codec, so EYG blocks are native
  IPFS citizens; gateways are interchangeable HTTP front-ends; pinning services
  provide availability. Caveats: gateway deplatforming risk, IPNS propagation
  latency.

### 4.3 Unison — the closest language comparison

Unison is the strongest prior art: a language whose codebase is *itself* an
append-only, content-addressed database.

- **[FACT, sourced]** Every definition has a structural content hash
  (base32, e.g. `#in3bl5u64l` — strikingly similar to EYG's `#cid` syntax).
  Variable names are De Bruijn-indexed so they don't affect the hash; comments
  were discarded at hash time (2019 design); the hash of a definition encodes
  its exact dependencies. Names are *metadata* resolved at parse time; collisions
  produce hash-qualified display names (`foo#hash1`); branches have independent
  namespaces; upgrades are expressed as *patches*.
  <https://www.unison-lang.org/blog/writeup-of-our-first-unison-meetup/> ·
  <https://lwn.net/Articles/978955/>
- **[FACT, sourced]** Unison 1.0 stabilised the distributed runtime; **Unison
  Share** — "a cross between a package registry, a code forge, and a code
  browser" — is the community hub, and is itself **centralized** (operated by
  Unison Computing, a public benefit corp).
  <https://www.unison-lang.org/unison-1-0/> · <https://lwn.net/Articles/978955/>

**Comparison with EYG:**

| Dimension | Unison | EYG today |
|---|---|---|
| Identity of code | Per-definition structural hash | Per-module dag-json CID |
| Hash input | Structure with De Bruijn names; comments dropped | dag-json block (canonical JSON) |
| Names | Pure metadata (namegraph), resolved at parse time | IR references; `@` resolved at eval time |
| Granularity | Definition-level; no diamond-dependency conflicts | Module-level; hub integer versions |
| Hosting | Content-addressed but Share is centralized | Hub at eyg.run, verified fetch |
| Distribution protocol | Peer sync protocol (Merkle diffing) | HTTP GET /modules/<cid> |

Lessons for EYG:

1. Unison proves content-addressing decouples *identity* from *hosting* — but
   also shows that without a decentralized naming/sync layer, the de-facto hub
   re-centralizes anyway (Unison Share). EYG should therefore fix **both** tiers,
   not just storage.
2. Unison's hash-qualifying on name collision and "names as metadata" is a
   lighter-touch model than EYG's hub-granted name ownership, and avoids the
   `Int` version constraint entirely.
3. EYG's module-level granularity is simpler than Unison's definition-level
   hashing and adequate; dag-json's nested CIDs allow finer granularity later
   without breaking `#cid` references.

---

## 5. Short-list of specs this system should follow

Recommended (the doc's decision from the research above):

1. **CID (ISO/CIDv1) + IPLD + dag-json codec 0x0129** — already followed; keep.
   <https://ipld.io/docs/codecs/known/dag-json/>
2. **Multibase** for CID rendering — already followed (`b`/base32).
3. **DNS (RFC 1035 records) / DNSLink** for human-anchored name binding — TXT
   records pointing names at CIDs; the mechanism atproto handles also use,
   minus the social stack.
4. **The Update Framework (TUF)** — role model for the signed namespace/registry
   metadata (delegation, expiry, rollback protection), even if implemented
   minimally rather than via a TUF library.
5. **Transparency-log pattern** (append-only log + signed checkpoints, per
   Rekor/PyPI PEP drafts) for package name grants and version publication —
   mirroring Go's checksum DB.
6. **OCI Distribution Spec** as the reference shape for a *hub-agnostic* HTTP
   fetch protocol (pull-by-digest, interchangeable registries) — EYG's
   `GET /modules/<cid>` is already a minimal version of this.
7. **IPNS (libp2p)** as an *optional* name protocol — its ed25519 keys match
   EYG signatory keypairs; include only if DNS anchoring is insufficient.

Considered and deliberately **not** short-listed as primary: blockchain name
registries (unnecessary once CIDs verify; adds governance/cost), atproto
(social-protocol coupling, P-256/did:plc mismatch — see §6), Arweave as primary
(addressing mismatch; keep as archival tier option), Freenet as primary
(no CID compatibility; keep as resilience tier option).

---

## 6. Candidate systems: comparison, value-adds, pitfalls

| System | Role it could play | Name→CID | Bytes | Trust anchor | Fit notes |
|---|---|---|---|---|---|
| **IPFS/IPLD** | Storage tier | via name layer | native (dag-json blocks) | CID | Zero-friction: EYG blocks *are* IPLD. Gateways = dumb HTTP. Pitfall: gateway deplatforming → need multiple + local daemon |
| **IPNS** | Optional name protocol | ed25519-signed records | – | publisher key | Keys match EYG signatories. Pitfall: slow propagation, DHT flakiness |
| **DNS TXT / DNSLink** | Primary name anchor | domain-owner TXT → CID | – | domain owner | Simple, universally resolvable, no new infra. Pitfall: domain = trust (same model as TLS certs — acceptable) |
| **Hub-as-DNS** | Transitional name registry | hub index | hub HTTP | hub | Smallest change; hub shrinks to signed index. Pitfall: still single-writer |
| **Git mirror + checksum log** | Auditability + resilience | signed commits/tags | git hosts | log + signatures | Mirrors anywhere (GitHub/Codeberg/personal). Pitfall: git hosting still semi-centralized |
| **AT Proto** | Name + discovery layer | DNS-verified handles → DID | PDS blobs | did:plc/did:web | Strong naming infra; but P-256/did:plc mismatch, Bluesky governance gravity, social-shaped storage. Not primary |
| **Arweave** | Permanent archival tier | via manifests | tx-id addressing (not CID) | pay-once permanence | Addressing bridge needed. Resilience only |
| **Freenet** | Censorship-resistance tier | freenet-git mirror possible | CHK/SSK (own hashes) | voluntary replication | No IPLD compatibility; availability voluntary; pre-1.0 platform. Resilience only |

**Value-add features of the recommended path (§7 FS-B):**

- Verifiable bytes from *any* source — a malicious or buggy mirror cannot
  substitute content (CID re-verification already implemented on the hub path).
- Human-meaningful names owned by domains, resolvable with zero EYG-specific
  infrastructure.
- Hub becomes optional convenience (pinning/caching), not a requirement.
- No new runtime effects needed: `system.Fetch` + `system.Hash` cover gateway
  fetch and verification.
- Path from today is incremental: every step keeps `@name` and `#cid` syntax
  working.

**Pitfalls avoided:**

- No protocol identifiers baked into import syntax (source stays portable;
  `eyg share` rewriting stays trivial).
- No importer-chosen version schemes (avoids un-comparable orderings across
  registries).
- No blockchain dependency (governance, cost, and key-model mismatches avoided).
- No coupling to a social protocol's roadmap/governance.
- No "versionless = invalid" language breakage — the publish gate already
  enforces determinism where it matters.

---

## 7. Ideal future states

### FS-A — "Verified multi-source" (minimal)

Keep the hub as name registry; make bytes fetchable from anywhere.

- **Name resolution:** hub (`POST /packages/pull`), unchanged.
- **Hosts:** ordered fallback list — hub, then IPFS gateways / mirrors for
  `GET-equivalent` CID fetches; local persistent block store consulted first.
- **Versioning:** unchanged (integer).
- **Trust anchor:** hub for names; CID verification for bytes (already done).
- **Insertion points:** `eyg_hub/client.gleam` (source-agnostic fetch),
  `config.gleam` (origin list), `loam/execute.gleam` (lookup unchanged),
  new persistent store in `loam` cache layer.
- **Solves:** SPOF for bytes, offline re-fetch, no new trust assumptions.
- **Does not solve:** name authorization centralization.

### FS-B — "DNS-anchored names + IPFS storage" (recommended)

- **Name resolution:** each package publishes a small **signed namespace
  record** (`{name, latest, releases: {n → cid}, signatory}`) to IPFS. A DNS TXT
  record (`_eyg.standard.eyg.run`) anchors the current namespace-record CID.
  `@standard` resolution: DNS → namespace record (ed25519-verified) → CID. The
  hub remains as a cache/mirror of this data (Go-model proxy), not an
  authority. Metadata format follows TUF's role/expiry ideas minimally.
- **Hosts:** IPFS (gateways + optional local Kubo) as primary byte store; hub
  and git mirrors as secondary; CID verification everywhere.
- **Versioning:** still integer tokens *for now*, but recorded opaquely so a
  later widening to string tokens is non-breaking (§9 M3).
- **Trust anchor:** domain ownership (names) + publisher ed25519 key
  (namespace records) + CID (bytes). Three independent, standard mechanisms.
- **Insertion points:** new resolver module beside `eyg_hub/client.gleam`;
  `execute.lookup_package/version` consult resolver chain; `publish.gleam`
  writes namespace records; config gains resolver/host lists.
- **Solves:** name authorization, byte SPOF, deplatforming of a single pinner.
- **Trade-off:** domain owners become name authorities (accepted: same model as
  TLS certificate domain validation).

### FS-C — "Fully pluggable distribution" (aspirational)

FS-B plus:

- **Name protocols as a configured chain:** DNS, IPNS (ed25519 match), and
  optionally atproto handles — each a resolver plugin; references remain
  protocol-neutral in source.
- **Version tokens widened to opaque strings** in the IR
  (`Version(package, token: String)`), registry-interpreted; lockfile
  (`eyg.lock`: name+token → CID) written by `run`/`share` for reproducibility.
- **Resilience tiers:** git mirror of the namespace log; freenet-git mirror;
  optional Arweave archival of published blocks.
- **Trust anchor:** unchanged trio, plus transparency-log auditing of
  namespace-record changes.
- **Cost:** IR-breaking change (Int → String versions) and a resolver plugin
  API; hence aspirational, sequenced after FS-B proves out.

---

## 8. Gap analysis — FS-B vs current state

| Component | Current (verified) | FS-B target | Gap / work |
|---|---|---|---|
| Byte addressing | CIDv1 dag-json, deterministic | same | **None — done** |
| Byte verification | `fetch_module` re-hashes & compares (`gleam_hub/client.gleam:98-113`) | same, for all sources | Port verification into a source-agnostic fetch path |
| Byte storage | hub only | IPFS + hub + mirrors as fallback | Gateway fetcher, fallback list config, local block store |
| Name→CID | hub `POST /packages/pull`; hub grants names | DNS TXT → signed namespace record | New record format + signing; DNS anchoring process; resolver |
| Namespace trust | hub name grants (`managing_signatories.md`) | domain owner + publisher signature | Policy decision with maintainer; migration for existing names |
| Versioning | `Int` in IR | opaque token (FS-C), integer-compatible now | None for FS-B; flag for FS-C |
| Publishing flow | `eyg publish` → hub submit | also writes namespace record to IPFS; prints CID | Extend `publish.gleam`; local CID computation (`eyg cid`) |
| Local caching | in-memory per run | persistent CID-keyed store | New store + GC policy |
| Effects | `Fetch`, `Hash` suffice | same | **None — no new effects needed** |
| Auditability | hub ledger (untethered) | transparency log of namespace changes | Append-only log of signed records (can reuse untethered) |

**Top risks:** (1) namespace migration for already-published packages — needs a
signing ceremony mapping hub-granted names to domains/keys; (2) IPFS gateway
reliability — mitigated by fallback chains and mirroring; (3) scope creep into
FS-C features before FS-B is proven.

---

## 9. Implementation plan (milestones)

### M1 — Trust-free fetching (FS-A core)
- [ ] Persistent content-addressed local block store (CID-keyed, with GC).
- [ ] Source-agnostic module fetch: try local store → origin list (hub, then
      configured gateways/mirrors); verify CID on every fetch (reuse
      `cid.from_tree` check).
- [ ] Config: `EYG_MODULE_HOSTS` / config-file host list with fallback order.
- [ ] `eyg cid <file>`: compute and print a module's CID locally without
      uploading (offline hash inspection).
- [ ] Test: fetch same CID from two different hosts; corrupt-bytes rejection test.

### M2 — Signed namespace records (FS-B core)
- [ ] Define namespace-record format (name, versions→CIDs, signatory key,
      expiry; TUF-inspired minimal roles).
- [ ] `eyg publish` additionally writes/signs the namespace record and uploads
      to IPFS; prints record CID.
- [ ] Resolver: DNS TXT → namespace record → CID, with signature verification;
      hub falls back to being a mirror of records.
- [ ] Migration plan doc for existing hub-granted package names (signing
      ceremony: hub principals ↔ domains).
- [ ] Test: resolver offline-with-cache; tampered-record rejection.

### M3 — Version tokens and lockfiles (FS-C prep)
- [ ] Widen `ir.Version`/`Release` from `Int` to opaque `String` token (IR +
      parser + printer migration; integer tokens remain valid).
- [ ] `eyg.lock`: record resolved name+token → CID on `run`/`share`; honour
      lockfile on subsequent runs.
- [ ] Resolver-chain config: multiple name protocols tried in order.
- [ ] Decision checkpoint with maintainer: is FS-C warranted?

### M4 — Resilience tiers (optional, FS-C)
- [ ] Git mirror of the namespace log (namespace records mirrored to a repo;
      checksum-auditable).
- [ ] Evaluate freenet-git mirroring and Arweave archival for published blocks.
- [ ] Evaluate IPNS resolver plugin (ed25519 alignment with signatories).
- [ ] Transparency-log monitoring of namespace-record changes (Rekor-pattern).

Each milestone is independently shippable; M1 alone removes the byte-level SPOF
and is fully backwards compatible.

---

## 10. References

Codebase (all `origin/main` @ `619ecd59`):
`spec/README.md` · `guides/syntax.md` · `guides/workspace_modules.md` ·
`guides/managing_signatories.md` · `guides/cli_effects_reference.md` ·
`eyg_packages/eyg/cid.eyg` · `languages/gmo/packages/eyg/src/eyg/ir/tree.gleam` ·
`languages/gmo/packages/loam/src/loam/execute.gleam` · `languages/gmo/packages/loam/src/loam/system.gleam` ·
`languages/gmo/packages/gleam_hub/src/eyg/hub/client.gleam` ·
`languages/gmo/packages/gleam_hub/src/eyg/hub/schema.gleam` ·
`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/config.gleam` ·
`languages/gmo/packages/gleam_cli/src/eyg/cli/share.gleam` ·
`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/store.gleam` ·
`languages/gmo/packages/untethered/src/untethered/ledger/schema.gleam`

Web sources:
- IPLD dag-json codec: <https://ipld.io/docs/codecs/known/dag-json/>
- The Update Framework: <https://theupdateframework.io/>
- Go supply-chain model (proxy/sumdb/mirrors):
  <https://sscsecurity.dev/appendices/appendix-g/> ·
  <https://blog.trailofbits.com/2026/10/14/package-managers-have-an-integrity-problem/>
- Transparency logs:
  <https://openssf.org/blog/2025/12/19/catching-malicious-package-releases-using-a-transparency-log/> ·
  <https://github.com/trailofbits/pypi-transparency>
- OCI Distribution Spec: <https://specs.opencontainers.org/distribution-spec/>
- Nix content-addressed store: <https://www.tweag.io/blog/2020-09-10-nix-cas/> ·
  <https://discourse.nixos.org/t/content-addressed-nix-call-for-testers/12881>
- dPAN: <https://www.researchgate.net/publication/277209822_dPAN_distributed_package_management_network>
- Dagnat & Koumadji 2011: <https://www.researchgate.net/publication/29599445>
- Blockchain+IPFS dependency management (D'mello 2019):
  <https://trap.ncirl.ie/3300/1/gavindmello.pdf>
- Cryptographic Registry Provenance (2026): <https://arxiv.org/abs/2605.03309>
- Unison meetup writeup (hashing/naming):
  <https://www.unison-lang.org/blog/writeup-of-our-first-unison-meetup/>
- LWN, "Programming in Unison" (2024): <https://lwn.net/Articles/978955/>
- Unison 1.0 announcement: <https://www.unison-lang.org/unison-1-0/>
- AT Protocol (Wikipedia): <https://en.wikipedia.org/wiki/AT_Protocol>
- Freenet: <https://freenet.org/>