---
name: Name resolution
description: How an EYG package name is registered and resolved - the signed record, the three name tiers, the anchor ladder (DNS TXT, well-known, gateways), trust pins with their rollback and fork rules, and the fediverse lineage of the design.
group: Tooling
order: 276
---

# Name resolution

## Why this page exists

`guides/packages.md` describes how `@name` resolves in the CLI today: lockfile,
record registry, hub. That ladder is the surface. Under it sits the model this
page documents: a name is registered as a signed, sequence-chained record and
resolved through independently configured anchors - so no central name authority
is needed, and the hub is a gateway, not an authority. The design took what the
fediverse got right about names that outlive their servers, and refused what it
got wrong; section 3 says which is which.

Status discipline, applied throughout: **wired** means a CLI path calls it
today; **decided, not yet syntax** means an operator decision is recorded but
the surface does not carry it; **sign-off pending** means spec text on the
branch lands only with the operator's sign-off. Citations are `path:line` into
this tree, verified 2026-12-17.

## 1. The model in one paragraph

A publisher registers a name by signing a record: the name, a sequence number,
the previous record's CID, a release map (version token -> content CID), and
the signing keys (`packages/loam/src/loam/ns.gleam`). Consumers resolve the
name through an anchor - a DNS TXT record, a well-known file, or a pinned key -
verify the signature chain, and fetch release bytes by CID. An anchor can be
wrong, stale or hostile; it cannot forge a record. A record can change its
mind only by publishing a new signed record; every change is sequenced and
visible to anyone holding the old one. The CID is the proof throughout: an
index, an anchor or a gateway can mislead you about *finding* a name, never
about *verifying* its content.

**The three name tiers.** The M1.5 grammar decision fixes three tiers, one
rule - a name resolves by where its locator lives: a **local alias**
(`@alice/hello`, locator the record registry, found by pack and add), a
**key-derived** name (`@ed25519:<hash>/hello`, locator the key hash, found
through anchors), and a **domain** name (`@hello.alice.net`, locator the
domain's records, found through DNS) (`guides/packages.md:269-281`). Bare
`@name` stays forever as the hub-legacy tier. The decision record - grammar
options A + C, the measured spike costs, the merge conditions - is
`guides/packages.md`, "Qualified names (grammar A + C)"; this page names the
tiers, that page owns the decision. The parser does not carry the qualified
forms today: the charset after `@` is lowercase, digits and underscore, so
`@alice/hello` and `@hello.alice.net` do not parse yet - decided, not yet
syntax (section 7).

## 2. Registering a name: the publisher ceremony

**Wired.** `eyg record init <name>` makes genesis; `eyg record publish <name>`
extends it (seq bumps, the release map appends) (`packages/gleam_cli/src/eyg/cli/record.gleam`,
usage strings at `packages/gleam_cli/src/eyg/cli/args.gleam:904-905`):

```
eyg record init math --key alice --release 1.0.0=<cid> \
  [--latest <token>] [--anchor <origin>] [--token-env <VAR>] \
  [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>]
```

Three things are validated **before anything is signed**, so a bad edit does
not land (`record.gleam:init`, the `use ... <- system.then(...)` ladder at the
top of the function):

- the gateway list (`record.gleam:494` `validate_gateways` - strict https
  origins, a reachability probe per entry),
- the domain shape (`ns.domain_problem`, normalised before signing),
- the witness proof file (`record.gleam:402` `read_witness` - a file that
  cannot be read refuses the ceremony outright).

The record is signed by the key the signatory store names; private keys never
leave the store (`guides/key_custody.md`).

**ns/1 vs ns/2.** A record with no gateways and no domain is `eyg/ns/1` -
the bytes that have always existed. A record that names gateways or a domain
is `eyg/ns/2`, a new spec string, not new fields on ns/1 (`spec/ns_format.md:49`).
The ns/2 extension adds two fields (`spec/ns_format.md:68-69`):

| field | shape | role |
| --- | --- | --- |
| `gateways` | ordered list of URL strings, required in ns/2, may be empty | the carriage ladder (section 4.3) |
| `domain` | string or absent | the domain this record binds to (section 4.4) |

**Sign-off pending.** The ns/2 spec text is drafted on the branch
(`spec/ns_format.md:49`, drafted `b2fb834d`, 2026-12-16) and lands only with
the operator's sign-off. One divergence is flagged for that sign-off: the spec
draft describes publish defaulting gateways to the hub plus the publisher's
own origin, while the shipped code implements explicit `--gateway` only - no
default list. The convention is recorded in the spec
(`spec/ns_format.md:81`): "The hub is gateway zero by convention" - it is
the convention the spec describes, not behaviour the CLI adds for you.

## 3. The fediverse lineage

The design is documented against the fediverse in the research responses at
`.ai-work/name-resolution-research-response-9.md` and
`.ai-work/name-resolution-research-response-10.md`, and the borrow list in
`.ai-work/module-name-resolution-roadmap.md` (all gitignored scratch - cited
as lineage; every behavioural claim in this page is cited from the tree).
The fediverse has the same problem EYG solves - a name is a pointer into
someone else's server - and is further along on portability, structurally
behind on the half EYG already solved.

**Imported, because it is right:**

- **Gateways as an ordered list in the object.** FEP-ef61's portable objects
  carry a `gateways` property - "an ordered list of gateways where the latest
  version of that actor object can be retrieved" (response-9 line 27). EYG's
  record carries the same shape (`spec/ns_format.md` ns/2 `gateways`), tried
  in order with the CID verified on arrival (`gateway.gleam`, header).
- **Bidirectional binding.** AT Proto's handle rule: "the DID document must
  claim the handle, and the handle must resolve to the DID identifier" -
  otherwise "anybody could create handle aliases for third-party accounts"
  (response-9 line 51). Mastodon's reciprocal `alsoKnownAs` Move rule is the
  same lesson (line 62). EYG's domain binding is exactly this: DNS names the
  key, **and the signed record names the domain**; a record claiming a domain
  it cannot be found at is not a valid record (`packages/loam/src/loam/domain_binding.gleam`,
  header; `spec/ns_format.md:109-115`). One direction is a claim anyone can
  make; two directions is a proof.
- **The tiny-pointer / bigger-record split.** DNS carries the small binding
  (its 255-octet cap), HTTP carries the record with its release map
  (`packages/loam/src/loam/well_known.gleam`, header).
- **Key-derived IDs.** FEP-ef61 requires `did:key`; EYG already had the
  construction - a key-derived name tier (`@ed25519:<hash>/hello`,
  `guides/packages.md` "Qualified names" table).

**Imported with a caveat: did:webvh.** did:webvh (DIF v1.0; Swiss e-ID, BC
Gov) is the standards-side confirmation that the record chain is standard-
shaped: a log of key-history versions from genesis, a self-certifying
identifier, pre-rotation, witnesses (response-10:48;
`module-name-resolution-roadmap.md:1577-1580`). Two pieces were adopted.
**Pre-rotation** - commit to the next key before using it - which the record
already carries (`keys.next`, `packages/loam/src/loam/ns.gleam:38-39`).
**Witnesses**, "independent parties co-signing updates"
(`.ai-work/package-manager/NEXT-PHASE-PLAN.md:1202-1203`): "its *witness* is
the one piece worth adding" (roadmap:1580) - that idea became the T18 sidecar
of section 5. What was deliberately not adopted is the DID layer itself:
response-10 names it "the useful thing to read even if you don't adopt it"
(response-10:46) - EYG's identity is the content hash, so a second identifier
format is the indirection the DID refusal below rejects. did:webvh's value
here is de-risking, not borrowing: the chain is what a standards body
converged on for domain-hosted identity (response-10:50).

**Refused, with the reasons:**

- **The DID layer.** FEP-ef61's DID machinery exists because the thing being
  identified has no natural content hash. EYG's identity *is* the hash of the
  content; a DID document would be a second indirection whose only job is to
  point at a CID that could be named directly (response-9 line 69).
- **An online handle lookup in the resolution path.** A WebFinger-style
  lookup is a network call before you know anything; a handle lookup here is
  a cache miss, not a failure (line 67).
- **"Migration = tell followers."** Mastodon's Move is a notification;
  EYG's transitions are cryptographic and verifiable by anyone - not softened
  to a fan-out (line 68).

**The adoption caveat.** FEP-ef61's content-addressed portable objects sat
unbuilt for years - its own discussion thread says so (line 29). That is an
argument for building the idea where identity already is the content hash,
not for adopting the FEP. EYG builds the shapes, not the spec.

## 4. Resolving a name: the anchor ladder

**Wired into the library and into `eyg upgrade`; not into `@name` references.**
The resolver ladder (`packages/loam/src/loam/resolver.gleam:99-110`) takes
tagged anchors - `HttpsAnchor`, `DohAnchor` (DNS-over-HTTPS), `WellKnownAnchor`
- in order. The trust ceremony is the CLI's caller: `eyg upgrade` re-resolves
a pinned name through `trust.resolve` (`packages/gleam_cli/src/eyg/cli/upgrade.gleam:292`),
which builds the anchor list from the pin (`trust.gleam:434`, `resolver.lookup`
at `trust.gleam:464`). `@name` references in `eyg run`/`eval`/`check` still
ride the lockfile -> record registry -> hub ladder (`guides/packages.md`
"How a name resolves"); wiring the anchor ladder into that path is not done.

The taxonomy governing the ladder (one rule): **authority failures stop,
transport failures fall through.** `Unauthorized` and `Stale` are authority
failures - they stop the ladder where they stand. `Transient`, `Absent` and
`Corrupt` are transport failures - they move to the next anchor, and after the
last one to the witness tier (section 4.5).

### 4.1 DNS TXT track

The TXT record at `_eyg.<name>` carries the pointer `{rec, key}` and serves
the pointer only; bytes come from the HTTP tracks (`dns_anchor.gleam`, header).
Version A is DNS-over-HTTPS - one HTTPS GET through the existing Fetch effect,
decided 2026-12-15 (`dns_anchor.gleam`, header; measured 0.03-0.43 s per query).

**Every TXT entry is read, never the first alone** - "that is how a second
record gets planted invisibly" (`dns_anchor.gleam`, header, T17). Entries that
parse to the same binding collapse; two **distinct** bindings claiming the name
refuse and show both, as `Unauthorized` - hard, no fall-through (resolution 8).
The rest of the rough-cases layer rides here: CNAMEs refused, answers whose
name is not the queried name refused, non-ASCII refused, TTL clamped, DNSSEC
carried but never gated.

### 4.2 Well-known track

`/.well-known/eyg/<name>` is the binding document (the frozen pointer JSON);
`/.well-known/eyg/records/<cid>` is the record bytes (`well_known.gleam`,
header, T15). The only anchor a plain static host can serve - it changes the
anchor from "must know how to edit TXT" to "upload a file". Its discipline:

- JSON content-type required, **no sniffing** (a well-known document that
  claims to be JSON must say so);
- a 64 KB pre-parse cap before anything is parsed;
- redirects: at most 3 hops, https only, within the same registrable domain;
- cache discipline: the cache holds the pointer - the hint - only: 24 h
  default when Cache-Control is absent, 48 h hard maximum, errors cached up
  to an hour; record bytes are evidence, verified on every arrival by their
  CID, never cached (`well_known.gleam`, header).

### 4.3 Gateway carriage: phase 2, never discovery

Once a CID is in hand - from a verified record, a lockfile pin, or any other
tier - the record's gateway list is the ordered origin ladder for the bytes it
names (`gateway.gleam`, header, T14). The ladder takes a **CID, not a name**,
and verifies the CID on arrival at every gateway; a gateway serving bytes whose
CID does not match is skipped, not trusted. "A locator is never an authority."

The two phases never mix, which is what dissolves the bootstrap circularity:
phase-2 inputs (CID, record bytes) are verified, not discovered. Discovery stays
the anchors' job - trust pin, DNS TXT, well-known, git. Precedence places the
gateway list last: DNS TXT > `.well-known` > gateways (`spec/ns_format.md:102`),
and in the precedence decision proper the gateway list **never enters at all**
- it decides where bytes come from once the record is in hand, never what is
true (`precedence.gleam`, header).

### 4.4 Domain binding: a claim met, not a claim made

The `domain` field is the record naming the domain whose DNS binding speaks for
its key; the proof is bidirectional (`domain_binding.gleam`, header, T16;
`domain_binding.gleam:91` `check`). Enforcement in the resolver is **gated on
the M1.5 grammar merge** (decision 11a, option (a)): the mechanism is built and
tested, the wiring point is recorded in the module header, and the first
qualified/domain name reaching the parser fires it. Until then a domain field
is validated at publish and bound at resolution, but no resolver refuses a
name for a missing binding.

### 4.5 The witness tier - and a terminology note

After the last anchor, the ladder falls to the **witness tier**: the last-seen
record, if the store carries its bytes (`guides/packages.md` "Anchors" section;
`resolver.gleam:196` `witness`). That is offline-with-cache: not a cache hit in
the performance sense, but the last-seen record answering when every mirror has
fallen through.

**Terminology note.** This page also uses "witness" for something else - the
external-evidence sidecar of section 5 (T18). The two are unrelated:

- **witness tier** (older usage, `packages.md`): the resolver's last-resort
  last-seen record, part of the cache;
- **witness sidecar** (T18, this page): publisher-carried external evidence
  (an OpenTimestamps proof) beside a record, never a resolution requirement.

`guides/packages.md` carries a parenthetical pointing here so the two readings
do not collide.

## 5. The witness sidecar: external evidence, mechanism only

**Wired as a mechanism; the calendar client is not built.** The idea's lineage
is did:webvh's witnesses (section 3): evidence outside the trust set, never a
name authority (`module-name-resolution-roadmap.md:1570`). `--witness <file>`
on `eyg record init`/`publish` attaches an OpenTimestamps-style proof beside
the record (`record.gleam:438` `attach_sidecar`, `record.gleam:390`
`witness_line`):

- the proof file is read **before anything is signed** (`record.gleam:402`),
  so a bad edit does not land - the same rule as gateways and domain;
- the sidecar is attached **after the record lands**, bound to the record CID
  this ceremony signed; the digest is derived from the CID's multihash, never
  typed (`packages/loam/src/loam/witness.gleam:66` `Sidecar`, `:94` `sidecar`,
  `:115` `sidecar_problem`);
- the witness label is the file's path - where the proof came from, as the
  publisher carries it;
- a sidecar for another record's CID, an empty proof, or a missing label is
  refused by `sidecar_problem` - a sidecar that witnesses nothing is noise.

**Verification against a calendar is NOT implemented.** It needs the OTS
verifier; the submission wire format is unverified, so the first real submission
is operator-gated (the trigger is named in `witness.gleam`'s header). Inclusion
is a sidecar, **never a resolution requirement** - a record is a record with or
without an external witness, and nothing here fetches, verifies, or refuses for
lack of one.

## 6. Trust: the pin is the only key

**Wired.** `eyg trust <name> <pubkey> --from <origin> [--anchor
dns-txt|well-known|git]` pins a key at its locator
(`packages/gleam_cli/src/eyg/cli/args.gleam:1077`); the pin stores the locator
and the anchor kind (`trust.gleam:64` `Pin`). Resolution through
`trust.resolve` (`trust.gleam:434`) uses the pin as the only key and the
locator as the only anchor:

- **TOFU is refused outright.** A name with no pin does not resolve - the
  refusal names the ceremony that must run first (`trust.gleam:431`, `:450`).
  First use is a deliberate act, never an accident. The library ladder still
  emits a `first_contact` signal for TOFU first contact (`resolver.gleam:7-10`,
  `:90`) - the cache layer tolerates pinning on first contact - but the CLI's
  trust path is the caller that refuses to: a pinless name refuses here, not
  at the cache.
- **Key mismatch names the mismatch and never falls through.** A record signed
  by a different key refuses by name - not through another anchor, not through
  the hub (`trust.gleam:resolve`, the `KeyMismatch` branch).
- **Seq high-water: rollback against the trust file.** The pin carries the
  highest seq seen for its name (`seq_high_water`, additive on read - a v1 pin
  reads as none and resolves exactly as before). The resolver raises it lazily
  where it sees records (`trust.gleam:567` `raise_high_water`), and a record
  below it is refused as a rollback - caught even when the cache, the hint
  store, was wiped (`witness.gleam:180` `rollback_problem`; refusal text
  `trust.gleam:585`). The protection rides the pin, which the user pinned
  deliberately, not the cache, which wiping must never break protection of.
- **Fork: split view, persisted and refused.** Two validly signed records for
  the same seq is not a verification failure - it is evidence of a fork. The
  pair is persisted, named, under `eyg/forks/` (`witness.gleam:144`
  `SplitView`, `:213` `forks_beside`; the resolver persists it best-effort at
  `resolver.gleam:245` `persist_fork`), and use of either is still refused
  until the user chooses. The refusal is the security action, the persistence
  the evidence, and the class is `Stale` whether or not the pair lands.

## 7. What is deliberately not built

The plan names each of these as explicitly not built, and the tree agrees
(`witness.gleam`, header; `guides/packages.md` "Decided directions"):

- **a freshness oracle** - nothing here tells you a record is current beyond
  the seq chain and the anchors;
- **a revocation service** - there is no second lookup path for revocation;
  a yank is advisory work with its own named trigger (`REMAINING-TASKS.md` C1);
- **a second lookup path for convenience** - the ladder has one discovery
  route per track; disagreement is a refusal, not a tie to break;
- **a skip-verification-in-dev flag** - verification is not optional anywhere.

Domain enforcement waits on the M1.5 grammar merge (section 4.4); the ns/2 spec
text waits on sign-off (section 2); qualified name syntax waits on the same
merge - the three tiers are enumerated in section 1, the decision record is
`guides/packages.md` "Qualified names", and the charset after `@` is today
lowercase, digits and underscore, so `@hello.alice.net` does not parse yet.

## 8. Where the detail lives

- `spec/ns_format.md` - the record format; the ns/2 extension at `:49`, anchor
  precedence at `:102`, what ns/2 does not add at `:120`, the anchor pointer at
  `:231`.
- `spec/lock_format.md` - the v1.1 reservation carrying the vouching anchor
  kind (`:106`).
- Module headers (each is the authoritative account of its rule):
  `packages/loam/src/loam/` - `dns_anchor.gleam`, `well_known.gleam`,
  `gateway.gleam`, `domain_binding.gleam`, `precedence.gleam`, `witness.gleam`,
  `resolver.gleam`.
- Tests (the behaviour, pinned): `packages/loam/test/` - `dns_anchor_test.gleam`,
  `well_known_test.gleam`, `gateway_test.gleam`, `domain_binding_test.gleam`,
  `witness_test.gleam`, `resolver_test.gleam`; `packages/gleam_cli/test/eyg/cli/` -
  `trust_test.gleam`, `record_test.gleam`.
- The fediverse research: `.ai-work/name-resolution-research-response-9.md`
  (scratch, gitignored - lineage only).