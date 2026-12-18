# grout V7 — end-user UX/UI task-script skeleton

Per `grout.md` §8 (V7, added 2026-12-17 per operator instruction, confirmed
same day): the plan must contain a pass proving grout is *useable by an
end-user to accomplish real program development*. Dev testing proves the
machinery is correct under the conditions the tests construct; useability is
proved by a human finishing real tasks unaided.

**Status: skeleton.** grout has no shipped code — V0 has not started; O-G1
and O-G2 are pending the operator's ruling (`grout-decision-memo.md`). These
scripts are written against grout.md's milestone definitions so each becomes
executable the moment its milestone lands. Keybindings do not exist yet; the
steps below are written as *user expectations* (what the user does and
expects), and each script is re-cut with concrete keys when its milestone
assigns them (grout.md §10: keyboard-first plus icons/menus — EYG's lesson
that keys alone are not discoverable).

**Method:** quality.md §4 (D9 end-user quality phase) — task scripts written
against the *user's* expectations, observable success criteria, a pass only
if the task completes without outside help on a clean build. Findings land in
`grout.md`'s Review section with ledger ids (F-G1, ...).

**Gate:** V7 passes before the grout plan closes (O-G2); a failure blocks
closure exactly as a missed milestone signal does (grout.md §8 V7).

## The template

Every grout task script carries:

- **id** (G1, G2, ...);
- **gated on** — the milestone (and decision, if any) that must land first;
- **host** — where the pass runs (Codium or browser; grout's host is decided
  with its shell, O-G1);
- **preconditions** — what must be installed (clean-install checklist) and
  built;
- **steps** — numbered, written as user expectations;
- **pass criteria** — observable, checked against quality.md §3's three
  clauses (completes without outside help; every failure names reason + next
  action; silence is never a failure mode);
- **result row** — date, wall time, outcome, findings ids.

## The scripts (G1–G7)

Real program development, seeded from grout.md §8 V7's list, plus G7 which
exercises the membrane rule (V4) — the one grout behaviour that goes past
tylr (tylr §5 names it as future work).

**G1 — build a record from the empty root hole.** *(gated on V2.)*
Open grout on the seed document (the lattice LR5 posture: root `Vacant`).
Using only the fill and insert-member gestures, build `{name: "A", age: 31}`.
*Pass:* the record exists as a term; the text projection renders it
source-like; the cursor info strip shows node kind/expected/inferred at the
cursor throughout; every gesture produced a visible change (no silent no-ops).

**G2 — wrap in a case via the kind picker.** *(gated on V2.)*
Select an expression; invoke wrap; choose `case` from the kind picker.
*Pass:* the picker lists applicable kinds ordered by applicability (weave
W3.7 posture); choosing `case` wraps and leaves the scrutinee/branch holes
fillable; undo restores byte-identity.

**G3 — delete a term, restore with undo including the selection.**
*(gated on V3; P7.)*
Select a term; delete it; undo.
*Pass:* delete leaves a hole, never an orphan (V3 clear-on-delete); undo
restores the term byte-identical **and the selection with it** — P7: undo
restores (document, selection) exactly.

**G4 — construct `small/06_let_block.eyg` from empty.** *(gated on V2;
this is V2's acceptance test, run by a human.)*
Keystroke script: no mouse, no corpus file open. Build the corpus program
from the empty root hole with the action set alone.
*Pass:* the constructed document's text parses to the corpus IR (the LR10
direction); the keystroke count is recorded as the V6 metric.

**G5 — evaluate around a hole and read the stop reason.** *(gated on V5,
option A — decision O-G3.)*
Build the plan's own signal example, `let x = ? -> int_add(x, 1)` (grout.md
§8 V5); run it.
*Pass:* the result panel shows the stop location plus the partial result
with a meaningful stop reason — not a raw error; a fully filled program
evaluates unchanged.

**G6 — carry a selection across a delete.** *(gated on V1/V3; the paper's
own limitation #1.)*
Pick up a selection into the backpack (or hold a selection across a position
being deleted).
*Pass:* forms remain insertable with a non-empty backpack, or the refusal is
shown, never silent; the balanced/imbalanced state is always visible (the
Fig 10 over-selection trap — a small over-selection visibly changes the
selection's tile classification instead of silently changing permitted
movement).

**G7 — membrane fill.** *(gated on V4.)*
Fill a hole whose expected type is `int` with a record term.
*Pass:* the hole keeps its expected type, the term becomes the hole's body,
and the error text lives **at the hole**, not at the file; the state still
classifies (I3: a mismatch is a membrane, not ⊥); undo removes both the term
and the membrane (the draft M5 acceptance).

## Benchmark references

The pass is calibrated against what already works, per grout.md §8 V7:
build.hazel.org/dev (a working typed-hole editor: cursor inspector,
explain-this, exercises with test feedback, command palette) plus the
shipped lattice/lever browser UX. A grout gesture that is slower or less
discoverable than its benchmark counterpart is a finding.

## Pass record

One row per task, filled when the task runs. Wall time recorded next to each
task (quality.md §4.4).

| task | gated on | date run | wall time | outcome | findings |
|---|---|---|---|---|---|
| G1 | V2 | | | | |
| G2 | V2 | | | | |
| G3 | V3 | | | | |
| G4 | V2 | | | | |
| G5 | V5 (O-G3) | | | | |
| G6 | V1/V3 | | | | |
| G7 | V4 | | | | |

## Closure rule

grout.md §4 binds: no work item starts before the plan exists **and** its
Review section is filled in. V7 is the last gate before that closure: the
plan closes only when every row above has run on a clean install and passed,
or its failure is triaged and fixed with a regression check (quality.md §4.4).
A failure blocks closure exactly as a missed milestone signal does.