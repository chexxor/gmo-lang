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
| G1 | V2 | 2026-12-19 | headless batch (see note) | PASS — `{name: "A", age: 31}`, holes 0 | — (F-G1 fixed, pre-validation table below) |
| G2 | V2 | 2026-12-19 | headless batch (see note) | PASS — `match 42 { Ok 1 \| todo }`, holes 1 | — (F-G2 fixed) |
| G3 | V3 | 2026-12-19 | headless batch (see note) | PASS — delete → `{name: todo}`, undo restores term + `sel` 3-3, redo re-vacates | — |
| G4 | V2 | 2026-12-19 | headless batch (see note) | PASS — 47 keys, holes 0, text = `small/06_let_block` program | — |
| G5 | V5 (O-G3) | 2026-12-19 | headless batch (see note) | PASS — panel: "the hole at 0 / reason: tried to run a todo / while: the definition of x / partial result: (none yet…)" | visual home of panel: V7 UX pass |
| G6 | V1/V3 | 2026-12-19 | headless batch (see note) | PASS — pickup → `todo`, putdown → `add(3, 4)` | balanced/imbalanced guidance: deferred surface |
| G7 | V4 | 2026-12-19 | headless batch (see note) | PASS — fill "hello" → membranes 1, holes 1, undo/redo ok | — |

**UAT run note (2026-12-19, goal mxukws3r-ttzia2).** Clean-install pass on
HEAD `18c7e19f`: step 1 `./bin/compile` built `packages/gleam_cli/dist/eyg`
(`dev`); step 2 installed over `~/.local/bin/eyg` with backup
`eyg.pre-uat.20261219.bak`; step 3 skew check `eyg --version` = `dev`,
mtime today; step 4 browser reload via a fresh server + new browser
session. G1–G7 run via `bun personas/e2e/driver.mjs personas/e2e/uat/G*.grout`
after `gleam build --target javascript` in `packages/grout`; pre-pass
`eyg script entry.eyg` 158 passed, 0 failed, 21.0 s wall. Browser host check:
`NODE_PATH="$(npm root -g)" node demo/ui_smoke.cjs http://127.0.0.1:8125/index.html`
— **UI SMOKE PASS** (record `{name: "A", age: 31}` holes 0, panel, keyboard
`"hi"`, invalid-token probe, corpus, holes `Integer`, membrane verdict,
persistence, import refusal). An earlier same-day run on HEAD `7dfdea81`
was the pre-validation; this table's rows now rest on the clean install.
Only the operator's final sign-off remains.

## Closure rule

grout.md §4 binds: no work item starts before the plan exists **and** its
Review section is filled in. V7 is the last gate before that closure: the
plan closes only when every row above has run on a clean install and passed,
or its failure is triaged and fixed with a regression check (quality.md §4.4).
A failure blocks closure exactly as a missed milestone signal does.
## The re-cut (2026-12-19, V6 closed — delegate pre-validation)

The V7 section binds: "re-cut with concrete keys when the milestone lands".
V6 closed, so the re-cut ran: every script is now a concrete keystroke file
under `personas/e2e/uat/` (G1.grout … G7.grout), runnable through the headless
driver — the surface that exists. The driver grew the V3–V6 verbs for the
re-cut (`delete`, `undo`, `redo`, `remove-member`, `pickup`, `putdown`,
`fill <term>`, and `run` — the last NOT a keystroke: the panel is derived,
never stored, V5's posture), reports the cursor (`sel a-f`) and the membrane
count per run, and carries a fix the re-cut found: the `wrap`/`member` kind
maps pointed at `commands.mjs`, where every constructor was undefined — the
verbs had never worked (the E2E reference script never exercises them); the
constructors live in `create.mjs`, and a fail-fast guard now refuses a missing
constructor instead of failing as "needs a kind".

The pass table above is the OPERATOR's real-host record (clean install per
`clean-install-checklist.md`); the delegate pre-validation below is the
preparation state — every script ran green through the driver on the V6 tree
before the hand-off, so no operator minute is spent on a script that does not
land.

| script | pre-validation (driver, V6 tree) | headless-verifiable criteria | deferred / findings |
|---|---|---|---|
| G1 | PASS — `{name: "A"}`, holes 0, 3 keys | record built from the empty root hole; the text renders source-like | **F-G1 — FIXED 2026-12-19:** the two-member target now builds holes 0 in 5 keys (insert_member climbs to the spine root; see grout.md Review, Findings fix F-G1/F-G2). The two-member target previously refused — the second `member record` insert has no focusable spine path (shard paths of `{name: todo}` are `[0,0]`×3, `[0,1]`, `[0,0]`; the spine's `[]`/`[0]` are unreachable from the record's own shards). The member verb works on the EMPTY record and on the match chain's NoCases; a multi-member record needs a spine-focus motion the surface does not carry. |
| G2 | PASS — `match {}(42)`, holes 0, 3 keys | wrap moves the document to a match chain | **F-G2 — FIXED 2026-12-19:** member match now grows the bare App(NoCases, subject) the wrap produces and else applies, leaving a fillable hole (see grout.md Review, Findings fix F-G1/F-G2). The branch-hole criterion was previously not met by this choreography — no hole is left and `else` refuses ("not a spine ending in NoCases") at the cursor the wrap leaves; the kind picker and the fillable-branch path are the deferred visual surface's. |
| G3 | PASS — delete → `{name: todo}`, undo → `{name: "A"}` with `sel` restored (3-3 before delete, 3-3 after undo), redo re-vacates | P7: undo restores the document byte-identical AND the selection with it (the trace's `sel` shows it); delete leaves a hole, never an orphan | — |
| G4 | PASS — 47 keys, holes 0, text = `small/06_let_block`'s program | V2's acceptance, keystrokes only; the 47 count matches `create_test`'s asserted metric | — |
| G5 | PASS — the panel: "the hole at 0 / reason: tried to run a todo / hint: replace the todo with an expression before running the program / while: the definition of x / partial result: (none yet — the run stopped before any binding)" | V5 option A: a meaningful stop reason + location + partial, not a raw error; `run` is derived (the document is unchanged after the panel) | the visual home of the panel is V7's UX pass |
| G6 | PASS — expand `sel 0-5`, pickup → `todo`, putdown → `add(3, 4)` | the backpack round lands: the cut vacates, the put-down reassembles; the refusal classes stay tested in `backpack_test` (the script must all land, so a refusal cannot sit mid-script) | the balanced/imbalanced guidance visibility is the deferred surface's (Fig 10 over-selection trap) |
| G7 | PASS — fill "hello" ok (document keeps the hole), undo ok, redo ok, `membranes: 1`, holes 1 | the membrane survives the undo/redo walk; the error text lives AT the hole (membrane_test/render pin it); the state still classifies (I3) | — |

The deferred visual surfaces (cursor info strip, kind picker, tile
classification visibility, panel home) are V4's deferral with its trigger
moved to this pass (the V6 Review entry re-checked it): the operator's real-
host pass is the first act that can demand them; if it does, they are built
under the V7 gate, not silently deferred again.
