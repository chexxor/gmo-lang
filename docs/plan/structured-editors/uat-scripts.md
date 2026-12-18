# UAT task scripts — the trio's passes

Executable materialization of `quality.md` §4.1: the numbered task scripts the
operator runs on the real hosts (Codium for weave; a browser for lattice and
lever). `quality.md` owns the method; this file owns the scripts and the pass
record. Every pass runs under the protocol in `clean-install-checklist.md` —
never on a warm tree.

The bar (quality.md §3), checked per task:

1. a real task completes **without outside help** — no reading of source, no
   guessing at undocumented behaviour;
2. every failure names its reason and next action — a refusal that does not
   say why fails the bar;
3. silence is never a failure mode — a button, key or command that does
   nothing visible is a defect.

Seeds: the operator's 2026-12-17 feedback rounds (findings #4–#6,
`uat-findings.md` F-004..F-006) plus the install-state findings #2/#3.
Each pass adds tasks as new findings arrive; a surprise becomes a task, so
the same surprise cannot happen twice (quality.md §4.1).

## weave — Codium, after reload so the new binary is picked up

Setup per script: the file named, the cursor where the script says. Keys are
the ones `commands.md` and the extension's keybindings own; if a key is dead,
that is finding #3 class (silence), not a user error.

**W1 — select a node.** Open any `.eyg` file; cursor on a variable;
`ctrl+alt+s`.
*Pass:* selection expands to the innermost node; the HUD/affordance strip
appears (nodeMode on); `ctrl+alt+up`/`down` walk parents/children.

**W2 — wrap.** With a node selected, `ctrl+alt+w`.
*Pass:* "Wrap selection in" quick-pick appears, kinds ordered by
applicability; choosing `let` wraps and leaves a fillable hole; undo restores
byte-identity.

**W3 — clear and re-expand.** `ctrl+alt+k` (clear) then re-expand.
*Pass:* node becomes a hole; expand lands on the same node (W3.4 invariant 3,
at the UI level).

**W4 — host rename.** F2 on a binder.
*Pass:* the host's own rename works on `.eyg` — weave deliberately delegates
rename to the host (weave.md M3 exclusions); nothing in the adapter fights it.

**W5 — go to definition.** F12 on a reference.
*Pass:* definition jumps (the W3.9 file tier) or a named advisory; never a
silent no-op.

**W6 — fresh-machine check.** *(gated on B1 — see the gated table below.)*
Install the extension against an old server.
*Pass:* the editor says "server too old", not "method not found".

## lattice — browser

**L1 — open, navigate, check.** Open `small/06_let_block`; navigate
next/prev/up/down; `check`.
*Pass:* navigation moves the focus; analysis survives navigation and is
cleared by edits (source principle 4, visible).

**L2 — rename honesty.** Rename the binder `f` → `g`.
*Pass:* the refusal names the count and the reason ("1 use of f would dangle
— rename the uses too"); renaming the use first, then the binder, succeeds.
This script *asserts the refusal* (F-007 encoded as expected behaviour), so a
future silent-break regression fails the pass.

**L3 — the three notation buttons.** *(partially gated on B5.)*
*Pass:* text renders source-like sugar; on a let/lambda program the buttons
must still change *something visible* or the document must say why they do
not (finding #3 rule — this half runs today). The table-renders-rows and
diagram-renders-branches halves need a record-list program and a case program
(B5's demo corpus); they are re-cut when B5 lands.

**L4 — from nothing to a program.** *(partially gated on B4.)* `new` → fill
the root hole; then *(after B4)* grow the expression with
wrap/insertMember/clear until `let x = 1 in x` exists.
*Pass:* a new document can become a real program without leaving the app.
The `new` + fill half runs today; the grow half is re-cut when B4 lands.

**L5 — history.** Undo/redo across a fill + an edit + a navigation.
*Pass:* history is linear and complete; the error count reflects the current
tree.

## lever — browser

**V1 — shared-use edit.** Open a pure record program; edit a constant shared
by two lists.
*Pass:* preview before apply; one gesture changes both sites (the R2
shared-use demonstration, at the UI level).

**V2 — honest degrade.** Open `medium/07_binary_ops`.
*Pass:* the canvas is read-only **and says why** ("computed from builtins;
the M1 tracer does not patch builtins" or equivalent). A bare read-only
canvas fails (finding #6).

**V3 — provenance pinning.** Edit a record field on a traced program.
*Pass:* provenance pins the edit to the traced path; the code pane re-renders
from the patched tree (LR-L3a).

## Gated tasks

| task | gated on | status |
|---|---|---|
| W6 | B1 (version/compat check, P0 backlog) | not runnable until B1 lands; re-cut then |
| L3 | B5 (notation demo programs, P1) | let/lambda discoverability half runs today; table/diagram halves re-cut when B5 lands |
| L4 | B4 (grow ops wired into the app UI, P1) | `new` + fill half runs today; grow half re-cut when B4 lands |

A gated task is never marked passed on its ungated half; the row stays open
until the gate lands and the full script runs.

## Pass record

One row per pass. Wall time is recorded next to each pass, as the repo does
for every loop (quality.md §4.4); a clean-install pass is operator time,
budgeted ~30–60 min per editor.

| pass | date | editor | host | wall time | tasks run | outcome | findings |
|---|---|---|---|---|---|---|---|
| *(empty — the first pass runs after the clean-install checklist is walked)* | | | | | | | |

Findings go to `uat-findings.md` with triage per quality.md §4.3; design-
decision triage escalates to the operator.