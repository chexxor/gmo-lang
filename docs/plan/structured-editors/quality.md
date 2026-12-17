# End-user quality — QA/UAT plan

Level 2 of 3, sibling of `PLAN.md` (scope/ordering/decisions) and the
per-editor milestone plans. This document owns the **end-user quality phase**:
the process by which the trio stops being "tested software" and becomes
"usable software", with its own loop, evidence rules and exit criteria.

Findings live in `uat-findings.md` (the ledger); this document is the method.

## 1. Why this document exists

Operator instruction, 2026-12-17 (verbatim):

> I expect the products we build to be useable by end-users, provide value for
> real editing tasks. Generally, It seems like we aren't planning and
> developing with that end-state in mind. We need to add QA and UAT to our
> process, it seems. Currently, it seems like we are satisfied with dev
> testing. Can you make a plan to iterate on these products with QA and UAT
> passes and address their concerns until their expectations of functionality
> are met?

`PLAN.md` §1 had already anticipated this phase — "M3–M4 and **user studies
remain out of scope: confirmed after this effort**, not assumed here" — and
M3 has since shipped (O5). This document is that confirmation. It records a
scope change as decision **D9** in `PLAN.md`.

The governing distinction:

- **Dev testing** (what we have): unit/property/snapshot/stdio tests over pure
  cores and protocol layers. It proves the machinery is correct *in the
  conditions the test constructs*.
- **QA** (what we add): the repo's own artifacts extended so install state,
  host wiring and fresh-machine behaviour are also covered by something
  executable.
- **UAT** (what we add): a human — the operator, on the real host (Codium for
  weave; a browser for lattice/lever) — executes task scripts written against
  *their* expectations, not ours. A task passes only if its observable success
  criteria are met without outside help.

## 2. Evidence the gap is real

Every row below was found by a human or by reading install state. None was
found by the test suites. This is the case for the phase, not an argument
against testing.

| # | finding | why dev testing missed it | state |
|---|---|---|---|
| 1 | weave `activate()` crashed on Codium: `vscode.workspace.onDidChangeTextEditorSelection` — the listener lives on `vscode.window` | `test/adapter.test.js` (40 asserts) tests the pure Node modules; `activate()` was never executed against a real API | fixed `ec0da590`, 2026-12-17 |
| 2 | weave "EYG: Wrap Selected..." → `method not found: eyg/wrapKinds` | **install-state skew**: the installed binary (`~/.local/bin/eyg`, built 2026-12-14) predates the W3 wiring (`96ad9aa4`, 2026-12-16). No test covers "the binary the editor spawns matches the tree" | fixed 2026-12-17: rebuilt from this tree, installed, stdio smoke proves dispatch; old binary kept at `~/.local/bin/eyg.pre-w3.bak`. Trap already recorded in the main repo (`docs/world/traps.md` trap-10: the host binary tracks the branch, not tags) |
| 3 | every nodeMode-gated keybinding (`ctrl+alt+w` wrap, `ctrl+alt+k` clear, …) and the W3.7 HUD were silently dead under skew #2 | `when: editorLangId == eyg && eyg.nodeMode` — the context key is set by `eyg/nodeMode`, which the old server did not answer. Keybindings fail *silently* when their `when` clause never holds | resolved by #2's fix; re-verify on the next pass (B7) |
| 4 | lattice: text/table/diagram buttons "have no obvious effect" | notations are tested over the full 32-program corpus (`notations_test`, `m2_signal_test`); the app embeds a curated 4-program subset of let/lambda/apply programs — no records/lists/cases — so table/diagram fall through to text by design. Discoverability is untested | expected behaviour; fix is B5 (demo program) + a USING.md note |
| 5 | lattice: after filling the seed document's hole with a variable, there is no way to grow the expression | the grow commands (`wrap`/`insertMember`/`clear`) exist at the channel level and are tested (LR4, `lr4_demo_test`); they are **not wired into the app UI** — the app's Msg surface has fill + leaf edit only | open → B4 |
| 6 | lever: `07_binary_ops` (and other builtin-heavy programs) render with no controls | the L1.4 degrade is by design (builtins → Computed origin → read-only with reason), but the operator saw "no controls", not "read-only because …" — the reason was not visible enough | open → B6 (verify the reason renders; if not, render it) |
| 7 | `USING.md` itself records that the VS Code and browser paths were "marked not-executed (no VS Code/browser session on this host)" | `guide.md` Review, 2026-12-15. The guide was written, never walked on a real host | open → first UAT pass, task script below |

Findings #4–#6 are the operator's 2026-12-17 feedback rounds, recorded in
`uat-findings.md` as F-004..F-006 with triage.

## 3. What "usable by an end-user" means

Per editor, the bar is three clauses, all checked by UAT:

1. **A real task completes without outside help** — no reading of source, no
   guessing at undocumented behaviour.
2. **Every failure names its reason and next action** — refusals say why
   (the trio's shared philosophy: ParEdit refuses to unbalance, lever's L1.4
   refuses with a reason, lattice's LR7 refuses with a count). A refusal that
   does not say why fails the bar.
3. **Silence is never a failure mode** — a button, key or command that does
   nothing visible is a defect (finding #3: dead keybindings; #4: no-op
   notation buttons; #6: silent read-only canvas).

| editor | persona | the real tasks (top of the list) |
|---|---|---|
| weave | an EYG programmer working in Codium/VS Code, staying in their editor | select/expand the node under the cursor; wrap/unwrap/clear/insert siblings & members; reorder; rename via the host; go to definition; install an effect handler; see diagnostics |
| lattice | a workbench user browsing and editing IR documents (the tree) | open a corpus program; navigate; fill holes from shapes; grow an expression; rename binders (with use-site honesty); switch notations to read the same document three ways; check |
| lever | an example-driven user: values first, structure follows | open a program; see what produces what; edit a constant/field/element with provenance pinning; preview before apply; understand why something is read-only |

## 4. The UAT method

### 4.1 Task scripts

A task script is a numbered procedure with **observable success criteria**
written before the pass runs, seeded from real operator expectations (the
2026-12-17 feedback rounds are the seed corpus — each became a task). Seeds:

**weave (Codium, after reload so the new binary is picked up):**

- W1 open any `.eyg` file; cursor on a variable; `ctrl+alt+s` (select node).
  *Pass:* selection expands to the innermost node; the HUD/affordance strip
  appears (nodeMode on); `ctrl+alt+up`/`down` walk parents/children.
- W2 with a node selected, `ctrl+alt+w`. *Pass:* "Wrap selection in" quick-pick
  appears, kinds ordered by applicability; choosing `let` wraps and leaves a
  fillable hole; undo restores byte-identity.
- W3 `ctrl+alt+k` (clear) then re-expand. *Pass:* node becomes a hole; expand
  lands on the same node (W3.4 invariant 3, at the UI level).
- W4 host rename (F2) on a binder. *Pass:* the host's own rename works on
  `.eyg` — weave deliberately delegates rename to the host (weave.md M3
  exclusions); nothing in the adapter fights it.
- W5 F12 on a reference. *Pass:* definition jumps (the W3.9 file tier) or a
  named advisory; never a silent no-op.
- W6 fresh-machine check (after B1 lands): install the extension against an
  old server. *Pass:* the editor says "server too old", not "method not found".

**lattice (browser):**

- L1 open `small/06_let_block`; navigate next/prev/up/down; `check`.
  *Pass:* navigation moves the focus; analysis survives navigation and is
  cleared by edits (source principle 4, visible).
- L2 rename the binder `f` → `g`. *Pass:* the refusal names the count and the
  reason ("1 use of f would dangle — rename the uses too"); renaming the use
  first, then the binder, succeeds. (This encodes F-007 as expected behaviour:
  the script *asserts the refusal*, so a future silent-break regression fails
  the pass.)
- L3 the three notation buttons. *Pass:* text renders source-like sugar;
  (after B5, on a record-list program) table renders rows; (after B5, on a
  case program) diagram renders branches. On a let/lambda program the buttons
  must still change *something visible* or the document must say why they do
  not (finding #3 rule).
- L4 `new` → fill the root hole → (after B4) grow the expression with
  wrap/insertMember/clear until `let x = 1 in x` exists. *Pass:* a new
  document can become a real program without leaving the app.
- L5 undo/redo across a fill + an edit + a navigation. *Pass:* history is
  linear and complete; the error count reflects the current tree.

**lever (browser):**

- V1 open a pure record program; edit a constant shared by two lists.
  *Pass:* preview before apply; one gesture changes both sites (the R2
  shared-use demonstration, at the UI level).
- V2 open `medium/07_binary_ops`. *Pass:* the canvas is read-only **and says
  why** ("computed from builtins; the M1 tracer does not patch builtins" or
  equivalent). A bare read-only canvas fails (finding #6).
- V3 edit a record field on a traced program. *Pass:* provenance pins the
  edit to the traced path; the code pane re-renders from the patched tree
  (LR-L3a).

Each pass adds tasks as new findings arrive; a finding that was a surprise
becomes a task, so the same surprise cannot happen twice.

### 4.2 Clean-install protocol

A UAT pass runs on a **clean install**, never a warm tree:

1. build the CLI from this tree (`packages/gleam_cli/bin/compile`);
2. install it where the host resolves it (`~/.local/bin/eyg` on this host;
   `eyg.serverPath` in the extension settings must point at it);
3. reload the host (Codium window reload / browser refresh) — the extension
   spawns `eyg lsp` at activation, so a stale process keeps the old binary;
4. run the task scripts; record every deviation, however small.

The protocol exists because findings #2/#3 were install-state failures: the
code was right, the installed artefact was not.

### 4.3 Findings ledger and triage

`uat-findings.md` carries one row per finding: id, editor, symptom, repro,
triage, status. Triage categories, each with a fixed route:

| triage | route | example |
|---|---|---|
| bug | fix + regression test in the same commit | F-001 (activate crash) |
| wiring gap | work item in this document's backlog | F-005 (grow ops not in UI) |
| install-state | QA artefact (B1–B3), not a code fix | F-002 (binary skew) |
| design decision | **escalate to the operator** (AGENTS.md: escalate, do not guess) | lever tracer-to-builtins (O4 option A) |
| expected-but-surprising | document it (USING.md) + encode it as a task script that asserts the behaviour | F-004, F-007, F-008 |
| deferred | the finding names its trigger, or it is not parked | B8–B11 rows |

### 4.4 The iteration loop

```
pass N (operator, clean install, task scripts)
  → findings recorded (uat-findings.md)
  → triage (delegate proposes; operator rules on design decisions)
  → fix batch (delegate: bugs + wiring gaps + QA artefacts, each with a
    regression test or an executable check)
  → headless pre-pass (delegate: suites + stdio demos + headless app demos —
    seconds to minutes, the cheap half)
  → pass N+1 (clean install again)
```

Exit criteria for the whole phase (all four, stated with evidence):

- every task script passes on a clean install on a real host;
- every failure a pass produces names its reason and next action (clause 2
  of §3, spot-checked per task);
- the findings ledger has no open bugs; every deferred finding names a
  trigger;
- `USING.md`'s "not-executed" paths are executed and marked executed, with
  the evidence committed (finding #7 closes this way).

Cadence and cost (measured per the repo's wall-time rule): the headless
pre-pass is seconds-to-minutes (suites + demos); a clean-install UAT pass is
operator time, budgeted at ~30–60 min per editor per pass; each pass records
its own wall time next to it, as the repo does for every loop.

### 4.5 Division of labour

- **Operator**: runs the passes on the real hosts (the only genuine end-user
  sessions available — this host has no Codium/browser automation), rules on
  design-decision triage, owns all outbound acts.
- **Delegate**: writes/extends task scripts, fixes, regression tests, QA
  artefacts, headless pre-passes, ledger upkeep. Never reports a pass as
  passed without the pass having run.
- **Personas** (2026-12-17, operator instruction): a QA persona and a UAT
  persona run as pi-harness subprocesses and take the repetitive, rule-bound
  slice of the loop above (demo runs, task-script execution through headless
  channels, friction logs, draft findings rows). They prepare and simulate;
  they do not replace the operator's real-host passes or escalation rulings.
  Build + qualification protocol (task ladder, adaptive escalation, graders,
  pass^k promotion): `agent-personas.md`.

## 5. Competitor survey — what to take

Searched 2026-12-17 (Kagi). The survey's purpose is not imitation; it is to
find where competitors have already paid for a UX lesson, so we do not pay
twice. Five sources, each mapped to a concrete adoption:

### 5.1 JetBrains IDEs — the command floor, keyed and scoped

"Surround With…" (`ctrl+alt+t`), "Unwrap/Remove…" (`ctrl+shift+delete`),
"Refactor This…" (`ctrl+alt+shift+T`): one key opens a picker **scoped to what
is applicable at the cursor**, and unwrap is a first-class inverse of wrap.

- Already ours: the transform table (`eyg/applicable`, W3.7) computes
  applicability + reason per command per position; the wrap picker orders
  kinds the same way; the keybindings exist (`ctrl+alt+w` etc.).
- **Take B8**: an `unwrap`/`remove` command does not exist anywhere in the
  tree (verified by grep, 2026-12-17). IntelliJ treats it as floor, not
  garnish — removing the enclosing node while keeping its children is the
  inverse of wrapping, and users hit it as often as wrap. Trigger: the first
  UAT task where a user needs to remove a wrapper.
- **Take (naming)**: when new commands land, prefer the competitors' verbs
  (surround/unwrap/slurp/barf/splice/raise) over invented ones — users arrive
  with those expectations.

### 5.2 ParEdit / Clojure structural editing — refuse rather than break

Balanced forms at all times; the command set is small and learnable ("kill,
slurp forward, barf forward, splice, raise" — clojure.org's own guide says
start there); `paredit-forward-delete` **refuses to delete a closing
delimiter unless the form is empty**, in which case it deletes the whole form.

- Validates our philosophy at the exact points we already enforce it: LR7
  (binder rename refuses with a count), L1.4 (lever degrades with a reason),
  weave's wrap/abstract "refuse rather than guess" (M0 contract). ParEdit is
  the proof that this philosophy is usable, not just correct.
- **Take (vocabulary)**: our chain tier maps onto the ParEdit set —
  `insertMember` ≈ slurp/barf, `wrap` ≈ raise/splice, `clear` ≈ kill. A future
  "structural commands" cheat-sheet in USING.md should present them in this
  order, because it is the order the literature says is learnable.
- **Take (delete semantics)**: structure-respecting delete — deleting into a
  form should never leave it unbalanced; lattice's `clear`-then-`expand`
  invariant (W3.4 #3) is the same guarantee on the tree side.

### 5.3 ast-grep — preview, patterns, and scriptability

Structural search/rewrite with meta-variables (`$X`, `$$$ARGS`), an
**interactive diff before applying**, YAML rules with fixes, `--update-all`
for batch.

- **Take (preview)**: weave applies structural edits directly (the edit is
  explicit, one undo entry); lever previews before apply. The competitors
  show that *preview-by-default* is what users trust for anything beyond a
  single-leaf edit. Adoption is scoped: preview the multi-site consequences
  of wrap/insertMember/rename in weave when they touch more than one site;
  single-leaf edits stay direct.
- **Take (scriptability, deferred)**: pattern-based rewrite as a future
  surface (a `.eyg` pattern language over the IR). Not in this phase — it is
  a new product surface, not a usability fix; recorded so it is not
  re-derived. Trigger: an operator request for batch structural migration.

### 5.4 Zed / Helix / neovim — selection as a fluid gesture

Tree-sitter incremental selection ("select a larger/smaller syntax node":
`[x`/`]x` in Zed; node-wise motions in Helix) plus text objects
(around/inside a function, class, argument). Selection is a *motion*, not a
command: the cursor goes from leaf to root without opening a menu.

- Already ours in shape: `selectNode`/`selectParent`/`selectChild`
  (`ctrl+alt+s/up/down`). The operator's 2026-12-17 flow used the palette
  twice instead — because the keybindings were silently dead under skew (#3)
  and because nothing in the UI says the keys exist.
- **Take B7 (discoverability)**: after the binary fix, verify the HUD strip
  and keybindings fire; add the key list to the HUD or the status bar so the
  fluid path is visible. The competitors' lesson is that structural editing
  dies if selection requires a menu trip — the menu is for discovery, the
  keys are for work.

### 5.5 Barista and the goal-directed line — mimic conventional editing

Barista (Ko et al. 2006) exists to build goal-directed editors (editlets —
the direct ancestor of lattice's fill-from-shapes); its stated usability
finding is that structured editors succeed only when the interaction
"mimics that of conventional text editors".

- Validates the trio's architecture: weave stays in the host (conventional
  editing, structural commands on top); lattice's text notation is the
  blanket fallback (the conventional view is always one click away); lever
  leads with values (the conventional "what does this produce" view).
- **Take (the rule)**: any new UI that hides the conventional view behind a
  mode switch fails review. This is the general form of finding #3/#6.

## 6. Improvement backlog

Sequenced; P0 before the next UAT pass, P1 targeted by it, P2 trigger-gated
(per the plan's own macro rule: "add them as macros only after users
complain").

| id | editor | item | triage source | effort |
|---|---|---|---|---|
| B1 | all | **Version/compat check**: `initialize_result` already returns capabilities — add the server version; the extension gates every command on a required-method set and reports "server too old — rebuild eyg" instead of "method not found"; `bin/install` verifies the installed binary answers `eyg/nodeMode` | F-002/F-003 class | small |
| B2 | weave | **`activate()` smoke test** with a mock `vscode`: activate() against stubs, assert every listener/command registers and the window-vs-workspace API split holds | F-001 class | small |
| B3 | all | **Clean-install script**: build → install → verify methods → headless pre-pass, one command, so §4.2 is executable not prose | F-002/F-007 class | small |
| B4 | lattice | **Wire `wrap`/`insertMember`/`clear` into the app UI** (Msg surface + view); the channel ops exist and are tested (LR4) — this is wiring, not new surgery | F-005 | medium |
| B5 | lattice | **Notation demo programs**: add a record-list program and a case-tree program to the embedded corpus (or annotate the buttons on non-applicable documents) so table/diagram visibly do something | F-004 | small |
| B6 | lever | **Render the degrade reason on the canvas**: `handle.gleam` computes the reason for Frozen regions — verify it renders; if it does not, render it ("read-only because …") | F-006 | small |
| B7 | weave | **HUD/keybinding discoverability**: after the binary fix, verify the strip + keys fire; surface the key list where the user will see it | F-003 residue | small |
| B8 | weave | **`unwrap`/`remove` command** (IntelliJ parity): remove the enclosing node, keep children | §5.1 | medium |
| B9 | lattice | **Rename-all-uses** (multi-cursor binder rename) instead of the two-step refuse-then-rename-each-use | §5.2, F-007 | medium |
| B10 | weave | **Structural copy/paste** with scope/capture checking (the M3 exclusions' own sequencing: build once, then both moveUp/moveDown-class commands and paste) | weave.md exclusions | large |
| B11 | lever | **Tracer-to-builtins** (O4 option A) so builtin-heavy programs are editable | F-006, standing decision | large — **operator decision required** (escalate, do not guess) |

## 7. What this plan does NOT change

- The depth contract's milestone structure (M0–M3 per editor) — this phase
  runs *over* the shipped milestones, not inside them.
- The escalation rules: B11 and any new effect/policy/dependency still go to
  the operator first (AGENTS.md).
- Local-commits-only: every fix in this phase lands as a local commit on
  `feat/structured-editors`; push/publish/merge remain the operator's acts.
- The pure-core/host-shell architecture (D4): UAT fixes live in hosts,
  adapters and UI wiring, never by putting I/O into the cores.