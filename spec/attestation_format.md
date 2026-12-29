# Attestations

This file freezes the decisions about the attestation container that must
hold beyond the commit that shipped it. The container is generated in
[languages/gmo/packages/loam/src/loam/attestation.gleam](../packages/loam/src/loam/attestation.gleam)
and operated by `eyg attest` in
[languages/gmo/packages/gleam_cli/src/eyg/cli/attest.gleam](../packages/gleam_cli/src/eyg/cli/attest.gleam);
where this file and that code disagree, the code is right and this file is
the bug. Sections marked **frozen** are the contract; sections marked
**reference** describe shipped shape.

## Why this file exists

The attestation container shipped (M2/P3) without a spec home: its rules
lived in the module headers. The digest-algorithm policy below is frozen
here because a reader's refusal of an unknown algorithm is a compatibility
surface, not an implementation detail, and the post-quantum migration story
is the reason the digest carries an algorithm name at all.

## The statement (reference)

A statement carries three slots: `subject` (a display name and a digest),
`predicateType`, and `predicate` (an opaque CBOR term whose shape is
determined by the predicate type). The canonical encoding is a DAG-CBOR map
with keys sorted by their encoded bytes; the statement's CID is the SHA-256
of those bytes in a v1 CID with the DAG-CBOR codec. Decoding tolerates what
it does not understand; the refusals live at enumeration and verdict, below.

## Digest algorithms (frozen)

- **A digest carries its algorithm name**: `{algorithm, value}` rather than
  a bare hash. The field exists for agility: a move to a post-quantum
  algorithm is a migration of one field on the producers that know it, not a
  re-signing of the world. **Post-quantum agility is the reason the field
  exists.**
- **This toolchain knows exactly one: `sha256`**
  (`attestation.known_digest_algorithm`). A reader that meets a digest
  naming another algorithm **refuses it by name** and never compares its
  value as if it were hashed with a known algorithm:
  - `eyg attest show` lists no entry for it and prints a note naming the
    algorithm: refused, not counted;
  - `eyg attest verify` answers `unknown digest algorithm '<name>' - not
    trusted` - before the signature, policy and age are consulted, because
    a statement under an unknown algorithm is not an attestation about this
    subject at all;
  - the `eyg add` report's attestation count does not claim it.
- **Refusal lives at enumeration and verdict, never at storage.** A signed
  statement naming an unknown algorithm may land in the store - the store
  verifies addresses, not understanding - and what the toolchain never does
  is treat its value as a verified subject.
- **CID multihashes.** Every CID this toolchain writes uses the sha2-256
  multicodec (0x12), and a CID naming another hash code is refused at
  decode, so a block cannot arrive under a non-sha256 address.

## The predicate catalogue (frozen)

The catalogue this toolchain ships is `license/v1`, `repro/v1` and
`test/v1` (`predicate_catalogue` in `eyg/cli/attest.gleam`, pinned by a
test). It is documentation, not a gate: the container stays generic, and a
predicate format not published is a compatibility surface this toolchain does
not refuse.

## The license/v1 predicate (frozen)

A license/v1 statement answers a license question about one subject. The
predicate is a CBOR map with exactly two string fields:

- `license` - an SPDX license identifier (for example `MIT`, `Apache-2.0`);
- `status` - `declared` (the publisher's own statement about the package)
  or `concluded` (what a scanner concluded about the bytes).

The two facts are rendered, never enforced. Which signers count is the
trust policy's answer - the issuer rules of `eyg attest verify` - and the
predicate never claims authority. Publisher-signed versus scanner-signed
lives in the record's issuer key, not in the predicate: a `declared`
statement under a scanner key and a `concluded` statement under a publisher
key are both legal records, and the policy decides what to trust.

### The subject decides the question

The subject is a CID, and its class decides which identity question the
statement answers:

- **module or block CID - byte identity**: "is my copy covered?" The
  statement names the bytes the reader holds, and deduplication cannot lose
  it.
- **record CID - package identity**: "is `@foo/bar` MIT?" The name resolves
  to its record, and the record's CID is the subject.

`eyg attest show` answers both questions - there is no second command:
`show <block-cid>` for byte identity, `show <record-cid>` for package
identity, and a purl-style name reaches the same answer by resolving the
name to its record and showing that CID.

### Blocks carry no license field

The license is provenance, not storage: blocks carry no license field, and
no listing merges two claims into one attribution. Two packages sharing a
block each carry their own statements, and the shared block itself is
reported unlicensed - never assumed to carry either root's claim.
`eyg attest show` answers the license question for every subject it shows:
a subject with no license statement renders
`license: none declared - none assumed`. Unlicensed is a reported fact,
never inferred from anything else. Obligations attach to provenance: the
signer of the statement carries the obligation, and the address the
statement names is the scope of the claim.

## What this file does not freeze

- The predicate shapes themselves - the fields of `test/v1` and `repro/v1`
  live in `loam/attestation.gleam` and evolve with it. The `license/v1`
  shape is frozen above.
- The record-schema migration story: [ns_format.md](./ns_format.md).