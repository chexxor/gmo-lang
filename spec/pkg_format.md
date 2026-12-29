# Blocks and bundles

This file freezes the format decisions that must hold **before the first block
is written**: the hash-schema tag every block carries, the bundle manifest's
spec version, and the policy that built content is preserved, never rehashed.
It is spec-only at the freeze; the store, `eyg bundle` and `eyg add` implement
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

## Cycles: the module reference graph is acyclic

A module reaches another module by reference: a content reference names a
block's CID, a pinned reference names a release, a relative reference names a
file. The reference graph those references form is **acyclic by
construction**, and this paragraph states that as the invariant, with the
paths that keep it - and the one path that does not, named as a defect.

- **A cycle of content references cannot be built.** Each block's CID is
  computed from its bytes; a cyclic pair would need CID(A) computed from
  bytes carrying CID(B) *and* CID(B) computed from bytes carrying CID(A) - a
  fixed point of the hash, which no builder computes bottom-up. Nothing lands
  a cyclic pair either: the store re-hashes every block under the name it is
  filed by (`verify_store_block` in
  [languages/gmo/packages/loam/src/loam/execute.gleam](../packages/loam/src/loam/execute.gleam)),
  and the hub client recomputes the CID from the bytes it parses before it
  answers. A block that does not hash to its name is refused at both doors.
- **A published module carries no relative reference.** `eyg share` and
  `eyg bundle` rewrite every relative import to the content reference of its
  dependency, and refuse an import cycle on that path: a transitive cycle is
  named, not packed (`share_fails_transitive_import_cycle_test`).
- **The tools that resolve a local import graph refuse a cycle.** `eyg check`
  walks the import graph with a visited path; a cyclic import is reported as
  a missing reference - the type the cycle needs cannot be computed - and the
  command exits 1 (`check_refuses_a_cyclic_import_test`).

**The run-time loop does not refuse, and that is a defect, not semantics.**
The effect loop `eyg run`, `eyg eval` and `eyg script` evaluate with
([languages/gmo/packages/loam/src/loam/execute.gleam](../packages/loam/src/loam/execute.gleam))
carries no visited set on the relative lookup: a cyclic local import
re-reads, re-parses and re-evaluates the cycle until the process is killed.
Measured 2026-12-16: a three-file cycle under `eyg run` exceeded a 15-second
timeout with no output (exit 124). The fix - a visited path through the
lookup ladder - is parked; its trigger is the next change to that ladder, or
the first operator report of a hung run.

**If a cycle ever reached the module cache, the wait would still terminate.**
The cache does not re-hash: presented with two mutually referencing modules,
both enter `DependsOn` waiting on the other, no fetch action remains, and the
pair resolves to `Unknown` - the store path names that outcome "could not be
evaluated". Nothing in that bookkeeping recurses:
`a_mutual_reference_deadlocks_the_wait_and_resolves_unknown_test` pins it.
The graph stays acyclic by construction; this is what the machinery does if a
future reference form ever breaks that.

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

The manifest is a JSON object with **exactly five fields, in this order**:

1. `spec` - the string `"eyg/pkg/1"`.
2. `roots` - a non-empty array of CID strings. `eyg bundle` writes exactly one
   root: the entry module's CID.
3. `release` - the CID of the release descriptor (§ below), named under the
   `eyg/release/1` codec. The descriptor travels as a `blocks/<cid>` tar
   entry but is **not** in the `blocks` inventory: the inventory is the
   module closure, and `release` points at the block that binds the roots
   and the attachment set together, so a lockfile pinning one descriptor CID
   pins both.
4. `blocks` - an array of block objects: the root first, then the closure's
   other blocks, in the order the manifest lists them.
5. `attachments` - an array of attachment objects, canonically sorted by
   `(for, cid)`; empty when the bundle carries no attachments. Each object
   carries exactly three fields, in order - `for` (the module CID the
   attachment belongs to), `tag`, and `cid` - and is unique per `(for, tag)`.

`eyg/pkg/1` has **no optional fields**: a writer always emits all five, and
each block object always carries exactly two fields, in order - `cid`, then
`dependencies`, an empty array when the block imports nothing inside the
bundle. There is no field whose presence may vary between two bundles of the
same content. A spec version that wants an optional field freezes the rule
for it when it freezes that version.

**Unknown top-level manifest fields are refused by name.** A reader that
meets a field it does not know refuses (`the bundle manifest carries an
unknown field ...`) rather than guessing; an unknown *attachment tag* is not
 a field and is retained verbatim (§6.1 of the packet-cooperation proposal).

### The release descriptor and the attachment registry

The descriptor is canonical JSON `{"spec": "eyg/release/1", "name",
"version", "seq", "roots", "attachments"}` with exactly those six fields in
that order. `eyg bundle` packs with `name` and `version` empty and `seq` 0
(a bundle has no declared release yet); a hub release sets them when it
signs the descriptor. Its CID is the descriptor's bytes hashed under the
`eyg/release/1` codec. The descriptor must agree with the manifest it sits
beside: same roots, same attachment set, or the bundle is refused. A
`release` CID the tar does not carry is a named refusal.

An attachment is a block whose CID is named under a private-use multicodec
code, allocated append-only from `0x300000`–`0x3FFFFF`; the tag is a
function of the CID's code, so a reader derives it from the address alone.
A code in the range that is not in the registry is an *unknown* tag: it is
retained on `add`, by GC and by unknown-codec lookup, and verified by
re-hash under its own code, but no consumer reads it.

| tag | code |
| --- | --- |
| `eyg/classes/1` | `0x300001` |
| `eyg/source/1` | `0x300002` |
| `eyg/sourcemap/1` | `0x300003` |
| `eyg/release/1` | `0x300004` |

The registry lives in code in `languages/gmo/packages/gleam_ir/src/eyg/ir/attachment.gleam`
and is mirrored here; a new tag appends a row and a code, never reuses
one. A 39-byte CIDv1 encodes to 63 base32 characters, 71 with the `blocks/`
prefix - under the 100-character ustar name limit.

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
[languages/gmo/packages/gleam_cli/test/eyg/cli/pack_test.gleam](../packages/gleam_cli/test/eyg/cli/pack_test.gleam)
pins this: it packs the same tree in two sandboxes that differ in cwd and
`HOME` and asserts the bundles are byte-identical. A pack whose bytes move
with the machine breaks that test, not this file.

## Empty and degenerate packages

The degenerate shapes state their behaviour, so a publisher meets a named
refusal and a resolver meets a named answer, never a guess. The policy under
the table: **a bundle is a module and its import closure, addressed by CID.**
Nothing in the format requires a module to export anything - the export set
is the record and diff layers' view of a module, never a pack or add gate -
and a closure of one is not a degenerate bundle, it is a bundle. The only
hard minimum is one root delivered: a bundle exists to deliver something.

| shape | layer | behaviour | pinned by |
| --- | --- | --- | --- |
| empty entry file | `eyg bundle` | refuses: `error: unexpected end of input` - an empty file holds no program, and the pack never guesses it meant the empty term | `pack_refuses_an_empty_entry_file_test` |
| module with no imports and no exports (the term `42`) | `eyg bundle` | packs: a one-block bundle whose root is the CID of the term itself | `pack_a_module_with_no_imports_or_exports_test` |
| bundle of one block | `eyg add` | resolves: the record names the single root, the block lands under its CID; the resolver never asks whether the module exports anything | `add_resolves_a_single_block_bundle_test` |
| bundle with no roots | `bundle.build` | refuses: `a bundle needs at least one root` | `build_refuses_a_bundle_without_roots_test` |
| manifest naming no roots | `bundle.parse` | refuses: `the bundle manifest names no roots` | `parse_refuses_a_manifest_without_roots_test` |
| bundle with no `manifest.json` | `bundle.parse` | refuses: `the bundle has no manifest.json` | `parse_refuses_a_bundle_without_a_manifest_test` |
| bundle with an entry that is not a block | `bundle.parse` | refuses: `the bundle has an entry that is not a block` | `parse_refuses_an_entry_that_is_not_a_block_test` |
| manifest declaring a block the tar does not carry | `bundle.parse` | refuses: `the manifest lists blocks the bundle does not contain` | `parse_refuses_a_bundle_that_is_missing_a_declared_block_test` |
| manifest stating an unknown spec | `bundle.parse` | refuses: `the bundle states spec ...; this toolchain knows eyg/pkg/1` | `parse_refuses_a_spec_it_does_not_know_test` |

The tests live in
[languages/gmo/packages/gleam_cli/test/eyg/cli](../packages/gleam_cli/test/eyg/cli): the
first two rows in `pack_test.gleam`, the third in `add_test.gleam`, the rest
in `bundle_test.gleam`.

## Policy: build preserves, never rehashes

`eyg build` (and every tool that turns content into other content) **preserves
existing content and never rehashes it**. A compiler upgrade that rehashed
already-stored content would quietly wrong every offline cache and every
lockfile that pins the old CIDs. The rule:

- Re-running a build over unchanged inputs reproduces the same CIDs.
- A build whose output would differ from stored content produces a **new**
  CID; the stored content is left alone, and the difference is reported.
- There is no operation that rewrites a block's bytes in place.