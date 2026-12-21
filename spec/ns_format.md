# Namespace records

This file freezes the format decisions for the EYG namespace record: the shape
of the signed evidence that a name resolves to a module, the rules a resolver
enforces before believing it, and the pointer an anchor publishes. The implementation is landed: `loam/ns` carries the schema and the pure
rules (14 tests), `loam/ns_errors` the resolver taxonomy mapping (12 tests),
`loam/ns_cache` the cache witness (12 tests), `loam/ns_record` the canonical
bytes, record CID and ed25519 envelope (chunk a2, 13 tests), `loam/anchor`
the git anchor version A (chunk c, 13 tests), `loam/record_store` and
`loam/resolver` the record block store and the lookup ladder (chunk b, 5 +
13 tests), `loam/iface` the interface block (chunk d, version B, 13 tests),
`loam/dns_anchor` the DNS anchor version A (chunk e1, DoH, 11 tests), and
`loam/well_known` the well-known track (T15). `loam/resolver` wires all
three tracks into one ladder - HTTPS, DNS (pointer over DoH, record bytes
over the ladder's HTTPS mirrors) and well-known - and `eyg trust` re-resolves
through the track the pin recorded (`dns-txt`, `well-known` or `git`);
`resolver_test` proves each track and the fall-through rules. The attestation
container awaits the keying answer.

A namespace record is the resolution unit of a name. The anchor publishes the
record's CID, not a name-to-CID mapping, so the anchor stays tiny and stable
while the namespace evolves, and anchoring is fully independent of storage.

## The record schema

A record carries the spec `eyg/ns/1`. A record carrying any other spec is
refused before any other rule runs. The `eyg/ns/2` spec - the gateway and
domain extension - is specified in "The `eyg/ns/2` extension" below; it
lands only with operator sign-off, and until then `eyg/ns/1` is the only
accepted spec.

| field | type | meaning |
| --- | --- | --- |
| `spec` | string | `"eyg/ns/1"`. |
| `name` | string | The name this record is evidence for. |
| `seq` | integer | Monotonic publication counter. |
| `prev` | CID or none | The CID of the predecessor record's canonical bytes. `none` only for the first record of a name. |
| `issued` | integer | Issuance time. |
| `expires` | integer or none | The lookup gate (below). Local and team anchors omit it. |
| `releases` | token to release entry | The version tokens the record names and the release each token resolves to. A release entry is `{cid: CID, accepts: [CID, ...]}` - the module CID and the interface CIDs this release accepts. |
| `latest` | token | The token the record currently points at; must be one of `releases`. |
| `keys` | object | `{active: keyid, threshold: integer, next: keyid or none}` - the signing state (below). |

A version token is a string on the wire. The surface forms that produce tokens
are M3.5's decision (opaque tokens); the record format does not change when
that lands - `@name:1` today and any token form later encode to the same
string-keyed map.

Releases are **append-only per token**: a token's CID may never change, and its `accepts` list may grow but never shrink (order-insensitive superset). Old tokens may be pruned but never rewritten - a pruned token is the roadmap's allowance, not a fork; a rewritten one is. A token that lost accepts entries is also a fork.

## The `eyg/ns/2` extension: gateways and domain

**Sign-off status: drafted on the branch 2026-12-16 (goal
`mxqo8w4m-t3rqqt`, task `ns2-spec-draft`); this section lands only with
the operator's sign-off at the merge.** Decisions behind it: resolutions
11a and 12a (`NS-AUDIT-escalations.md`, operator 2026-12-16) - one bump
carries both fields, `domain` optional until the domain tier exists,
gateway churn stays in-record.

`eyg/ns/2` is a new spec string, not a set of new fields on `eyg/ns/1`:
the migration rules above apply in full - a dual-reader period, the first
`ns/2` record for a name chains onto the last `ns/1` record through
`prev`, nothing migrates in place, and old readers keep resolving only
`eyg/ns/1`. Everything frozen above is unchanged by this extension: the
chain rules, the append-only token map, the signing state, the expiry
gates, the raw-field signatures. The extension adds two fields:

| field | type | meaning |
| --- | --- | --- |
| `gateways` | ordered list of URL strings | The carriage ladder (below). Required in `eyg/ns/2`; may be empty. |
| `domain` | string or absent | The domain this record binds to (below). Optional until the domain tier exists. |

### `gateways`: the carriage ladder, never a discovery input

An ordered list of gateway URLs - any origin serving CID-verified bytes.
The resolver reads the list as a **phase-2 carriage ladder**: it tries the
entries in order and verifies the CID on arrival at each; a gateway that
serves bytes whose CID does not match is skipped, not trusted. The list is
never a discovery input: what a name resolves to comes from the anchors and
the signed record (roadmap resolution 7 - "a locator is never an
authority").

- The hub is gateway zero by convention: the publisher names the hub first
  (`eyg package publish` defaults the list to the hub plus the publisher's
  own origin and signs it). The hub's disappearance must be a non-event -
  remove it from the list and the same build passes; the test suite pins
  exactly this.
- A gateway entry may be any origin serving CID-verified bytes. GHCR/OCI
  registries are the strongest fit (digest-addressed blob store); IPFS
  pinning is flaky carriage. The record CID is CIDv1/DAG-CBOR/SHA-256
  while OCI digests are bare `sha256:<hex>` strings: the gateway client
  derives the OCI digest from the CID's multihash - a derivation function,
  never a schema field. Storing it would be a redundant second spelling of
  the same hash.
- The list is mutable across records, not within them: every gateway change
  is a new signed record (`seq+1`), one signature per change (decision
  12a). Gateways participate in chain verification like every other field.
- Publish-time URL validation mitigates the typo cost: `eyg package
  publish` validates every entry - a syntactic HTTPS check plus one probe
  fetch - before signing, so a bad edit does not land. Revisit trigger
  (named, per the deferral rule): the first automated mirror rotation, or
  gateway changes exceeding one per release.

Anchor precedence places the list last: DNS TXT > `.well-known` > the
record's own gateway list, and two kinds disagreeing is a refusal, not a
tie to break (roadmap resolution 10). The list is carriage, not evidence.

### `domain`: the signed half of a bidirectional binding

Optional until the domain tier exists (decision 11a): schema ships,
enforcement follows the M1.5 grammar merge. When present, the record names
the domain whose DNS binding speaks for its key. The rule is the
bidirectional one the fediverse insists on (AT Proto's handle rule): DNS
names the key, **and the signed record names the domain** - a record
claiming a domain it cannot be found at is not a valid record. One
direction is a claim anyone can make; two directions is a proof.

Until enforcement lands, the field is evidence like any other: signed,
chain-verified, never trusted alone. A `domain` change is a record change
under the churn rule above.

### What `eyg/ns/2` does not add

No new effect, no new artifact class, no change to the interface block or
the anchor pointer format. The anchor-kind-on-the-pin work (`{dns-txt |
well-known | git}` on the trust pin and the lockfile v1.1 reservation)
rides the lockfile spec (`spec/lock_format.md`), not this one.

## The name rules

The same rules the local record registry uses, because the same directory
walk is at risk: a name is not empty, carries no path separator (`/` or `\`)
and no `..`. A record for a name that could walk out of a directory is refused
before anything is written or believed.

## The record's own shape

Checked before any transition or lookup, in this order: the spec; the name
rules; `releases` non-empty; `latest` among `releases`. A record failing any
of these is not evidence for anything.

## The aliasing defence

A record is only evidence for the name it carries: `record.name` must equal
the queried name. A record served for the wrong name is refused regardless of
its signature - the signature proves the publisher signed these bytes, not
that these bytes answer the question asked.

## Expiry gates names, never bytes

- `expires` absent: the record never expires.
- At or past `expires`: an online lookup of a *new* CID hard-fails.
- Anything already pinned (lockfile, block store, `#cid`) executes forever,
  with no clock trust: the expiry check runs on the lookup path only, never on
  the pinned path. Expiry is a property of names, and bytes outlive names.

The clock enters at `validate(record, queried, now)`, never at
`verify_transition`: a transition is true whenever it was signed, and only the
lookup path trusts the time.

## The chain rules

The first record of a name chains onto nothing: `prev` must be `none`.

Serving the same CID again is a re-announcement - a mirror, not a transition -
and passes. Any other record against its predecessor is checked by five rules,
each with a test in `loam/test/loam/ns_test.gleam`:

1. **The name never changes.** A record under a different name is a mismatch,
   not a successor.
2. **`seq` moves forward.** A regression is rollback (`SeqRegression`); the
   same `seq` under a different CID is a fork (`Fork`). Same seq and same CID
   is the re-announcement above.
3. **The token mapping is append-only.** A token the predecessor carried that
   now names a different CID is a fork (`TokenFork`). A vanished token is
   pruning, which is allowed.
4. **`prev` binds the chain.** The record's `prev` must be the CID of its
   predecessor's canonical bytes, or the chain is broken (`BrokenChain`).
5. **The key changes only to the announced successor.** When `keys.active`
   changes, the predecessor's `keys.next` must have pre-committed to it, or
   the change is unannounced (`KeyChangeWithoutCommitment`). `keys.next` is
   the pre-commitment: an unannounced key change is detectable because the
   previous record committed to the successor first.

## The signing state

`keys.active` is the key that signed the record; `keys.threshold` is the
number of signatures a record must carry; `keys.next` is the pre-commitment
of the successor. A key rotation is signed by the old **and** the new keys at
`seq+1` (the signature rules are chunk a2). No delegation tree in v1.

## Attribution: what `eyg blame` walks, and what it cannot

Attribution is a chain of CID-keyed links the records already carry: `prev`
(the supersedes link) and `keys.active` (the signer). `eyg blame <name>`
walks that chain - `record.blame` in
[packages/gleam_cli/src/eyg/cli/record.gleam](../packages/gleam_cli/src/eyg/cli/record.gleam)
- and renders, per record, the authorship the chain names. Three statements,
stated plainly because the shape forces them:

- **Blocks carry no authorship.** Attribution lives outside the content hash:
  the chain is record bytes, never block bytes, and landing attribution
  changes no block (`blame` is pinned to leave the bundle byte-identical).
- **Authorship is per record.** A record names its signer; per-line or
  per-block authorship is unavailable - content is addressed by CID, so
  there is no line to blame. `git blame` on fetched code is meaningless at
  this granularity, and no listing here pretends otherwise.
- **Authorship metadata is a hint, not a signature.** The record's signature
  proves the named key signed the record; whether that key belongs to the
  author the chain names is not verified by the listing, and no rendering
  upgrades it. Whether an author counts is the trust policy's answer (the
  signatory store, the record tier's pins), never the chain's.

A chain that does not hold (a fork, a regression, a changed mapping) does not
blame: `eyg blame` names the problem and exits 1. A record whose key has no
local signatory still blames: the claim stands, rendered unverifiable.

## The encoding (chunk a2, pending the gbor pick)

- **Canonical record bytes**: DAG-CBOR, keys sorted by their encoded bytes -
  determinism is the constructor's job, the codec does not sort.
- **The record CID** is the hash of the canonical bytes. It is what the anchor
  publishes and what `prev` carries.
- **The envelope** is a CBOR map of the record fields plus the signatures;
  every CID is a tag-42 link (a byte string whose bytes are the multibase
  identity prefix `0x00` followed by the v1 CID bytes).
- **Signatures**: ed25519 over the canonical record bytes, `threshold` of
  them. The codec is gbor, an existing workspace dependency; adding it to
  `loam`'s `gleam.toml` is the pending pick (`.ai-work/package-manager/
  M2-escalations.md` section 1). Hand-rolling the codec is rejected: the
  workspace's one-codec rule exists because hand-rolled codecs drift.

## The anchor pointer

An anchor publishes `{rec=<record CID>, key=<keyid>}` - the record's CID and
the signing key, nothing else:

- **DNS track**: a TXT record at `_eyg.<name>` carries the pointer. DNSSEC
  stays optional, off by default, with a per-zone require flag.
- **Git track**: a blob or ref in the anchor repository carries the pointer;
  config pins make it immutable and offline-verifiable (`git bundle` for an
  air-gap).

The pointer format is shared by every anchor version measured in
`.ai-work/package-manager/M2-escalations.md` sections 2 and 3; the transports
(git protocol vs raw record fetch, native resolver vs DNS-over-HTTPS) are the
operator's picks. The pointer survives whichever transport is chosen, and a
CID mismatch is never fixed by trying another anchor.

## The resolver taxonomy

Every problem the pure rules raise maps to a class (`loam/ns_errors.gleam`,
each choice a test). The roadmap names some directly; the rest follow the rule
the taxonomy exists for - authority failures never fall through:

| class | problems | fall-through? |
| --- | --- | --- |
| Unauthorized | name mismatch; unannounced key change; hostile name | no - hard fail |
| Stale | expired; seq regression; token fork; fork; broken chain | no - hard fail |
| Corrupt | wrong spec; `latest` unknown; no releases | yes - next mirror, then hard fail |
| Transient | (resolver-level: a transport failure) | yes |
| Absent | (resolver-level: no record exists) | yes |

Transient and Absent are the resolver's own classes - a transport failure or a
missing name never becomes a record problem. Corrupt falls through because a
mirror may simply be broken: the authority signed nothing wrong, the bytes
simply are not a record.

## The interface block (version B)

The interface block is the package metadata that replaces the semver claim
(roadmap, "Computed compatibility"): `{exports, effects, accepts, requires}`.
The subtyping judgment `iface(A) ⊑ iface(B)` was built and measured
(`spike/iface-subtyping/`): row polymorphism makes it fiddly, and the
roadmap's own threshold says do not build it. What ships is **version B**
(the operator's pick, `.ai-work/package-manager/M2-escalations.md` §6):
set membership over signed evidence.

- **Shape.** Four slots, all present in every block: `exports` (name to
  type-expression CID), `effects` (declared effect labels), `accepts`
  (prior-interface entries), `requires` (reserved, empty).
- **Encoding.** The record's encoding: DAG-CBOR, map keys sorted by their
  encoded bytes, CIDs as tag-42 links (`loam/cbor`). The lists are ordered
  by the constructor - effects and requires by label, accepts by the encoded
  bytes of each entry - so two blocks that differ only in list order share
  a CID.
- **The CID.** SHA-256 of the canonical bytes, v1 CID, DAG-CBOR codec
  (0x71) - the record CID's construction. `accepts` entries carry the CID of
  the prior interface's block: a prior interface is accepted by the address
  of ITS block.
- **The accepts entry.** The pair `{iface, attestation}`: the prior
  interface's CID, and the CID of the `test/v1` attestation certifying that
  the publisher re-elaborated dependents against it and tested them. The
  pair is structural - an entry without its attestation cannot be written,
  which is what makes "carries a test attestation" structural.
- **The upgrade rule.** `eyg upgrade` proposes the newest release whose
  `accepts` contains the pinned interface - "newest" by the record's `seq`,
  monotonic by the chain rules above. No release carrying the entry is not
  an error: the client stays on its pin.
- **What fills the slots.** `exports` stays empty until a type serializer
  exists (the IR has no type-expression node); `effects` is a declaration to
  be checked against the derived row, never the source of truth (review §6);
  `requires` is reserved until the 9/10 reconciliation (the DERIVED
  requirements report of response 10 vs the `host[]`-in-the-block shape of
  response 9).

The block is not yet wired into the record: the record's publisher claim
(response 9's split) is where accepts rides, and that wiring follows the
record-split and attestation-keying decisions, not this format.

## Extension rule

The record format tolerates unknown fields on decode: a record with extra
fields decodes successfully, ignoring the unknown fields. This allows the
format to evolve without breaking old readers.

**Requirement for the version that introduces unknown fields**: The signature
verification must verify against the received bytes, not re-derived bytes.
This means either:

1. **Raw-field preservation**: Keep the original CBOR bytes for signature
   verification, or
2. **Record the requirement**: Document that unknown fields must be preserved
   for signature verification.

**Decision: raw-field preservation, implemented.** The shipped verifier
follows option 1: `ns_record.verify_envelope` verifies the signatures over
the canonical record bytes taken from the received bytes - the envelope's
map minus `sigs` - and every CID check re-hashes the received bytes, never
bytes re-derived from a decoded record. Unknown fields therefore stay
verifiable, and tampering with any field, known or unknown, refuses the
record.

## Migration: what happens when the record schema changes

Record schemas evolve, and this section states what survives a change and
what does not. Every rule below is a consequence of a decision already
frozen above - the spec check, raw-field signatures, the append-only token
map, the chain rules - not new policy.

### Unknown fields resolve; unknown specs do not

A record carrying fields a reader does not know decodes successfully and
ignores them (the extension rule above), and because the signature covers
the received bytes, the record resolves exactly as it did before - for old
and new readers alike. What resolves: the name, the chain, the releases -
everything the record was evidence for.

A record stating a spec other than `eyg/ns/1` is refused before any other
rule runs. A new schema (`eyg/ns/2`, ...) is therefore a new spec string,
not a set of new fields: old readers refuse the whole record. Migration to
a new spec is a **dual-reader period** - readers that know both specs
accept both, old readers keep resolving only `eyg/ns/1`, and the anchors
publish whatever spec their records carry.

### Nothing migrates in place; everything new is signed

Signatures are over the canonical record bytes (the envelope minus `sigs`).
Any schema change - a new field with a value, a new spec string, a changed
encoding - changes the canonical bytes, and so demands a new signature.
There is no re-signing of old records: a record whose bytes change is a
different record. Reusing the predecessor's `seq` with different bytes is a
fork (chain rule 2); advancing `seq` makes it a successor - either way the
old record stays as history and never moves. A schema migration therefore
never rewrites history; it writes new records:

- The new schema's first record for a name chains onto the old schema's
  last record through `prev` (the predecessor's canonical bytes). The chain
  survives the schema change only for readers that know both specs.
- Old records stay resolvable for readers that know their spec: their CIDs,
  their signatures and their tokens never change.
- Pins are unaffected in either direction: a lockfile and the block store
  pin module bytes by CID, and expiry gates names, never bytes.

### What needs re-signing, stated plainly

| change | old readers | re-signing |
| --- | --- | --- |
| a new field with a value | resolves: the field is ignored, the signature covers it | yes - new bytes, new signature, new record; the old record stays valid as history |
| a new spec string | refuses the record | yes - and only dual readers resolve the new records |
| a token's surface form (`@name:1` toward non-integer tokens) | unchanged: tokens are strings on the wire | no - the record format does not change (M3.5) |
| a key rotation | unchanged | no new schema: old and new keys sign at `seq+1` (the signing state above) |

### The serializer cutover (M5)

The type serializer that fills the interface block's `exports` slot - with
the definition blocks, manifest v2 and dual reader that ride with it - is a
schema-adjacent change, and this section's rules are the ones it inherits:
new bytes are new signatures, the chain carries the cutover through `prev`,
and pins never move. Its own story - old-module-CID stability, the
dual-reader period, the manifest-v2 cutover - has a placeholder in
`.ai-work/package-manager/M5.5-design.md` section 8. Until the serializer
exists, `exports` stays empty and no record depends on it, so the cutover
cannot fork a chain: there is no consumer whose behaviour a filled slot
could change.

## What this spec does not freeze

- **The anchor transports.** The pointer format is frozen; git-protocol vs raw
  record fetch is picked (version A) and implemented; the DNS anchor (DoH)
  awaits implementation.
- **The interface block's wiring into the record** - the record split and the
  attestation keying question - and the type serializer that fills `exports`.
- **The attestation container, the migration ceremony, `eyg upgrade`.**