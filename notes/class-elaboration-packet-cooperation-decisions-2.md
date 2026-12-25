---
name: class-elaboration-packet-cooperation-decisions-2
description: Operator decisions O1–O6 on the packet-cooperation proposal (second critique round), with options and implications, for the critic's third review pass. Self-contained; companion to class-elaboration-packet-cooperation-proposal.md.
date: 2026-12-24
---

# Decisions on the packet-cooperation proposal — round 2

**Status:** operator decisions, recorded 2026-12-24, for the
critic's third review pass. Companion to
`class-elaboration-packet-cooperation-proposal.md` (as revised
after the second critique) and
`class-elaboration-packet-cooperation-critique-digest-2.md`.
Each item states the question, the options considered, and the
choice. All six were decided in a single turn; every answer was
agreement with the recommendation put to the operator.

## O1. Signature verification policy default?

**Options.** (a) Verify when a trust root is configured;
refuse unattested releases only when policy says so. (b)
Always refuse without a signature. (c) Never verify in v1.

**Choice: (a), with the trust root keyed by packet name.**
The descriptor carries the declared name and version, so a
trust root is pinned per packet name (not per publisher
key globally) and verification checks the signature over
the descriptor CID against that name's root. First install
without a trust root works (trust-on-first-use, descriptor
integrity only). Once a publisher key is pinned as a trust
root for that packet name, detached signatures over
descriptor CIDs are verified, and unsigned releases from
that publisher are refused. The descriptor remains
mandatory and is the release identity either way.
Key rotation, revocation and rollback were deferred to v2
here; superseded by `class-elaboration-packet-cooperation-decisions-3.md`
Q3 (operator, 2026-12-24): full lifecycle in v1.

## O2. Where does the release descriptor live?

**Options.** (a) In the bundle tar as a `blocks/<cid>` entry,
and hub-served by name. (b) Hub-served only. (c) Both,
independently.

**Choice: (a).** One descriptor, two delivery routes, same CID.
Offline `eyg add` reads it from the tar; hub `eyg add` reads
it from the hub index before fetching any payload, so the v1
refusal for attachment-declaring packets (§6.3) happens before
a single block is pulled.

## O3. Provenance record emission?

**Options.** (a) Build report file only. (b) Attestation only.
(c) Both: the build report is the raw record; the attestation
references its CID.

**Choice: (c), with the build report in the project directory.**
The report is the auditable artifact (sorted by occurrence
address, pinning elaborator version, module/table/override
CIDs, and per-selection provenance per proposal §5.5). It is deterministic: canonical JSON, no timestamps and no
absolute paths, so the same build from the same inputs
yields the same bytes and the same CID. The attestation
references the report's CID. It is a build artifact, not
content, so it does not go in the store.

## O4. Structural passing — scope boundary and surface sugar?

**Options.** (a) State the boundary in the guide now: imported
functions take dictionaries as explicit parameters; internal
holes in libraries are rejected with a named `Undetermined`
error; sugar desugars in the source adapter as a follow-up.
(b) Extend the pass to discharge internal holes against the
subscriber's resolution environment. (c) Leave it unstated.

**Choice: (a), with the sugar update in the same implementation
wave.** The guide states the boundary explicitly: a
polymorphic library function is

```eyg
let total = (d: {add: (a, a) -> a}, x, y) -> { d.add(x, y) }
```

and an internal hole such as `let total2 = (x, y) -> { add(x, y) }`
is rejected as `Undetermined`, not silently filled. The
ergonomic sugar — writing a bare class name at a call site —
desugars in the source adapter to a dictionary parameter and
ships in the same implementation wave (not parked). Sugar
is available only in commands that elaborate (e.g. `run`,
`check`, `compile`); `share` never elaborates and never
accepts sugar, so a shared bundle contains no sugar-expanded
forms.

## O5. Codec allocation for tag-bound CIDs?

**Options.** (a) Small fixed registry in `spec/pkg_format.md`:
one CIDv1 codec per attachment tag, allocated by hand,
append-only, never reused. (b) Derive the codec from the tag
string (e.g. a hash of the tag). (c) One codec for all
attachments, tag kept in the payload.

**Choice: (a), pre-allocating the first four.** The registry
lives in `spec/pkg_format.md`, append-only, never reused,
and draws only from the multicodec private-use range
`0x300000–0x3FFFFF` (never assigned a public meaning, so
EYG does not squat on the first-come-first-served public
table). Pre-allocated now: `eyg/classes/1`, `eyg/source/1`,
`eyg/sourcemap/1`, and `eyg/release/1` (the descriptor, O2).
EYG attachment CIDs are not expected to decode under
third-party IPLD tooling, which treats unknown codecs as
errors; only EYG parses them. The tag is therefore a function of the
CID everywhere; `verify(bytes, cid)` needs no external tag
claim, and the attachment index is keyed by `(for, cid)`.

## O6. Tar caps — the numbers?

**Options.** (a) Conservative defaults. (b) Generous defaults.
(c) No caps in v1, named-error requirement only.

**Choice: (a).** Manifest ≤ 64 KiB; per-block ≤ 16 MiB; entry
count ≤ 512; total uncompressed ≤ 64 MiB. Every exceedance is a
named error, not a truncation or silent drop. `blocks/<cid>`
must fit the 100-character `ustar` name field or the pack is
refused. EYG bundles are IR JSON and small declaration tables,
so 64 MiB total is far above any legitimate v1 bundle; caps
can be raised by a spec amendment when a real bundle needs it.

## What remains open after these decisions

Nothing in the B/C lists from digest-2 remains undecided.
Implementation may proceed in the proposal's §8 order, with
the sugar update in the same wave as the structural-passing
work (O4). The next review pass is asked to check the
revised proposal against these six decisions, not to
re-litigate them.
