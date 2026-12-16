# Blocks and bundles

This file freezes the format decisions that must hold **before the first block
is written**: the hash-schema tag every block carries, the bundle manifest's
spec version, and the policy that built content is preserved, never rehashed.
It is spec-only at the freeze; the store, `eyg pack` and `eyg add` implement
these rules in M0b.

## Blocks

A **block** is the unit of content addressing: a payload of bytes, hashed as
they are, addressed by the CID those bytes produce. Every block travels with a
**hash-schema tag** that says how its payload bytes are to be decoded.

- The tag is a namespaced identifier, e.g. `eyg/ir/1`.
- The tag is **not part of the hashed bytes**. A block's CID addresses its
  payload; the tag says how to read that payload. This keeps today's CIDs
  valid: `eyg/ir/1` payloads are exactly the dag-json bytes the toolchain
  writes today, frozen as they are.
- A block's bytes are never rewritten in place. Content that changes gets a
  new CID; the old block stays resolvable because its tag still says how to
  read it.

### Hash-schema versions

- **One schema's bytes are frozen forever.** A tool writing `eyg/ir/1` payload
  bytes must produce byte-identical output for the same term, forever. The
  check is the golden corpus: [ir_suite.json](./ir_suite.json) - every entry's
  term must canonicalise to the bytes its CID names.
- **A new schema means new CIDs.** If the canonical bytes of a term must
  change - a new node, a new canonicalisation rule - that ships as a new tag
  (`eyg/ir/2`, ...). Old blocks are not migrated and not rehashed: they remain
  resolvable under their own tag, and a reader decodes each block by its tag.
- Canonicalisation drift is the failure mode this rule exists to prevent: it
  silently invalidates a content-addressed ecosystem, so two implementations
  must agree byte-for-byte, and the corpus is the agreement.

## Bundles

A **bundle** is a container of blocks plus a manifest. The manifest carries:

- `spec: "eyg/pkg/1"` - the bundle format version, frozen with this file. A
  bundle that does not state a spec version, or states one this toolchain does
  not know, is rejected, not guessed at.
- The bundle's **roots**: the CID(s) the bundle exists to deliver.

The bundle is **addressed by its roots, not by a self-referential CID**: the
manifest is not part of a CID that names the bundle, and there is no manifest
identity to keep in sync. Tools that need to name a bundle name its roots.

The manifest declares; it does not execute. It carries no executable content
and no paths into content - those rules belong to the record and attestation
layers that bind manifests to provenance.

### Manifest serialisation

The manifest is a JSON object with **exactly three fields, in this order**:

1. `spec` - the string `"eyg/pkg/1"`.
2. `roots` - a non-empty array of CID strings. `eyg pack` writes exactly one
   root: the entry module's CID.
3. `blocks` - an array of block objects: the root first, then the closure's
   other blocks, in the order the manifest lists them.

`eyg/pkg/1` has **no optional fields**: a writer always emits all three, and
each block object always carries exactly two fields, in order - `cid`, then
`dependencies`, an empty array when the block imports nothing inside the
bundle. There is no field whose presence may vary between two bundles of the
same content. A spec version that wants an optional field freezes the rule
for it when it freezes that version.

### Determinism across machines

Packing the same tree produces **byte-identical bundles** on every machine:
the working directory, `HOME` and every absolute path are outside the format.
Each source of variation is closed:

- **Block payloads** are the canonical IR bytes of the frozen schema above:
  the meta a node carries where it was read from does not travel into a
  block, so no path, span or machine state survives.
- **The manifest** carries no timestamp, no path and no hostname - only the
  spec version, the roots and the block inventory, serialised in the field
  order above.
- **The tar** fixes every machine-dependent header field: mode `0644`, uid
  and gid zero, mtime zero, `ustar` format, user and group `root`. The
  archive is `manifest.json` first, then the `blocks/<cid>` entries in
  manifest order, ended by two 512-byte zero blocks.

The conformance test in
[packages/gleam_cli/test/eyg/cli/pack_test.gleam](../packages/gleam_cli/test/eyg/cli/pack_test.gleam)
pins this: it packs the same tree in two sandboxes that differ in cwd and
`HOME` and asserts the bundles are byte-identical. A pack whose bytes move
with the machine breaks that test, not this file.

## Policy: build preserves, never rehashes

`eyg build` (and every tool that turns content into other content) **preserves
existing content and never rehashes it**. A compiler upgrade that rehashed
already-stored content would quietly wrong every offline cache and every
lockfile that pins the old CIDs. The rule:

- Re-running a build over unchanged inputs reproduces the same CIDs.
- A build whose output would differ from stored content produces a **new**
  CID; the stored content is left alone, and the difference is reported.
- There is no operation that rewrites a block's bytes in place.