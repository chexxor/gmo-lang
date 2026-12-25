---
name: class-elaboration-packet-cooperation-decisions-3
description: Operator decisions Q1–Q3 on the packet-cooperation proposal (third critique round): verify-first on re-generalization, old-reader test as a hard gate, and full trust-root lifecycle (rotation/revocation/rollback) in v1 — superseding the v2 deferral in O1.
date: 2026-12-24
---

# Decisions on the packet-cooperation proposal — round 3

**Status:** operator decisions, recorded 2026-12-24, for
the next review pass. Companion to
`class-elaboration-packet-cooperation-proposal.md` (as
revised after the third critique),
`class-elaboration-packet-cooperation-critique-digest-3.md`
and `class-elaboration-packet-cooperation-decisions-2.md`.
Each item states the question, the options considered, and
the choice. All three were decided in a single turn.

## Q1. Does the checker re-generalize at module boundaries? (§3.9)

**Context.** Structural dictionary passing (§5.2) publishes
a polymorphic library function with its dictionary as an
ordinary parameter, e.g.
`let total = (d: {add: (a, a) -> a}, x, y) -> { d.add(x, y) }`.
One imported `total` serves both `int` and `string` call
sites only if the checker re-generalizes on import
(let-polymorphism across the module boundary). If it does
not, structural passing still works, but only per
instantiation, and the guide's promise must say so. This is
the load-bearing assumption behind B3 (polymorphic typed
functions in imported libraries).

**Options.** (a) Verify first, branch on the result. (b)
Decide the fallback now, blind. (c) De-scope the promise
now.

**Choice: (a), as long as it does not disagree with the
critic's concerns.** It does not: digest-3 B1 requires the
checker behaviour be verified before the structural-passing
work starts and warns that a failure needs a different
mechanism, not a note. So the decision taken now is the
process only: run the §8 re-generalization test against the
real checker *before* the `eyg/classes/1` tenant. If it
generalizes, proceed as planned. If not, the fallback
(per-instantiation imports, or caller-supplied dictionaries)
becomes a separate, evidence-based decision at that point —
not pre-decided here. The `eyg/classes/1` tenant is gated
on this check; §8 steps 1–3 are not.

## Q2. Old-reader safety: hard gate? (C1)

**Context.** `eyg/pkg/1` is frozen. New manifests carry an
`attachments` field the old parser never saw. The C1 safety
argument (corrected in digest-2) rests on the new parser
rejecting unknown top-level manifest fields with a named
error, pinned by an old-reader-meets-new-manifest test.
That the old parser ignores unknown keys is currently
inferred from the `raw_decoder` shape, not run — digest-3 B2.

**Options.** (a) Hard pre-implementation gate. (b) Implement
first, test later. (c) Warn instead of reject on unknown
fields.

**Choice: (a).** The old-reader-meets-new-manifest test runs
before §8 step 3 (the `attachments` field work). If the old
parser *rejects* unknown keys, C1 is safer than argued; if
it *ignores* them, the new parser's reject-with-named-error
rule is mandatory. Either outcome passes with evidence.
Warn-and-ignore (c) is rejected: it reintroduces the
silent-drop hazard on the new side.

## Q3. Trust-root rotation / revocation / rollback: v1 or v2? (O1 follow-on)

**Context.** O1 pins a trust root per packet name: once
pinned, detached signatures over descriptor CIDs are verified
and unsigned releases from that publisher are refused. The
original O1 wording deferred rotation, revocation and
rollback to v2 — locally an operator can edit their pin, but
there was no signed way for subscribers to learn a key was
rotated, compromised, or that a descriptor was rolled back.
Digest-3 B3 recorded that deferral as a decision, not an
accident.

**Options.** (a) Keep v2, document the gap. (b) Pull forward
minimal rotation only (dual pinning by explicit operator
action). (c) Full lifecycle in v1: signed rotation,
revocation, and rollback protection.

**Choice: (c).** Full trust-root lifecycle in v1,
superseding the v2 deferral in O1 and in proposal §9.
Accepted trade-offs, stated plainly: this adds design and
implementation work that §8 does not yet itemize (rotation
record format and authentication, revocation propagation,
the ordering/rollback rule), and it delays the
packet-cooperation wave for a security feature whose
threat model is hypothetical for a not-yet-released format.
The mechanisms are design work for the implementation
phase; no further operator decision is needed to start it,
but the §8 order gains a trust-lifecycle item before the
`eyg/classes/1` tenant can claim signature verification is
complete.

## Readiness implied by these decisions

Ready to start: §8 steps 1–3 (Part 1; source-map keying;
`attachments` field), subject to the Q2 gate before step 3.
Not yet ready: the trust lifecycle (needs the design work
above) and the `eyg/classes/1` tenant (needs the Q1 check).
