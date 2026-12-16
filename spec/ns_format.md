# Namespace records

This file freezes the format decisions for the EYG namespace record: the shape
of the signed evidence that a name resolves to a module, the rules a resolver
enforces before believing it, and the pointer an anchor publishes. It is spec
first, implementation half-there: `loam/ns` carries the schema and the pure
rules (14 tests), `loam/ns_errors` the resolver taxonomy mapping (12 tests),
`loam/ns_cache` the cache witness (12 tests), `loam/ns_record` the canonical
bytes, record CID and ed25519 envelope (chunk a2, 13 tests), `loam/anchor`
the git anchor version A (chunk c, 13 tests), `loam/record_store` and
`loam/resolver` the record block store and the lookup ladder (chunk b, 5 +
13 tests), `loam/iface` the interface block (chunk d, version B, 13 tests),
`loam/dns_anchor` the DNS anchor version A (chunk e1, DoH, 11 tests; the
resolver-ladder wiring for both tracks is pending). The attestation
container awaits the keying answer. Freezing the schema now means the transports
implement against a contract, not a draft.

A namespace record is the resolution unit of a name. The anchor publishes the
record's CID, not a name-to-CID mapping, so the anchor stays tiny and stable
while the namespace evolves, and anchoring is fully independent of storage.

## The record schema

A record carries the spec `eyg/ns/1`. A record carrying any other spec is
refused before any other rule runs.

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

## What this spec does not freeze

- **The anchor transports.** The pointer format is frozen; git-protocol vs raw
  record fetch is picked (version A) and implemented; the DNS anchor (DoH)
  awaits implementation.
- **The interface block's wiring into the record** - the record split and the
  attestation keying question - and the type serializer that fills `exports`.
- **The attestation container, the migration ceremony, `eyg upgrade`.**