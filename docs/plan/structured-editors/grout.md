# grout — a tile-based visual editor with typed holes (milestone plan)

Level 2 of 3 (PLAN.md §4). This plan owns the work items of the editor named
`grout` (O-G1, ruled 2026-12-18): a visual editor following the tile-based editing model of
**tylr** [Moon, Blinn, Omar, TyDe '22 — local copy
`~/Downloads/tiny-tylr-tyde2022.pdf`] together with the typed-hole model of
**Hazelnut** [Omar et al., POPL '17], built by re-using the trio and the two
prototypes rather than rebuilding them. It digests the operator's "five
commitments" implementation draft; §2 records the corrections that draft needed
before it could be executed here.

**Status: DRAFT 2026-12-18 — O-G1–O-G5 ruled by the operator; expert project
review pending.** A fourth editor is a scope addition beyond the trio + two
prototypes (PLAN.md §6), so per §4 it goes to the operator before any work item
starts. 2026-12-17: **V7 (end-user UX/UI pass) added per operator instruction
and confirmed same day**; hazel-repo license/reuse mapping recorded at
`.ai-work/structured-editors/hazel-reuse-mapping.md` — operator reviewed and
approved 2026-12-17 (reference-only license mode; baseline `dev @ 0693dcaf`;
port deferred to bounded work item V0.1 at V0 start; derive-synthesized-holes
as the V0/V3 design default). Nothing from hazel has entered the tree.
2026-12-18: **the operator ruled all five open decisions** — §11 records the
ruling text verbatim; every ruling follows the delegate recommendation, with one
nuance noted there (O-G1 ruled the name only; its package-shape half stands as
recommended unless the review objects). UAT preparation landed the same day
(commit `2d24ace3`: trio task scripts in `uat-scripts.md`, the clean-install
protocol in `clean-install-checklist.md`, and the V7 script skeleton G1–G7 in
`v7-scripts.md`); the bounded first work item is specced at
`.ai-work/structured-editors/v0.1-port-spec.md`. The §4 rule still binds: no
work item starts before this plan exists **and** its Review section is filled
in — the expert project review is the next step and fills Review. Before V0
additionally needs (memo, "after ruling"): the hazel tree re-fetch (baseline
rule), the V0.1 port decision (mapping §9.1, MIT notices), and the O-G4
dependency list. Work items will be tracked in the goal task list; commit
messages name their item id (V0.1, ...).

## 1. Why this exists

The trio each probe one answer to "where does the edit happen" (PLAN.md §1);
the two prototypes (D8/O3 = B + A) each proved one half of the model this
editor wants. `holes` proved a document of IR terms with `Vacant` holes stays
legal and classifiable at every edit state (P0.3 Review: 15,849 abstract/fill +
8,282 split/refill round trips, kill signal SURVIVES). `tiles` proved a text
document partitions into delimiter tiles and shards that survive arbitrary
edits with locality (P0.4 Review: 2,856 byte-exact + 2,856 length-change corpus
edits, SURVIVES). Neither prototype has a cursor model, a selection model, a
visual surface, or types at the holes. `grout` is the synthesis: the paper of
record for structure is tylr; Hazelnut supplies the typed-hole semantics tylr's
own §5 names as future work ("sort inconsistencies much like Hazelnut allows
for type inconsistencies"); the Hazel UI (build.hazel.org) supplies the visual
vocabulary.

| source | gives | what it fixes |
|---|---|---|
| **tylr** §3 (paper of record) | three strata terms → tiles → shards; disassembly on selection; the grouter (convex/concave grout, invoked after every modification); the backpack (visible, attached to cursor, movement guided by balance) | "can only select whole terms"; "deleting does the wrong thing" |
| **Hazelnut** (via the draft; tylr §5) | holes as first-class edit targets carrying expected types; membranes (an inconsistent insertion goes *inside* a hole); errors always at a hole, never "the program is ill-typed"; the cursor is part of the edit state | top-down-only construction; "can't create from scratch" |
| **Hazel UI** | the four elements worth copying (draft §13): hexagon holes, holes panel, cursor-type readout, evaluate-around-holes result | "what do I do next" |
| **tylr study** §4.2–4.3 | three limitations to design against, not rediscover: (1) users could not insert/remove forms while holding something in the backpack; (2) a small over-selection changed which movements were permitted (Fig 10); (3) no move-past-closing-bracket-by-typing (task C-t slowdown). Positive result to protect: 36/67 backpack selections were balanced/imbalanced — inexpressible in a term-based editor — and drove the significant speedups on tasks B-m (p<0.05) and D-m (p<0.001) | the prior attempts' failure modes |

The draft's one-sentence summary survives the corrections: **make `Hole` a
node (it already is: `Vacant`), make the selection part of the state, make
every action total, and re-use what the repo already proves.**

## 2. Corrections to the prior draft (read before the rest)

The draft was written against an imagined codebase ("your two editors edited
nodes"). Seven of its load-bearing claims do not survive contact with this
repo. Each was verified against the tree on 2026-12-17. The design core —
commitments C1–C5, invariants I1–I5, the action set, properties P1–P8 — is
kept; what follows is where it is re-grounded.

| # | draft claim | repo fact | consequence |
|---|---|---|---|
| 1 | a new `Term` surface type with `to_ir`/`from_ir`; "Term is where holes and edits live"; "never derive an edit from `ir.Node`" | **Inverted for EYG.** IR is the canonical document (PLAN.md §3; ADR-001-ir-as-the-stable-interface): `Vacant` is a first-class IR node (`packages/gleam_ir/src/eyg/ir/tree.gleam:29`), and the ratified authoring channel is `Edit.Replace(path, node)` over raw IR (lattice LR8; commands.md). lattice M0's datum: 18 non-core constructors share one grammar-cell editor — no per-node code is needed for a new term type | no new term type; the document is `ir.Node` with `Vacant` holes (the holes prototype's model); the surface is lattice's sugar chains (`sugar.gleam`: record/list/case) + the text projection with the LR10 round trip `parse(to_text(p)) == p` over all 32 |
| 2 | "the previous version still has no save path" | lattice LR6: `document.open(encode(x)) == x` over all 32 (`packages/lattice/src/lattice/document.gleam`) | V6 reuses encode/open; it does not build them |
| 3 | the grouter needs convex/concave grout over an operator-precedence token stream | EYG IR is a tree with chain shapes (cons/extend/case/apply), not a token stream. Grout = `Vacant`: "always legal (Vacant fits any slot)" — the `clear` command (commands.md). Chain surgery is measured: weave W3.5 resolved 169/169 chain members over the corpus; remove 140/29 with all 29 refusals verified inherent (`f()` class) | the grouter reduces to: clear-on-delete (never orphan), chain repair via `transform.gleam`, Vacant collapse after a fill (the holes round trip already proves refill-after-abstract) |
| 4 | "re-use as much as possible … the corpus loader and the IR JSON decoder — that's it" | the reuse inventory (§5) spans morph, holes, tiles, `gleam_parser/transform.gleam`, the checker, the corpus, the navigation spec, the perf harness | the build cost drops by more than half; §8's milestones are cut against what exists |
| 5 | evaluation "goes around holes" with `Unknown` values as the minimum viable version | the interpreter currently does `ir.Vacant -> Error(break.Vacant)` (`packages/gleam_interpreter/src/eyg/interpreter/state.gleam:112`). Unknown propagation is a language-semantics change | V5 offers option A (catch the break; show stop location + partial result; no language change) vs option B (escalated: new interpreter semantics — operator decision per AGENTS.md "escalate, do not guess") |
| 6 | the Lustre web host needs a dependency decision | lustre is already a dependency of lattice and lever; morph ships `morph/lustre.gleam` bindings | no new external dependency; no escalation on this axis |
| 7 | the acceptance program "corpus `small/06_let_block`" | the real corpus has it: `editors/corpus/small/06_let_block.eyg` (14 small, 10 medium, large + realistic tiers; 32 total, D7) | the draft's acceptance test is executable as written, against the real corpus |

What the draft gets right and the plan keeps verbatim in spirit: the five
commitments (§3); "the document has a legal empty state and everything below it
is reachable by typing" — lattice's seed document already opens the root
`Vacant` and fills through the fill command (LR5); the cursor info strip as the
single highest-value UI element; "the UI calls `action.apply` and nothing else"
(= PLAN.md D4, pure cores, hosts as shells); keystroke-script tests as the
regression net for the interaction model — "the thing that actually broke last
time".

## 3. The five commitments, re-grounded

| | commitment | where it already lives | what grout adds |
|---|---|---|---|
| **C1** | the editable value is a term with holes; `Hole` is a constructor at *every* position, not just leaves | `ir.Vacant` is exactly this; the holes prototype's document; lattice renders `Vacant` as `?` (LR2) | nothing — do not rebuild it |
| **C2** | every state is typeable; an insertion whose type is inconsistent goes *inside* a hole (a membrane) rather than being rejected | the checker classifies every state with no new pass (holes `classify`: Todo reports are exactly the document's holes); mismatch reports carry the requirement origin — what the position needed before the value supplied (`gleam_analysis`) | surfacing expectations at every hole + membrane fill (V4) |
| **C3** | the cursor is part of the state; the action semantics is a total function `(state, action) → state` | morph's `#(focus, zoom)` projection + navigation, property-tested (navigation-spec.md: up-then-down identity, no dead ends, no unreachable nodes); the buffer rule: edits clear analysis, navigation keeps it (LR5/LR11) | shard-level cursor + selection ranges (V1); totality of every action over the Replace channel |
| **C4** | a selection may cut anywhere in the linear shard sequence; terms disassemble into tiles to meet it | the tiles prototype: total scan, partition invariant, locality | the shard layer over the tree projection + disassembly on selection (V0/V1) — this is the paper's own contribution and the genuinely new stratum |
| **C5** | every state is evaluable; evaluation goes *around* holes | the interpreter stops at holes with a break; lever's pipeline runs the pure slice (`run.gleam`: text → IR → value) | V5, option A or B (decision O-G3) |

## 4. Invariants I1–I5 (what is already proven vs what is new)

| | invariant | status |
|---|---|---|
| **I1** | every slot a constructor requires exists; an unfilled one is `Vacant`, never "absent" | **proven by the type** — IR constructors are total over `Expression`; there is no absent slot. lattice LR2 measured the render collisions (~250 Extend/Variable pairs + 3 String) and fixed them; injectivity is a corpus property |
| **I2** | hole ids unique within a state; filling never creates a hole except via repair | **new for grout, small** — the holes prototype fills *named* declared holes via `ir.link.fill`; grout's anonymous Vacants need an id namespace (the draft's `IDGen`) |
| **I3** | analysis always returns infer + expect per node; a mismatch is a membrane, not ⊥ | **the inference half exists** (the checker); the expect map is one table over constructor shapes (~a dozen cases — weave's type-shadow ordering for prefill, `packages/gleam_parser/src/eyg/parser/transform.gleam:81,335`, is the precedent) |
| **I4** | the document always encodes and parses as a program | **proven**: LR6 `open(encode(x)) == x` and LR10 `parse(to_text(p)) == p`, both over all 32 |
| **I5** | layout is injective: two different terms never render to the same shards | **proven over `to_text`** (LR2); the shard layout adds path + side, so P6 re-states it at shard level |

If a state satisfies I1–I5 there is nothing else that can go wrong — the draft's
point, and the property the leaf-only attempts lacked.

## 5. Reuse inventory

| asset | provides to grout |
|---|---|
| `morph` | projection + navigation (`next_vacant` = gotoHole, `move_up/down/left/right`, screen-order `next/previous`, `increase/decrease`); transformations (assign = extract-let, wrap family, delete, extend); the analysis-aware insert family (12 commands incl. `make_case`, `make_open_case`, `make_tagged`, `make_record`, `perform`, `insert_builtin`); buffer + its edit rule; picker; **lustre bindings** |
| `gleam_ir` | `Vacant`; `link.fill`; IR as the canonical document |
| `gleam_parser` | lossless CST; the lexer token stream (shard source); `transform.gleam` — the command floor: clear / insertSibling / wrapKinds / chain insertMember / removeMember / moveUp / moveDown, plus the kind list the type-shadow orders |
| `gleam_analysis` | the one checker: Todo verdicts at Vacants, declared-hole typing (`contextual.gleam`: a declared hole takes its declared type, no Todo verdict), mismatch with requirement origin. No second checker, no new pass (holes precedent) |
| `gleam_interpreter` | evaluation of the filled slice; `break.Vacant` as the stop-at-hole signal (V5) |
| `holes` | document operations: `classify`, `all_paths`, `node_at`, `replace_at`, `fill`, `abstract`, `split`, `fill_by_name`; the round-trip evidence posture |
| `tiles` | the shard layer: total scan (unmatched delimiters become `Opener`s/`Mismatch`es — the tile paradigm's incomplete state), partition invariant (`check_partition`), locality; the byte-fidelity precedent |
| `lattice` | sugar chains (record/list/case), `document.encode/open/new`, the seed document, undo/redo posture, `Vacant`-as-`?` rendering, the LR10 text round trip — re-used **by pattern**, not as a package dependency (O-G5 ruled 2026-12-18: A) |
| `weave` | the SelectionRange algebra (expand/shrink, anchored round trip 30/30); the HUD-as-one-transform-table pattern; refusals-with-reasons posture |
| trunk | the 32-program corpus (incl. `small/06_let_block.eyg`, `small/09_hole.eyg`); navigation-spec properties; the commands.md vocabulary; `editors/perf` |

No new external dependency: `lustre`, `gleam_json`, `gleam_stdlib` are already
used in-repo; every in-repo dependency follows the P0.3/P0.4 package-shape rule
(a new *external* dependency is an escalation, not a detail).

## 6. Action map

The draft's ~20 actions, all total over `(state, action) → state`, mapped to
what exists. "reuse" = existing implementation bound to keys; "new" = grout
code. The vocabulary stays the one commands.md owns — grout binds it, it does
not redefine it.

| action | source |
|---|---|
| move by shard / by tile / up / down | reuse morph navigation + the V1 shard layer |
| next / previous hole | reuse `navigation.next_vacant` (loops at the top) |
| expand / shrink / select term | reuse the weave SelectionRange algebra |
| insert char (token edit at a leaf) | reuse the lattice sugar editors / text surface |
| delete → hole, never orphan | reuse `clear` semantics (Vacant always fits); chain removal via `transform.gleam` with recorded refusal classes (weave W3.5 posture) |
| wrap (kind picker) / unwrap | reuse lattice wrap (7 kinds) / morph transformations; unwrap = replace with the selected child |
| insert sibling hole | reuse weave `insertSibling` (screen-order position) |
| insert member (field/element/arm/argument) | reuse lattice `insert_member` / the weave chain tier |
| abstract (extract let) / split | reuse morph `assign` / holes `split` (commands.md records the morph split gap; holes fills it) |
| fill (hole ← term or shape) | reuse lattice `fill` + the weave type-shadow prefill; **membrane is new** (V4) |
| case-split / decompose | reuse the morph insert family: `make_case`, `make_open_case`, `make_tagged`, `make_record` — all analysis-aware |
| suggest | **new** (V4): terms from scope whose inferred type matches the hole's expect — the checker already produces the infer map |
| backpack pick-up / put-down | **new** (V3) |
| undo / redo | reuse the buffer; extend to restore the selection too (P7) |

## 7. What is genuinely new

1. **The shard layer over the tree** (V0). Tiles derived from chain shapes
   (weave's `chain_at` classification is the precedent — 169/169 members
   resolved over the corpus); shards = tokens of the sugar rendering.
   `shards(term)` carries path + side per shard, which is what makes C4 and
   disassembly-on-selection one structure instead of two.
2. **Linear selection + the backpack** (V1/V3). Selection as a range over the
   shard sequence; pick-up/put-down with balance guidance — balanced contents
   allow free movement, imbalanced contents only traversal past balanced ranges
   (tylr §3.2). The paper's three limitations are design *requirements*: forms
   remain insertable with a non-empty backpack (or the refusal is shown, never
   silent); the balanced/imbalanced state is always visible (Fig 10's
   over-selection trap); typing a closing delimiter moves past it (C-t).
3. **Membranes** (V4). A fill whose type does not fit: the hole keeps its
   expected type, the term becomes the hole's body, and the error text lives at
   the hole, not at the file. tylr §5 names exactly this as future work; this
   is where grout goes past the paper, with Hazelnut's membrane rule as the
   spec.
4. **The visual surface** (every V). Terms as convex hexagon outlines (tylr
   Fig 4a); tiles with convex/concave tips (Fig 4b); holes as hexagons with
   `? : T` on hover; the backpack visible at the cursor; the cursor info strip
   (node kind / expected / inferred / scope — the draft's highest-value
   element); the holes panel (Hazel's). Lustre via morph's bindings.

## 8. Milestones

Each milestone names its shape, what it reuses, what is new, its learn-or-kill
signal, its acceptance evidence, and its gate (`bin/agent/gate.sh grout`, plus
corpus evidence committed per D6). Sequential; each closes with a Review entry
here before the next starts (§4 rule).

### V0 — document, projection, tile+shard view (read-only)
Document = IR with Vacants (the holes model). Projection = the sugar/text layer
with the LR10 round trip inherited. Tiles + shards per §7.1. No editing.
- **Signal:** every position of every corpus program addresses as a
  (path, tile, shard) triple; shard→path round trip over all 32.
- **Accept:** headless demo over all 32 programs; tile partition rendered; zero
  unaddressable positions.

### V1 — cursor + linear selection
The morph projection cursor; expand/shrink; shard-range selection;
move-past-delimiter-by-typing.
- **Signal (selection expressivity — the paper's own bet):** every shard range
  used in the paper's Fig 6/10 examples is expressible, and an over-selection
  visibly changes the selection's tile classification instead of silently
  changing permitted movement.
- **Accept:** P3/P4 at shard level over the corpus; every node reachable by
  expand from some shard (the draft's M1 acceptance, re-cut).

### V2 — create from nothing ← the acceptance test the prior attempts lacked
Root-hole seed (the lattice LR5 posture); the insert family + wrap kind picker
+ insertSibling/insertMember + abstract/split; type-shadow prefill.
- **Signal:** can every corpus program be built from the empty root hole with
  the action set alone? Measure buildability over all 32; record each refusal
  with its reason.
- **Accept (keystroke script, no mouse, no corpus):** construct
  `small/06_let_block.eyg` from empty; the constructed document's text parses
  to the corpus IR (the LR10 direction). Keystroke count recorded as the V6
  metric.

### V3 — delete & grout + backpack
Clear-on-delete; chain removal with recorded refusals; Vacant collapse after a
fill; the backpack with balance guidance.
- **Signal:** P5 (grout idempotent); backpack unload always reassembles
  (partition property, tiles precedent); P2 — 10,000 random action sequences of
  {move, expand, shrink, insert-char, delete, wrap, insertMember} each leave a
  state satisfying I1–I5 with `classify` returning.
- **Accept:** the draft §6 worked-example table re-cut to EYG shapes — the
  `f(4)`/`[1,2,3]`/`{name: "A", age: 31}` rows map to apply spines, cons
  chains, extend chains; the empty-document row is V2's seed.

### V4 — types at holes
The expect map (one table over constructor shapes over the checker); hole
decorations `? : T`; the holes panel; the cursor info strip; membrane fill;
case-split/decompose/suggest.
- **Signal:** every Vacant in every corpus program has an expected type or an
  honest Unknown; a wrong-typed fill produces a membrane *and* the state still
  classifies.
- **Accept:** a 12-program fixture with a hand-written expected-type golden
  table; the membrane acceptance per the draft M5 (the error names the
  mismatch; undo removes both the term and the membrane).

### V5 — evaluation around holes (decided: option A — O-G3 ruled 2026-12-18)
- **Decided — option A (no language change):** catch `break.Vacant`;
  the result panel shows the stop location plus the partial result, in lever's
  pipeline posture.
- **Escalation path — option B:** `Unknown` propagation in
  `gleam_interpreter` — a language-semantics change requiring a further
  operator decision, escalated only if A's signal fails at V5 acceptance
  (AGENTS.md: escalate, do not guess). Fill-and-resume stays out of scope
  either way (the draft's own position: "can wait for a paper").
- **Signal (A):** `let x = ? -> int_add(x, 1)` shows a meaningful stop reason,
  not a raw error; a filled program evaluates unchanged.

### V6 — persistence, history, measurement
encode/open (LR6 reuse); undo/redo extended to the selection (P7); save/load
`.eyg.json`. Perf per `editors/perf` + the LR11 W1.3 protocol (warm,
slowest-of-10, wall µs; budget asserted as ~2× measured worst, recorded-not-
asserted on stress tiers). Keystroke metrics: the V2 count, render/analysis
timings per tier.
- **Accept:** one-page finding per D6. The 10-task user benchmark **defers to
  quality.md's D9 end-user quality phase** — deferral with trigger: that phase
  opens; confirmed by the O-G2 ruling, 2026-12-18 (the draft's M8-style user
  benchmark lives in V7 / quality.md's D9 phase, not inside the plan).

### V7 — end-user UX/UI pass (added 2026-12-17 per operator instruction)

The plan must contain a pass proving grout is *useable by an end-user to
accomplish real program development* — dev testing proves the machinery is
correct under the conditions the tests construct; useability is proved by a
human finishing real tasks unaided (quality.md §1's dev/QA/UAT distinction;
D9, opened 2026-12-17, is the trio's phase — V7 is grout's instance of it and
supersedes the V6 deferral *for grout*).

- **Method:** quality.md's UAT method — task scripts written against the
  *user's* expectations, observable success criteria, a pass only if the task
  completes without outside help on a clean build; findings land in the Review
  section below with ledger ids (F-G1, ...).
- **Scripts (5–10, real program development):** build a record from the empty
  root hole; wrap an expression in a case via the kind picker; delete a term
  and restore it with undo *including the selection*; construct
  `small/06_let_block.eyg` from empty (V2's acceptance, run by a human);
  evaluate around a hole and read the stop reason (V5 option A); carry a
  selection across a delete without losing it (V1/V3). The skeleton has
  landed: `v7-scripts.md` (G1–G7, commit `2d24ace3`, 2026-12-18) — each
  script gated on the milestone that makes it executable, re-cut with concrete
  keys when the milestone lands, results recorded in its pass table.
- **Benchmark references:** build.hazel.org/dev (a working typed-hole editor:
  cursor inspector, explain-this, exercises with test feedback, command
  palette) plus the shipped lattice/lever browser UX.
- **Gate:** V7 passes before the grout plan closes (O-G2 ruled 2026-12-18:
  depth A, closed by V7); a failure blocks closure exactly as a missed
  milestone signal does.

## 9. Properties P1–P8 (reuse notes)

| | property | status |
|---|---|---|
| **P1** | projection round trip (`to_ir(from_ir(x)) == x`) | **proven as LR6 + LR10 over all 32** — inherited by depending on the same projection, not re-proved |
| **P2** | random action sequences preserve I1–I5 | new (fuzz; the holes 15,849+8,282 sweep is the precedent shape) |
| **P3** | move forward then back is identity | tree-level proven (navigation-spec); shard-level new (V1) |
| **P4** | selection of a node's shard span yields that node | weave's anchored round trip 30/30 exists; extended to shard level |
| **P5** | the grouter is idempotent | new (small) |
| **P6** | shard layout is injective | `to_text` injectivity proven (LR2); shard-level new |
| **P7** | undo restores (document, selection) exactly | the buffer rule exists; the Sel extension is new |
| **P8** | `decode(encode(doc)) == doc` | **proven** (LR6) — inherited |

Plus keystroke-script tests (the draft's regression net for the interaction
model): V2's acceptance is the first.

## 10. What we refuse to build (kept from the draft, re-grounded)

- **No new notation registry** — lattice already ships text/table/diagram;
  grout ships the text projection; registry reuse is post-grout.
- **No multi-file workspace** — weave's file tier (DefinitionProvider,
  addImport) is the home; grout consumes it later.
- **No effect-aware evaluation** — V5 is the pure slice; `perform`/`handle`
  stay editable leaves (the morph insert family has `perform`).
- **No second type checker** — `gleam_analysis` only (holes precedent: no new
  pass).
- **No mouse-first palette** — keyboard-first plus icons/menus (EYG's lesson:
  keys alone are not discoverable — lattice M2).
- **No custom diff** — post-grout.
- **No new external dependency** — the P0.3/P0.4 package-shape rule.

## 11. Operator decisions — ruled 2026-12-18

All five ruled by the operator 2026-12-18. Every ruling follows the delegate
recommendation that framed it in the decision memo
(`.ai-work/structured-editors/grout-decision-memo.md`); the ruling text is
recorded verbatim. One nuance: O-G1 ruled the name only — the recommendation's
package-shape half was not separately ruled and stands as recorded below
unless the expert review objects.

| id | decision | ruling (operator, 2026-12-18) |
|---|---|---|
| **O-G1** | name + package shape | **Name: `grout`.** Package shape stands as recommended unless the review objects: one package following the lattice pattern — pure core + Lustre app shell, javascript target, in-repo deps only. |
| **O-G2** | depth | **A (recommended).** V0–V4 + V5 option A + V6, closed by V7 (end-user UX/UI pass, operator-confirmed 2026-12-17). The draft's M8-style user benchmark lives in V7 / quality.md's D9 phase rather than inside the plan. |
| **O-G3** | evaluation around holes | **A (recommended first).** Catch `break.Vacant`; the result panel shows the stop location plus the partial result, in lever's pipeline posture. No language change. Signal: `let x = ? -> int_add(x, 1)` shows a meaningful stop reason, not a raw error; a filled program evaluates unchanged. |
| **O-G4** | relation to the prototypes | **A (recommended).** Depend on both as packages (the in-repo-dependency precedent); their property suites stay alive as gates. Absorb their code later only if a prototype is declared dead. |
| **O-G5** | lattice reuse boundary | **A (recommended).** Depend on `morph` + `gleam_parser/transform.gleam` directly; port lattice's `document.encode` or ask lattice to factor it into `gleam_ir`; do **not** depend on the lattice package — it is an app, not a library. |

Working agreement once ruled: worktree `/home/chexxor/Git/eyg-structured-editors`,
branch `feat/structured-editors` (PLAN.md §3 — one branch for the whole
effort), local commits only; gates per PLAN.md §3/§7.

## Review

*(empty — the expert project review is the next step (2026-12-18) and fills
this section; a milestone closes only when its signal is recorded here and
the Review entry is updated, per PLAN.md §4. No work item starts before this
section is filled in, per the §4 rule.)*