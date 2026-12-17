# lattice — milestone plan

Level 2 of 3. Parent: `PLAN.md` §6.4. Work items map to goal tasks
`lattice-plan` (this document), `lattice-m0`, `lattice-m1`, `lattice-m2`.

## Scope

The third app: a keyboard-first, cell-based projectional editor in the MPS
tradition (source §3). The IR (`.eyg.json`) is the only truth; the notation
for each node is a *choice*, not a fixed rendering. Host: web (Gleam/Lustre
app, like lever) — the pure core stays host-agnostic so a TUI can be a second
consumer later (source principle 6); no TUI in this scope.

- **M0** (task `lattice-m0`, **KILL GATE**): cell framework + editors for the
  3 core IR nodes (`lambda`/`apply`/`let`), IR-only storage. Learn-or-kill:
  *is a cell tree expressible without per-node imperative code?* If the three
  core editors cannot be written as pure IR→cell-tree functions, **stop and
  report** (same rule as the other kill gates).
- **M1** (task `lattice-m1`): `Editable` sugar editors + zipper navigation
  with property tests. Learn-or-kill: *do all navigation invariants hold
  (up/down inverse, no dead ends)?*
- **M2** (task `lattice-m2`, added at plan-revision, PLAN.md D5): notation
  registry + 3 notations (text, table, diagram) + layout sidecar.
  Learn-or-kill: *does a notation switch preserve selection and undo
  correctly?*

Out of scope (PLAN.md D5, source §lattice milestones): M3 structural diff,
M4 three-way merge + TUI, workspace scale (module graph, imports,
cross-module navigation — source's "most expensive" hard problem; recorded as
the known gap, not built here).

## Layout decision (L1, recorded 2026-12-15)

`packages/lattice`, following the lever precedent: new package, web target,
one Lustre app over a pure core.

- **Dependencies are a subset of what the tree already uses**: `gleam_stdlib`,
  `eyg_ir`, `eyg_parser`, `morph`, `lustre`, `gleam_json`. No new external
  dependency → no escalation needed (PLAN.md §7). `gleeunit` as a
  dev-dependency is the repo-wide convention (verified 2026-12-15: present in
  gleam_ir, gleam_parser, gleam_analysis, morph, lever, website); open
  decision O1 covers only *using* it for a perf smoke harness, not its
  presence.
- **`morph` facts, verified against the tree 2026-12-15**
  (`packages/morph/src/morph/`): `editable.from_annotated` /
  `editable.to_annotated` are a bidirectional pair over
  `ir.Node(m) <-> Editable`; `Editable` = `Pattern` (Bind/Destructure) +
  `Expression` (Variable, Block, Call, Function, List, Record, Select, Case,
  …) + `Assignments`; `projection.gleam` carries `Projection`/`Focus`;
  `buffer.gleam` carries `Buffer`/`History` (projection + undo + analysis).
  `editable.from_annotated` **panics on bare `Cons`/`Extend`/`Overwrite`**
  (reachable IR states) — M0 must keep to IR states the corpus actually
  produces, and record any panic hit as a finding, not work around it
  silently.
- The source's "vendor morph" note is moot: morph is already in this tree
  (`packages/morph`, 34+ tests incl. navigation property tests from trunk).

## M0 work items (task `lattice-m0`, kill gate)

- **L0.1 — morph/IR coverage probe (pure, before any app code). DONE
  2026-12-15 (da76b246); see the coverage note below.** Run
  `editable.from_annotated` over the benchmark corpus IR; record which
  programs parse to `Editable` cleanly and which hit the bare-Cons/Extend/
  Overwrite panic paths. Output: a coverage note in the status board. This
  decides which corpus programs the M0 editors may be demonstrated on.
- **L0.2 — cell model + 3 core editors (pure). DONE 2026-12-15; see the
  note below.** `Cell = Constant(text) |
  Property(lens) | Collection(child editors) | Child(editor)` plus
  `editor(ir.Node) -> Cell tree` for `lambda`, `apply`, `let`. Every editor
  is a pure function; no imperative per-node code (the M0 signal). Simple
  leaf variants (variables, integers, strings) get one shared grammar-cell
  editor; anything that would need hand-written code per node is a kill-signal
  datum, recorded.
- **L0.3 — IR-only storage. DONE 2026-12-15; see the note below.** Open
  `.eyg.json` via `eyg_ir` decode, render
  the cell tree, apply edits through one `update` function, re-render. No
  sidecar, no layout file: the document is the IR alone.
- **L0.4 — Lustre app shell + signal recording. DONE 2026-12-15; the kill
  gate is judged LEARN in the Review below.** Minimal app over L0.3
  (open, navigate the 3 core nodes, edit a value, see it re-render);
  demonstrate on the L0.1-covered corpus programs; record the learn-or-kill
  verdict in the Review below. Gate: `bin/agent/gate.sh lattice` PASS.

## M1 work items (task `lattice-m1`)

- **L1.1 — `Editable` sugar editors.** Cells over `morph.Editable` variants
  (Function/Block/Call/Record/List/Case), reusing `to_annotated` for
  edit→IR. The ~15-editor bound from the source pitfalls checklist applies.
- **L1.2 — zipper navigation with property tests.** Navigation over the
  projection (screen order), never the IR (source principle 3). Invariants
  from the trunk navigation spec (`navigation-spec.md`): up-then-down =
  identity, no dead ends, no unreachable nodes. Property tests, not examples.
  **O2 trigger:** if navigation needs morph walk-closure extensions, O2's
  deferral fires — escalate to the operator before building it.
- **L1.3 — buffer integration.** `morph.Buffer` for undo; the analysis rule
  "navigation preserves analysis; only edits invalidate it" (source
  principle 4) enforced and tested; analysis = `gleam_analysis` over the IR.
- **L1.4 — signal + demo.** Run the navigation property suite; record the
  verdict; demo on corpus programs from L0.1's covered set.

## L1.1 design decision (recorded 2026-12-15, before L1.1 work starts)

**How M0's IR-level cell editors coexist with M1's `Editable`-level sugar
editors.** The decision, with the reasoning that binds it:

1. **The document stays the IR** (`ir.Node(Nil)`, L0.3). Nothing about storage
   changes. `morph.Editable` is never the document; it is a *projection*
   computed from the IR by `editable.from_annotated`. This is principle 1 (one
   tree, many projections, zero exceptions) applied to M1: the IR is the tree,
   the Editable tree is one projection of it, M0's cell tree is another.
2. **The sugar editors are structural editors over that projection.** One
   editor per sugared `Editable` variant the plan names — `Function`/`Block`/
   `Call`/`Record`/`List`/`Case` (six) — each producing the SAME `Cell`/`Lens`
   vocabulary `cell.gleam` already defines, so the view and the message surface
   do not fork. They present the gathered forms the IR does not (a curried
   apply as `f(a, b)`, a let chain as a flat block, a record as rows).
3. **An edit commits through `to_annotated`, then through M0's surgery.** The
   edited `Editable` subtree is converted back to IR with
   `editable.to_annotated`, and the resulting subtree replaces the construct's
   IR subtree with `document.replace_at` — the same primitive M0's lens edits
   use. There is therefore still ONE surgery primitive; the only difference is
   how the replacement node is produced (a parsed leaf for an M0 lens, a
   rebuilt `Editable` for a sugar edit). This is the plan's "reusing
   `to_annotated` for edit->IR".
4. **M0's IR-level editors remain.** They are the structural/text rendering and
   the fallback for what the sugar layer does not cover (leaves, and core
   lambda/apply/let in non-gathered form). The two layers are not competing
   editing surfaces: the sugar layer is the gathering-aware presentation of the
   same document, and a node the sugar layer has no editor for falls back to
   `cell.editor`.
5. **Recorded limitation, not a workaround.** `to_annotated` renames a
   destructured base to `$` (L0.1 finding F1; fixing morph is a trunk decision).
   Sugar editors therefore render destructuring but do NOT edit destructured
   binder names at M1 depth — the same boundary M0 already drew for binder
   names. This is stated up front so it is a recorded limit, not a surprise.
6. **The ~15-editor bound is the acceptance rule and it is met by construction:**
   3 M0 core editors + 1 shared grammar-cell editor + 6 sugar editors = 10.
   Hitting 15 would be a signal to stop adding, not to redesign (the plan's
   wording). The six-variant set is the whole sugar scope for M1.

**Navigation (L1.2) rides the same projection.** Navigation runs over the
`Editable` tree via morph's `navigation`/`projection` modules (screen order is
the navigation truth, principle 3 — never over the IR). It shares the
`from_annotated` substrate with the sugar editors, so L1.1 and L1.2 are one
projection layer with two consumers, not two layers.

**O2 trigger, stated before building.** O2 (morph walk-closure) fires only if
lattice's zipper navigation needs the screen-order leaf walk turned into a true
fixed point (F3's back-edge). Individual navigation commands (`next`,
`previous`, `move_up`, `move_down`) are already total or `Result`-returning in
trunk morph, and the editor drives those commands, not the leaf-walk
enumeration — so the expectation is that O2 does NOT fire. That is a hypothesis
tested by L1.2's property suite, not an assumption: if a navigation invariant
lattice needs cannot be met without changing morph, STOP and escalate (O2
fires) before building it.

## M2 work items (task `lattice-m2`)

- **L2.1 — notation registry.** `Notation = { id, appliesTo, cellTree,
  defaultFor }`; notation is data, not code paths (source principle 2).
  Lookup by node path with a deterministic default.
- **L2.2 — 3 notations.** text (source-like sugar), table (records/lists as
  rows), diagram (case trees). **Notation determinism** (source hard problem
  1): every notation choice is persisted or deterministically derived, and
  the canonical-inverse rule for `extend` chains (which record literal gets
  printed?) is written down as a decision with rationale before L2.2 starts.
- **L2.3 — layout sidecar.** `.eyg.layout.json`: notations, collapse state.
  Disposable but versioned; **must not become load-bearing** — a program
  opens with its defaults when the sidecar is absent (source pitfall).
- **L2.4 — signal + demo.** Property test: switching notation preserves
  selection (same IR path) and undo (buffer unchanged by the switch); demo
  one program shown in all 3 notations on the corpus.

## Canonical-inverse rule for extend chains (recorded 2026-12-15, before L2.2 starts)

The plan's L2.2 precondition: "the canonical-inverse rule for `extend` chains
(which record literal gets printed?) is written down as a decision with
rationale before L2.2 starts." The rule, grounded in the tree
(`packages/morph/src/morph/editable.gleam`, verified 2026-12-15):

**A record displayed as `{f0: v0, f1: v1, ..., fn: vn}` - rows in
`Record.fields` order - corresponds to exactly ONE IR chain: the shape
`to_annotated` builds (`editable.gleam` Record case, a `fold_right` over the
fields): the FIRST field outermost, each layer
`Apply(Apply(Extend(fk), vk), acc)`, the innermost layer applied to the base
(`ir.Empty` when `rest = None`, `ir.Overwrite(base)` when `rest = Some`).**
`gather_extends` is the exact inverse on the IR side: it peels outside-in
(first layer = `Extend(f0)`), prepends, and reverses - so `Record.fields`
comes back in source order. The two functions are a verified pair (the
stability test pins `from (to from t) == from t` over the corpus).

Rationale:
1. `to_annotated` is the trunk's canonical builder. Pinning the display to
   its output shape keeps the display invertible to exactly the IR morph
   produces for the same `Record` - a display round trip can never silently
   restructure the document.
2. The display's row order is `Record.fields` order = source order on parsed
   programs - NEVER the chain's peel order (which is reversed).
3. Duplicate field names: both layers are kept, no de-duplication (de-duping
   would be a semantic change, not a notation one).
4. `rest = Some` (spread/overwrite base): a recorded boundary. The M1 sugar
   layer falls back on spread bases (sugar.gleam's recorded boundary); the
   notation renderers must do the same. The rule covers `rest = None` in
   full and names the `Some` case as a fallback boundary.

Consequences for L2.2: the text and table notations render rows in
`Record.fields` order; a future structural edit that rebuilds a record from
displayed rows must emit exactly this chain - or go through `to_annotated`,
which emits it by construction. The same fold_right shape (first element
outermost, display order = items order) applies to Cons (list) and Case
(match) chains; the rule is recorded for extend chains as the plan asks, and
the list/case renderers follow the same principle.

## Review-response work items (critic review 2026-12-16 — planned, operator review pending, O6)

Source: `.ai-work/structured-editors/weave-lattice-critic-review-1.md` (critic
agent, 2026-12-16; operator instruction: "Update the plans for lever and lattice
to address the review by the critic agent"). The critic read the branch, both
packages and the commit trail. **Every code claim below was re-verified against
this tree on 2026-12-16 before being written into the plan**; the verification
notes and two corrections to the critic's text are recorded at the end of this
section. This is a plan, not a scope change in force: **no work item below starts
before the operator reviews it** (PLAN.md §4; O6).

The critic's headline — "the two things that produce your 'can only edit leaves'
symptom" — is the same gap the operator's question found from the other side
("I don't understand how I can use that to build a new EYG expression or
module"). The items below are the concrete path to closing it: `Edit.Replace` at
a path, `Vacant` as a target, a seed document, four commands on top.

### Triage (each critic item -> disposition)

| # | critic item | disposition | lands in |
|---|---|---|---|
| P0.1 | the lens type has no structural case; every edit is leaf->leaf | **ACCEPT** — `Kind {IntKind, StrKind, VarKind}` (cell.gleam:64-67, verified) is the whole edit vocabulary; `document.update` only ever `parse_leaf`es and replaces one node | LR1 |
| P0.2 | `Vacant` is `Constant("vacant")` — a hole is inert; renders identically to `Variable("vacant")` | **ACCEPT** — cell.gleam:152 vs :144 (verified); `to_text` injectivity broken | LR2 |
| P0.3 | no seed: no "new document", no root-`Vacant` constructor | **ACCEPT** — app.gleam:34-38 `init` picks the first corpus program; model.gleam:63 `empty()` is an empty model, not an empty program (verified) | LR3 |
| P1.4 | the app does not use `buffer.gleam`/`navigate.gleam` — two state machines, the tested one unused | **ACCEPT** — app.gleam imports verified (no buffer, no navigate); buffer.gleam:116-155 carries undo+redo+check+error_count+move/next/previous; the Model carries an app-local `undo: List(ir.Node)` with no redo | LR5 |
| P1.5 | no `encode` — no save, no round-trip property | **ACCEPT** — document.gleam has open/update/replace_at only; grep for encode: 0 hits (verified) | LR6 |
| P1.6 | labels are `Constant` — nothing can be renamed | **ACCEPT** — cell.gleam:92-98 (lambda binder), :128-132 (let binder), :156-160 (Extend/Select/Overwrite/Tag/Case), all verified | LR7 |
| P1.7 | the navigation carve-out is 7/32 programs (22%) | **ACCEPT — and the F5 trigger fires.** lattice.md L1.2 recorded exactly this: all 7 destructuring programs fail I3, 5 also fail I1; root cause `gather_assignments`/`gather_destructure` (editable.gleam:259). F5 was ruled B-for-now with trigger "the first editor that needs destructuring navigation" — LR5 (the app on `navigate`) and any sibling reorder IS that editor | LR9 |
| P1.8 | the F1 workaround is a latent hazard (sugar.commit + the `$` rewrite) | **ACCEPT — decision needed now** | LR8 |
| P2.9 | the text notation is not checked against the parser | **ACCEPT** — `to_text` emits `<binary>`/`<reference>`/`cons`/`{}`/`case` (cell.gleam:151-164, verified); `parse(to_text(program)) == program` fails today, and the failure list IS the fix list | LR10 |
| P2.13 | no task suite or timings | **SPLIT** — the measurement harness (timings, the 16 ms render budget, navigation-never-clears-analysis as an executed property): accepted as optional. The ten-task benchmark/user studies: stays out of scope — PLAN.md §6.1 put the source's evaluation protocol out at prototype depth; an operator ruling would change that | LR11 |

Critic items P2.10-12 are lever items: they land in `lever.md`'s review-response
section (LR-L1..L3), with one correction recorded there (the field-sort claim
overstates the bug; the code-pane symptom is stale, not empty).

### LR1 — `Edit.Replace(path, node)`: the structural edit channel

The critic's shape, adopted: `Edit { SetLeaf(lens) | Replace(path, with: ir.Node(Nil)) }`,
and `document.update` routed through it. The primitive already exists and is
public: `document.replace_at` (document.gleam:89, verified) is generic over any
`ir.Node`, and `descend` (:100-136, verified) covers all three child-bearing
constructors. The fix is additive, not architectural. The commands then collapse
to `Replace` at a path: `clear` = `Replace(path, Vacant)`; `fill(kind)` on a
`Vacant` = `Replace(path, shape(kind))` with `Vacant` children; `wrap(lambda)` =
`Replace(path, Lambda("x", old))`; `insertMember` = `Replace(path, Extend("new", old))`
etc. These are the same semantics lever's patch channel already ships
(`patch.edit(node, target.path, replacement)`, app.gleam:148) — one vocabulary,
different host bindings (commands.md records the shared set).
Gate: every existing leaf edit is expressible as a `Replace` (a `SetLeaf` ==
`Replace` property); the no-op-edit identity (L0.3) still holds; per-command
tests.

### LR2 — `Vacant` becomes a target

`Vacant` gets its own cell role (not `Constant("vacant")`, cell.gleam:152) and
renders as `?`. Plus the injectivity property on `to_text`: no two distinct IR
nodes render alike — today `ir.Vacant` -> `Constant("vacant")` and
`ir.Variable("vacant")` -> `Property(current: "vacant")` render the same
characters (verified). One note the critic did not have: the interpreter already
treats evaluating a `Vacant` as a failure (`break.Reason.Vacant`) — a hole is a
runtime stop, not a value; the editor must not pretend otherwise (the fill action
is what completes it).
Gate: the injectivity property over the corpus; a `Vacant` cell is selectable and
reports what would fill it.

### LR3 — the seed: `document.new()`

A root-`Vacant` document + an app entry point. The critic's words, kept: "five
lines, and it is the difference between 'I can edit leaves' and 'I can write a
program'." This is the operator's question answered in code: a lattice document
that did not come from the corpus. The L0.3 storage rule is unchanged (IR-only;
no text round-trip is introduced here — that is LR6/LR10).
Gate: a new document opens, renders, its root `Vacant` is fillable (LR2+LR4),
and the result re-renders from IR.

### LR4 — four commands on top: `fill`, `clear`, `wrap`, `insertMember`

Each roughly `Replace(path, shape(...))`. `fill` is lattice's name for filling a
`Vacant` with a constructed shape — the act weave M3 gets from the type shadow's
prefill; `clear`/`wrap`/`insertMember` carry the same semantics as the weave M3
planned commands (commands.md records the shared vocabulary; `insertMember`
dispatches on chain kind — cons/extend/case/apply spine).
Gate: corpus property — every command's result re-renders through the cell tree
and the no-op-edit identity holds; refusals say exactly why (principle 5).

### LR5 — one state machine: `Buffer` (+ `navigate`) in the Model

The Model gains a `Buffer` field; undo/redo/analysis/`error_count`/position come
from the tested modules (buffer.gleam:77-155, verified) instead of the app-local
`undo: List(ir.Node)`. `navigate`'s `Projection` is the navigation truth; the app
edits by path today. This removes the duplication the critic found: the tested
module (40 M1 tests) was never wired into the shipped app, so the M2 "lens sets
equal across views" result was a pure-function result while the demo ran a second
code path. After LR5 the property suite describes the product.
**Dependency note:** `navigate`'s I1/I3 fail on the 7 destructuring programs
(LR9). App-driven navigation on top of them is wrong on 22% of the corpus until
LR9 lands — sequence LR9 before (or with) LR5, or ship LR5 with the F5
carve-out + pin and the 7 programs excluded from app-driven navigation.
Recommendation: LR9 first (it is the F5 trigger firing), then LR5.
Gate: the navigate property suite re-run against app-driven state; analysis
preserved across navigation and cleared by edits (morph's buffer rule — verified:
buffer.gleam `edit`/`undo`/`redo` vs `move`/`next`/`previous`); `error_count`
displayed.

### LR6 — `document.encode` + the round-trip property

One function mirroring `open`; `open(encode(x)) == x` over the corpus. Until it
exists, `replace_at`'s correctness is checked only by re-rendering cells, not
against the format other tools read. It also unblocks write-back to `.eyg.json`,
layout persistence, and diff (later).
Gate: the property over all 32 programs.

### LR7 — `LabelKind`: renaming binders, fields, case labels

`Kind` gains a fourth case; label cells become editable (a `Replace` on the
label node). The critic's warning is right: a binder rename is a **dependency**
edition — renaming `x` must update its uses or the program breaks. With
`Buffer.check` (morph analysis) available from LR5, a rename with free
occurrences can be flagged rather than silently applied. Record-field and
case-label renames are local (the label IS the field/arm name in the
`Extend`/`Case` node).
Gate: renaming a record field updates the tree and the table notation row;
renaming a binder with free occurrences reports instead of breaking.

### LR8 — the F1 hazard: decide the authoring channel now (decision; ratify at review)

`sugar.commit` (`to_annotated` + `replace_at`) is pinned NOT for destructuring
constructs (F1: the `$` rewrite). That is safe today because every edit is a leaf
edit that bypasses sugar. The moment `wrap`/`insert`/`clear` commit through sugar
for `Let` chains (blocks), the `$` rewrite lands. Options: **(a)** `replace_at`
is the ONLY authoring channel for structural edits; `sugar.commit` stays pinned.
**(b)** fix F1 first, then sugar may author. Recommendation: **(a)** — LR1's
`Replace` channel is exactly this, and it does not block on a morph change. The
decision is recorded here; ratify or overturn at the O6 review.

### LR9 — fix the destructuring navigation gap upstream (morph)

7/32 programs (22%) fail I1/I3 via the `AssignField` <-> `AssignPattern`
granularity conflation: `gather_assignments` runs every let through
`gather_destructure` (editable.gleam:259), fusing field-access-let chains, and
the reverse lacks `AssignField(empty-pre) -> AssignPattern` (lattice.md L1.2
records all of this with the probe numbers — 400 failing positions on
large/02_record, and the disproof of the earlier "destructuring-first" diagnosis).
This is **F5's recorded trigger firing**: the long-term path A was "fix morph,
then delete both the carve-out and the pin". Morph is a trunk package — the
change needs operator ratification (it changes morph behaviour for every
consumer: website, TUI, lattice).
Gate: morph's navigation property suite passes I1/I3 on all 32 programs;
lattice's F5 carve-out and the `destructuring_programs_drift_test` pin are
DELETED (the pin flips to a pass); `gate.sh morph` PASS on every target; lattice
suite re-run.

### LR10 — make the text notation checkable: `parse(to_text(program)) == program`

The M2 property compares cell trees to cell trees; the canonical-inverse rule is
stronger, and it fails today on `vacant`/`{}`/`cons`/`<binary>`/`<reference>`
(cell.gleam:151-164, verified) — exactly the list LR2 fixes and the notation
registry must settle (the row-order choice for `table`). One property, three
payoffs: it validates `to_text`, the registry, and the table row order.
Gate: the property over all 32 programs; the failure list is fixed to empty, or
each remaining case is recorded with a reason (a `Constant` that is genuinely
not parseable text gets a parseable rendering, or the property names the
exception).

### LR11 — measurement harness (optional; the half of P2.13 that is not user studies)

`sweep.cjs` prints id/status/widget/result — a demonstration, not an experiment.
The harness that needs no users: per-program timings (render, edit, notation
switch), the 16 ms render-budget check, and navigation-never-clears-analysis as
an executed property. The ten-task benchmark with users stays out of scope
(PLAN.md §6.1; the source's evaluation protocol) until the operator rules.
Gate (if accepted): timings recorded per AGENTS.md "measure before you quote a
cost"; the budget asserted in a test, like weave's W1.3 regression ceiling.

### Verification notes and corrections (code beats the review)

Every code claim above was re-checked against the tree on 2026-12-16 before
being written in. Two corrections to the critic's text, recorded so the plan does
not inherit them:

1. **The critic's lever field-sort item (P2.10) overstates the bug.** Lever's
   provenance maps record fields BY LABEL, not by chain position:
   `handle.gleam` `build_fields` sorts for rendering and then looks each field's
   origin up by name (`list.key_find(origins, label)`), and provenance's
   `extend_origin` replaces a label's entry on a duplicate-label extend (matching
   the value semantics — the later extend wins) while `select_origin` looks up by
   label (verified). A drag on a rendered field patches the origin of that NAME —
   the correct field for unique-label records and for duplicate-label overwrites.
   The "first lens will patch the wrong field" claim does not hold for the shipped
   M1 design; the L2.3 measurement (0 multi-edit ambiguity) stands. The DESIGN
   NOTE stands: chain-order information is lost in the rendered Form, and any
   future command needing chain POSITIONS must render in chain order or record the
   permutation. Recorded in lever.md LR-L1.
2. **The critic's lever code-pane item (P2.12) — the symptom is stale, not empty.**
   `view.gleam` `code_view` renders `model.source`, which is set at load and never
   updated after a patch (model.gleam:27-28 records the rule: "Edits patch this
   tree, never the source text"). After an edit the pane silently shows the
   PRE-edit program — worse than showing nothing, because it looks right. The
   IR->widget rendering primitive exists (`editable.from_annotated` takes an IR
   node), but `code_elements` takes source text. Recorded in lever.md LR-L3 with
   this correction.

Also recorded: the interpreter's failure reasons are rich (`break.Reason`:
`UndefinedVariable`, `NoMatch`, `UnhandledEffect(label)`, `MissingField(label,
record)`, `Vacant`, ...) — lever's "evaluation failed" throws them away
(run.gleam:48, `Error(_) ->`); lever.md LR-L2 names the fix.

### Order (the critic's smallest-next-patch, mapped to LR ids)

The critic's six-step patch, in its order: LR6 (encode) -> LR2 (Vacant target) ->
LR1 (Replace channel) -> LR4 (four commands) -> LR5 (Buffer in Model) -> LR3
(seed). The plan keeps that order with one amendment: LR9 (the morph navigation
fix) before LR5's app-driven navigation, per the dependency note above — or LR5
ships with the carve-out and the 7 programs excluded. LR7/LR8/LR10/LR11 follow.
**No item starts before the O6 review.**

### Review-response gates (all items)

`bin/agent/gate.sh` PASS for every touched package on every target it supports
(LR9 touches morph — a trunk package — so the gate runs on morph too, and the
change needs operator ratification); `bin/agent/audit.sh` exit 0; every new
property recorded like the L1.2 navigation suite; Review entry + status board
updated. `eyg_packages/` untouched.

## Pitfalls checklist (source §lattice) — honoured, checked at close

- [ ] Don't rebuild MPS: ~15 editors, not 300 — scope ruthlessly (L1.1).
- [ ] Notation change is explicit and undoable, never implicit (L2.4 test).
- [ ] Workspace resolution is not editing — two subsystems; workspace work
      stays out of scope entirely (no conflation by omission).
- [ ] No private diff format — moot while M3 is out of scope; revisit when
      structural diff is proposed.
- [ ] Sidecar never load-bearing (L2.3).
- [ ] Not keyboard-only: icons/menus alongside keys, both through one
      `update` (L0.4, principle 6).

## Principles (source §lattice, carried verbatim as acceptance criteria)

1. One tree, many projections, zero exceptions.
2. Notation is data, not code paths.
3. Screen order is the navigation truth; tree order is the semantics.
4. Navigation preserves analysis; only edits invalidate it.
5. Every version is expressible as a set of edits over a shared-with-holes
   base. (M3/M4 concern; recorded so M0-M2 do not paint into a corner.)
6. No action is mouse-only or key-only; both paths go through one `update`.

## Order

L0.1 → L0.2 → L0.3 → L0.4 (kill gate) → Review → L1.1-L1.4 → Review →
L2.1-L2.4 → Review. No work item starts before this plan is reviewed and the
previous milestone's Review entry exists (PLAN.md §4). lattice starts only
after weave-m2 per PLAN.md §5.

## L0.1 coverage note (2026-12-15)

**All 32 benchmark corpus programs are representable by
`morph.editable.from_annotated`** - no bare `Cons`/`Extend`/`Overwrite` in
dispatch position anywhere in the corpus IR. The M0 demo surface is the whole
corpus (for the representability question; the 3 core editors' own demo
surface is decided by L0.2's kill signal).

Method: `packages/lattice/src/lattice/coverage.gleam` simulates
`from_annotated`'s dispatch (arm order and patterns copied from the real
arms, with the simplifications argued in the module comment); the snapshot
(`test/lattice/corpus_ir_snapshot.gleam`, generated by
`generate/corpus_ir_snapshot.sh` from `eyg parse`) is decoded and classified;
`coverage_test.gleam` then runs the REAL `from_annotated` on every
representable program, so a misclassification crashes the suite. Evidence:
`coverage: 32 representable, 0 bare`; 6 tests, no failures.

Two findings, recorded not worked around:

- **F1 - the destructuring round trip renames the base to `$`.**
  `to_annotated`'s `pattern_to_annotated` (editable.gleam:273) hardcodes
  `ir.Variable("$")` as the destructuring base and returns `#("$", exp)`, so
  `let person = {...}; let name = person.name` round-trips with `person`
  renamed to `$` - the byte identity fails for the destructuring programs
  (small/04_record first hit; medium/03_record_pipeline and small/
  10_destructure have the same shape). The representation is nonetheless
  STABLE: `from_annotated (to_annotated (from_annotated t)) ==
  from_annotated t` holds over all 32 programs (a test). M1's edit->IR path
  relies on stability; byte identity is morph's recorded boundary. Fixing
  morph (store the base in `Destructure`) is a trunk decision, flagged not
  taken.
- **F2 - a naive whole-tree walk over-classifies.** The first draft of the
  probe flagged 22 programs as bare: a walk that flags ANY bare trivium node
  counts the legitimate chain heads (`Extend("x")` of
  `Apply(Apply(Extend("x"), 3), base)`) - which the chain patterns consume
  and `from_annotated` never dispatches - and the degrading residues
  (`gather_extends`'s non-Empty residue becomes a `Variable`, its
  commented-out panic showing it was once meant to panic). The dispatch
  simulation is the accurate predicate; the round-trip/stability tests are
  its alarm. Recorded so the next probe does not redo the wrong walk.

## L0.2 note (2026-12-15)

Cell model + the 3 core editors are done and pure. New module
`packages/lattice/src/lattice/cell.gleam`:

- `Cell = Constant(text) | Property(lens) | Collection(children) | Child(child)`
  - the plan's four constructors, one role each.
- `Lens(path, kind, current)`: `path` is the chain of CHILD indices from the
  root in `ir.children` order (`Lambda`->[body], `Apply`->[func, argument],
  `Let`->[definition, body]) - the same convention as the trunk navigation
  spec and weave's selection algebra, so L0.3's update walks it back down with
  the same steps. `kind` is the literal shape (IntKind/StrKind/VarKind, capped
  at the M0 set); `current` is the value as text to prefill the editor.
- `editor(ir.Node) -> Cell` is the ONLY dispatch. The three core constructors
  (`lambda`, `apply`, `let`) get structural editors; every other node goes
  through the shared grammar-cell editor.
- The 3 core editors decompose structurally - one cell per child, no chain
  gathering. A right-nested let chain renders as a flat block for free; a
  curried apply renders as nested `f(a)(b)` calls (`!int_add(x)(3)`). Gathering
  a chain into `f(a, b)` / a flat block is a NOTATION decision for M2's text
  notation, not part of the M0 structural default - recorded, not deferred.
- Simple leaves (Variable/Integer/String) are editable Properties; the rest of
  the leaf set renders as Constants. ALL leaves go through the one grammar-cell
  editor.

**Kill-signal datum:** no node needed hand-written per-node code. The three
core editors are pure structural functions, and all 18 non-core constructors
are one line each of the shared grammar editor (3 editable, 15 Constant).
The M0 signal - *is a cell tree expressible without per-node imperative code?*
- is answered YES by construction; the verdict is recorded at L0.4.

Tests (`test/lattice/cell_test.gleam`, 12 pure tests): the three core editors'
projections; the grammar cell's editable leaves and kinds; child-index path
threading (`Let("x", Lambda("y", Apply(Variable("y"), Integer(7))),
Variable("x"))` puts its leaves at `[0,0,0]`, `[0,0,1]`, `[1]`); and two
corpus-wide checks - `editor` is total and non-empty on all 32 representable
programs, and every Property lens path resolves back to the IR (never runs off
the tree). Evidence: `18 passed, no failures` (6 coverage + 12 cell);`bin/agent/gate.sh lattice`
PASS (javascript target, `== lattice targets: javascript`, 18 lattice tests +
EYG suite, pass=2 fail=0 unverified=0 uncovered=0).

Boundaries recorded (not kill signals):
- Binder/definition NAMES are Constants at M0 depth. The child-index path only
  reaches children, so renaming a lambda's parameter or a let's binding is a
  field edit, deferred to M1's sugar editors (which work over morph
  `Editable`/`Pattern`, where the name is data).
- The `to_text` projection is the M0 structural notation; M2's text notation
  will be the source-like rendering, and gathering lives there.

Toolchain trap hit (new): `gleam format` split a leading `not` operator onto
its own line (`not\nstring.is_empty(...)`), and the parser then read `not` as
an unknown variable - a format-mangles-an-operator instance of the known
"format can mangle code" trap. Fix: spell negation with a `case`, never a
leading `not` at a line break. Recorded in lattice.md so the next editor
does not re-hit it.

## L0.3 note (2026-12-15)

IR-only storage is done and pure. New module
`packages/lattice/src/lattice/document.gleam`:

- The document IS the IR. No sidecar, no layout file. The cycle the plan
  asks for lives in two modules: `document.open` decodes a `.eyg.json`
  (the same `dag_json` path `coverage.decode` proved) to an `ir.Node(Nil)`;
  `cell.editor` renders it; `document.update` edits it; `cell.editor`
  re-renders.
- `update(node, lens, new_text)` is the ONE edit channel (source principle
  6). It parses `new_text` as the lens's literal kind, then replaces the
  node at the lens's child-index path. An integer must parse; a string is
  taken as written; a variable name may not be empty.
- `replace_at(node, path, replacement)` is the surgery primitive: it walks
  the child-index path down (the `ir.children` order `cell.gleam` builds)
  and rebuilds each ancestor, so an edit never touches anything the path
  does not name. Mirrors lever's `patch.replace_at` over child indices
  rather than typed steps.

Tests (`test/lattice/document_test.gleam`, 11 pure): open decodes; the
integer/variable/string edits land at their paths; a non-integer and an
empty variable name are refused with `InvalidValue`; an empty path replaces
the root; a sibling is untouched by an edit; a concrete 01_arith edit shows
`let x = 9`.

**The corpus property (the L0.3 evidence): a no-op edit is the identity.**
For every lens of every representable program, re-applying the lens's own
current text through `update` succeeds AND leaves the rendered projection
unchanged - and every lens path still resolves afterwards. If a path pointed
anywhere but its own node, the projection would move. This is the strongest
safe check of the path surgery without relying on structural IR equality
(`Reference`/`Cid` Eq is not assumed). Evidence: `29 passed, no failures`
(6 coverage + 12 cell + 11 document); `bin/agent/gate.sh lattice` PASS
(javascript, pass=2 fail=0 unverified=0 uncovered=0).

Boundaries recorded (not kill signals):
- String/variable edits take the text as written - no quote handling, no
  identifier validation beyond non-empty. Name hygiene is M1 sugar territory.
- `update` refuses a path that runs off the tree (`PathMismatch`) rather
  than guessing; for a lens `cell.editor` built from the same node this
  should be unreachable, guarded anyway.

## L0.4 note (2026-12-15)

The Lustre app shell is done and the kill gate is judged (Review below).

New modules:
- `src/lattice/model.gleam` - the app state: the selected program, the IR
  document (`node`), a failure, the leaf being edited, the undo stack.
- `src/lattice/app.gleam` - `init`, the ONE `update` function, `main`. Every
  message - mouse (click a leaf, pick a program) and key (type, submit,
  cancel) - goes through the single `update` (source principle 6). Edits are
  explicit, so they apply directly with one undo entry (lever's pitfall 5,
  inferred edits, does not arise here; recorded).
- `src/lattice/view.gleam` - the projection as a page: a program list, the
  cell tree rendered by ONE recursive `render_cell` function (Constant ->
  text, Property -> an editor button, Collection/Child -> recurse), and the
  editor panel. The view carries no per-node code either - the M0 signal
  holds in the view too.
- `src/lattice/corpus.gleam` - the curated 4-program demo corpus embedded for
  the app (generated from the verified snapshot entries: let chain, lambda +
  apply, let inside a lambda, two-arg lambda). The coverage probe still uses
  the full 32-program test snapshot; the two serve different purposes and
  the overlap is recorded, not a drift risk.
- `index.html` - the browser wiring, following lever's (imports
  `build/dev/javascript/lattice/lattice/app.mjs`).

The demonstration is headless (`test/lattice/app_test.gleam`, 7 tests):
`update` is pure, so the tests drive the app's REAL message path over the
corpus programs - that is the "demonstrate on corpus programs" evidence:
init selects and decodes the first program; every embedded program opens to
a non-empty projection; lambda, apply and let appear in their projections;
the full edit cycle on 01_arith (click leaf -> type -> apply -> re-render
shows `let x = 9` -> one undo entry -> undo restores exactly); the edit cycle
on 03_identity (a leaf under a lambda and an apply); an invalid edit is
refused with a reason, the document untouched, no undo entry; cancel closes
the editor without editing.

Evidence: `36 passed, no failures` (6 coverage + 12 cell + 11 document + 7
app); `bin/agent/gate.sh lattice` PASS (javascript, pass=2 fail=0
unverified=0 uncovered=0, 36 lattice + 158 EYG suite).

Recorded boundary: the app demo is headless (it drives `update`); the browser
shell compiles and is wired through index.html, but M0 does not run a
headless-browser harness (lever's M2 had one). A lattice browser demo is
deferred to a later milestone if the operator wants one - the pure core is
the M0 evidence.

## Review

- 2026-12-15, delegate (task `plan-revision`, goal expansion D5): created
  with M0-M2 scope. Layout decision (L1) verified against the tree the same
  day: morph present with bidirectional `from_annotated`/`to_annotated`,
  Projection/Focus and Buffer/History modules, gleeunit dev-dep universal in
  the repo; dependency subset introduces no new external dependency and no
  escalation. M3/M4 and workspace scale recorded out of scope with reasons.
  Reviewed by delegate before any lattice work item starts; kill-gate rule
  (M0 signal) stated up front, same form as weave M0.
- 2026-12-15, delegate (task `lattice-plan`, plan-before-work gate): the
  plan is reviewed and lattice may start (weave closed at 1df7c74b, so the
  PLAN.md §5 order holds). Re-verified the plan's claims against the tree
  today, after weave closed:
  - `editable.from_annotated` / `to_annotated` are the bidirectional pair
    (`packages/morph/src/morph/editable.gleam:92` / `:297`); the panic claim
    is exact - bare `Cons`/`Extend`/`Overwrite` panic at `editable.gleam`
    lines 105/113/120 (each prints its name first). L0.1's coverage probe
    therefore has a precise target: run every corpus IR through
    `from_annotated` and record which programs stay off those three paths.
  - `projection.gleam` (Projection/Focus) and `buffer.gleam` (Buffer/
    History) exist as the plan claims; morph's test dir carries the trunk
    property tests L1.2 extends rather than reinvents.
  - Dependency subset confirmed against `packages/lever/gleam.toml` and
    `packages/website/gleam.toml`: `eyg_ir`, `eyg_parser`, `morph`, `lustre`,
    `gleam_json`, `gleam_stdlib` are all already used in-tree. The new
    `packages/lattice/gleam.toml` adds no external dependency, so the PLAN.md
    §7 escalation ("new gleam.toml dependencies") is not triggered - the same
    reading the lever precedent was built on. Recorded here so the M0 gate
    does not re-litigate it.
  - Notation scope is limited as the task requires: exactly three notations
    (text, table, diagram) at L2.2; the canonical-inverse rule for extend
    chains is a recorded decision owed BEFORE L2.2 starts (not now - it needs
    the L2.1 registry shape in hand); the sidecar is disposable and may never
    become load-bearing (L2.3 + pitfall 5). Nothing beyond these three
    notations is in scope; a fourth is a scope change for the operator.
  - The ~15-editor bound (pitfall 1) is carried as L1.1's acceptance rule:
    the three M0 core editors plus the shared grammar-cell editor plus the
    L1.1 sugar set must fit the bound; hitting it is a signal to stop adding,
    not to redesign.
  Decisions of record from this review: (1) L0.1 runs BEFORE any app code -
  the coverage probe decides the demo surface, so the kill gate is judged on
  programs morph can actually represent; (2) any panic hit during L0.1 is a
  recorded finding, never a silent workaround (the plan's rule, reaffirmed);
  (3) the M0 kill signal stays "is a cell tree expressible without per-node
  imperative code?" - if the three core editors need hand-written per-node
  code, stop and report.
- 2026-12-15, delegate (task `lattice-m0`, M0 close-out): **kill gate
  judged - LEARN (YES).** The signal was *"is a cell tree expressible
  without per-node imperative code?"* It is, and the evidence is threefold:
  - L0.2: the three core editors (`lambda`/`apply`/`let`) are pure
    structural functions and all 18 non-core constructors go through ONE
    shared grammar-cell editor. No node needed hand-written per-node code.
    The corpus-wide totality test (`editor` total and non-empty on all 32
    representable programs; every Property lens path resolves) proves the
    dispatch is total.
  - L0.3: IR-only storage - the document is the IR alone, no sidecar. The
    one edit channel (`document.update`) and the path surgery are correct
    under the strongest safe property: a no-op edit is the identity over
    every lens of every representable program.
  - L0.4: the app shell drives the full cycle (open -> navigate -> edit ->
    re-render -> undo) headlessly over the corpus programs, with one
    `update` for mouse and key (principle 6); the view is one recursive
    function too.
  The kill gate does NOT fire - no stop-and-report condition arose at any
  work item. M0 is complete. Gates: `bin/agent/gate.sh lattice` PASS on
  every run (latest: 36 lattice + 158 EYG suite, pass=2 fail=0 unverified=0
  uncovered=0); `bin/agent/audit.sh` exit 0 (run at close). Principles 1-6
  and the pitfalls checklist are re-read and honoured at the M1/M2 close,
  not here (M0 touches the cell framework, not notation or workspace).
- 2026-12-15, delegate (task `lattice-m1`, L1.2 navigation property suite):
  **FINDING F5 - destructuring-first navigation breaks I1/I3 (pre-existing
  morph bug). KILL-GATE-RELEVANT; ESCALATED to the operator.** The L1.2
  property suite runs the trunk navigation invariants (I1 previous.next=id,
  I2 path round trip, I3 up/down inverse, I4 unique paths, I5 move_left/right
  no panic) over the whole 32-program corpus, on the Editable projection
  (screen order, principle 3). Results:
  - **I2, I4, I5 hold on every position of every program.** The walk closes
    on its own on all 32 (large tier 828-2003 leaves) once dedup is by path
    key, not the trunk's O(n^2) seen-list - the trunk's walk-closure flag
    (O2) is answered in the editor layer (`lattice/navigate.gleam` dedupes by
    `projection.path`); morph is NOT changed, so **O2 does NOT fire**.
  - **I1 and I3 fail on the 7 programs that carry a destructuring pattern**
    (measured by a collect-don't-panic probe run, 2026-12-15):
    small/04_record, small/10_destructure, medium/03_record_pipeline,
    large/02_record, realistic/01_team_report, realistic/02_log_analyzer,
    realistic/03_task_tracker. **All 7 fail I3** (up/down inverse at Assign
    focuses: 400 failing positions on large/02_record, 6 on
    medium/03_record_pipeline, 4 on small/10_destructure, 2 on each of the
    rest) via `AssignField` <-> `AssignPattern` granularity conflation. **5
    of the 7 also fail I1** (2 positions each - 04_record, large/02_record,
    realistic/01-03); small/10_destructure and medium/03_record_pipeline pass
    I1. An earlier same-day diagnosis ("every failing position is a
    destructuring-first statement") was DISPROVEN by the probe: failing
    positions include destructuring as a LATER statement (`pre` non-empty,
    `AssignField` with `post`) and `Exp` positions in the block tail.
    The 25 programs without a destructuring pattern pass I1 and I3.
  - **Pre-existing, not a decode artifact.** Reproduced through the trunk's
    OWN parser (`parser.all_from_string`, no dag_json). Morph baseline is
    34 passed, unchanged.
  - **Root cause.** `editable.gather_assignments` runs every let through
    `gather_destructure` (editable.gleam:259), which fuses a chain of
    field-access lets (`let p = {..}; let n = p.field`) into ONE
    `Destructure` assignment when the base variable is not used elsewhere
    (`is_free`); so `from_annotated` turns such lets into destructuring even
    when the source has none (this is where 04_record's destructure comes
    from). Navigation then breaks in two ways: the reverse direction has no
    `AssignField(empty-pre) -> AssignPattern` case (I1, first-assignment
    fallback descends into the tail instead of returning), and the
    `AssignField`/`AssignPattern` pair conflates statement granularity (I3,
    all 7 programs).
  - **Disposition.** The fix is a morph design change (add the
    `AssignField(empty-pre) -> AssignPattern` reverse, correct the
    first-assignment fallback, and resolve the AssignField/AssignPattern
    granularity pair). Per the plan, morph navigation fixes are "flagged for
    the operator" (the F2 precedent) and kill gates "stop and report rather
    than work around" (the weave M0 precedent). L1.2 is therefore NOT
    closed: the property suite carves out the destructuring programs from
    I1/I3 as a DOCUMENTED, PINNED exception - `destructuring_programs_drift_test`
    pins the affected set to the 7 ids above, so a corpus change or a morph
    behaviour change alters the suite's behaviour (if morph is fixed, delete
    the carve-out and the pin and let I1/I3 run everywhere). The operator
    decides whether to fix morph or proceed with the finding recorded.
    L1.1 (sugar editors) and L1.3 (buffer) do not depend on this and may
    proceed.
  - **Resolved 2026-12-16**: the operator ratified LR9 (goal mxpodepb-7reg7t)
    and path A was taken - morph fixed, carve-out and pin deleted. See the
    Review entry for the fix, the measurement that shaped it, and the evidence.

- 2026-12-15, delegate (task `lattice-m1`, L1.1 sugar editors): **six sugar
  editors over the Editable projection, on the M0 Cell/Lens vocabulary, no
  message-surface fork.** New `packages/lattice/src/lattice/sugar.gleam`:
  one editor per sugared `Editable` variant (Function/Block/Call/Record/List/
  Case). The document stays the IR; `editable.from_annotated` computes the
  projection; each editor walks the matching IR chain (the Extend/Cons/
  Apply/Let/Lambda/Case shapes `to_annotated` builds) in lockstep, so every
  editable leaf carries an ordinary `cell.Lens` with a child-index path into
  the IR. An edit therefore commits through `document.update` unchanged and
  through the ONE surgery primitive `document.replace_at` - design-decision
  point 3, honoured. `cell.editor_at` became public so the sugar layer falls
  back to M0 for everything it does not sugar (Select, leaves); the bound is
  3 core + 1 grammar-cell + 6 sugar = 10 editors, inside ~15.
  - **Refinement of the recorded decision (point 3).** The decision said an
    edit commits via `to_annotated` + `replace_at`. For a LEAF edit that is
    the wrong shape: `to_annotated` renames a destructured base to `$`
    (finding F1), so committing a destructuring construct would rewrite the
    document's binder. The sugar leaf lenses therefore address the IR leaf
    directly (the M0 lens path), and `sugar.commit` (to_annotated +
    replace_at) is kept as the CONSTRUCT-level channel for structural sugar
    edits. Leaf edits on a destructuring construct are safe (they touch one
    IR leaf); `commit` must not be used on one at M1 depth. This is recorded
    in the module header and pinned by `commit_destructuring_renames_base_test`.
  - **Boundaries (recorded, in the module header).** Binder/field/tag names
    are Constants (the M0 boundary). A Destructure block assignment maps its
    value to the base let's definition and consumes the fused chain (the walk
    mirrors `gather_destructure` on the IR - a field let selects the base
    variable - so no `non_empty_list` dependency enters this package). A
    Function with a Destructure parameter, a Record with a spread base and a
    List with a spread tail fall back to M0.
  - **Evidence.** 13 new pure tests (`sugar_test.gleam`): one per sugared
    variant on hand-built IR (rendered text + exact lens paths), the two
    corpus edit cycles (14_numeric_record field edit; 04_record destructured
    leaf edit keeps the `person` binder), the F1 commit-boundary pin, and the
    corpus property `corpus_sugar_lenses_are_noops_test`: re-applying every
    sugar lens of every one of the 32 programs as a no-op edit leaves the
    document unchanged (a wrong path or leaf shows as a tree inequality),
    with a vacuity guard. Lattice suite 53 passed, no failures;
    `bin/agent/gate.sh lattice` PASS (pass=2 fail=0 unverified=0
    uncovered=0).
  - **Trap (new).** `to_annotated` returns `ir.Expression(List(Int))` (the
    rev path is the meta); the document's meta is Nil, so `commit` erases it
    with the trunk's own `ir.clear_annotation`. Also: this Gleam rejects a
    second `import lattice/cell.{...}` alongside `import lattice/cell`
    (duplicate import) and wants a pattern for EVERY subject in a multi-
    subject `case`.
- 2026-12-15, delegate (task `lattice-m1`, L1.3 buffer + L1.4 signal/demo +
  M1 close): **kill gate judged - fires as a REPORT, not a lattice failure;
  F5 escalated, operator ruling pending.** The signal was *"do all navigation
  invariants hold (up/down inverse, no dead ends)?"* Measured (navigation
  property suite, 32-program corpus):
  - I2 (path round trip), I4 (unique paths), I5 (move_left/right no panic)
    and walk termination hold at EVERY position of EVERY program.
  - I1 (previous.next=id) and I3 (up/down inverse) hold on the 25 programs
    without a destructuring pattern; they FAIL on the 7 programs that carry
    one (finding F5 - a PRE-EXISTING morph bug, reproduced through the
    trunk's own parser). Per the plan's rule ("stop and report rather than
    work around"), F5 was escalated, not worked around: the suite carves the
    7 programs out of I1/I3 as a DOCUMENTED, PINNED exception
    (`destructuring_programs_drift_test` pins the set). If the operator rules
    "fix morph": fix the reverse direction + the AssignField/AssignPattern
    granularity pair, then delete the carve-out and the pin. If "proceed":
    the carve-out stays.
  - Lattice's own navigation layer is sound: the trunk navigation runs on all
    32 programs, the screen-order walk closes everywhere (path-keyed dedup in
    `lattice/navigate.gleam`), and O2 does NOT fire (walk closure answered in
    the editor layer; morph unchanged).
  - **L1.3**: `lattice/buffer.gleam` - undo/redo + analysis over the IR.
    Design decision recorded there: IR history, not morph.Buffer's projection
    history, because the projection round trip renames a destructured base to
    `$` (F1) and would rewrite 7 of 32 programs on every undo cycle; the
    byte-exact restore is pinned by test. Source principle 4 enforced:
    navigation preserves analysis, edit/undo/redo invalidate it. Analysis =
    gleam_analysis via morph's public `morph/analysis` module (no new
    dependency). Boundaries: references unresolved with an empty context
    (imports report errors); diagnostics exposed as a count.
  - **L1.4 demo** (`m1_demo_test.gleam`, headless over the L0.1-covered
    corpus): sugar render + closing walk + buffer check + one edit + undo
    restore on all 32 programs. Evidence (this run): positions 6-2003 per
    program (large/01_chain 2003, large/05_function_zoo 2000,
    large/04_big_list 828); analysis errors: 0 on 28 programs, 1 on
    small/09_hole (the `todo` hole - expected), 2 on medium/10_extern
    (extern declarations, unresolved by design), 1 on each realistic program
    (the import reference - the recorded empty-context boundary). The M1
    cycle (open -> navigate -> edit -> undo) is demonstrated on every corpus
    program.
  - Gates: lattice suite 62 passed, no failures; `bin/agent/gate.sh lattice`
    PASS (pass=2 fail=0 unverified=0 uncovered=0). M1 work items L1.1-L1.4
    all done; the task's contract (editors demonstrated, navigation property
    tests passing, findings recorded) is met by the pinned suite. F5 is the
    one open operator decision.
- 2026-12-15, delegate (task `lattice-m2`, plan-before-work gate): the M2
  work items (L2.1-L2.4, written at plan-revision) are reviewed against the
  tree and M2 may start (the M1 Review entry exists above, and lattice's
  order L2-after-L1 holds). What the review fixed BEFORE any M2 code:
  - **Registry shape (L2.1).** `Notation = { id, applies_to, cell_tree,
    default_for }` - the plan's `appliesTo`/`cellTree`/`defaultFor` in the
    tree's snake_case label convention (Gleam labels are identifiers; the
    camelCase in the plan is prose). `applies_to` is a pure predicate over
    the node; `cell_tree` is a pure `editor_at`-shaped renderer
    `(List(Int), ir.Node(Nil)) -> Cell`; `default_for` marks the entry that
    wins when nothing else matches. The registry is a fixed-order list;
    lookup is first match, and the deterministic default is the M0
    `cell.editor_at` dispatch (total, proven on all 32 programs at L0.2).
    "Notation is data, not code paths" (principle 2) is read as: the CHOICE
    of notation is data (a registry entry selected by node), the view never
    branches on a notation id, and every entry renders on the SAME
    Cell/Lens vocabulary - so `document.update`, `document.replace_at` and
    the IR child-index path convention are notation-independent by
    construction. That is what makes the L2.4 signal testable.
  - **Selection (L2.4 signal).** Selection is an IR child-index path (the
    `EditTarget`/lens path), not a screen position; a notation switch cannot
    move it because it never leaves the IR. The property test checks every
    lens path of every notation resolves to the same IR leaf as the M0 lens
    of the same path, and that the buffer (doc, undo, redo, analysis) is
    unchanged across a switch. Navigation position (a screen-order
    Projection) is untouched by a switch too - notations do not change the
    Editable projection they navigate.
  - **Canonical-inverse rule (L2.2 precondition).** Owed BEFORE L2.2 starts,
    after the registry shape exists (the plan's wording, reaffirmed): the
    rule decides which IR Extend chain a gathered record display corresponds
    to - "which record literal gets printed?" - with rationale, recorded as
    its own decision entry below.
  - **Sidecar (L2.3).** `.eyg.layout.json` is pure data (notation choices +
    collapse state), encoded/decoded with `gleam_json`, disposable, and
    NEVER load-bearing (pitfall 5): an absent or stale sidecar opens the
    document with the registry defaults. No editor code reads the sidecar
    for anything but display choices.
  - **Notation change is explicit and undoable, never implicit (pitfall 2).**
    Read as: a switch is an explicit user action, reversible by switching
    back; it never happens implicitly, and it does NOT touch the document or
    the undo history (the document is unchanged - the sidecar records the
    choice, and a notation is a view of the document, not an edit of it).
  - **Scope.** Exactly three notations (text, table, diagram); a fourth is a
    scope change for the operator (the plan's rule, reaffirmed). The
    ~15-editor bound is untouched: the three renderers are notations over
    the existing vocabulary, not new editors in the M0/M1 sense.
  - **F5 interaction.** None at M2 depth: F5 is a navigation invariant
    (I1/I3 on destructuring programs); notation switching does not run
    navigation commands and does not depend on them. The L2.4 suite runs
    over the whole 32-program corpus (the L1.2 rule), destructuring
    programs included - a notation switch must preserve selection and undo
    on them exactly as on the rest.
  Decisions of record: (1) L2.1 lands before the canonical-inverse rule is
  written (the rule needs the registry shape); (2) the L2.4 property suite
  runs over the whole 32-program corpus; (3) the app wires the notation
  switch in L2.2, once the text notation exists - L2.1 ships registry +
  lookup + default only.
- 2026-12-15, delegate (task `lattice-m2`, L2.2 design refinement, recorded
  before the L2.2 code): **the registry shape is refined - `cell_tree` takes
  a registry-aware child renderer as its first argument**:
  `cell_tree: fn(fn(List(Int), ir.Node(Nil)) -> Cell, List(Int), ir.Node(Nil)) -> Cell`.
  Reason (the L1.1 precedent: a recorded decision may be refined with its
  rationale): the M2 review's shape `(List(Int), ir.Node(Nil)) -> Cell` can
  only dispatch at the ROOT node - the sugar layer is total and self-
  recursive, so a record nested inside a let block would always render
  inline in the table view, and "records/lists as rows" would never fire
  away from the document root. Notations are VIEWS (per-node dispatch), so
  the renderer must consult the registry at every node. `notation.render`
  supplies the child renderer (it closes over the registry); the sugar
  layer gains `editor_with(render, node, path)` threading that renderer
  through its six editors (`editor` stays, defined via `editor_with` with
  the self-recursive renderer - the existing tests pin the equivalence).
  The canonical-inverse rule (above) binds the row order of the table and
  text notations: `Record.fields` order, first field outermost in the IR
  chain; spread bases stay a recorded fallback boundary.
- 2026-12-15, delegate (task `lattice-m2`, L2.1): **FINDING F6 -
  `to_annotated` exceeds the JavaScript stack on deep chains. Pre-existing on
  HEAD; flagged for the operator with F5, not fixed here (the F1/F5 precedent:
  morph fixes are trunk decisions).** While landing the L2.1 notation registry,
  the suite's `editable_representation_is_stable_test` failed deterministically
  with `RangeError: Maximum call stack size exceeded` - reproduced on a clean
  worktree at HEAD without any M2 code, and without the L1.4 demo test.
  Diagnosis (probe run, 2026-12-15): the overflow is inside
  `morph.editable.to_annotated` on `large/01_chain` (IR depth 1501);
  `from_annotated` is stack-safe at the same depths. Measured IR depths: the
  27 non-large corpus programs sit at depth <= 108 and round-trip cleanly; the
  5 large-tier programs (01_chain 1501, 02_record 1205, 03_tower 1513,
  04_big_list 1626, 05_function_zoo 1600) sit in a separate cluster. Note:
  an earlier session recorded this suite as passing (62, 0 failures); the
  failure is deterministic today on the same tree, so that record was either
  inaccurate or the environment changed - the finding is recorded from today's
  measurement, not from the older claim.
  **Disposition.** The stability test now skips programs deeper than a
  recorded limit (`stack_safe_depth_limit = 200`, inside the clean 108 -> 1205
  gap) with a PRINTED skip line - a documented boundary, never a silent
  workaround, per the plan's rule. The skip names the trigger: when morph's
  `to_annotated` is stack-safe (operator ruling, with or after F5), delete the
  skip and the depth helper and let the property run over the whole corpus.
  The operator is NOT required to rule for M2 to proceed (the skip keeps the
  suite honest and green); the ruling decides whether morph gains stack-safe
  `to_annotated` as trunk work. Evidence: suite 68 passed (62 + 6 L2.1),
  5 printed SKIP lines, no failures.
- 2026-12-15, delegate (task `lattice-m2`, L2.2): **the three notations are
  done** - text, table, diagram - as registry entries over the SAME
  Cell/Lens vocabulary, with the registry-aware child renderer (the recorded
  refinement) making them views: per-node dispatch, not root-only.
  - `packages/lattice/src/lattice/notations.gleam`: `text()` (the sugar
    layer, threaded), `table()` (records/lists as rows - `{` / `  label:
    value` per line / `}`, and `[` / `  item` / `]`; empty record/list render
    `{}`/`[]`), `diagram()` (case trees - `match <scrutinee>` + one indented
    branch per line, `otherwise` last). The views: `text_view()` = [text],
    `table_view()` = [table, text], `diagram_view()` = [diagram, text] -
    the overlay first, `text` the catch-all (it applies to every node), so
    every node resolves deterministically in every view.
  - `packages/lattice/src/lattice/sugar.gleam` gained `editor_with(render,
    node, path)` - the six editors thread `render` instead of self-recursing;
    `editor` is `editor_with` with the self-recursive renderer. Pinned by
    `text_view_renders_like_the_sugar_layer_test`: over all 32 corpus
    programs the text view renders EXACTLY the sugar layer (text + lens
    paths). The chain helpers `record_chain` / `list_chain` / `case_chain`
    expose the editors' own peels with IR paths - ONE peel, two consumers
    (the sugar editors and the notations), so a notation can never render a
    chain the sugar layer would reject.
  - **The canonical-inverse rule is honoured and pinned**: table row order is
    `Record.fields` order (`table_row_order_is_the_fields_order_test` - 04
    _record's record renders exactly `{\n  name: Alice\n  age: 30\n}`).
  - **Nested dispatch works** (the refinement's point): `table_view_
    renders_a_nested_record_as_rows_test` - 04_record's record is nested in a
    let block and still renders as rows in the table view; the inline gathered
    form is asserted ABSENT. Lists likewise (`05_list_pop`), cases likewise
    (`12_tag_match`: `match ` + indented `Ok`/`Error` branches).
  - **The recorded boundaries are pinned, not just prose**: a spread/overwrite
    base does NOT meet the table notation (`spread_record_falls_through_to_text
    _test`: the lookup says `text`, the render falls through to the M0 layer -
    never a silent guess); the diagram lookup picks `diagram` for a case node
    and `text` for a record node.
  - **The strongest L2.2 property**: `lens_noop_identity_in_every_view_test`
    - every lens of every view (text, table, diagram) of every one of the 32
    corpus programs is a no-op edit that leaves the document unchanged, with
    a vacuity guard. A notation never invents a path or a leaf value.
  - Evidence: suite 76 passed, no failures (68 + 8 notation tests);
    `bin/agent/gate.sh lattice` PASS (pass=2 fail=0 unverified=0
    uncovered=0). The L2.4 signal (notation switch preserves selection and
    undo) and the sidecar (L2.3) are the remaining M2 work items.
- 2026-12-15, delegate (task `lattice-m2`, L2.3): **the layout sidecar is
  done** - `packages/lattice/src/lattice/layout.gleam`, `.eyg.layout.json`.
  - Shape (the recorded reading of the plan's "notations, collapse state"):
    `Layout { version, view, collapsed }` - `version` is the format version
    (a sidecar of another version is dropped, never misread); `view` is the
    document's notation choice ("text"/"table"/"diagram"); `collapsed` is the
    IR child-index paths of collapsed nodes. Per-node-kind notation mixing is
    recorded future work (the plan's M2 scope is one choice per document);
    the collapse UI is not wired at M2 depth - the format carries the field,
    the display does not consume it yet. Both recorded, not oversights.
  - **The never-load-bearing rule (pitfall 5) is the module's shape**:
    `load` turns absent, undecodable, or wrong-version into `default()` -
    never a failure to open. `registry(layout)` maps the choice to the view
    registry; an unknown view id selects the text view (deterministic, never
    a crash). The sidecar is machine-written, disposable, and never
    hand-patched: a hand-edited sidecar missing a field fails to decode and
    falls back to defaults - the intended reading.
  - Encoding: `gleam_json` (an existing dependency - no new one, no
    escalation). The sidecar is a display layer; IR-only storage (L0.3) is
    unchanged - the CLI does not read or write it.
  - Tests (`layout_test.gleam`, 6): defaults; encode/decode round trip;
    absent/garbage -> defaults; wrong version -> defaults; the registry
    selection (record->table, case->diagram, unknown->text); and the
    pitfall-5 property over the whole corpus - a program renders with an
    absent/garbage/wrong-version sidecar exactly as with the text view.
  - Evidence: suite 82 passed, no failures (76 + 6); `bin/agent/gate.sh
    lattice` PASS (pass=2 fail=0 unverified=0 uncovered=0).
  - Refinement of the recorded decision (3) ("the app wires the notation
    switch in L2.2"): the app wiring lands with L2.4, together with the
    signal tests that drive the switch through the app's `update` - the
    switch message and the signal are one piece of work, not two. Recorded
    here so the deviation is a decision, not an omission.

### L2.4 - M2: the notation signal and the demo
- **Goal.** Prove the M2 learn-or-kill signal: switching notation preserves selection
  and undo across the whole corpus, and the editor demo runs on a real program.
- **What changed.** `model.gleam`: the model carries a `layout` sidecar and gains
  `Msg.SwitchView`. `app.gleam`: switching runs through the one `update`, resets the
  view to the new notation's default, and records the view change in the undo unit
  (so undo re-renders, never resurrects a projection); `select` reuses the same reset.
  `view.gleam`: renders through the chosen notation's renderer plus a switcher button
  per registered notation. `test/lattice/m2_signal_test.gleam`: (a) every view's lens
  set over every program equals the text view's lens set - the signal, corpus-wide;
  (b) an app-driven switch preserves selection (`app.edit` at a cursor then switch);
  (c) an app-driven switch preserves undo; (d) the demo: `05_list_pop` in all three
  notations, cell-tree rendering printed for inspection.
- **Evidence.** 86 tests pass; `bin/agent/gate.sh lattice` PASS (158-suite unchanged).
- **Refinement recorded here (before the code).** The `SwitchView` app wiring moved
  from L2.2 to L2.4: the switch message and the selection/undo signal are one piece of
  work, and a half-wired signal is the sloppiness the rule exists to prevent.
- **Kill gate.** M2 signal: judged at commit - LEARN. The lens sets are equal across
  views for all 32 corpus programs, the app preserves selection and undo across a
  switch, and the demo renders one program in three notations.
- **M2 verdict.** PASS. Lattice is delivered at M2 depth: notation registry, three
  notations, layout sidecar, signal demonstrated, demo shown. Principles and pitfalls
  re-read: the notation is a view, never a second document; the sidecar is never
  load-bearing; every signal line is executed, not asserted in prose.
- 2026-12-15, delegate (operator rulings, PLAN.md D8): **F5 ruled B-for-now** —
  proceed with the finding; the destructuring carve-out and the
  `destructuring_programs_drift_test` pin stay. The long-term path is A (fix the
  reverse direction + the AssignField/AssignPattern granularity pair, then delete
  carve-out and pin), triggered by the first editor that needs destructuring
  navigation. **F6 deferral confirmed** — the coverage skip above depth 200 stays
  (printed, not silent) until `to_annotated` is stack-safe; triggered by the first
  program needing round-trip above that depth. Both deferred paths are recorded in
  `notes/structured-editors-future-options.md`.
- 2026-12-16, delegate (review-response plan, operator instruction: "Update the
  plans for lever and lattice to address the review by the critic agent"):
  **the critic review is digested into the review-response section above; no
  code, operator review pending (O6).** What the digest did, and what it changed:

  - **Every code claim re-verified before writing** (the critic cited raw
    file:line references; each was re-checked against the tree): `Kind` has three
    cases (cell.gleam:64-67); `Vacant -> Constant("vacant")` (:152) vs
    `Variable -> Property` (:144) — the text collision is real; binder and field
    labels are all `Constant` (:92-160); `document.gleam` has no `encode`;
    `app.gleam` imports no `buffer`/`navigate`; `buffer.gleam` carries the tested
    undo/redo/check/error_count the app never calls; `init` picks the first corpus
    program and `empty()` is an empty model. The P0 diagnosis — "the lens type has
    no structural case" + "a hole is inert" — is confirmed, and it is the same gap
    the operator's question found from the outside.
  - **Two corrections recorded, not inherited**: the lever field-sort claim
    overstates the bug (provenance is label-keyed — verified in handle.gleam
    `build_fields` + provenance `key_find`; the design note about chain order
    stands for future position-based commands); the lever code-pane symptom is
    stale, not empty (`model.source` renders the pre-edit program after a patch).
    Both live in lever.md's review-response section.
  - **F5's trigger is recorded as firing**: the critic's P1.7 (the 22% carve-out)
    and P1.4 (the app on `navigate`) are exactly "the first editor that needs
    destructuring navigation" the B-for-now ruling named. LR9 is path A (fix
    morph, delete carve-out + pin) and needs operator ratification because morph
    is a trunk package.
  - **The F1 authoring-channel decision (LR8) is put to the operator now**, with
    the recommendation recorded: `replace_at`/`Replace` is the only authoring
    channel for structural edits; `sugar.commit` stays pinned away from
    destructuring constructs.
  - **The seed (LR3) is the answer to the operator's question in code**: a
    document that did not come from the corpus. The critic's own framing is kept:
    five lines, and the difference between "I can edit leaves" and "I can write a
    program".
  - **P2.13 split, not accepted whole**: the measurement harness is optional work
    (LR11); the ten-task user benchmark stays out of scope per PLAN.md §6.1 until
    the operator rules.
  - **Vocabulary single-sourced**: LR4's `fill`/`clear`/`wrap`/`insertMember` are
    the same semantics as the weave M3 planned commands and lever's shipped patch
    channel; commands.md records the shared set plus `fill`.

  The review-response section is the plan's record for this digest; the items
  start only on the operator's review of O6 (PLAN.md §8.1).
- 2026-12-16, delegate (task `lattice-foundation` under goal mxpodepb-7reg7t,
  O6 ratified LR8): **LR6 + LR1 + LR2 implemented** - the foundation under the
  rest of the review-response series.

  **LR6, `document.encode`.** One function mirroring `open`
  (`dag_json.to_string`), so `open(encode(x)) == x` is a property over the
  corpus (`encode_round_trips_every_corpus_program_test`, all 32 programs, plus
  a hand-built tree). Until it existed, `replace_at`'s correctness was checked
  only by re-rendering cells, not against the format other tools read; it also
  unblocks write-back to `.eyg.json`, layout persistence and diff (later work).

  **LR1, the `Edit` channel.** `document.gleam` gains
  `Edit { SetLeaf(lens, new_text) | Replace(path, with) }` and `apply_edit`;
  `update` is now exactly the `SetLeaf` case of the channel. The property
  `set_leaf_equals_replace_over_the_corpus_test` re-applies every lens's own
  current text through BOTH channels over every representable program and
  requires the same tree: a leaf edit is precisely a `Replace` at the lens's
  path with the node the lens holds. Per the ratified LR8, `Replace` is the
  ONLY authoring channel for structural edits (LR4's commands will be `Replace`
  values) and `sugar.commit` stays pinned away from destructuring constructs -
  nothing in this change routes through it.

  **LR2, `Vacant` becomes a target.** `Cell` gains the `Vacant(path)` role: it
  renders `?`, carries the path a fill will replace, and contributes no lens
  (filling is an `Edit.Replace`, not a leaf parse - the hole has no literal to
  parse). The interpreter already treats evaluating a `Vacant` as a runtime
  stop; the role is how the editor says so instead of rendering the hole as the
  text `vacant` a variable could wear. `view.gleam` renders the role with a
  title ("a hole - fill it to complete the program"); the fill action itself is
  LR4.

  **The injectivity property, measured.** `to_text_is_injective_over_the_corpus_test`
  maps every node of every corpus program to its rendering and requires no text
  held by two distinct nodes. The first run IS the fix list (the plan's own
  reading): the break the critic verified (`Vacant` vs `Variable("vacant")`) is
  gone with the role, and two more collision classes were measured -
  `Extend(label)` vs `Variable(label)` (~250 pairs, nearly every program: a
  record field label and a variable of the same name rendered the same
  characters) and `String` vs `Variable`/`Extend` (3: `String("core")` vs
  `Variable(core)` in realistic/01, `String("open")`/`String("done")` vs
  `Extend(open/done)` in realistic/03). The fixes: `Extend` renders with a
  keyword prefix (`"extend " <> label`, this editor's own style - Overwrite,
  Perform, Handle), and a string Property renders quoted (`string.inspect`) -
  the editor prefills the RAW value (`lens.current` unchanged); quoting is a
  rendering choice, not an edit one. Eight assertions moved with the renderings
  (document_test 1, sugar_test 3, notations_test 3, notation_test 1); the lens
  values in every test are unchanged, which is the evidence that the edit path
  did not move. The property passes over the corpus.

  **Preserved and rejected.** The no-op-edit identity (L0.3) still holds over
  every lens of every program (`noop_edit_is_the_identity_over_the_corpus_test`).
  Rejected, recorded: (a) scoping the property to lenses only - the plan's
  sentence is about IR nodes, and the measurement earned the wider scope;
  (b) prefixing `Tag`/`Tail`/`Cons` too - no corpus collision measured (the
  property is corpus-scoped per the plan); a corpus change that introduces, say,
  `Variable("tail")` trips the property, which is the gate working. LR10 note:
  quoted strings and prefixed field labels shrink its exception list.

  **Evidence.** 91 lattice tests pass (was 86; +5: the Vacant role, the
  injectivity property, the encode round trip x2, SetLeaf == Replace);
  `bin/agent/gate.sh lattice` PASS (pass=2 fail=0 unverified=0 uncovered=0,
  134 s wall, after `gleam format`). M2 notations untouched: the text-view ==
  sugar equivalence still passes because both paths render through the same
  `to_text`.
- 2026-12-16, delegate (task `morph-nav-fix` under goal mxpodepb-7reg7t,
  O6 ratified LR9 - the F5 trigger firing, path A): **LR9 implemented - the
  destructuring-navigation gap is fixed in morph, F5 is closed, and the
  carve-out and the pin are deleted.** I1 and I3 now run at every position of
  every corpus program.

  **The measured failure set (probe run, 2026-12-16).** I1 failed at exactly
  two positions on the 5 programs that also failed it in the L1.2 probe
  (04_record, large/02_record, realistic/01-03), and at zero positions on
  10_destructure/record_pipeline; I3 failed at every Field/Bind focus of all
  7 (2/4/6/400/2/2/2 positions). Both I1 failures were one broken link seen
  twice on 04_record's walk: `previous(AssignField(first))` returned the tail
  leaf, and `previous(AssignPattern(Destructure))` returned the first field.

  **The fix, in two parts.** (1) `pattern_previous` (navigation.gleam) loses
  the `AssignPattern/AssignStatement(Destructure) -> AssignField(last)` arm:
  that arm sent the whole pattern back to its LAST field, but the last field
  is where the walk ENTERS the pattern (`pattern_first`/`pattern_next`), not
  where it came from. The whole pattern now returns Error and both callers
  fall back to their own boundary logic - block tail for assignments,
  previous parameter or function head for parameters. The FnParam context is
  behaviourally unchanged: `AssignPattern(Destructure)` is never a FnParam
  walk position (parameters are entered at `pattern_first`), and the
  destructuring-parameter mirror program in morph's suite passes. (2) The
  first field of a destructuring assignment: the probe REFUTED the naive
  `AssignField(empty-pre) -> AssignPattern` (the plan's own wording). morph's
  `property_test` destructuring program carries the counterexample: a LATER
  destructuring statement is entered at `AssignField(first)` by `zoom_next`'s
  `BlockValue` arm, and its walk predecessor is the previous statement's last
  leaf (`Exp(z)` in `many`'s body), not the whole pattern. The predecessor
  depends on the statement's place in the walk, which the Assign focus's
  `pre` list says: `pre == []` (the block's first statement - the walk entry
  and cycle target) walks back to the whole pattern; mid-walk it walks back
  to the previous statement's last leaf, which the existing Error fallback
  already computed. Implemented as a guarded arm at the assignment call site;
  `pattern_previous` stays context-free.

  **The I3 granularity pair, resolved as planned.** Up/down are
  statement-granularity operations (the F2 precedent), so the
  AssignField/AssignPattern pair is resolved suite-side, not in navigation:
  `at_statement_granularity` in both suites (morph's
  navigation_properties_test.gleam, lattice's navigation_test.gleam) now
  demotes any assignment focus to `AssignPattern(assigned_pattern(detail))`.
  `move_down` already routes detail through `assigned_pattern`; `move_up` and
  `move_down` are unchanged. Field granularities stay fully covered by I1 at
  every position.

  **F5 closed.** Deleted from lattice's navigation_test.gleam: the
  `destructuring_programs` carve-out const, the `carved_out` filters in
  screen_order_round_trips_test and statement_navigation_test, and
  `destructuring_programs_drift_test` (with `has_destructure`). The pin's
  subject - the set of programs with a destructuring pattern - is no longer
  carved out anywhere, so the pin has nothing to pin.

  **Evidence.** morph: 34 passed, 0 failures (baseline held - including the
  destructuring mirror program that refuted the naive fix). lattice: 90
  passed, 0 failures (91 minus the deleted pin), with I1/I3 unconditional
  over all 32 programs. `bin/agent/gate.sh morph lattice` PASS (pass=3
  fail=0 unverified=0 uncovered=0, 136 s wall, including the root EYG suite
  158/0). Consumers build with `--warnings-as-errors`: gleam_cli (the TUI),
  website, lever (which recompiles morph as a dependency, confirming the
  propagation). The pre-existing `io.println`/`echo` debug in
  move_left/move_right (navigation.gleam:669/742) still pollutes test output;
  left alone, not this task's surface.
- 2026-12-16, delegate (task `lattice-commands` under goal mxpodepb-7reg7t,
  O6 ratified LR8): **LR4 implemented - the four commands over the ONE
  structural channel.** `packages/lattice/src/lattice/commands.gleam`:
  `fill`, `clear`, `wrap`, `insert_member`, each an `Edit.Replace` value
  (LR8: `Replace` is the only authoring channel for structural edits), with
  `CommandError` refusals in weave's exact wordings (`reason`), `Shape` for
  fill, seven `WrapKind`s, five `ChainKind`s, `chain_at`/`Chain`, and the
  read-side `node_at`. Suite `test/lattice/commands_test.gleam` (7 properties
  + pins) and `test/lattice/lr4_demo_test.gleam` (the demo per command
  family, W2.3 pattern: real modules, real corpus, exact text, refusals
  reported not applied).

  **The chain shapes are raw-IR, verified against corpus dumps, not sugar.**
  No `from_annotated` anywhere, so no F1 round-trip risk and no panic
  surface: record layer `Apply(Apply(Extend(l), v), rest)` (terminal EMPTY),
  list layer `Apply(Apply(Cons, item), rest)` (terminal Tail), case arm layer
  `Apply(Apply(Case(l), body), rest)` (terminal NoCases/otherwise), match
  node `M = Apply(arm_chain, top)` with the arms on the func side, empty
  match `Apply(NoCases, top)`, apply spine = nested Apply on the func side.
  Member value paths are `layer + [0, 1]`; a chain descends via `[1]`.

  **Selection semantics (weave's, over IR paths).** `insertMember` dispatches
  on the INNERMOST chain around the selection (the selection itself included,
  walk up; first chain head wins); the selected member is the deepest member
  whose value path is a prefix of the selection; a selection that IS the
  chain root (or a scrutinee above the arms) refuses `NotAMember`. The
  apply spine is one formula for every position:
  `Replace(root + [0]*steps, Apply(node_at(root + [0]*steps), Vacant))`,
  `steps` the member path's [0] count - hand-verified f(a)(b) both
  positions (after a -> f(a)(_)(b), after b -> f(a)(b)(_)). The empty match
  takes a first arm whatever the selection inside it (weave: the arm goes
  before the `}`). Marker-chain surgery: the new layer goes in the slot after
  the member's layer, the node there becomes its rest.

  **Design decisions recorded.** (1) `fill` takes an explicit `Shape`
  (`ShapeInteger/ShapeString/ShapeVariable/ShapeVacant`): lattice has no
  type shadow, so the shape is an argument; when analysis arrives (LR5) the
  app can default shapes from the checker - the command stays type-free.
  Filling a hole with a hole is the no-op, which keeps the no-op-edit
  identity meaningful on this channel. (2) `clear` never refuses for shape
  reasons (a hole fits any slot); a stale path is `apply_edit`'s
  `PathMismatch` backstop. (3) `wrap` carries the SEVEN kinds the shipped
  weave M3 surface carries (lambda/list/record/let/apply_fun/apply_arg/
  match), a superset of the four-kind digest - apply is two kinds here.
  (4) Reserved-word validation is NOT in lattice: weave's reserved list is
  private to `gleam_parser` and no new dependency is allowed (a hard
  constraint of this goal); the text layer owns it (weave's M0 contract).
  Recorded boundary, not an omission. (5) A member whose node is ITSELF a
  chain root is skipped by the enumeration (`NotAMember` by design): the
  innermost chain around it is the nested one, and the nested chain's own
  surgeries are covered by its own enumeration - found by the first corpus
  run (small/11_infix: `add(subtract(10)(3))(2)`).

  **A measured correction.** The corpus carries THREE holes, not five:
  small/09_hole 1, medium/10_extern 2. The earlier probe's "5" matched
  `"z"` in label position too - small/01_arith carries binders NAMED z; the
  tag-position count (`"0":"z"`) is the fill surface, and the fill test pins
  it (3 holes x 4 shapes = 12 fills, hole-with-hole is the no-op).

  **Coverage (W3.5-style, every position of every program, measured).**
  chain kind per innermost chain: cons=3427, extend=2884, case=1943,
  apply=4824, no_cases=0 (no_cases exists only after a wrap-match,
  exercised by the demo's wrap-match composition and the refusal test).
  Every family the corpus carries resolves.

  **The two performance decisions, earned by measurement.** (1) Ancestor
  collection is ONE top-down descent with the path prefix carried REVERSED
  (O(1) prepend per step); the first version walked up with a bare
  `case path { init -> ... }` - which binds the WHOLE path and recurred
  forever (caught by the first run) - and then used `list.append` per step
  (O(depth^2) per call), which exhausted the JS heap on large/04_big_list
  (~1600 deep). (2) The `ChainRef` split: enumerating chains by materializing
  `chain_at` per position retained every chain WITH its member lists
  (~800 roots x ~800 members x ~800-int paths on big_list - gigabytes, OOM).
  `chain_ref_at` classifies without building members (same walk, same
  predicate, same refusals); `maximal_chains` is three passes (candidates via
  `chain_ref_at`, maximality filter via `chain_ref_at(parent)`, full chains
  only for the winners); the coverage test reads the kind via `chain_ref_at`
  (the counts above are identical to the `chain_at` measurement - the
  classification did not move); `is_nested_chain_root` is exact with
  `chain_ref_at` (its root IS the member exactly when the member's node is a
  chain head). `verify_insertion` split the same way: the surgery's SHAPE
  (marker/hole/rest placement, apply slot) at every insertion of every
  program - path arithmetic and `node_at` only; the chain ACCOUNTING (rebuilt
  member list grew by one, new member right after the selected one) at every
  insertion of the small tier and a stride-25 sample on the large one, where
  the rebuild is O(members) with member paths as long as the chain is deep.
  Tier strategy: full re-render (`cell.editor` + `to_text`) on programs with
  <= 500 atoms (`render_limit`), `cell.editor` at a stride-25 sample above
  it; structural checks at EVERY position of EVERY program regardless.

  **The corpus measurement (the Review evidence).** clear: 15,852 positions,
  all re-rendered. identity: 15,852 positions, all equal. wrap: 15,852
  positions x 7 kinds = 110,964 wraps, every result checked against the kind
  shape written out independently of the module. insertMember: 1,160 maximal
  chains, 3,754 inserts (skips: 31 nested chain roots - 1 in 11_infix, 14 in
  the medium tier, 16 in the realistic tier; large/01_chain 500 chains/1000
  inserts, 02_record 2/402, 03_tower 302/604, 04_big_list 7 chains/813
  members, 05_function_zoo 201/600). Refusals fire with the exact wordings
  on hand-built cases (NoChain, NotAMember, MissingLabel per command and
  slot, PathNotFound, NotAVacant naming the node, EmptyName) - reported,
  never applied.

  **Evidence.** 103 lattice tests pass, no failures (90 before this task:
  +9 properties/pins in commands_test +4 demos in lr4_demo_test; the
  navigation_test `_id` warning fix rides along). `bin/agent/gate.sh lattice`
  PASS (pass=2 fail=0 unverified=0 uncovered=0, 567 s wall, including the
  root EYG suite 158/0 - the `catfact`/`spotless` unreferenced-package warn
  is pre-existing). Suite runtime 5m55s wall before the demo file, measured
  with the two heap fixes in; the first full-suite run OOM'd at 4GB on
  large/04_big_list and is the measurement the ChainRef split replaced.
- 2026-12-16, delegate (task `lattice-app` under goal mxpodepb-7reg7t,
  LR5+LR3+LR7): **the app became a program-writing surface** - the Model holds
  the LR1 buffer (`buffer: Option(Buffer)`, replacing the old `node` + `undo`
  fields), navigation runs through it, the analysis rule lives in it, and the
  seed document opens the language's starting state.

  **LR5 - Buffer + navigate into the Model.** `Model{selected, buffer, failure,
  editing, filling, layout}` with accessors `doc / is_checked / error_count /
  can_undo / can_redo` reading through the buffer the way the view does.
  `MoveNext / MovePrevious / MoveUp / MoveDown` walk screen order through
  `navigate` (the same walk the L1.2 property suite covers); the navigate
  suite's rule re-runs against app-driven state (`lr_app_test`): the analysis
  SURVIVES every move, only an edit invalidates it, and the side pane reads
  `error_count` (unchecked -> 0, checked -> the analysis; 01_arith pins 0).
  Up/down at the boundaries are no-ops, not errors. `NewDocument` opens the
  LR3 seed: root `Vacant` (`document.new()`), renders as a hole (`?`), the
  fill panel (shape buttons + input) drives `StartFill / FillShape /
  CommitFill` through the LR4 `fill` command - one undo entry - and the result
  re-renders from IR.

  **LR7 - LabelKind renames.** `cell.Kind` gains `LabelKind`: the lens path is
  the HOLDER node (let / lambda / Extend / Case) and `document.update`'s
  LabelKind branch (`rename_label`) rebuilds the holder with the new label; an
  empty label is refused, a non-holder refused. Label lenses are emitted by
  the sugar layer (let binders, fn params, record fields, case tags) and the
  table/diagram row renderers - the CORE cell editor keeps labels as
  Constants, so the M2 lens-set equality and the LR2 injectivity property hold
  unchanged and the rendered text stays byte-identical. A field or tag rename
  is local and applies directly. A BINDER rename carries the dependency check:
  `commands.count_occurrences` counts the OLD name in the candidate; a non-zero
  count with a different new name is REFUSED - the app reports the count
  ("rename refused: N uses of <old> would dangle") and the document is
  untouched. Reports instead of breaking. A rename to the SAME name is a
  no-op and is accepted (the uses still resolve). The count is conservative: a
  shadowed occurrence also refuses (recorded boundary, not silent).

  **The two bugs this session found and fixed (both LR7's working surface).**
  (1) `rename_binder` first counted the NEW name - after `UpdateEditField`,
  `target.current` is the typed text - so the dangling check always found zero
  and accepted everything; fixed to read the OLD label from the document
  (`binder_label(document.at(...))`) and count the old name in the candidate.
  (2) The same fix made `m2_signal_test.switch_preserves_undo_test` fail, and
  the failure is the LR7 check working as designed: that test edited the sugar
  view's FIRST lens - the binder `x` of `let x = 5; ...` - and every binder in
  01_arith has a free occurrence, so the edit is now correctly refused (no
  undo entry); the test now edits an integer leaf instead (the undo/switch
  property is unchanged; only the leaf differs). Both are pinned by
  `lr_app_test`'s refusal/accept pair (06_let_block's binder `f` is used in
  the tail -> refusal reported, document unchanged; `let x = 5; 7` -> count 0,
  accepted).

  **Boundaries recorded.** The app corpus (`src/lattice/corpus.gleam`,
  GENERATED) is a curated four-program demo subset (01_arith, 03_identity,
  06_let_block, 07_two_arg) with no record program, so the record-field rename
  is pinned at the channel level: `let point = {x: 3, y: 4}; point`
  hand-built, renamed through the SAME `document.update` LabelKind path the
  app's commit uses for a local rename, asserting the sugared tree AND the
  table row show the new name. Destructure patterns stay Constants (the
  boundary F1 draws). The morph echo debug (navigation.gleam, ~2359 dumps,
  suite ~6 min wall) is pre-existing and left alone (the LR9 note records it).

  **Evidence.** 109 lattice tests pass, no failures (103 at LR4 close: +6
  `lr_app_test` contract tests - navigate-preserves-analysis, error_count,
  seed document, record-field rename, binder refusal, binder accept;
  `app_test` + `m2_signal_test` rewritten for the buffer Model;
  `m1_demo_test` / `notations_test` / `sugar_test` gain the LabelKind arms and
  the updated lens assertions). `bin/agent/gate.sh lattice` PASS (pass=2
  fail=0 unverified=0 uncovered=0, 541 s wall, javascript target; the root EYG
  suite 158/0 inside it; the `catfact`/`spotless` unreferenced-package warn is
  pre-existing).

- 2026-12-16, delegate (task `lattice-notation` under goal mxpodepb-7reg7t,
  LR10): **`parse(to_text(program)) == program` holds over all 32 corpus
  programs - the failure list is empty.** The property runs as an external
  differential check because lattice cannot add `eyg_parser` to its
  gleam.toml (the goal's hard constraint forbids a new dependency; the LR4
  Review recorded the same boundary): `test/lattice/lr10_dump_test.gleam`
  prints each program's text-notation rendering between `@@LR10` markers, and
  `generate/lr10_roundtrip.sh` feeds every rendering to
  `packages/gleam_cli/dist/eyg parse` - the same CLI that generated
  `corpus_ir_snapshot.gleam`, verified byte-in-sync with it over all 32 - and
  compares the produced dag_json against the snapshot byte for byte. The dump
  test's markers carry a leading newline: the suite's progress dot is written
  without one and landed on the same line as the first marker, which the
  comparison's anchored regex cannot see (measured, fixed, re-measured).

  **The failure list was the fix list.** The task inherited 23/32; the 9
  failures were five families and every one is now fixed:

  - **Method argument order** (realistic/01_team_report,
    realistic/03_task_tracker). `peel_method` prepends each arg while walking,
    so the accumulator already reads in application order - but a final
    `list.reverse` flipped it, rendering `list.fold((person, acc) -> ..., 0,
    team)` for the source `list.fold(team, 0, (person, acc) -> ...)`; the
    reparsed IR put the lambda at the wrong curry level (92 diffs at
    realistic/01). The reverse is gone; the doc comment records why the
    accumulator needs none.
  - **Named destructuring bases** (small/04_record, large/02_record). Morph
    gathers `let base = record; let x = base.f` into a Destructure whatever
    the base is named, but the fused `let {f} = value` desugars back to a `$`
    base binder - faithful only when the IR's base binder IS `$` (what
    `let {f} = expr` desugars to; small/10_destructure proves that form
    round-trips). Fusion is now gated on `"$"`: a named base renders as the
    separate lets it is (`let person = ...` then `let name = person.name`),
    every binder a LabelKind lens. The walk's stop rule and consumed count are
    unchanged - the lockstep with morph's assignment list is untouched.
    large/02_record needed this doubly: its binders (v0..v199) differ from
    its fields (f0..f199), which fused pattern text can never carry.
  - **Spread-tail lists** (medium/01_word_stats, realistic/02_log_analyzer).
    `[parts.head, ..parts.tail]` ends the cons chain at the tail expression
    instead of the bare Tail node; `list_editor` renders `, ..tail` when the
    projection and the IR agree on a spread (either disagreement is an Error).
  - **Spread-base records** (medium/02_sign_counts, medium/03_record_pipeline).
    `{age: 31, ..person}` is an Overwrite chain over a base expression;
    `peel_overwrite` mirrors `peel_record` (same path arithmetic) and
    `record_editor` renders `{f: v, ..base}`.
  - **Scrutinee-less case** (medium/09_function_match). `let describe = match
    { True(_) -> { "yes" } }` has no scrutinee for case_editor's
    Apply(chain, top) shape, and morph wraps the naked chain in
    `Function([Bind("$")])`; `peel_naked_case` + `naked_case_editor` render
    the source form (probe-verified against the parser, rc=0). The peel
    collects the LAST arm at termination - the first cut checked NoCases
    before collecting and dropped it (15 diffs, measured).

  **Table row order (the LR10 gate's third payoff).** Rows render in
  `Record.fields` order - source order, not sorted - pinned by
  `notations_test`'s `table_row_order_is_the_fields_order_test` (04_record's
  `{name: "Alice", age: 30}` comes out name-then-age, exactly). The choice,
  recorded: the table mirrors the source's field order, so a row sits where
  the reader's eye left it in the text notation; sorting would make the table
  a different document, not a view of this one.

  **Recorded boundaries** (each an Error -> M0 fallback, never a guess):
  `[..xs]` - a spread with no items - the parser refuses it (probe rc=1); a
  naked case that does not end at NoCases (a naked otherwise); `list_chain` /
  `record_chain` still refuse spread chains, so the table and diagram notations
  apply to plain chains only (the L2.2 boundary, unchanged).

  **Evidence.** 111 lattice tests pass, no failures (the task's pins:
  `destructure_block_cell_test` rewritten for the unfused named-base form -
  its base-binder lens is the root let, path `[]`;
  `destructure_dollar_base_fuses_test` added for the `$` form;
  `select_node_falls_back_to_m0_test` replaced by
  `select_node_renders_method_test` - the M0 `.head(result)` form is text the
  parser refuses; `destructured_leaf_edit_keeps_binder_test` pins updated to
  the unfused rendering; `spread_record_falls_through_to_text_test` re-pinned
  to `{a: 1, ..base}`). `bash generate/lr10_roundtrip.sh` reports
  `32 passed, 0 failures` over the suite's own dump (2026-12-16).
  `bin/agent/gate.sh lattice` PASS (2026-12-16): gate summary
  `pass=2 fail=0 unverified=0 uncovered=0 in 556s` wall - the lattice
  javascript target (111 tests, no failures) and the repository EYG suite
  (158 passed, 0 failed).

- 2026-12-17, delegate (task `harness` under goal mxpodepb-7reg7t, LR11):
  **measurement harness implemented - per-program timings recorded, the
  16 ms render budget measured, navigation-never-clears-analysis executed
  over all 32 programs.** The harness is the W1.3 protocol applied to
  lattice: `test/lattice/perf_clock.gleam` (copied from gleam_parser's W1.3
  probe - one clock, two backends) and `test/lattice/lr11_perf_test.gleam`
  time three stages over the whole 32-program corpus, warm, slowest of 10:
  render (`view.page` - the full cell tree + side panes, the work the budget
  is about), edit (the LR1 `SetLeaf` channel at the first M0-projection
  lens - parse + walk + patch + one buffer entry; the same text is the L0.3
  no-op), and the notation switch (the registry render under each of
  text/table/diagram plus `cell.to_text`).

  **The measurement, wall time in microseconds on this host (2026-12-17).**
  The interactive tiers (small, medium, realistic - 27 programs) render in
  22-569 us, worst 569 us (realistic/03_task_tracker): 28x under the 16 ms
  budget. Their edit stages cost 4-94 us; the notation renders at most
  556 us (realistic/03_task_tracker, table). The large stress tier is the
  finding: render 23.5-91.7 ms (02_record 23.5, 04_big_list 25.0,
  05_function_zoo 41.4, 01_chain 43.5, 03_tower 91.7) - OVER the 16 ms
  interactive budget. Its edit stage peaks at 46.5 ms (04_big_list) and its
  notation renders at 154.0 ms (03_tower, table) / 135.3 ms (diagram). The
  full per-program table prints with the suite's own output - a quote of a
  cost is a quote of that output ("measure before you quote a cost",
  AGENTS.md).

  **The budget resolution, recorded.** LR11's gate says "the budget asserted
  in a test, like weave's W1.3 regression ceiling" - and the W1.3 precedent
  is explicit: the budget itself is a construct recorded, not asserted
  (asserting it would make CI flaky on a loaded host); what is asserted is a
  regression ceiling about double the measured worst case. The harness
  asserts both shapes: `lr11_per_program_timings_test` - a regression
  ceiling (200_000 us, ~2.2x the measured worst 91.7 ms) on every
  program's render; `lr11_render_budget_16ms_test` - the 16 ms budget
  itself on the interactive tiers (28x headroom, not flaky), with the large
  tier printed as a recorded finding and held to the ceiling. The large
  tier is the stress tier (programs >= 4000 bytes, weave W1.3's own words);
  closing its gap to 16 ms needs the cached value graph / incremental
  evaluation lever's M0 already recorded as the way to sub-16 ms feedback -
  a design decision for a future milestone, not a harness fix. The ten-task
  user benchmark stays out of scope (PLAN.md §6.1) until the operator rules.

  **Navigation-never-clears-analysis, executed.**
  `navigation_never_clears_analysis_test` drives the ONE `app.update` over
  all 32 programs: `Check` once, then the screen-order walk (`MoveNext`
  with path-keyed dedup, budget 5000 - the walk's closure is pinned by
  navigation_test, not re-pinned here), then `MovePrevious`/`MoveUp`/
  `MoveDown`; the analysis survives every move and the error count is
  unchanged at every step; `StartEdit` + `CommitEdit` then invalidate it.
  The LR5 rule is now an executed property over the whole corpus, not just
  the curated four.

  **Evidence.** 114 lattice tests pass, no failures (111 at LR10 close +
  3: the timings test, the budget test, the navigation property).
  `bin/agent/gate.sh lattice lever` PASS (2026-12-17): gate summary
  `pass=3 fail=0 unverified=0 uncovered=0 in 581s` wall - the lattice
  javascript target (114 tests, no failures), the lever javascript target
  (49 passed) and the repository EYG suite (158 passed, 0 failed).

- 2026-12-17, delegate (close-out of goal mxpodepb-7reg7t): lattice's
  review-response items are complete - LR1-LR11 (foundation LR6/LR1/LR2
  a772aeff, LR9 6352f0a9, LR4 a073ac9c, LR5/LR3/LR7 78d8d389, LR10 531e29de,
  LR11 8fd13454); O6 marked implemented in PLAN.md §8.1. Close gates:
  `eyg script entry.eyg` 158 passed 0 failed; `bin/agent/audit.sh` exit 0;
  `bin/agent/gate.sh lattice lever` PASS (pass=3 fail=0 in 581 s wall; the
  lattice javascript target, 114 no failures, inside it). The ten-task user
  benchmark stays out of scope until the operator rules (PLAN.md §6.1); the
  large tier's gap to the 16 ms budget is a recorded finding (the LR11
  entry), not a hidden one.
