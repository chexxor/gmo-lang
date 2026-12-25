---
name: class-elaboration-packet-cooperation-decisions-4
description: Operator decisions F1, D1, D2 on the packet-cooperation proposal (specialist-return round): monomorphisation-on-import fallback if re-generalization fails, freshness deferred out of v1, and the specialist's Q3 trust-lifecycle design accepted as recorded.
date: 2026-12-24
---

# Decisions on the packet-cooperation proposal — round 4

**Status:** operator decisions, recorded 2026-12-24, all
agreed in a single turn. Companion to
`class-elaboration-packet-cooperation-proposal.md`,
`class-elaboration-packet-cooperation-critique-digest-4.md`
and `class-elaboration-packet-cooperation-decisions-3.md`.
These refine Q1 and Q3 from decisions-3; they do not
re-open C1–C5, B1–B5 or O1–O6.

## F1. Fallback if the checker does not re-generalize (§3.9)

**Question.** Q1 (decisions-3) was verify-first: run the
§8 two-type import test against the real checker before
the `eyg/classes/1` tenant. The fact itself is not a
decision. What was pre-committed now, so a failed check
needs no second round, is the fallback.

**Choice: (A) monomorphisation-on-import.** If the
checker generalises but does not re-instantiate per use
site, instantiate the imported body per use site at the
import; the dictionary stays an ordinary parameter. The
guide then stops promising "a polymorphic library
function is written once" — it becomes true only per
instantiation, with code duplication proportional to
the instantiation graph, and that limit is stated in
the guide. "Pass the dictionary explicitly" is not a
fallback: under a re-instantiation failure the explicit
form fails identically, because it is the parameter
type `a` that is frozen.

**Gate unchanged:** the `eyg/classes/1` tenant waits for
the check. §8 steps 1–3 are unaffected either way.

## D1. Freshness (withholding detection) is deferred

**Question.** Q3(c) (decisions-3) chose the full
trust-root lifecycle in v1, superseding the earlier v2
deferral. The specialist's return split that into
rotation/`seq`/revocation, and freshness — a
timestamp-role idea that detects a mirror withholding
new releases — which the specialist recommended
deferring.

**Choice: (B) freshness deferred; the rest in v1.**
Rotation chains, `seq`-ordered rollback protection and
revocation statements ship in v1; freshness becomes a
v2 gate, designed now to accept it. Rationale as
recorded: withholding degrades to "you did not get an
update", never "you installed something wrong", so it
is the one lifecycle piece whose absence degrades
gracefully. Q3(c) is thereby refined, not reversed:
everything that prevents a wrong install is in v1;
only freshness detection waits.

## D2. Specialist's Q3 design accepted as recorded

**Choice: (A) accept as recorded** (digest-4, Q3). The
design moves from proposal to decided:

- **What signs what.** Detached signature over the
  descriptor CID, by the key pinned for the packet
  name; rotation/revocation statements signed by
  outgoing/new or successor keys; key id carried as
  signature metadata outside the descriptor (canonical,
  CID unchanged).
- **Rotation.** `rotate` statement
  `signed_by(old_key) { name, old_key_id, new_key_id,
  effective_seq }`, with a two-key overlap window:
  publish the rotation before switching keys; subscribers
  move the pin when they accept a release with
  `seq ≥ effective_seq`. Chains recorded in the lockfile
  for offline verification.
- **Revocation.** `revoke` statement signed by the key
  or its successor, effective `effective_seq` onward.
  Stops new installs and new resolutions under that pin;
  does **not** invalidate an already-locked descriptor —
  a lockfile is a record of what was verified, and
  retroactively breaking installed builds is worse.
  Offline machines are stale by necessity: revocation
  protects against the next fetch, not a build that
  never fetches.
- **Rollback.** On `add`, refuse a release whose `seq`
  is not greater than the highest recorded for the
  name; refuse a rotation whose `effective_seq` is
  below an accepted `seq`. A re-issued release signed
  by a compromised key with a higher `seq` is outside
  v1 detection (threshold/delegated timestamp: later).

## What remains open after these decisions

No operator decisions remain. The only open items are
evidence: the Q1 re-generalization check and the Q2
old-reader experiment (digest-4), both gates with
pre-committed handling. Implementation may proceed in
§8 order: steps 1–3 now (Q2 gate before step 3), the
trust lifecycle in parallel, `eyg/classes/1` after the
Q1 check, with the guide paragraph written last.
