---
name: class-elaboration-packet-cooperation-decisions
description: Operator decisions on the packet-cooperation proposal (C1–C5, B1–B5), with the options considered and the choice made, for the critic's second review pass. Self-contained; companion to class-elaboration-packet-cooperation-proposal.md.
date: 2026-12-24
---

# Decisions on the packet-cooperation proposal

**Status:** operator decisions, recorded 2026-12-24, for the
critic's second review pass. Companion to
`class-elaboration-packet-cooperation-proposal.md` and
`class-elaboration-packet-cooperation-critique-digest.md`.
Each item states the question, the options considered, and the
choice. Where the proposal text was revised to match, the
section is cited.

## §C — operator guidance

### C1. Keep `eyg/pkg/1` and amend it in place, or bump the spec?

**Options.** (a) Amend `eyg/pkg/1` in place: add the mandatory
`attachments` field; old parsers reject new bundles because the
new parser requires the field. (b) Bump to a new spec version
anyway, so old/new parsers reject rather than misparse.

**Choice: (a) keep `eyg/pkg/1`, amend in place.** The format is
unpublished (initial format-freeze commit only; all occurrences
outside spec/tests are local UAT runs against local builds).
Correction after the second critique, confirmed by the
Q2 experiment (`notes/packet-cooperation-q2-evidence.md`):
the guard is *not* the field requirement itself — the old
parser *does* ignore unknown top-level keys and silently
drops `attachments`/`release` (accept-and-drop, verified
through `bundle.parse`). Strictness therefore protects
readers built from this point on, not today's reader. The
guard is that the **new** parser rejects unknown top-level
manifest fields with a named error, pinned by an
old-reader-meets-new-manifest test. (Old stores would
also refuse attachment blocks at verification, but that
is loud failure at the wrong layer, only if the tar
entries are visited at all.)

### C2. Source policy default?

**Options.** Default ship source; opt-in; opt-out. One switch
for source + maps, or separate switches?

**Choice: opt-in, never default, separate switches.**
`--include-source` and `--include-sourcemap`. Source can contain
comments, secrets, third-party code, and licence obligations an
author cannot foresee. A source map may exist without its
source; maps are sanitized (no filesystem paths) and warned
about, since they leak identifiers and structure.

### C3. Hub fallback for class tables at elaborate time?

**Options.** (a) No elaborate-time hub fallback: tables only from
the lockfile/dependency closure or an explicit `--classes`
override (recorded as a build input); missing table plus
unresolved holes is an error. (b) Fall back to the hub at
elaborate time.

**Choice: (a) no hub fallback.** Elaboration is offline from
the lockfile. `eyg add` pins attachments, so hub installs still
work without an elaborate-time fetch.

### C4. Canonical-encoding specifics?

**Options.** Freeze exact rules now, or leave them to
implementation.

**Choice: freeze now.** Field order as written (`spec, roots,
blocks, attachments`; block: `cid, dependencies`; attachment:
`for, tag, cid`); attachments sorted by `(for, tag)`; blocks
root-first, then sorted by CID; strings kept as raw UTF-8 bytes
(no Unicode normalization); integers only; tar: `manifest.json`
first, then `blocks/<cid>` sorted, mtime 0, mode `0644`, uid/gid
0, `ustar`, no symlinks/pax/path traversal; size limits
inherited from the tar layer.

### C5. Source-map wire unit for spans?

**Options.** Byte offsets (matching ADR-008: bytes in,
characters out), or line/column (UTF-8 bytes vs. UTF-16 code
units).

**Choice: byte offsets on the wire.** Line/column conversion
happens only at rendering.

## §B — valid concerns discussed

### B1. Transitive visibility and merging of class tables?

**Options.** (a) Direct-only visibility: only the entry
program's own tables plus explicit overrides; dependency
tables are invisible. (b) Transitive with conflict-as-error:
all dependency tables visible; two definitions of the same
`(class, head)` are a hard `Ambiguous` error. (c) Transitive
with priorities: in-scope beats dependency beats transitive.

**Choice: (a) direct-only, with provenance recorded.** Each
selection records which packet declared the class and which
declared the instance. Transitivity is revisited only if a
real packet needs it.

### B2. Does EYG claim coherence ("same class + type ⇒ same dictionary")?

**Options.** (a) Claim it — then lexical precedence
(in-scope wins, exact hides catch-all, otherwise `Ambiguous`)
is insufficient and an orphan/provenance rule is eventually
required. (b) Do not claim it — dictionaries are ordinary
explicit values; deferring the orphan rule is honest and safe.

**Choice: (b) do not claim coherence.** The guide must state
this explicitly rather than imply it. The orphan/provenance
rule is deferred until something actually needs the guarantee.

### B3. Constrained holes as a publishable feature?

**Options.** (a) Out of scope for v1: libraries take dictionaries
as explicit arguments; holes are entry-program only. (b) In
scope: the checker marks a bare name as a constrained hole
when its label matches a class in the supplied table, and
`share` publishes it as an explicit dictionary parameter.
(c) Defer, but design the publish gate to accept a future
marking.

**Choice: (b) in scope, via structural dictionary passing**
(second critique). Polymorphic typed functions in imported
libraries must be usable. The dictionary is an ordinary
parameter whose type is the class record, e.g.
`(d: {add: (a, a) -> a}, x, y) -> d.add(x, y)`; the constraint
*is* the parameter type, re-derivable from IR bytes, so
nothing is serialized, nothing is marked, and no coherence or
orphan rule is needed. `eyg share` stays non-elaborating and
takes no table: a free name is always a typo. The ergonomic
sugar (a bare class name at a call site) desugars in the
source adapter to a parameter — a surface-syntax follow-up,
not a format question. This resolves the B1 × B3 gap without
label-carrying constraints.

### B4. Release descriptor vs. signed release record?

**Options.** (a) Content-addressed release descriptor binding
the exact `(for, tag, cid)` attachment set (integrity, not
authenticity). (b) Signed release record binding the set
(authenticity). (c) Both.

**Choice: (c) both, layered** (critic's second-pass
recommendation, adopted). The descriptor is mandatory now and
is the identity: `eyg/release/1`, canonical JSON
`{spec, roots, attachments}` plus the declared name/version;
the lockfile pins one descriptor CID per release and per
dependency edge, so roots and attachment set cannot be mixed
across releases. A signature, when present, is detached over
the descriptor CID, never over the content, and is optional
in v1 (verification policy is an operator decision). The
descriptor also fixes the B5 gap: a hub resolving a name to a
descriptor CID lets `eyg add` refuse attachment-declaring
packets before fetching any payload.

### B5. Hub scope for v1?

**Options.** (a) Bundle-only v1: attachments ship only in
bundle tars; hub installs lose them. (b) Hub raw-bytes path
now: `lookup_attachment` works for hub and store alike.

**Choice: (a) bundle-only for v1, with a guard.** A hub `add`
of a packet that declares attachments must refuse (named
error), rather than silently dropping them. The hub
raw-bytes attachment path is deferred to v2. This guard is
required for the choice to be safe; a silent loss is not
acceptable.

## What remains open after these decisions

- Signature verification policy (when a trust root is
  configured, verify detached signatures over descriptor
  CIDs; when policy says so, refuse unattested releases).
- Tar caps' numbers (manifest bytes, per-block bytes, entry
  count, total uncompressed bytes).
- B1's provenance record format (fields on `External` /
  selection records) — the shape is fixed in proposal §5.5;
  the record's emission into build report / attestation is
  not yet specified.
