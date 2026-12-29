---
name: Name resolution
description: How an EYG packet name is registered and resolved - the vocabulary (records, directories, gateways, pins, witnesses), the three name tiers, the directory ladder, the trust rules, and the fediverse lineage of the design.
languages: EYG, GMO
group: Tooling
order: 276
---

# Name resolution

## Why this page exists

`guides/use/packages.md` describes how `@name` resolves in the CLI today: lockfile,
record registry, hub. That ladder is the surface. Under it sits the model this
page documents: a name is registered as a signed, sequence-chained record and
resolved through independently configured directories - so no central name authority
is needed, and the hub is a gateway, not an authority. The design took what the
fediverse got right about names that outlive their servers, and refused what it
got wrong; section 4 says which is which.

Status discipline, applied throughout: **wired** means a CLI path calls it
today; **decided, not yet syntax** means an operator decision is recorded but
the surface does not carry it; **sign-off pending** means spec text on the
branch lands only with the operator's sign-off.

## 1. The vocabulary: the new concepts, and why they carry these names

The design coins or borrows a handful of words. Each earns its place by doing
one job; section 4 says where each came from.

- **Content identifier (CID)** - the fingerprint of content itself: a hash of
  the bytes, written into the record and into every directory that points at it.
  Verify the hash and you have verified the content, whoever served it. The
  CID is the proof throughout this page.
- **Record** - the signed, sequenced statement that a name *is*: its name, a
  sequence number, the previous record's CID, a release map (version token ->
  content CID), and the signing keys. The word is borrowed from logs and
  ledgers: an auditable entry, signed, chained to the entry before it. A
  name's history is the chain of records, and anyone holding an old record can
  check every claim in it. The CLI's commands for the record tier are
  `eyg packet init|publish|show` - the command speaks the user's noun, the
  artifact keeps the spec's.
- **Directory** - a place where names are listed and served: a DNS TXT record,
  a well-known file, a repository path. A name is a free-floating label: it has
  no server and no home; a directory is an addressable place, queried
  independently, that holds the name's current claim in place - the way an
  anchor holds a floating hull, which is the design's earlier working name for
  this tier (the spec `spec/ns_format.md`, held for sign-off, still says
  "anchor"). The directory carries a deliberately tiny pointer - just the
  current record's CID and the signing key - and it says "this record is the
  current claim." You check the directory; it never decides for you.
- **Gateway** - a door, not a decision. The name and the shape are inherited
  from FEP-ef61's portable objects, which publish a `gateways` property:
  "an ordered list of gateways where the latest version of that actor object
  can be retrieved." Bytes fetched from any gateway are re-hashed against the
  CID the record names; a gateway serving the wrong bytes is skipped, not
  trusted. A locator is never an authority.
- **Pin (trust pin)** - from map pinning and SSH's known-hosts file: a
  deliberate, named act that makes one public key the only key for a name.
  Nothing else unlocks the name - not the hub, not a cache, not first use.
- **Witness** - the word does two jobs here, and this page keeps them apart
  (the terminology note is in section 5.5): the **witness tier**, the
  resolver's last resort - the last-seen record answering when every directory
  has fallen through - and the **witness sidecar**, external evidence carried
  beside a record, typically an OpenTimestamps proof that someone with a
  calendar saw this version at this time. The sidecar idea is inherited from
  did:webvh, where independent witnesses co-sign each version.
- **Hub** - the default origin most clients know. "Gateway zero" by
  convention: publishers name it first, but the hub is a gateway, not an
  authority - its disappearance must be a non-event.

## 2. The model in one paragraph

A publisher registers a name by signing a record; consumers resolve the name
through a directory - a DNS TXT record, a well-known file, or a pinned key -
verify the signature chain, and fetch release bytes by CID. A directory can be
wrong, stale or hostile; it cannot forge a record. A record can change its
mind only by publishing a new signed record; every change is sequenced and
visible to anyone holding the old one. An index, a directory or a gateway can
mislead you about *finding* a name, never about *verifying* its content.

**The three name tiers.** The grammar decision fixes three tiers, one rule -
a name resolves by where its locator lives: a **local alias**
(`@alice/hello`, locator the record registry, found by pack and add), a
**key-derived** name (`@ed25519:<hash>/hello`, locator the key hash, found
through directories), and a **domain** name (`@hello.alice.net`, locator the
domain's records, found through DNS). Bare `@name` stays forever as the
hub-legacy tier. The decision record - the grammar options, the measured spike
costs, the merge conditions - is `guides/use/packages.md`, "Qualified names
(grammar A + C)"; this page names the tiers, that page owns the decision. The
parser does not carry the qualified forms today: the charset after `@` is
lowercase, digits and underscore, so `@alice/hello` and `@hello.alice.net` do
not parse yet - decided, not yet syntax (section 8).

## 3. Registering a name: the publisher ceremony

**Wired.** The command surface is `eyg packet`: the command speaks the user's
noun - the packet you are registering - while the artifact keeps the record
format spec's noun, a record. `eyg packet init <name>` makes genesis;
`eyg packet publish <name>` extends it (the sequence number bumps, the
release map appends):

```
eyg packet init math --key alice --release 1.0.0=<cid> \
  [--latest <token>] [--directory <origin>] [--token-env <VAR>] \
  [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>]
```

Three things are validated **before anything is signed**, so a bad edit does
not land:

- the gateway list - strict https origins, a reachability probe per entry;
- the domain shape - normalised before signing;
- the witness proof file - a file that cannot be read refuses the ceremony
  outright.

The record is signed by the key the signatory store names; private keys never
leave the store (`guides/use/key_custody.md`). The ceremony prints the two values
a pointer needs - the record's CID and the signing key id - so you can place
the record at a directory the moment it signs.

**ns/1 vs ns/2.** A record with no gateways and no domain is `eyg/ns/1` -
the bytes that have always existed. A record that names gateways or a domain
is `eyg/ns/2`, a new spec string, not new fields on ns/1. The ns/2 extension
adds two fields (the record format spec, `spec/ns_format.md`, owns both):

| field | shape | role |
| --- | --- | --- |
| `gateways` | ordered list of URL strings, required in ns/2, may be empty | the carriage ladder (section 5.3) |
| `domain` | string or absent | the domain this record binds to (section 5.4) |

**Sign-off pending.** The ns/2 spec text is drafted on the branch (2026-12-16)
and lands only with the operator's sign-off. One divergence is flagged for that
sign-off: the spec draft describes publish defaulting gateways to the hub plus
the publisher's own origin, while the shipped code implements explicit
`--gateway` only - no default list. "The hub is gateway zero by convention" is
the convention the spec describes, not behaviour the CLI adds for you.

## 4. The fediverse lineage

The design is documented against the fediverse in the research responses at
`.ai-work/name-resolution-research-response-9.md` and
`-10.md`, and the borrow list in `.ai-work/module-name-resolution-roadmap.md`
(all gitignored scratch - cited as lineage; this page's behavioural claims are
drawn from the tree itself). The fediverse has the same problem EYG solves -
a name is a pointer into someone else's server - and is further along on
portability, structurally behind on the half EYG already solved.

**Imported, because it is right:**

- **Gateways as an ordered list in the object.** FEP-ef61's portable objects
  carry a `gateways` property - "an ordered list of gateways where the latest
  version of that actor object can be retrieved". EYG's record carries the
  same shape, tried in order with the CID verified on arrival. The word and
  the structure both came from there.
- **Bidirectional binding.** AT Proto's handle rule: "the DID document must
  claim the handle, and the handle must resolve to the DID identifier" -
  otherwise "anybody could create handle aliases for third-party accounts".
  Mastodon's reciprocal `alsoKnownAs` move rule is the same lesson. EYG's
  domain binding is exactly this: DNS names the key, **and the signed record
  names the domain**; a record claiming a domain it cannot be found at is not
  a valid record. One direction is a claim anyone can make; two directions is
  a proof.
- **The tiny-pointer / bigger-record split.** DNS carries the small binding
  (its 255-octet cap), HTTP carries the record with its release map.
- **Key-derived IDs.** FEP-ef61 requires `did:key`; EYG already had the
  construction - a key-derived name tier (`@ed25519:<hash>/hello`).

**Imported with a caveat: did:webvh.** did:webvh (DIF v1.0; Swiss e-ID, BC
Gov) is the standards-side confirmation that the record chain is standard-
shaped: a log of key-history versions from genesis, a self-certifying
identifier, pre-rotation, witnesses. Two pieces were adopted. **Pre-rotation**
- commit to the next key before using it - which the record already carries
(a `next` key slot in the record's key set). **Witnesses**, "independent
parties co-signing updates": "its *witness* is the one piece worth adding" -
and that idea became the witness sidecar of section 6. What was deliberately
not adopted is the DID layer itself: the research names it "the useful thing
to read even if you don't adopt it" - EYG's identity is the content hash, so a
second identifier format is the indirection the DID refusal below rejects.
did:webvh's value here is de-risking, not borrowing: the chain is what a
standards body converged on for domain-hosted identity.

**Refused, with the reasons:**

- **The DID layer.** FEP-ef61's DID machinery exists because the thing being
  identified has no natural content hash. EYG's identity *is* the hash of the
  content; a DID document would be a second indirection whose only job is to
  point at a CID that could be named directly.
- **An online handle lookup in the resolution path.** A WebFinger-style lookup
  is a network call before you know anything; a handle lookup here is a cache
  miss, not a failure.
- **"Migration = tell followers."** Mastodon's move is a notification; EYG's
  transitions are cryptographic and verifiable by anyone - not softened to a
  fan-out.

**The adoption caveat.** FEP-ef61's content-addressed portable objects sat
unbuilt for years - its own discussion thread says so. That is an argument for
building the idea where identity already is the content hash, not for adopting
the FEP. EYG builds the shapes, not the spec.

## 5. Resolving a name: the directory ladder

**Wired into the library and into `eyg upgrade`; not into `@name` references.**
The ladder climbs tagged directories - an https directory, a DNS-over-HTTPS
directory, a well-known directory - in order. The trust ceremony is the CLI's caller:
`eyg upgrade` re-resolves a pinned name through the trust path, which builds
the directory list from the pin. `@name` references in `eyg run`/`eval`/`check`
still ride the lockfile -> record registry -> hub ladder
(`guides/use/packages.md` "How a name resolves"); wiring the directory ladder into
that path is not done.

The taxonomy governing the ladder is one rule: **authority failures stop,
transport failures fall through.** A refusal about what the record *says* -
a signature that does not verify, a name that does not match, a rollback, a
fork - is an authority failure: it stops the ladder where it stand. A failure
about *reaching* it - a timeout, a missing record, bytes that do not hash to
the CID - is a transport failure: it moves to the next directory, and after the
last one to the witness tier (section 5.5).

### 5.1 DNS TXT track

The TXT record at `_eyg.<name>` carries the pointer - the record CID and the
signing key, nothing else - and serves the pointer only; bytes come from the
HTTP tracks. Version A reads the zone through DNS-over-HTTPS: one https
request, decided 2026-12-15, measured 0.03-0.43 s per query on the reference
machine.

**Every TXT entry is read, never the first alone** - "that is how a second
record gets planted invisibly". Entries that parse to the same binding
collapse; two **distinct** bindings claiming the name refuse and show both -
a hard refusal, no fall-through. The rest of the rough-cases layer rides
here: CNAMEs (aliases) refused, answers whose name is not the queried name
refused, non-ASCII refused, time-to-live clamped to the 300-3600 second
window, DNSSEC validation status carried and displayed but never gated on.

### 5.2 Well-known track

`/.well-known/eyg/<name>` is the binding document (the frozen pointer JSON);
`/.well-known/eyg/records/<cid>` is the record bytes. The only directory a
plain static host can serve - it changes the directory from "must know how to
edit TXT" to "upload a file". Its discipline:

- JSON content-type required, **no sniffing** (a well-known document that
  claims to be JSON must say so);
- a 64 KB pre-parse cap before anything is parsed;
- redirects: at most 3 hops, https only, within the same registrable domain;
- cache discipline: the cache holds the pointer - the hint - only: 24 h
  default when Cache-Control is absent, 48 h hard maximum, errors cached up
  to an hour; record bytes are evidence, verified on every arrival by their
  CID, never cached.

### 5.3 Gateway carriage: phase 2, never discovery

Once a CID is in hand - from a verified record, a lockfile pin, or any other
tier - the record's gateway list is the ordered origin ladder for the bytes it
names. The ladder takes a **CID, not a name**, and verifies the CID on arrival
at every gateway; a gateway serving bytes whose CID does not match is skipped,
not trusted. "A locator is never an authority."

The two phases never mix, which is what dissolves the bootstrap circularity:
carriage inputs (CID, record bytes) are verified, not discovered. Discovery
stays the directories' job - trust pin, DNS TXT, well-known, git. Precedence
places the gateway list last: DNS TXT > `.well-known` > gateways, and in the
precedence decision proper the gateway list **never enters at all** - it
decides where bytes come from once the record is in hand, never what is true.

### 5.4 Domain binding: a claim met, not a claim made

The `domain` field is the record naming the domain whose DNS binding speaks
for its key; the proof is bidirectional - DNS names the key, and the signed
record names the domain. Enforcement in the resolver is **gated on the
qualified-names grammar merge**: the mechanism is built and tested, and the
first qualified/domain name reaching the parser fires it. Until then a domain
field is validated at publish and bound at resolution, but no resolver refuses
a name for a missing binding.

### 5.5 The witness tier - and a terminology note

After the last directory, the ladder falls to the **witness tier**: the last-seen
record, if the store carries its bytes. That is offline-with-cache: not a
cache hit in the performance sense, but the last-seen record answering when
every mirror has fallen through.

**Terminology note.** This page also uses "witness" for something else - the
external-evidence sidecar of section 6. The two are unrelated:

- **witness tier** (older usage, also in `packages.md`): the resolver's
  last-resort last-seen record, part of the cache;
- **witness sidecar** (this page): publisher-carried external evidence (an
  OpenTimestamps proof) beside a record, never a resolution requirement.

`guides/use/packages.md` carries a parenthetical pointing here so the two readings
do not collide.

## 6. The witness sidecar: external evidence, mechanism only

**Wired as a mechanism; the calendar client is not built.** The idea's lineage
is did:webvh's witnesses (section 4): evidence outside the trust set, never a
name authority. `--witness <file>` on `eyg packet init`/`publish` attaches an
OpenTimestamps-style proof beside the record:

- the proof file is read **before anything is signed**, so a bad edit does not
  land - the same rule as gateways and domain;
- the sidecar is attached **after the record lands**, bound to the record CID
  this ceremony signed; the digest is derived from the CID's own hash, never
  typed;
- the witness label is the file's path - where the proof came from, as the
  publisher carries it;
- a sidecar for another record's CID, an empty proof, or a missing label is
  refused - a sidecar that witnesses nothing is noise.

**Verification against a calendar is NOT implemented.** It needs the
OpenTimestamps verifier; the submission wire format is unverified, so the
first real submission is operator-gated. Inclusion is a sidecar, **never a
resolution requirement** - a record is a record with or without an external
witness, and nothing here fetches, verifies, or refuses for lack of one.

## 7. Trust: the pin is the only key

**Wired.** `eyg trust <name> <pubkey> --from <origin> [--directory
dns-txt|well-known|git]` pins a key at its locator; the pin stores the
locator, the directory kind, and the highest sequence number seen. Resolution
uses the pin as the only key and the locator as the only directory:

- **Trust-on-first-use is refused outright.** (Trusting a key the first time
  you see it - SSH's default when you first connect to a host.) A name with no
  pin does not resolve; the refusal names the ceremony that must run first.
  First use is a deliberate act, never an accident. The library ladder can
  still signal first contact - the cache layer tolerates pinning on it - but
  the CLI's trust path is the caller that refuses to: a pinless name refuses
  here, not at the cache.
- **Key mismatch names the mismatch and never falls through.** A record signed
  by a different key refuses by name - not through another directory, not through
  the hub.
- **Sequence high-water: rollback against the trust file.** The pin carries
  the highest sequence number seen for its name (additive on read - an older
  pin reads as none and resolves exactly as before). The resolver raises it
  lazily where it sees records, and a record below it is refused as a rollback
  - caught even when the cache and the hint store were wiped. The protection
  rides the pin, which the user pinned deliberately, not the cache, which
  wiping must never break protection of.
- **Fork: split view, persisted and refused.** Two validly signed records for
  the same sequence number is not a verification failure - it is evidence of a
  fork. The pair is persisted, named, under `eyg/forks/`, and use of either is
  still refused until the user chooses. The refusal is the security action,
  the persistence the evidence, and the refusal stands whether or not the pair
  lands.

## 8. Trust limits: what is deliberately not built, with the trigger that earns each change

A trust design that does not state its limits states a lie. Each limit below
is deliberate, and each names the trigger that would earn a change - a
deferral without a trigger is not parked, it is lost.

- **Revocation does not exist, and cannot be added by deletion.** Records are
  append-only: a signature that must be retracted cannot be un-signed, only
  superseded by a new signed record and announced out of band - the human
  half of that is the key-custody page's runbook
  (`guides/use/key_custody.md`). There is no revocation service and no second
  lookup path for one. The planned shape is a signed deprecated-or-unsafe
  annotation layer keyed by the module CID, with client blocklists: a yank -
  the ecosystem word for withdrawing a release - that blocks new dependency
  edges while existing locks keep working. **Trigger:** before the first
  left-pad-shaped incident (a critical module withdrawn, everything
  downstream broken) - a yank layer built after the incident is a eulogy, not
  a defence.
- **A freeze is safe but invisible.** When no un-compromised key threshold
  can sign, the name is frozen: directories keep serving the last record and
  resolvers keep believing it until it is superseded. A frozen name serves
  stale evidence, never false evidence - that is the design - but nothing
  machine-detects it. There is no freshness oracle: nothing tells you a
  record is current beyond the sequence chain and the directories, and a client
  that has not re-resolved cannot tell a freeze from ordinary operation
  without the out-of-band notice. The record's `expires` field is the only
  record-level gate (an online lookup of a new CID hard-fails at or past it;
  local and team directories omit it). **Trigger:** the first organisation that
  needs machine-detectable freeze - that is when the expiry field and an
  online check earn their wiring, not before. Retiring a packet for good is
  **deaccession** (`guides/use/key_custody.md` defines the term); the freeze is
  today's practice.
- **The DNS track is a hint, never an authority.** DNS carries the pointer -
  the small binding - never the record; the record is verified by its
  signature on every track, and a hostile directory cannot forge it. But DNS
  caches outlive intent (time-to-live of minutes to an hour), so a DNS
  record is never a revocation channel either, and the ladder has one
  discovery route per track: disagreement between tracks is a refusal, not a
  tie to break. **Trigger:** the first real disagreement between the DNS and
  well-known tracks in the wild - that is when the precedence rule earns a
  second look; until then a tie-break would be a guess with a flag.
- **Display discipline: directory, name, fingerprint, age.** A tool that reports
  trust must show what it trusted - the directory origin, the name, the key id
  (the fingerprint) - and the record's age: its sequence number, and its
  issued time, which the record carries. `eyg packet resolve` prints today:
  the name, the source it resolved from, the record CID and its sequence, the
  key id, and the module CID; the issued time rides in the record, and a
  re-resolve through `eyg upgrade` is how a consumer checks freshness.
  A human deciding whether a record is the one they were told about compares
  name, directory and fingerprint first; sequence then decides freshness. A
  display that drops the fingerprint, or shows only the name, is the hole the
  fingerprint closes. **Trigger:** the first time a consumer has to guess
  which key a tool trusted - that guess is the bug, and the missing display
  line is the fix.

Two more things the plan names as not built, and the tree agrees:

- **a second lookup path for convenience** - the ladder has one discovery
  route per track; disagreement is a refusal, not a tie to break;
- **a skip-verification-in-dev flag** - verification is not optional anywhere.

Domain enforcement waits on the qualified-names grammar merge (section 5.4);
the ns/2 spec text waits on sign-off (section 3); qualified name syntax waits
on the same merge - the three tiers are enumerated in section 2, the decision
record is `guides/use/packages.md` "Qualified names", and the charset after `@`
is today lowercase, digits and underscore, so `@hello.alice.net` does not
parse yet.

## 9. Where the detail lives

- `spec/ns_format.md` - the record format: the ns/2 extension, the pointer,
  the track precedence, what ns/2 does not add (the spec is held for sign-off
  and still says "anchor").
- `spec/lock_format.md` - the v1.1 reservation carrying the vouching kind.
- Module headers (each is the authoritative account of its rule), under
  `languages/gmo/packages/loam/src/loam/`: the record (`ns`), the error taxonomy
  (`ns_errors`), the directory tracks (`dns_anchor`, `well_known`, `anchor`),
  carriage (`gateway`), domain binding (`domain_binding`), precedence
  (`precedence`), the ladder (`resolver`), the sidecar and fork/rollback
  rules (`witness`), the cache (`ns_cache`).
- Tests (the behaviour, pinned), under `languages/gmo/packages/loam/test/` and
  `languages/gmo/packages/gleam_cli/test/eyg/cli/`: one test file per module above.
- The fediverse research: `.ai-work/name-resolution-research-response-9.md`
  and `-10.md`, `.ai-work/module-name-resolution-roadmap.md` (scratch,
  gitignored - lineage only).