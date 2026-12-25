---
name: class-elaboration-packet-cooperation-critique-digest
description: Digest of the expert critique of the packet-cooperation proposal: what was applied, what remains a valid concern to discuss, and what needs operator guidance. Companion to class-elaboration-packet-cooperation-proposal.md.
date: 2026-12-24
---

# Critique digest — packet-cooperation proposal

Companion to `class-elaboration-packet-cooperation-proposal.md`.
The proposal was revised in place where the critique was plainly
correct. This file keeps the rest, sorted, so nothing is silently
adopted or silently dropped.

## A. Applied — critic obviously correct

- **Publish invariant rewritten.** "A hole can never be
  published" was wrong: a constrained dictionary hole is an open
  dictionary parameter, not a defect. Only free, unbound
  identifiers are defects; publishing must not require
  elaborating against one instance set. (§4, §5.2)
- **Source-map keying redesigned.** Subtree CID is not a unique
  location (`f(x, x)`). Maps now key on occurrence addresses:
  `(module CID, structural path)`, tied to the exact pass;
  elaboration-produced nodes degrade. (§2, §6.2)
- **Tag binding.** Attachment blocks use a tag-bound,
  domain-separated hash; the same bytes under two tags get
  different CIDs. (§2, §6.1)
- **Roots do not authenticate attachments.** The attachment set
  must be bound by a content-addressed release descriptor or a
  signed release record, and pinned in the lockfile. Roots/module
  CIDs are unchanged, but the earlier "no lockfile entry
  changes" claim was wrong once attachments are pinned. (§6.1)
- **Lock-time resolution.** Names resolve at `add`/lock time;
  elaboration is offline from the lockfile (name, resolved CID,
  class-table CID). `--classes` overrides are recorded build
  inputs. No table + unresolved holes is an error. (§5.3)
- **Resolution environment.** The store is a fetch mechanism,
  not discovery: elaboration sees tables only from an explicit
  environment (lockfile/closure + explicit override). (§5.5)
- **Shape/details.** Top-level `attachments` with `for`;
  uniqueness per `(for, tag)`; sorted, canonical JSON; tar
  normalization and size limits; persisted attachment index
  keyed by `(for, tag)` for `lookup_attachment` and GC;
  unknown tags retained, required semantic attachments error
  when missing; source opt-in, maps may exist without source,
  sanitized (no filesystem paths). (§6.1–§6.3, §8)
- **Sequencing.** Source-map local-compute-first (validate
  occurrence keying) before format wiring, independent of the
  class-table work; classes before source/maps. (§8)

## B. Valid concerns — discuss before implementing

1. **Transitive visibility and merging.** Which dependency
   tables are visible — direct only, or transitive? When two
   visible tables conflict, is a hard `Ambiguous` error enough,
   or is a deterministic merge wanted? How is provenance
   (class-declaring packet, instance-declaring packet) recorded
   per selection? (§5.5, proposal R2)
2. **Lexical precedence is not coherence.** "In-scope wins;
   exact hides catch-all; otherwise `Ambiguous`" is a resolution
   rule. If EYG ever claims "same class + type ⇒ same
   dictionary" (laws, optimisations, cross-packet interchange),
   an orphan/provenance rule is eventually required. Deferring
   it is acceptable only if that claim is explicitly *not*
   made. (Proposal R3)
3. **Constrained holes as a feature.** The pass today fills
   only determined, entry-program holes and reports generic
   ones as `Undetermined`. Publishing constrained holes as
   explicit dictionary parameters needs checker marking that
   distinguishes them from typos — is that in scope, and
   what does the marking look like? (Proposal R4)
4. **Descriptor vs. signature.** Both bind the attachment set,
   but a content-addressed release descriptor and a signed
   release record differ in what the hub, attestation layer, and
   lockfile must each do. Picking one (or both) shapes the
   trust model. (Proposal R1)
5. **Hub scope for v1.** Do attachments need a hub raw-bytes
   path now, or are bundles sufficient for v1? If bundles only,
   hub-only installs lose attachments. (Proposal R5)

## C. Operator guidance needed — neither settled fact nor design error

- **Amending `eyg/pkg/1` vs. bumping the spec anyway.** The
  format is unpublished, so amending in place is defensible;
  the critic suggests a bump/draft marker anyway so old and
  new parsers reject rather than misparse. Confirm: keep
  `eyg/pkg/1` as decided, or bump?
- **Source policy default.** Critic says opt-in, never default.
  Confirm the default and whether source/maps are separate
  flags or one publish switch.
- **Hub fallback for tables.** Critic says no elaborate-time
  hub fallback. Confirm whether any hub fallback is wanted for
  hub-only installs, or whether missing tables are always an
  error.
- **Canonical-encoding specifics.** Field order, Unicode
  normalization, number formatting, sort order for
  `attachments`/`blocks`: pick the exact rules (proposal
  requires them; does not freeze them).
- **Column units.** Spans are byte offsets internally
  (ADR-008: bytes in, characters out); confirm that is the
  `eyg/sourcemap/1` wire unit too.
