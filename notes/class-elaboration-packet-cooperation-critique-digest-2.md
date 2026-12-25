---
name: class-elaboration-packet-cooperation-critique-digest-2
description: Digest of the second expert critique of the packet-cooperation proposal: contradictions fixed, B1×B3 gap closed by structural dictionary passing, B4 decided as descriptor-mandatory / signature-detached, and what remains open.
date: 2026-12-24
---

# Critique digest 2 — packet-cooperation proposal

Second-pass digest, same method as
`class-elaboration-packet-cooperation-critique-digest.md`:
apply what is plainly correct, keep the rest as concerns /
operator decisions. The proposal and decisions documents were
revised in place where marked below.

## A. Applied — critic plainly correct

- **Contradiction: §6.2 tenant table.** The `eyg/sourcemap/1`
  row still said "subtree-CID → span entries" while §2 said
  occurrence addresses. Table row fixed (§6.2).
- **Contradiction: §5.5 "dependency closure".** That is
  transitive; B1 chose direct-only. Reworded to "the entry
  packet's own tables plus an explicit `--classes` override"
  (§5.5).
- **Contradiction: §5.2 hedging.** "If `share` ever elaborates"
  removed. Resolved by the B1×B3 fix below: `share` stays
  non-elaborating and takes no table.
- **Contradiction: §2 glossary vs. release descriptor.** The
  glossary now distinguishes transport (bundles addressed by
  roots) from releases (what a lockfile pins, addressed by a
  descriptor CID) (§2).
- **C1 safety argument corrected.** The field requirement was
  backwards as written: the old parser may ignore unknown
  top-level keys and silently drop `attachments`. The real
  guard is that the *new* parser rejects unknown top-level
  manifest fields with a named error, pinned by an
  old-reader-meets-new-manifest test (decisions C1, proposal
  §6.1, §8).
- **B1 × B3 gap closed by structural dictionary passing.**
  A polymorphic library function's dictionary is an ordinary
  parameter whose type is the class record; the constraint is
  the parameter type, re-derivable from IR bytes — no carried
  constraint, no marking layer, no table visibility needed
  across a packet boundary. Label-carrying constraints
  rejected (§7.9). Provenance record shape fixed in §5.5
  (occurrence path, class/head, selected packet/version/
  module/entry_path/via/table_cid, declared_class_by; sorted
  by occurrence address; emitted into build report and
  attestation, never into a bundle). Elaborated CID
  reproducibility now includes the elaborator version (§5.5, §8).
- **B4 decided: both, layered.** `eyg/release/1` descriptor
  (canonical JSON `{spec, roots, attachments}` + declared
  name/version) is mandatory and is the release identity; the
  lockfile pins one descriptor CID per release and per
  dependency edge; signatures are detached over the descriptor
  CID and optional in v1 (§6.1, decisions B4). Synergy noted:
  hub `add` can read the descriptor and refuse
  attachment-declaring packets before fetching any payload
  (§6.3).
- **Which tag when verifying?** The tag is derivable from the
  CID itself (CIDv1 codec / multihash code); the attachment
  index is keyed by `(for, cid)` (§2, §6.3).
- **Smaller specifications.** Source-map spans index into the
  exact bytes of the `eyg/source/1` block (no normalization);
  header names the source CID; spans carry offset + length;
  occurrence paths are defined against the canonical dag-json
  encoding of the named module CID (§6.2). GC root set is the
  lockfile's pinned descriptor CIDs (plus explicitly kept entry
  modules), not "bundles" (§6.3). Tar caps and `ustar`
  name-length limits are required with named errors (§6.1).
  §5.3 now states that in v1 a `@packet:version` entry's
  payload must have landed via a bundle.
- **Tests added** (§8): old-reader-meets-new-manifest;
  descriptor-only lockfile pinning; elaborated CID
  reproducibility including tool version; non-ASCII source
  offsets; tar caps; hub refusal naming packet and attachment
  count.

## B. Valid concerns — discuss before implementing

1. **Signature verification policy.** Descriptor-only v1 is
   trust-on-first-use at first install. When a trust root is
   configured, detached signatures over descriptor CIDs should
   be verified; when policy says so, unattested releases are
   refused. The default policy is an operator decision (§9).
2. **Descriptor as a block: where does it live?** The
   proposal defines `eyg/release/1` as a canonical-JSON block
   but does not freeze where it is carried in a bundle tar or
   how the hub serves it by name. The B5 refusal test depends
   on reading it before fetching payloads.
3. **Provenance record emission.** The §5.5 shape is fixed;
   what emits it into the build report / attestation, and in
   what file, is unspecified.
4. **Structural passing and the entry-program pass.** The
   elaboration pass today fills only determined, entry-program
   holes. Structural parameters make imported polymorphic
   functions usable without a table, but a library function
   that still uses a hole internally (rather than a parameter)
   remains `Undetermined` — the scope boundary should be
   stated in the guide, not discovered by users.
5. **Codec allocation for tag-bound CIDs.** Making the tag a
   function of the CID requires a CIDv1 codec per attachment
   tag; the registry/allocation rule for new tags is not yet
   specified.

## C. Operator guidance needed

- **Signature verification policy default** (see B1): verify
  when a trust root is configured; refuse unattested releases
  only when policy says so — or always refuse without a
  signature? This is a security/policy default, not a design
  detail.
- **Tar caps' numbers**: manifest bytes, per-block bytes,
  entry count, total uncompressed bytes. The proposal
  requires explicit caps with named errors; the numbers are
  not yet chosen.
- **Descriptor carriage** (see B2): in the bundle tar as a
  `blocks/<cid>` entry, or hub-served separately? Affects
  `eyg add` refusal ordering and offline descriptor use.

## Kept unchanged (critic confirmed)

Occurrence addresses; tag-bound attachment hashes; in-place
`eyg/pkg/1` freeze; source opt-in with separate flags and
sanitized maps; no elaborate-time hub fallback; no coherence
claim; Part 1 before Part 2; source maps computed locally
before any format wiring.
