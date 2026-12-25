---
name: class-elaboration-packet-cooperation-critique-digest-3
description: Digest of the third expert critique of the packet-cooperation proposal: O5 vs §2 hash/codec conflict resolved, private-use codec registry with the fourth codec, descriptor carriage in the tar, and sugar scope vs "share never elaborates" fixed; §9 now states nothing remains undecided on paper.
date: 2026-12-24
---

# Critique digest 3 — packet-cooperation proposal

Third-pass digest, same method as digests 1 and 2: apply
what is plainly correct, keep the rest as concerns /
operator decisions. The critic's verdict was that the
proposal is close to approvable — Part 1 had not regressed
and O1–O6 resolved the second-pass items — with four
mechanism fixes needed before code. All four are applied
below, in the proposal and in decisions-2; nothing here
re-opens a settled question.

## A. Applied — critic plainly correct

- **O5 vs §2: hash-level domain separation dropped; the tag
  is the CID codec field.** §2 no longer says the tag is
  part of what is hashed. The rule is now: `digest =
  multihash(payload)`, the CIDv1 codec prefix binds the
  tag, verify re-hashes the payload with the multihash
  algorithm named in the CID and compares, decode is
  per-tag. Consequences that fall out: "same bytes under
  two tags → distinct CIDs" still holds by construction;
  an unknown codec still verifies and is retained (no
  domain-separation string needs to be known); the per-tag
  decode check is what stops a class table being read as
  source (§2).
- **Codec registry: private-use range, four pre-allocated
  codecs.** The registry draws only from
  `0x300000–0x3FFFFF`, the multicodec private-use area,
  not the first-come-first-served public table.
  Pre-allocated now: `eyg/classes/1`, `eyg/source/1`,
  `eyg/sourcemap/1`, and `eyg/release/1` (the descriptor,
  O2) — the fourth codec the O2(a) choice requires.
  §6.1 states EYG attachment CIDs are not expected to
  decode under third-party IPLD tooling (unknown codecs
  are errors there) and shows the ustar arithmetic:
  CIDv1 with a 4-byte private-use codec + sha2-256 is
  39 bytes → 63 base32 chars → 64 with the `b` prefix →
  71 with `blocks/`, under the 100-character name field
  (re-check if the multihash ever grows).
- **Descriptor's place in the tar fixed.** The descriptor
  is a `blocks/<cid>` tar entry (so offline `eyg add` and
  the hub serve the same CID), but it is **not** listed
  in the `blocks` inventory — it is a release, not a
  payload block. The `release` field names it; a
  descriptor missing from a v1 tar is a named error
  (§6.1). Hub `eyg add` reads it by name before fetching
  any payload, so the §6.3 refusal for
  attachment-declaring packets still happens first.
- **O4 sugar vs "share never elaborates" resolved.**
  Sugar (bare class name at a call site) desugars in the
  source adapter, and only where elaboration runs:
  `run`, `check`, `compile` and the other elaborating
  commands. `share` never elaborates and never accepts
  sugar (§5.2, decisions-2 O4), so a shared bundle
  contains no sugar-expanded forms. Spans are propagated
  through desugaring (a sugar-using file keeps a span at
  the bare class name, §8). "Own tables" (§5.5) is now
  defined by the descriptor: the entry packet's `for` =
  the entry module CID in the entry descriptor, plus an
  explicit `--classes` override — not by transitive
  closure.
- **Remaining third-pass fixes applied earlier this
  round:** §3.9 states re-generalization at the module
  boundary as a checked assumption to verify against the
  checker before implementation (not a proved fact);
  §4 hub trust surface stated; §5.1 cross-reference to
  §5.5; §6.2 classes canonical encoding, source bytes
  unnormalized; §6.3 `(for, cid)` attachment index, GC
  roots = pinned descriptor CIDs; §7.9 label-carrying
  constraints rejected; §8 new tests appended (unknown
  codec retained *and* verified; two releases of one
  module consult only the descriptor's table; missing
  descriptor named error).
- **Decisions-2 clarifications recorded:** O1 trust root
  keyed by packet name (the descriptor carries name and
  version; rotation/revocation/rollback = v2); O3 build
  report deterministic (canonical JSON, no timestamps,
  no absolute paths, so the attestation CID is stable);
  O5 registry as above; O4 sugar scope as above.
- **§9 rewritten:** decisions C1–C5, B1–B5 and O1–O6 are
  all recorded; "nothing remains undecided on paper";
  implementation proceeds in §8 order with the sugar
  update in the same wave as structural passing (O4).

## B. Valid concerns — discuss before implementing

1. **§3.9 re-generalization is still an assumption, not a
   proof.** Using one imported dictionary function at
   both `int` and `string` depends on the checker
   re-generalizing at the module boundary. The §8 test
   exists; the checker behaviour must be verified before
   the structural-passing work starts. If it does not
   re-generalize, B3's promise needs a different
   mechanism, not a note.
2. **Old-reader behaviour is inferred, not yet tested.**
   The C1 safety argument rests on the new parser
   rejecting unknown top-level manifest fields, pinned
   by the old-reader-meets-new-manifest test (§8). Until
   that test runs, "the old parser ignores unknown keys"
   is a hypothesis from the `raw_decoder` shape, not a
   fact.
3. **Trust-root rotation/revocation/rollback is v2 by
   decision, not by accident.** A pinned root that is
   compromised stays trusted in v1. Acceptable for v1
   only because trust roots are opt-in and the descriptor
   remains mandatory either way; do not let the v2 gap
   silently grow into v1 behaviour.

## C. Operator guidance needed

None outstanding. The third critique asked for no new
operator decision: its four fixes were mechanism choices
with a clear right answer, and §9's open questions
(signature policy default, tar caps) were already
decided as O1 and O6. If the §3.9 check (B1) fails,
that returns as an operator decision — the
re-generalization mechanism, not its paperwork.

## Kept unchanged (critic confirmed)

Occurrence addresses; in-place `eyg/pkg/1` freeze; source
opt-in with separate flags and sanitized maps; no
elaborate-time hub fallback; no coherence claim;
structural dictionary passing; bundle-only v1 with hub
refusal; descriptor mandatory, signature detached and
optional; Part 1 before Part 2.
