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
in — the expert project review arrived 2026-12-18 (verdict: approve with
changes; four blocking items B1–B4, all plan text, no re-ruling required).
All six of its minimum edits plus the N1–N7 items are applied per the Review
disposition below, so the §4 condition is now satisfied: the Review section is
filled in, and V0 may open (the operator's act). Before V0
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
| **C2** | every state is typeable; an insertion whose type is inconsistent goes *inside* a hole (a membrane) rather than being rejected | the checker classifies every state with no new pass (holes `classify`: Todo reports are exactly the document's holes); mismatch reports carry the requirement origin — what the position needed before the value supplied (`gleam_analysis`) | surfacing expectations at every hole + membrane fill (V4); the membrane is editor state, ephemeral, classified by one named function (§7.3) |
| **C3** | the cursor is part of the state; the action semantics is a total function `(state, action) → state` | morph's `#(focus, zoom)` projection + navigation, property-tested (navigation-spec.md: up-then-down identity, no dead ends, no unreachable nodes); the buffer rule: edits clear analysis, navigation keeps it (LR5/LR11) | shard-level cursor + selection ranges (V1) — one cursor, tree motions derived (§6a); totality of every action over the Replace channel |
| **C4** | a selection may cut anywhere in the linear shard sequence; terms disassemble into tiles to meet it | the tiles prototype: total scan, partition invariant, locality | the shard layer over the tree projection + disassembly on selection (V0/V1) — this is the paper's own contribution and the genuinely new stratum |
| **C5** | every state is evaluable; evaluation goes *around* holes | the interpreter stops at holes with a break; lever's pipeline runs the pure slice (`run.gleam`: text → IR → value) | V5 option A (O-G3 ruled 2026-12-18; B is the escalation path) |

## 4. Invariants I1–I5 (what is already proven vs what is new)

| | invariant | status |
|---|---|---|
| **I1** | every slot a constructor requires exists; an unfilled one is `Vacant`, never "absent" | **proven by the type** — IR constructors are total over `Expression`; there is no absent slot. lattice LR2 measured the render collisions (~250 Extend/Variable pairs + 3 String) and fixed them; injectivity is a corpus property |
| **I2** | hole ids unique within a state; filling never creates a hole except via repair | **new for grout — not small** (review N6): `Vacant` carries no id, so hole identity is editor state — a sidecar map in the editor state, remapped by every structural edit. Path-derived ids would change on every wrap, breaking hole order and P7. It couples with `Edit.Replace`'s signature (which addresses by path, not hole id). Budget: ~a day in V1. The holes prototype's named declared holes (`ir.link.fill`) do not have this problem; grout's anonymous Vacants do |
| **I3** | analysis always returns infer + expect per node; a mismatch is a membrane, not ⊥ | **the inference half exists** (the checker); the expect map is one table over constructor shapes (~a dozen cases — weave's type-shadow ordering for prefill, `packages/gleam_parser/src/eyg/parser/transform.gleam:81,335`, is the precedent). The membrane half is editor state classified by one named function, `classifyMembrane(hole, body)` (§6) — *not* a new checker pass: `classify` over the document sees a membrane-clad hole as `Vacant` and would never surface the body's type error (review B2) |
| **I4** | the document always encodes and parses as a program | **proven**: LR6 `open(encode(x)) == x` and LR10 `parse(to_text(p)) == p`, both over all 32 |
| **I5** | layout is injective: two different terms never render to the same shards | **proven over `to_text`** (LR2); the shard layout adds path + side, so P6 re-states it at shard level |

If a state satisfies I1–I5 there is nothing else that can go wrong — the draft's
point, and the property the leaf-only attempts lacked.

## 5. Reuse inventory

| asset | provides to grout |
|---|---|
| `morph` | projection + navigation (`next_vacant` = gotoHole, `move_up/down/left/right`, screen-order `next/previous`, `increase/decrease`); transformations (assign = extract-let, wrap family, delete, extend); the analysis-aware insert family (12 commands incl. `make_case`, `make_open_case`, `make_tagged`, `make_record`, `perform`, `insert_builtin`); buffer + its edit rule; picker; **lustre bindings** |
| `gleam_ir` | `Vacant`; `link.fill`; IR as the canonical document; `document.encode/open/new` — the LR6 cycle, factored out of lattice at V0.0 (2026-12-18), evidence in both homes |
| `gleam_parser` | lossless CST; the lexer token stream (shard source); `transform.gleam` — the command floor: clear / insertSibling / wrapKinds / chain insertMember / removeMember / moveUp / moveDown, plus the kind list the type-shadow orders, and the refusals-with-reasons posture; `selection.gleam` — the SelectionRange algebra (expand/shrink/select_at/enclosing), evidence in `selection_test.gleam` + `corpus_selection_test.gleam` |
| `gleam_cli` | the LSP wiring: `eyg/selectNode`, `eyg/selectionChain`, `eyg/wrapKinds` with the type-shadow ordering (`wrap_class`, `type_checks` via the checker the diagnostics run) |
| `gleam_analysis` | the one checker: Todo verdicts at Vacants, declared-hole typing (`contextual.gleam`: a declared hole takes its declared type, no Todo verdict), mismatch with requirement origin. No second checker, no new pass (holes precedent) |
| `gleam_interpreter` | evaluation of the filled slice; `break.Vacant` as the stop-at-hole signal (V5) |
| `holes` | document operations: `classify`, `all_paths`, `node_at`, `replace_at`, `fill`, `abstract`, `split`, `fill_by_name`; the round-trip evidence posture |
| `tiles` | the shard layer: total scan (unmatched delimiters become `Opener`s/`Mismatch`es — the tile paradigm's incomplete state), partition invariant (`check_partition`), locality; the byte-fidelity precedent |
| `lattice` | sugar chains (record/list/case), the seed-document posture, undo/redo posture, `Vacant`-as-`?` rendering, the LR10 text round trip — re-used **by pattern**, not as a package dependency (O-G5 ruled 2026-12-18: A). (`document.encode/open/new`, once listed here, are `gleam_ir`'s since V0.0; lattice delegates.) |
| `weave` | host of the selection/transform surface, not its owner: the vscode adapter and its LSP client consume gleam_parser's algebra and gleam_cli's wiring (the 30/30 anchored round trip was measured in weave W1.4; the code and tests are gleam_parser's, and grout depends on gleam_parser directly); the HUD-as-one-transform-table pattern (extension-side) |
| trunk | the 32-program corpus (incl. `small/06_let_block.eyg`, `small/09_hole.eyg`); navigation-spec properties; the commands.md vocabulary; `editors/perf` |

No new external dependency: `lustre`, `gleam_json`, `gleam_stdlib` are already
used in-repo; every in-repo dependency follows the P0.3/P0.4 package-shape rule
(a new *external* dependency is an escalation, not a detail).

**Prototype ownership boundary (O-G4-A, review's smaller item):** `holes/` and
`tiles/` stay owned by their existing property suites, which are gates. grout
depends on their interfaces; the changes grout needs land as additions that
keep those gates green, not as refactors for grout's convenience. If a
prototype must change shape, its own Review entry records the change in the
same commit.

## 6. Action map

The draft's ~20 actions, all total over `(state, action) → state`, mapped to
what exists. "reuse" = existing implementation bound to keys; "new" = grout
code. The vocabulary stays the one commands.md owns — grout binds it, it does
not redefine it.

| action | source |
|---|---|
| move by shard / by tile / up / down | reuse morph navigation + the V1 shard layer |
| next / previous hole | reuse `navigation.next_vacant` (loops at the top) |
| expand / shrink / select term | reuse the gleam_parser SelectionRange algebra (`eyg/parser/selection.gleam`; weave consumes it over LSP, grout depends on gleam_parser directly) |
| insert char (token edit at a leaf) | reuse the lattice sugar editors / text surface |
| delete → hole, never orphan | reuse `clear` semantics (Vacant always fits); chain removal via `transform.gleam` with recorded refusal classes (weave W3.5 posture) |
| wrap (kind picker) / unwrap | reuse lattice wrap (7 kinds) / morph transformations; unwrap = replace with the selected child |
| insert sibling hole | reuse `transform.insertSibling` (gleam_parser; screen-order position) |
| insert member (field/element/arm/argument) | reuse lattice `insert_member` / the gleam_parser chain tier (`transform.gleam`) |
| abstract (extract let) / split | reuse morph `assign` / holes `split` (commands.md records the morph split gap; holes fills it) |
| fill (hole ← term or shape) | reuse lattice `fill` + the type-shadow ordering (gleam_cli's `wrapKinds`); **membrane is new** (V4): one new function `classifyMembrane(hole, body)` attaches the verdict to the hole; the membrane itself is editor state, ephemeral, never in the document (§7.3) |
| case-split / decompose | reuse the morph insert family: `make_case`, `make_open_case`, `make_tagged`, `make_record` — all analysis-aware |
| suggest | **new** (V4): terms from scope whose inferred type matches the hole's expect — the checker already produces the infer map |
| backpack pick-up / put-down | **new** (V3.5) |
| undo / redo | reuse the buffer; extend to restore the selection too (P7) |

### 6a. One cursor (review B3 resolution)

**One cursor, not two.** The state carries a single selection, `Sel(anchor_shard,
focus_shard)` — a shard range over the layout. Every tree motion is *derived*
from it: `move_up` selects the enclosing node's first shard; `next_vacant`
scans the layout for `role=Hole` shards in document order; expand/shrink run
over shard spans via the `span(node)` definition of §8 V0. morph's navigation
property suite is re-stated over these derived motions, not kept alongside them
— a second, app-local cursor beside a tested one is exactly the failure mode of
the last build (the §2 posture). V1 builds the derived motions and the property
suite over them; nothing else moves.

### 6b. Input-mode model and key map (review B4 resolution) — fixed at V1

**No text mode.** Typing is always "token edit at the shard cursor": the text
projection renders the document but never captures keys — the conventional view
stays one glance away (Barista's rule, quality.md §5.5) but it is not an edit
surface. A keystroke is interpreted against the layout at the cursor, never
against a character buffer.

- **Typing in a hole:** the first character opens a token at the hole's shard
  (kind hinted by the expect map from V4 onward; neutral before that). The
  token commits when the cursor leaves the hole or on Enter; deleting the
  in-progress token restores the hole to `Vacant` (I2).
- **Closing-delimiter typing:** typing `)` while inside `f(4` moves past the
  delimiter — the cursor steps outside the call. This is tylr limitation 3's
  requirement (task C-t), and it is a *typing* rule: implemented as a layout
  motion, not as text surgery.
- **Enter** commits the in-progress token. **Tab / Shift-Tab** = next /
  previous hole (the `next_vacant` derivation of §6a). **Escape** abandons the
  in-progress token, then shrinks the selection to a single shard.
- **Expand / shrink** reuse weave's key bindings (`ctrl+alt+s` / `ctrl+alt+up`
  / `down` family — the algebra is reused, the keys are not invented); they
  carry into V7 as-is unless a V7 finding re-cuts them.

The key map is **fixed at V1 and frozen until V7**: V2's keystroke script is
the interaction regression net, and a key that moves afterwards stops being a
regression net. A V7 finding that demands a key change re-cuts V2's script in
the same pass.

## 7. What is genuinely new

1. **The shard layer over the tree** (V0). Tiles derived from chain shapes
   (the `chain_at` classification in gleam_parser's `transform.gleam` is the
   precedent — 169/169 members
   resolved over the corpus); shards = tokens of the sugar rendering.
   `shards(term)` carries a `(path, role)` pair per shard under the B1 rule of
   §8 V0, which is what makes C4 and disassembly-on-selection one structure
   instead of two.
2. **Linear selection + the backpack** (V1; backpack V3.5). Selection as a range over the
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
   A membrane is **editor state, not document state** (review B2): `Vacant` has
   no child slot, so the membrane record lives in the editor state
   `Ed = { doc: ir.Node, membranes: Map(HoleId, Term), sel, history }` and the
   document stays raw IR. Three consequences, decided now: (1) **ephemeral** —
   save writes IR only; the membrane body is not persisted (the `.eyg.json`
   format is not ours to extend); (2) **classified by one named function** —
   `classifyMembrane(hole, body)` (§6) attaches its verdict to the hole, because
   `classify` over the document sees a membrane-clad hole as `Vacant` and would
   never surface the body's type error; (3) **undo moves both** — term and
   membrane together, P7's business (a state pair, not a term edit).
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

### V0.0 — factoring (review N1; bounded)

O-G5-A leaves three assets without an owner: the sugar printer (`to_text`),
the SelectionRange algebra (the review text said "weave's"; the tree reading
of 2026-12-18 found it is gleam_parser's), and `document.encode/open`.
P1/P4/P8 say "inherited" — true only once someone factors them. The bullets
below were cut before that reading; each now carries its resolution, and the
Review entry of 2026-12-18 records the full disposition:

- `document.encode/open` → `gleam_ir` — **done**: factored into
  `packages/gleam_ir/src/eyg/ir/document.gleam` (the O-G5 option "ask lattice
  to factor it into `gleam_ir`"); lattice keeps thin calls into it, and new
  toolchain-level LR6 evidence lives in
  `packages/gleam_ir/test/eyg/ir/document_test.gleam`; lattice's corpus sweep
  (LR6 over all 32) now runs through the delegation unchanged.
- SelectionRange algebra → **no move needed**: it is gleam_parser's
  (`eyg/parser/selection.gleam`, evidence `selection_test.gleam` +
  `corpus_selection_test.gleam`), not weave's, and grout already depends on
  gleam_parser. §5/§6/§7/§9 attributions corrected in the same commit.
- sugar printer (`to_text`, LR10 direction) → **factoring rejected as
  unbounded**: the printer is lattice's notation chain (`notation.gleam`,
  `notations.gleam`, `cell.to_text`), coupled to lattice's Cell view model,
  and `morph` has no `eyg_parser` dependency to receive it cleanly. grout V0
  ships its own thin IR→text projection, verified through the LR10 differential
  harness pattern (dump out, `eyg parse` back). Switch trigger: lattice ever
  factors its notation into a package.
- lattice/weave keep thin calls into the factored modules; no behaviour change,
  no new dependency (all in-repo).

- **Signal:** `bin/agent/gate.sh` green on every touched package; the LR6/LR10
  suites pass in their new homes.
- **Kill:** none — factoring, not research.
- **Accept:** grout's first dependency list imports the factored modules, and
  §5's "re-use" claims point at them.

### V0 — document, projection, tile+shard view (read-only)
Document = IR with Vacants (the holes model). Projection = the sugar/text layer
with the LR10 round trip inherited. Tiles + shards per §7.1. No editing.

**Shard addressing is a `(path, role)` map, not a bijection (review B1).** The
sugar rendering is order-changing and many-to-one at the spine: `user.name` is
`Apply(Select("name"), Variable("user"))`, whose leaf tokens appear in reverse
tree order; record/list/case delimiters belong to the *chain*, not to any
single node; `{}`/`[]` render `Empty` *instead of* a token; `f()` is a spine
with a slot and no token (the W3.5 refusal class). So a shard is not "a token
at a path" — it is a `(path, role)` pair. The rule that makes every token land
somewhere: **a token's path is the innermost node or chain whose structure
requires the token; its role says which structural feature the token realises.**
Delimiters are chain properties (roles `Open`/`Close`/`Sep`/`Key`), never
nodes. Worked decomposition (the five rows the review requires):

| source | token | tile | shard path (shape) |
|---|---|---|---|
| `{name: "A", age: 31}` | `{` | record-open | `(path=outer Extend, role=Open)` |
| | `age` | field key | `(path=inner Extend, role=Key("age"))` |
| | `31` | leaf | `(path=inner Extend.value, role=Leaf)` |
| | `,` | separator | `(path=inner Extend, role=Sep)` |
| `f()` | `(` / `)` | call | `(path=Apply, role=Open/Close)`, zero inner shards |

From this, `span(node) = { s : s.path == node or s.path descends from node } ∪
{ s : s.owner-path == node }` — the shards owned by the chain are included
without pretending the chain's delimiters are nodes. This is the only
definition that makes P4 well-posed. Any token that genuinely cannot be given
one `(path, role)` under this rule is a **V0 finding** — recorded here, not
discovered at V1's review.
- **Signal:** every position of every corpus program addresses as a
  `(path, role, tile, shard)` quadruple under the B1 rule above; shard→path
  round trip over all 32.
- **Accept:** headless demo over all 32 programs; tile partition rendered; zero
  unaddressable positions.
- **Kill:** if any corpus token cannot be given one `(path, role)` under the B1
  rule, the shard stratum does not port; grout falls back to tree-level
  selection and C4 is descoped.

### V1 — cursor + linear selection
The single cursor of §6a (`Sel(anchor_shard, focus_shard)` over the layout);
expand/shrink; shard-range selection; move-past-delimiter-by-typing (§6b). The
key map is **fixed here and frozen until V7** (§6b), because V2's keystroke
script is the interaction regression net.
- **Signal (selection expressivity — the paper's own bet):** every shard range
  used in the paper's Fig 6/10 examples is expressible, and an over-selection
  visibly changes the selection's tile classification instead of silently
  changing permitted movement.
- **Accept:** P3/P4 at shard level over the corpus; every node reachable by
  expand from some shard (the draft's M1 acceptance, re-cut). P3 is proved on
  the *derived* motions of §6a, not kept alongside morph's own navigation.
- **Kill:** if the paper's Fig 6/10 selections cannot be expressed without a
  new stratum, tylr's premise does not port, and the backpack and shard layer
  are descoped.

### V2 — create from nothing ← the acceptance test the prior attempts lacked
Root-hole seed (the lattice LR5 posture); the insert family + wrap kind picker
+ insertSibling/insertMember + abstract/split; type-shadow prefill.
- **Signal:** can every corpus program be built from the empty root hole with
  the action set alone? Measure buildability over all 32; record each refusal
  with its reason. Every refusal is then classified **inherent-language** or
  **missing-action** (review N5), and the pass criterion is: the
  missing-action class is empty. A buildability number with unclassified
  refusals proves nothing.
- **Accept (keystroke script, no mouse, no corpus):** construct
  `small/06_let_block.eyg` from empty; the constructed document's text parses
  to the corpus IR (the LR10 direction). Keystroke count recorded as the V6
  metric.
- **Kill:** if a human cannot construct the acceptance program from the empty
  root hole with the action set alone, the plan's central promise (create from
  nothing) is false; stop and re-scope before V3.

### V3 — delete, grout & repair
Clear-on-delete; chain removal with recorded refusals; Vacant collapse after a
fill. The backpack is split out into V3.5 (review N3): the riskiest new thing
(all three tylr limitations are backpack findings) no longer rides with the
most necessary (delete + repair + P5/P2), so a backpack failure cannot take
down the repair gate.

**Infix operators (review N2).** Correction #3 reduces grout to `Vacant`,
which is right for node slots but not for the surface's infix operators:
deleting `+` from `x + y` would leave a `Builtin` with a dropped argument
slot — the concave-grout analogue. Rule: a builtin whose argument slot is
vacated becomes `Vacant` *in the argument slot*, spine intact. Recorded under
the existing refusal taxonomy — adjacent to, but not the same as, the `f()`
class (which is a spine with a slot and no token).

- **Signal:** P5 (grout idempotent); P2 — 10,000 random action sequences of
  {move, expand, shrink, insert-char, delete, wrap, insertMember} each leave a
  state satisfying I1–I5 with `classify` returning.
- **Accept:** the draft §6 worked-example table re-cut to EYG shapes — the
  `f(4)`/`[1,2,3]`/`{name: "A", age: 31}` rows map to apply spines, cons
  chains, extend chains; the empty-document row is V2's seed.
- **Kill:** if the grouter is not idempotent at any corpus position, or P2's
  fuzz leaves one state violating I1–I5, "every state is legal" fails and the
  tylr model does not port to EYG IR; stop.

### V3.5 — backpack (split from V3, review N3)
The backpack with balance guidance: pick-up/put-down; balanced contents allow
free movement, imbalanced contents only traversal past balanced ranges
(tylr §3.2; the paper's three limitations are design requirements — §7.2).
- **Signal:** unload always reassembles (partition property, tiles precedent)
  over a stated universe — the 32-program corpus plus the P2 fuzz generator
  (review N5); Fig 10's balanced/imbalanced range pairs classify as in the
  paper, and the 36/67 expressiveness result reproduces.
- **Accept:** the tylr study's three limitations are each demonstrated absent
  in the app: forms insertable with a non-empty backpack (or a shown refusal),
  over-selection visibly changes classification, move-past-closing-bracket-by-
  typing works (§6b).
- **Kill:** if the balanced/imbalanced pairs cannot be classified from the
  layout, or the 36/67 result does not reproduce, the backpack is descoped —
  tylr's positive result does not port — and selection stays menu-driven.

### V4 — types at holes
The expect map (one table over constructor shapes over the checker); hole
decorations `? : T`; the holes panel; the cursor info strip; membrane fill;
case-split/decompose/suggest.
- **Signal:** every Vacant in every corpus program has an expected type or an
  honest Unknown; a wrong-typed fill produces a membrane *and* the state still
  classifies.
- **Accept:** a 12-program fixture with a hand-written expected-type golden
  table; the membrane acceptance per the draft M5 (the error names the
  mismatch; undo removes both the term and the membrane — P7: a state pair).
  **Reanalysis policy (review N4):** the expect map is recomputed at every
  hole after every edit while the buffer rule clears analysis on edit — so
  reanalysis runs at edit-end, debounced, and the ceiling is ≤16 ms on the
  medium tier. Perf is not deferrable to V6: a 200 ms reanalysis breaks the
  interaction model whatever V6 measures. The cursor info strip doubles as the
  "where am I" breadcrumb (review's smaller item; node kind + expected +
  inferred + scope).
- **Kill:** if the expect map cannot be built as one table over constructor
  shapes — i.e. it needs per-node code — lattice M0's datum is wrong for holes
  and the typed-hole surface is descoped to inference-only.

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
- **Kill:** if `break.Vacant` carries no position that maps back to a hole,
  option A cannot show a stop location; O-G3 escalates to option B (operator
  decision — the escalation path of the ruling).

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
- **Kill:** if medium-tier interaction latency exceeds the V4 ceiling (≤16 ms)
  by more than 2× after the measurement pass, the visual surface is not
  interactive; stop and re-scope toward a read-mostly tool.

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
| **P4** | selection of a node's shard span yields that node | gleam_parser's anchored round trip exists (measured 30/30 in weave W1.4; code `eyg/parser/selection.gleam`, evidence `corpus_selection_test.gleam`); extended to shard level |
| **P5** | the grouter is idempotent | new (small) |
| **P6** | shard layout is injective | `to_text` injectivity proven (LR2); shard-level new |
| **P7** | undo restores (document, selection, membrane state) exactly | the buffer rule exists; the Sel extension is new; a membrane is a state pair that moves together (review B2) |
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

## 12. Operator rulings for (A)–(C) — given in session chat, 2026-12-19

Recorded here so the (C) gating ruling is inspectable in the tree, not
only asserted in commit messages. The rulings were given by the operator
in this session's chat (the transcript is the primary record; this
section quotes it verbatim and names the decision each message rules).

| decision | ruling (operator, verbatim, 2026-12-19) |
|---|---|
| (A)+(B) sign-off — the gate for (C) | "I sign-off" — after the hand-off packet (`8d68229c`) was presented and the (A) E2E re-run evidence was shown. (C) did not start before this message. |
| Visual-surface host for (C) | Browser host, as the confirmed draft's default: a browser shell over the pure grout core, driven through rendered UI by a fresh agent. |
| E2E model switch | "The strata server is not decommissioned for a bit, please use muse-local/muse-glimmer-1.5 model." — after strata returned 401 and deepinfra 402; every (C)/(D)/(E) E2E run since uses `muse-local/muse-glimmer-1.5`. |

## Review

### 2026-12-18 — expert project review (verdict: approve with changes)

The review below is reproduced as written, for the record; its six minimum
edits and the N1–N7 items are resolved in the plan text above (disposition at
the end).

I read the whole plan. Verdict up front: **approve with changes — four blocking
items must be settled before V0 opens, none of them fatal.** The corrections
table (§2) is the most valuable thing in the document and would have caught the
last build's failure. What follows is written to be pasted into the empty
**Review** section.

#### Verdict

| | Finding |
|---|---|
| **Substance** | Sound. The reuse inventory is real, not aspirational, and every "proven" claim points at evidence I can trace to a prior prototype's Review entry. |
| **Restructuring** | The inversion of my draft (IR canonical, no new `Term` type) is the right call for EYG and shrinks the work materially. |
| **Blocking** | B1–B4 below. Two are internal contradictions between a commitment and the IR ruling; two are missing models the milestones silently depend on. |
| **Condition** | None of B1–B4 requires re-ruling. All four are plan text. Resolve, then V0 opens. |

#### Blocking

**B1 — The shard→path map is not a bijection, and V0's signal assumes it is.**
Correction #1 makes the document raw IR and the surface a sugar rendering. That
rendering is *order-changing* and *many-to-one at the spine*:

- `user.name` in text is `Apply(Select("name"), Variable("user"))` — the leaf
  tokens appear in the reverse of tree order.
- `{name: "A", age: 31}` is a right-nested `Extend` chain; `[1, 2, 3]` is a
  `Cons` chain; `match x { L -> 1 }` is a `Case`/`NoCases` chain. The `{`, `}`,
  `[`, `]`, `,`, and the arm delimiters belong to **no single node** — they are
  properties of the chain.
- `{}` and `[]` stand for `Empty`, which has no token of its own; the
  delimiters render *instead of* the node.
- `f(a, b)` is an `Apply` spine; the comma sits between the two `Apply`s, and
  `f()` is the refusal class (`29` of them recorded in weave W3.5) where the
  spine has a slot and no token.

So "shard carries path + side" is not yet a definition, and V0's signal ("zero
unaddressable positions; shard→path round trip over all 32") cannot be
evaluated until it is. V1's "selection of a node's shard span yields that node"
depends on the same definition.

*Required before V0 opens:* add a worked decomposition to §8 V0 with at least
these five rows, and a rule that makes every token land somewhere (table as
reproduced in §8 V0 above), then define `span(node)` — the only thing that
makes P4 well-posed, and it lets delimiters belong to their chain without
pretending they are nodes. If a token genuinely cannot be given one path under
this rule, that is the finding — and you want it at V0, not V1's review.

**B2 — Membranes have nowhere to live.** C2 says "the term becomes the hole's
body." Correction #1 says the document is raw IR with `Vacant`. **`Vacant` has
no child slot** (`#(Vacant, Nil)`). So a membrane cannot be a document state.
It has to be editor state — `Ed = { doc: ir.Node, membranes: Map(HoleId, Term),
sel, history }` — and that decision has three consequences the plan should
state now: (1) **Persistence drops membranes.** Save writes IR; the membrane
body is lost unless you also write a sidecar (and the `.eyg.json` format is not
yours to extend). Decide: ephemeral, and say so in V4. (2) **"No new pass" is
not quite true.** `classify` sees the document; a membrane-clad hole is `Vacant`
to it, so its body's type error never surfaces. You need either a small
elaboration or a per-membrane classification call whose verdict is attached to
the hole. One function, but name it in §6 rather than discovering it in V4.
(3) **Undo must move both.** V4's accept already says "undo removes both the
term and the membrane" — good; make it P7's business, since it is a state-pair,
not a term edit.

**B3 — Two cursors, or one. Pick now.** §6 lists "the morph projection cursor"
and "shard-range selection" as separate rows. C3 says *the* cursor is part of
the state. If both exist they will disagree — which is exactly the failure mode
of the last build (an app-local model beside a tested, unused buffer). State
the reduction: **one cursor, `Sel(anchor_shard, focus_shard)` over the layout.**
Then derive every tree motion from it — `move_up` = select the enclosing node's
first shard; `next_vacant` = scan the layout for `role=Hole` shards in document
order; morph's navigation property suite is re-stated *over these derived
motions*, not kept alongside them. (The alternative — morph's `#(focus, zoom)`
canonical, shard index derived — is also fine, but P3 must then be proved on
the derived index, and expansion needs the layout anyway.) Either way, write
the sentence. Without it, V1 builds the second cursor and V2's keystroke script
encodes whichever one came first.

**B4 — The input mode model is missing.** §6 has "insert char (token edit at a
leaf) | reuse … text surface" and the refusal list has "keyboard-first plus
icons/menus", but nothing states how typing and structure interact. V2's
acceptance is a keystroke script, and a keystroke script cannot be written
without this. Decide, in one paragraph, before V1 closes: is there a *text mode*
at all, or is typing always "token edit at the shard cursor"? Typing in a hole:
does the first character open a token? Does it commit on space/close-delimiter?
Does typing `)` while inside `f(4` move past the delimiter? (V1 lists this as
tylr's third limitation as a requirement; it is a *typing* rule and has no
structural analogue.) What do `Enter`, `Tab`, `Escape` do? Which key is
"expand" and which is "shrink", and do they survive the V7 pass?
**Fix the key map in V1, not V7.** V2's script is the interaction regression
net; if the keys change afterwards, the net has to be rewritten and stops being
a regression net.

#### Non-blocking, but should be text before the relevant milestone

| # | Issue | Fix |
|---|---|---|
| **N1** | O-G5 leaves three things without an owner: the text printer (`to_text`), weave's SelectionRange algebra, and `document.encode`. P1/P4/P8 say "inherited" — true only once someone factors them into `morph`/`gleam_ir`. | Add a bounded V0.0: *factor printer + SelectionRange + encode into [package]; move LR6/LR10 evidence with the code.* Otherwise grout reimplements them and "re-use" is false. |
| **N2** | Correction #3 reduces grout to "`Vacant`", which is right for nodes but not for the surface's **infix operators**. Deleting `+` from `x + y` leaves a `Builtin` with a dropped argument slot — the concave-grout analogue. | One paragraph in V3: a builtin whose argument slot is vacated becomes `Vacant` in the argument slot, spine intact; record it under the existing refusal taxonomy (it is adjacent to, but not the same as, the `f()` class). |
| **N3** | V3 bundles the riskiest new thing (backpack: all three tylr limitations are backpack findings) with the most necessary (delete + repair + P5/P2). A backpack failure then takes down the repair gate. | Split: **V3 = delete, grout, repair** (P5, P2). **V3.5 = backpack**, signal: Fig 10's balanced/imbalanced range pairs classify as in the paper; 36/67 imbalanced selections expressible. |
| **N4** | V4 needs the expect map *at every hole* after every edit, while the buffer rule clears analysis on edit. Perf is deferred to V6 — too late; a 200 ms reanalysis breaks the interaction model whatever V6 measures. | Put the reanalysis policy (on edit-end, debounced) and a ceiling in **V4's accept** (e.g. ≤16 ms medium tier). |
| **N5** | Two signals are not falsifiable. V2: "measure buildability over all 32; record refusals" — any number passes. V3: "unload always reassembles" — over what universe? | V2 pass: *every refusal is classified inherent-language or missing-action, and the missing-action class is empty.* V3: state the universe (corpus + fuzz generator). |
| **N6** | I2 calls hole ids "new, small". They are neither: `Vacant` carries no id, so identity is sidecar or path-derived, and path-derived id changes on every wrap — which breaks hole order and P7. | Say what an id *is* (editor state, remapped by every structural edit) and note it couples with `Edit.Replace`'s signature. Roughly a day in V1. |
| **N7** | §8 preamble promises "learn-or-kill signal"; every signal below is an acceptance criterion. | Add one kill sentence per milestone — e.g. V1 kill: *if Fig 6/10 selections cannot be expressed without a new stratum, tylr's premise does not port and the backpack and shard layer are descoped.* |

Smaller: the plan has no "where am I" breadcrumb separate from the cursor-info
strip (the strip covers node kind, which is close enough — optional); and
dependency on the `holes` prototype (O-G4 A) means grout's needs will push
changes into a prototype whose suite is a gate — write the ownership boundary
down.

#### What to keep exactly as written

- **§2, the corrections table.** Seven items, each one changing a milestone.
  This is what makes the plan executable rather than a wish, and it is the part
  that should be quoted back at the next retro.
- **"`Vacant` is already the hole; do not rebuild it."** Correct, and it is
  why grout is smaller than my draft implied.
- **V2's acceptance** — build `small/06_let_block.eyg` from the empty root
  hole, keystrokes only, no mouse, no corpus. That is the gate the last build
  failed, and it is stated correctly (root-hole seed, action set alone).
- **Refusals-with-reasons carried from weave W3.5.** Turns buildability into a
  measurement instead of a pass/fail.
- **§10's six refusals** — all correct, and the effect/import boundary from the
  earlier rounds survives intact.
- **V7 with UAT scripts written now and re-cut at each milestone**, as the
  closure gate. Correct sequencing: the human is in the loop at the end of every
  milestone, not only at the end of the project.
- **Operator decisions verbatim in §11.** Good practice; the O-G3 option-A/B
  escalation path is the right shape for "escalate, do not guess".

#### Minimum edits to make the Review section non-empty

1. §8 V0: add the five-row decomposition table + the `span(node)` definition
   (B1).
2. §6 or a new §6a: one paragraph — *one cursor, tree motions derived* (B3).
3. New §6b: the input-mode model and the key map, fixed before V2's script
   (B4).
4. C2 / I3 / §7.3: membranes are editor state, ephemeral, classified by one
   named function, and undo moves both (B2).
5. A V0.0 factoring item for printer / SelectionRange / encode (N1).
6. Split V3; add the missing-action pass criterion and the kill sentences
   (N3, N5).

Everything else can be appended as it becomes relevant. With those six in, I'd
sign the Review section as **approved; V0 may open.**

---

**Disposition (delegate, 2026-12-18).** All six minimum edits are applied; every
blocker and every non-blocking item is resolved in plan text (the verdict
required no re-ruling):

1. **B1** — §8 V0 now carries the worked five-row decomposition, the `(path,
   role)` rule ("a token's path is the innermost node or chain whose structure
   requires the token"), the `span(node)` definition, and the rule that an
   unassignable token is a V0 finding; V0's signal is re-cut to the `(path,
   role, tile, shard)` quadruple; §7.1 follows.
2. **B3** — new §6a: one cursor, `Sel(anchor_shard, focus_shard)` over the
   layout; every tree motion derived; morph's property suite re-stated over the
   derived motions; V1's accept names it.
3. **B4** — new §6b: no text mode; typing is token edit at the shard cursor;
   hole-typing, closing-delimiter typing (C-t), Enter/Tab/Escape, expand/shrink
   keys; the key map is fixed at V1 and frozen until V7.
4. **B2** — §7.3: membrane = editor state (`Ed`), ephemeral, classified by one
   named function `classifyMembrane(hole, body)` (named in §6 and I3), undo
   moves both (P7 re-cut); the C2 row points at it.
5. **N1** — new V0.0 factoring item: encode/open → `gleam_ir`, printer +
   SelectionRange → `morph`, LR6/LR10 evidence moves with the code.
6. **N3/N5** — V3 split into V3 (delete, grout, repair) and V3.5 (backpack);
   V2's pass criterion is the empty missing-action class; V3.5 states its
   universe (corpus + fuzz generator).

Non-blocking: **N2** (infix-operator grout paragraph in V3), **N4** (reanalysis
at edit-end, debounced, ≤16 ms medium-tier ceiling in V4's accept), **N6** (I2
rewritten: hole identity is editor state, remapped by structural edits, coupled
with `Edit.Replace`, ~a day in V1), **N7** (a kill sentence per milestone
V0.0–V6), the prototype ownership boundary (§5), and the breadcrumb note (V4).
What the review said to keep exactly as written is untouched (§2, V2's
acceptance, the refusals-with-reasons posture, §10, V7, §11).

The reviewer's conditional signature — "with those six in, I'd sign the Review
section as **approved; V0 may open**" — is satisfied by this disposition. A
milestone closes only when its signal is recorded here and the Review entry is
updated, per PLAN.md §4. Whether and when V0 opens is the operator's act.

### Pre-V0 gates (2026-12-18)

Recorded before V0.0 opens, per the plan's working agreement.

- **Hazel re-fetch (baseline rule):** dev @
  `0693dcafde9dfc46ef202460a4809e2e25b76f07`, committed
  2026-12-17T16:20:17Z — re-fetched 2026-12-18 via the GitHub API
  (read-only), unchanged from the port-spec baseline; no port-spec row needs
  re-mapping.
- **V0.1 port status:** **deferred-with-trigger** — the operator has not ruled
  the port at V0 start (the goal constraint requires an explicit license
  ruling). Trigger: an explicit operator ruling runs V0.1 per
  `.ai-work/structured-editors/v0.1-port-spec.md` with MIT notices; until
  then the tiles-prototype pattern proceeds.
- **Dependency list (O-G4-A):** declared in `packages/grout/gleam.toml`:
  gleam_stdlib, eyg_ir, eyg_parser, holes, tiles — the V0 needs (document = IR
  with Vacants; projection; shard layer). Materialization per milestone:
  morph at V0.0/V1 (factored printer + SelectionRange, navigation),
  gleam_analysis at V4, lustre with the app shell (O-G1 shape). No new
  external dependency.
- **Skeleton:** `packages/grout/` — javascript target, pure core, package
  shape per O-G1; registered in CONTRIBUTING.md's javascript list so
  `bin/agent/gate.sh grout` covers it (the gate derives its matrix from that
  list and reports unlisted packages UNCOVERED).
- **Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 in 23 s wall
  (2026-12-18): the grout package (format/build/test) plus the EYG suite,
  which the gate pulls in when the branch diff touches `eyg_packages/`.
  First run failed `format --check`; `gleam format` fixed both files; second
  run green.

### V0.0 — factoring (2026-12-18) — CLOSED, signal green

N1's three assets were resolved by reading the tree first; two of the plan's
three moves turned out to be wrong in ways only the code could show. This
entry records what shipped, what was rejected, and the two corrections.

**Shipped — `document.encode/open` → `gleam_ir`:**

- New `packages/gleam_ir/src/eyg/ir/document.gleam`: the dag_json cycle
  (`open`/`encode`/`new`), factored out of lattice with no behaviour change;
  the module doc records the N1 provenance and the path-convention boundary
  (paths belong to the consumers; only the storage cycle is shared).
- `packages/lattice/src/lattice/document.gleam` keeps thin calls into it;
  the two imports that went with the factoring are removed; no behaviour
  change — lattice's own suite (114 tests, including the LR6 corpus sweep
  over all 32) passes through the delegation unchanged.
- New toolchain-level LR6 evidence: `packages/gleam_ir/test/eyg/ir/document_test.gleam`
  (4 tests: let-tree round trip, lambda-with-hole round trip, the Vacant seed
  opens and round-trips, garbage refused). gleam_ir suite: 52 passed on both
  beam and javascript (48 before + the 4 new; the 53rd grep hit in
  `car_test.gleam` is a commented-out declaration, not a test).

**Correction 1 — the SelectionRange algebra is gleam_parser's, not weave's.**
`eyg/parser/selection.gleam` (Path, all_paths, node_at, span_at, expand,
shrink, select_at, enclosing), evidence `selection_test.gleam` +
`corpus_selection_test.gleam`; weave's `selection.js` is the client-side LSP
controller that consumes it over the wire, and gleam_cli's lsp wiring is the
other consumer. No move was needed — grout already depends on gleam_parser.
The plan attributed it to weave in §5 (weave + gleam_parser rows), §6
(expand/shrink, insertSibling, insert-member, fill rows), §7.1 (chain_at
precedent) and §9 (P4); all are corrected in this commit, and the V0.0
section carries the resolution inline.

**Correction 2 — printer factoring rejected as unbounded.** The plan sent the
sugar printer (`to_text`, LR10 direction) to `morph`. Reading the tree:
the printer is lattice's notation chain (`notation.gleam`, `notations.gleam`,
`cell.to_text`), coupled to lattice's Cell view model, and `morph` has no
`eyg_parser` dependency — factoring it would have dragged the view layer
along or forked it, both unbounded. Resolution: grout V0 ships its own thin
IR→text projection, verified through the LR10 differential harness pattern
(dump out, `eyg parse` back). Switch trigger: lattice ever factors its
notation into a package. This supersedes the pre-V0 entry's dependency note
("morph at V0.0/V1 (factored printer + SelectionRange, navigation)").

**Gate:** `bin/agent/gate.sh gleam_ir lattice` — pass=3 fail=0 in 733 s wall
(2026-12-18): gleam_ir 52 passed on beam + javascript, lattice 114 passed on
javascript, EYG suite 158 passed / 0 failed. Pre-existing warning, not from
this work: `entry.eyg` references neither `eyg_packages/catfact` nor
`eyg_packages/spotless` — equally true on `origin/main` (both landed
unwired in a3327d21); flagged for the operator under
`invariant.entry-suite-list`, not acted on here.

**Trap recorded:** the lattice suite now takes ~8 minutes (the LR4/LR5 corpus
chain tests added 2026-12-16 dominate), so a foreground `gate.sh` over
 gleam_ir + lattice exceeds the 600 s tool ceiling — first attempt killed at
480 s mid-suite; the full run measured 733 s backgrounded. Run it
backgrounded and poll. The banked "lattice 107 s" number predates those tests.

**Kill rule:** none (factoring, not research) — nothing to evaluate.
**Accept:** grout's `gleam.toml` already imports `eyg_ir` and `eyg_parser`;
§5's re-use claims now point at the factored modules and their true owners.

### V0 — document, projection, tile+shard view (2026-12-18) — CLOSED, signal green

The read-only stratum shipped: the IR→text projection verified through the LR10
differential, the shard layer carrying B1's `(path, role)` vocabulary, and the
corpus evidence over all 32 programs. The corpus differential caught three
projection bugs the hand-built unit tests did not — the reason the sweep exists
(P0.4 Review: "both scan and locality bugs passed the hand-built unit tests and
failed only at corpus scale").

**Shipped — `packages/grout/src/grout/projection.gleam` (IR→text + shard map):**
record/overwrite/list member chains (`{k: v}`, `{k: v, ..base}`, `[a, b]`,
`[a, ..t]`), both match forms (subject-less `match {...}` = bare clause chain,
`match <s> {...}` = `Apply(chain, subject)`), `match {}` for `NoCases`,
`| otherwise`, destructuring let `let {a, b} = v` reconstructed from the
desugared `$` chain, grouped lambdas `(x, y) -> { body }`, call spines, field
access, builtins `!f(a)`, `todo`, strings (the five escapes), references
(`import "..."` + `ir.reference_to_string` for the package forms). Errors are
`Unrepresentable(what, path)` — recorded, never guessed. Deep chains are
flattened for the JS stack: the let-chain collector and the member/branch
renderers are self-tail or manually threaded (verified as `while(true)` loops
in the built JS).

**Shipped — `packages/grout/src/grout/shards.gleam`:** the shard layer —
`Role` (B1's vocabulary), `Shard` (path/owner/role/span), `span_of` (§8's
definition), `in_document_order`, `dangling_paths` (the shard→path round trip).
Every path rule is recorded in the module doc (chain delimiters → outermost
marker; call delimiters → spine root; comma → next member; destructuring
pattern tokens → the `Let("$")` node; W3.5 span-overlap not re-addressed).

**Shipped — corpus evidence:** `generate/corpus_snapshot.sh` embeds the 32
corpus sources as a Gleam module (no CLI, no new dependency);
`test/grout/corpus_test.gleam` runs the round-trip differential
(`parse→to_ir→project→re-parse→to_ir`, `dag_json` equality — IR-equivalence,
spans aside), the shard quadruple sweep (`dangling_paths` empty, spans in
bounds and disjoint, `tiles.check_partition` clean), and two headless demos
(per-program shard counts; the full `small/04_record` shard+tile render).
`test/grout/projection_test.gleam` adds 35 unit tests (exact text, role+path
shard assertions, recorded refusals, parser-built destructuring, extern desugar,
hand-built IR round trips).

**Signal — GREEN.** Every position of every corpus program addresses as a
`(path, role, tile, shard)` quadruple under the B1 rule, and the shard→path
round trip holds over all 32: the sweep reports `dangling_paths == []`, spans
in bounds and disjoint, and a clean tile partition for every program. No token
of any corpus program is unaddressable; the kill rule does not fire — the shard
stratum ports.

**Kill rule — evaluated, SURVIVES.** "If any corpus token cannot be given one
`(path, role)` under the B1 rule, the shard stratum does not port." None could
not: the sweep proves every emitted shard carries a valid `(path, role)` and
addresses a node of the original tree, and the round trip proves nothing was
dropped. Grout does not fall back to tree-level selection; C4 stands.

**Findings (recorded per §8, not discovered at V1's review):**

- **(i) extern ascription loss.** `extern x : T` carries its ascription in the
  declaration table, not the IR; the IR holds `let x = Vacant`. The projection
  renders `let x = todo` — an IR property, not a projection loss; the ascription
  is unrecoverable from the IR alone.
- **(ii) infix renders as prefix calls.** `10 subtract 3` and `subtract(10, 3)`
  are the same IR (`Apply(Apply(Variable("subtract"), 10), 3)`); the
  `let infixl ...` declaration is not in the IR. The projection renders infix as
  prefix calls — IR-equivalent, deliberately not text-equivalent.
- **(iii) destructuring span overlap (W3.5).** The pattern tokens take the
  `Let("$")` node's path; the desugared inner lets they become keep overlapping
  spans. Not re-addressed here, per the shard module doc.
- **(iv) JS-target parser stack limit is engine-dependent.** `claim` in
  `gleam_parser`'s `cst.gleam` destructures its recursive result — not a tail
  call — so it costs one stack frame per token in a child's span. On **node/V8**
  this overflows on `large/01_chain` and `large/03_tower` (verified directly
  against the built modules); on **bun/JavaScriptCore** — the gate's runtime —
  all 32 programs parse and project (evidence: the corpus sweep and the shard
  counts below). The prior session recorded this as a blocker on the strength of
  the node probe; the gate runs bun, and under bun the full 32-program
differential is covered, so no scoping was needed. Recorded for the operator as
  a trunk follow-up: make `claim` tail-recursive or iterative. It is a
  `gleam_parser` (trunk) change with its own gate, beyond V0's scope, and it was
  **not** made here. Any V7 browser host on a V8 engine inherits the limit.
- **(v) Overwrite/spread records render.** The handoff recorded spread records
  as an open gap; `{k: v, ..base}` and `[a, ..t]` now render via the Overwrite
  and Cons markers (the corpus's `medium/02`, `medium/03`, `medium/01` exercise
  both).
- **(vi) path-convention bug found and fixed.** The prepend path form
  (`[0, ..path]`) is correct only at the root; every path is now a root-first
  append (`list.append(path, [i])`), matching `ir.children`, `holes`' paths and
  `lattice.document.at`. A nested-match dangling test caught it before it shipped.

**Bugs the corpus differential caught and fixed (the sweep earning its place):**

- **(vii) match clause order.** The parser folds first-in-source outermost; the
  clause-chain peel returns members in source order, but the match peels reversed
  them a second time, rendering clauses back-to-front. Fixed by removing the
  redundant reverse; the unit test that encoded the wrong convention
  (`match_two_branches_test`) was corrected to the parser's fold in the same
  change.
- **(viii) destructuring peel ran past the pattern.** `let {name, age} = updated`
  desugars to lets over `$` followed by the rest of the program; the peel kept
  peeling into the following `let rebuilt = {...}` and refused it as "not a
  field of `$`". The pattern now ends at the first binding that is not a field of
  `$`; that binding is the continuation. The continuation is rendered at its real
  path, not the `$` node's.
- **(ix) member-chain peel broke on an Apply-shaped spread tail.** In
  `[parts.head, ..parts.tail]` the tail `parts.tail` is itself an `Apply` (field
  access), which the peel tried to read as another chain member, fell through to
  the call spine, and refused as "a list marker alone". A non-member node reached
  after peeled members is now the chain's tail.

**Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 in 26 s wall (2026-12-18):
the grout package on its javascript target (format check, warnings-as-errors
build, `gleam test --target javascript --runtime bun` — 40 passed / 0 failed)
plus the EYG suite (158 passed / 0 failed), which the gate pulls in because the
branch diff touches `eyg_packages/` (pre-existing, not this work). The beam
target was run as a cross-check (`gleam test --target erlang` — 40 passed /
0 failed); grout ships javascript-only per the pre-V0 skeleton (O-G4-A), so beam
is evidence, not a supported target. Pre-existing warning, not from this work:
`entry.eyg` references neither `eyg_packages/catfact` nor `eyg_packages/spotless`
(equally true on `origin/main`); flagged for the operator under
`invariant.entry-suite-list`.

**Corpus evidence (headless demo, gate runtime bun):** every program projects —
`small/01_arith` 25 shards … `large/01_chain` 5005 shards / 14297 bytes,
`large/03_tower` 4997 / 12195, `large/05_function_zoo` 5401 / 13630,
`realistic/03_task_tracker` 278 / 929 — with no parse failure and no refusal;
the `small/04_record` tile partition renders with 0 violations.

**Tried and rejected:** the prepend path convention (correct only at the root);
the second clause reverse in the match peels; peeling the destructuring pattern
past its first non-`$` binding; reading an Apply-shaped member-chain tail as a
chain member. The trunk `claim` fix (finding iv) is offered to the operator, not
taken here.

### V1 — cursor + linear selection (2026-12-18) — CLOSED, signal green

The single cursor of §6a shipped: one `Sel(anchor_shard, focus_shard)` over the
layout, derived tree motions, the shard-range selection of the paper's own bet,
and the key map fixed and frozen until V7. The corpus differential did its job
again — it caught a pre-existing path bug that no hand-built test had (finding
i), and it forced two performance rewrites before any of the sweep could run
(findings vi).

**Shipped — `packages/grout/src/grout/cursor.gleam`:** `Sel`, the §6a motions
(`next`/`previous` by shard, `move_up`, `expand`/`shrink`), `step_past_delimiter`
(the §6b typing-past-close rule), `next_vacant`/`prev_vacant` (the Tab motions),
and the coverage index (`coverage`/`coverage_at`: for every node, the first and
last shard it covers, as an Int-keyed trie — see finding vi). `expand` lands a
cursor on the innermost node whose span the selection's LCP path reaches; the
motions are deliberately classification-blind — the balance guidance that
consumes the classification is V3.5's backpack, not silent motion rules.
**Shipped — `packages/grout/src/grout/shards.gleam`:** `covers` factored out of
`span_of` (same predicate, reusable by the coverage index) and `at` made public
for the read-side walk. No other change.

**Signal (selection expressivity — the paper's own bet):** green.
`fig_6_10_expressibility_test` over the corpus programs: Fig 6a's balanced
argument range on `add(3, 4)` selects `"3, 4"` and classifies `Balanced`;
Fig 6b's imbalanced range selects `"(3"` and classifies `Open(n: 1)`; Fig 10's
over-selection (adding the opening paren) selects `"(3, 4"` and flips the
classification `Balanced → Open(n: 1)` — a VISIBLE change of classification, not
a silent change of permitted movement. The same over-selection on the record
braces of `small/04_record` (`{name: "Alice", age: 30`) classifies `Open(n: 1)`.
No new stratum was needed: the kill rule did not fire.

**Accept — P3 at shard level:** `p3_point_walk_test` walks every position of
every corpus program with the derived motions; green.
**Accept — P4 at shard level, corpus sweep:** the set-form sweep (post-order LCP
fold + path-trie membership, `go_p4` in `cursor_test.gleam`) over all 32 programs
records **15455 covered nodes, 68 unanchored, 329 empty-span**. Empty-span nodes
are excluded by definition (a contiguous selection cannot land on an empty span).
Every ANCHORED node passes: its span LCP either equals the node path or is a
strict extension (`is_strict_extension`) — the 68 unanchored nodes are the
recorded finding class (finding ii), counted and explained, not failures. The
hull form of P4 is NOT swept (it costs minutes on the large programs); the
mechanism is recorded and tied back in the demo instead (finding viii).
**Accept — every node reachable by expand:** `expand_reachability_test` over the
corpus, tier-capped per the corpus-selection precedent (small/ = every node;
medium/ and realistic/ = every 8th; large/ = every 1024th — finding v). A node
is reachable when it is the selection_node of its first covering shard or of
some iterate of `expand` from it; the hull-swallowed nodes are exempt, and the
exemption IS the recorded finding class (finding iii). Green after finding i's
fix. The chain climb runs on the coverage index (`climb_via`), and the walkthrough
demo ties the two together: `climb_via == cursor.expand` asserted on
`small/04_record`.
**Accept — vacancy walk:** `vacancy_walk_test` lands `next_vacant`/`prev_vacant`
on every vacant position of the corpus (the strided landing check, finding iv);
green.

**Key map — fixed at V1, frozen until V7 (§6b).** Recorded here as the contract
requires, and in `cursor.gleam`'s module doc; V2's keystroke script is the
regression net:

| key | action | derivation |
|---|---|---|
| Tab / Shift-Tab | next / previous hole | `next_vacant` / `prev_vacant` |
| Enter | commit the in-progress token | host: the token commits at the hole's shard |
| Escape | abandon the token, then shrink to one shard | host: `Sel(focus, focus)` |
| ctrl+alt+s / ctrl+alt+up / ctrl+alt+down | expand / shrink | weave's keys, reused |
| arrows / up | move by shard / move up | `next` / `previous` / `move_up` |
| typing a character | token edit at the cursor's shard | §6b: no text mode |
| typing `)` / `}` / `]` inside the group | step past the delimiter | `step_past_delimiter` |

There is NO text mode: the projection renders the document but never captures
keys; a keystroke is interpreted against the layout at the cursor.

**Kill rule — evaluated, did not fire.** The plan's V1 kill: *if the paper's
Fig 6/10 selections cannot be expressed without a new stratum, tylr's premise
does not port, and the backpack and shard layer are descoped.* Fig 6a/6b/10 are
all expressible as contiguous shard ranges with the existing vocabulary; the
tylr premise ports.

**Findings.**

i. **`parent_path` dropped the first step, not the last** (pre-existing, found
   by the reachability sweep, fixed this session). Paths are root-first, but the
   parent computation recursed on the SUFFIX, so `parent_of([1,0,0])` returned
   `[0,0]` instead of `[1,0]`. Consequences before the fix: `expand(Sel(7, 7))`
   on `small/01_arith` climbed the suffix tree and landed shard 3 instead of the
   `[1,0,0]` hull `(7, 10)`; ~100 reachability nodes failed; `move_up` and
   `expand` were both wrong wherever depth ≥ 2 mattered. Fixed to a tail-dropping
   recursion in `cursor.gleam` and the test-local `parent_of`; post-fix verified
   (`expand(Sel(7,7)) = (7,10)`, `expand(Sel(9,9)) = (4,14)` on 01_arith) and the
   full suite green. The bug predates this session's work — recorded as a V1
   suite finding, not a V1 regression.
ii. **Unanchored structural nodes** (~68 corpus-wide): no shard exists at the
    node's own path and its span does not branch (e.g. the record-desugaring
    `Apply` wrapper). Their span LCP is a strict extension of the node path.
    Under the plan's span definition the LCP always extends the node, so
    extension is the only failure class; the sweep counts unanchored nodes as
    the recorded finding and fails on anything else. The reachability exemption
    structure (finding iii) anticipates the class.
iii. **Hull-swallowed nodes** are exempt from reachability: when the contiguous
    `Sel(anchor, focus)` of a node's coverage span selects a DIFFERENT node
    (the hull swallows the node), the selection cannot land on it by construction.
    The exemption is the finding, not a hole in the proof.
iv. **`next_vacant` rebuilds the vacancy set per call** — fine for the walk
    (1 s corpus-wide with the strided landing check) but not for keystroke use.
    Trigger recorded for V2: a cached vacancy set before Tab becomes a keystroke
    motion.
v. **Suite-cost scoping:** the reachability and P4 sweeps are tier-capped
    (small/ every node; medium/ + realistic/ every 8th; large/ every 1024th),
    per the corpus-selection precedent. Uncapped P4 was >300 s and FAILING before
    the rewrites below; capped and rewritten it is 2.5 s and passing.
vi. **Performance rewrites, measured:** (a) the coverage index was a
    `Dict(List(Int), ..)` — whole-key hashing per operation made
    `large/01_chain` coverage 118 s; rewritten as an Int-keyed trie (`CovNode`),
    0.6 s, whole-corpus prepared+coverage 2.9 s. (b) The P4 sweep was a
    per-node span scan; rewritten as the post-order LCP fold, >300 s and failing
    → 2.5 s and passing. (c) `vacancy_walk` >90 s → 1 s (tier-strided landing
    check). API unchanged in all three.
vii. **The walkthrough demo** (`cursor_walkthrough_demo_test`) renders
    `small/04_record` end to end: projection, shard selection, `selection_node`,
    the expand chain, and the `climb_via == cursor.expand` tie-back.
viii. **Hull-form P4 not swept:** the hull (the minimal subtree containing a
    selection) is the right object for the delete/repair stratum, but sweeping
    it corpus-wide costs minutes on the large programs; the mechanism is
    recorded in the test module doc and tied back via the demo. Trigger for a
    future sweep: V3's delete/repair needs it at the hull level anyway.

**Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 in 33 s wall (2026-12-18):
the grout package on its javascript target (format check, warnings-as-errors
build, `gleam test --target javascript --runtime bun` — 46 passed / 0 failed,
10.92 s wall including compile) plus the EYG suite (158 passed / 0 failed),
which the gate pulls in because the branch diff touches `eyg_packages/`
(pre-existing, not this work). Beam cross-check green (`gleam test --target
erlang` — 46 passed / 0 failed); grout ships javascript-only per O-G4-A, so
beam is evidence, not a supported target. Pre-existing warning unchanged:
`entry.eyg` references neither `eyg_packages/catfact` nor
`eyg_packages/spotless` (flagged for the operator under
`invariant.entry-suite-list`).

**Corpus evidence (P4 sweep, gate runtime bun):** covered / unanchored /
empty-span per program — `small/01_arith` 15/0/0, `small/06_let_block` 16/0/0,
`small/07_two_arg` 15/0/0, `small/10_destructure` 19/4/8,
`medium/08_oldest_person` 115/8/12, `large/01_chain` 3003/0/0,
`large/02_record` 2207/2/202, `large/03_tower` 2573/0/0,
`large/05_function_zoo` 2999/1/1, `realistic/01_team_report` 118/7/16,
`realistic/03_task_tracker` 176/8/23; totals 15455/68/329 over 32 programs.

**Tried and rejected:** the `Dict(List(Int), ..)` coverage index (O(depth²)
hashing — replaced by the trie); the per-node span-scan P4 sweep (replaced by
the post-order fold); per-query reachability scans (replaced by the coverage-
index climb, tied back in the demo); sweeping the hull form corpus-wide (cost;
recorded instead, finding viii).

### V2 — create from nothing (2026-12-18) — CLOSED, signal green

The construction layer shipped: the insert family, the wrap-kind picker,
insertSibling/insertMember, abstract/split, type-shadow prefill, and the
headless command surface that turns them into keystrokes. The buildability
sweep did its job — it found one genuine action-set gap (finding iii), two
builder dispatch bugs (findings iv, v), and a commit-token state bug
(finding i), and the missing-action class is now empty with all 32 built.

**Shipped — `packages/grout/src/grout/create.gleam`:** `Refusal`
(`Inherent` / `MissingAction`, the review-N5 classification), `WrapKind` (7,
wire names in step with `gleam_parser`'s `transform.gleam`), `MemberKind`
{Record, List, Match, Argument}, `ChainKind` + `chain_kind`, `seed` (the
empty root hole — the lattice LR5 posture), `wrap`, `insert_member`,
`insert_sibling` (chains append; fixed-arity refuses), `abstract`
(extract-let = `Let(name, N, Var(name))`), `split`, the leaf family
(variable/integer/string/builtin/reference/tagged/field_access/overwrite/
empty/no_cases/hole/spread), `insert_else` (finding iii), and `token_commit`
(lexical prefill: digits→Int, quoted→String with escape-unescape,
`!name`→Builtin, `todo`→Vacant, identifier→Variable, else Inherent).

**Shipped — `packages/grout/src/grout/commands.gleam`:** the headless command
surface — `State {doc, sel, token}`, `Command` (V1's frozen motions + the
token rules + the V2 insert family), `apply` (re-projects per command; a
projection refusal is a refusal), `Key` + `interpret` + `run_script`. Landing
rule: structural insertions land at the first hole at/under the action path in
document order; leaf insertions land on the inserted leaf's own shard.

**Signal (buildability over all 32, review N5): green.**
`buildability_sweep_test` drives the builder through the corpus: **built=32,
missing-action=0, inherent=0**. The pass criterion — the missing-action class
empty — is met, and the sweep executes rather than enumerates: every built
document round-trips text→parse→IR against the corpus IR. The one genuine
action-set gap the sweep found (else-terminated match chains) was closed by
`insert_else`, not by weakening the criterion.

**Accept (keystroke script, no mouse, no corpus): green.**
`acceptance_let_block_test`: a 47-keystroke script constructs
`small/06_let_block` from the empty root hole; `count_holes == 0` (the
program is complete); the built document's projected text parses to the
corpus IR (the LR10 direction, meta cleared before compare); the keystroke
count is asserted against the script so the number cannot drift silently.
**Keystroke count: 47** — the V6 metric, recorded here as the baseline. The
script's shape is the spine fact from finding ii: the corpus call spine is
FUNC-nested (`(int_add x) 1`) while `WrapApplyFun` nests through the argument
position, so the script types the builtin leaf first, wraps, types the
argument, expands (the spine-wrapping motion), wraps again, types the next
argument, commits.

**Key map — V2 additions on top of V1's frozen §6b table** (V1's bindings
unchanged; V2's recorded as the contract requires, and in `commands.gleam`'s
module doc):

| key | action |
|---|---|
| ctrl+alt+w | wrap at the cursor (kind + label) |
| ctrl+alt+m | insert a chain member (kind + label) |
| ctrl+alt+n | insert a sibling hole |
| ctrl+alt+e | extract-let with a name |
| ctrl+alt+t | split |
| ctrl+alt+v / d / ' | insert a variable / integer / string |
| ctrl+alt+b | insert a builtin |
| ctrl+alt+r | insert a reference |
| ctrl+alt+g | insert a tagged value |
| ctrl+alt+f | insert a field access |
| ctrl+alt+o | insert a record update |
| ctrl+alt+, | insert the empty record |
| ctrl+alt+; | insert the empty match chain |
| ctrl+alt+h | insert a hole |
| ctrl+alt+. | turn a list tail into a spread |
| ctrl+alt+/ | turn a match chain's NoCases into an else branch (new in V2) |

**Kill rule — evaluated, did not fire.** The plan's V2 kill: *if a human
cannot construct the acceptance program from the empty root hole with the
action set alone, the plan's central promise (create from nothing) is false.*
The acceptance script constructs it keystrokes-only, and the sweep shows every
one of the 32 corpus programs constructible from the empty root hole with the
action set alone. The central promise holds.

**Findings.**

i. **CommitToken kept the stale token.** After a commit, the rebuild carried
   the old token into the new state, so the stale buffer concatenated
   (`f4`/`x1`/`yy` over successive edits). Fixed: the rebuild after a commit
   lands the new hole with the empty token. A state-machine bug the unit
   tests alone had not isolated; the sweep's multi-step scripts exposed it.
ii. **`move_up` is not the spine motion — `expand` is.** `move_up` lands on
   the FIRST shard of the enclosing span; shards are text-sorted tokens, so
   that is a leaf (e.g. the `!` of a builtin), not the structural node. The
   spine-wrapping motion is Expand (ctrl+alt+s): `selection_node`'s LCP
   collapses to `[]`, `cursor_path` falls back to the focus shard — the
   closing paren, whose path IS the spine node (call parens take the outermost
   Apply's path). Recorded as a motion fact; the acceptance script builds on
   Expand + WrapApplyFun rather than changing the wrap kinds' nesting
   direction, because those wire semantics must stay in step with
   `gleam_parser`'s `transform.gleam`.
iii. **Genuine action-set gap: else-terminated match chains.** 8 corpus
   programs end their match chain with an `else` expression instead of a
   `NoCases` terminator — the else expression IS the chain bottom. No action
   produced one. Closed by `insert_else` (swaps the NoCases terminator for a
   hole — the exact precedent of `insert_spread` on the list Tail), plus
   `Command.InsertElse` and the ctrl+alt+/ binding, and a builder `go_match_chain`
   walk. Found by the sweep, classified missing-action, then the criterion
   re-run: empty. Escalation not required — the action set is V2's deliverable
   defined by corpus coverage, and the precedent is in-milestone.
iv. **Builder dispatch bug: `head_of` (leftmost head) dropped receivers.**
   `build_app` dispatched on the leftmost head, so a call on a field access
   (`list.filter(f, x)`) was sent to the select-spine builder, dropping the
   receiver and the arguments. Fixed to OUTERMOST dispatch: func directly
   Sel/Tag → marker builder; func = App(Ovw..) → overwrite; else call spine.
   `head_of` deleted. Builder-side bug, not an action-set gap; recorded
   because the sweep's classification forced the distinction to be made
   explicitly.
v. **Builder leading-path drops.** `go_record_rest` / `go_list_rest` /
   `go_match_bare` dropped the leading path component (record/list/match
   member value holes are at `path ++ repeat1(depth) ++ [0,1]`; the
   spread-tail at `path ++ repeat1(n-1) ++ [1]`). Builder-side; fixed; the
   sweep's refusals named the positions, which is what the N5 classification
   is for.
vi. **Split drops the snippet; per-command re-projection costs.** `split`
   (ctrl+alt+t) extracts around the cursor but drops the snippet — recorded
   as a V3.5 trigger in the code comment. Every command re-projects the
   document; at 50-test-suite scale this is invisible, but it is the V6
   metric's baseline (finding: the keystroke count and the projection cost
   are both measured at V6, not guessed now).

**Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 unverified=0 in 33 s
wall (2026-12-18): the grout package on its javascript target (format check,
warnings-as-errors build, `gleam test --target javascript --runtime bun` —
**50 passed / 0 failed**, 11.64 s wall including compile) plus the EYG suite
(**158 passed / 0 failed**), which the gate pulls in because the branch diff
touches `eyg_packages/` (pre-existing, not this work). Beam cross-check green
(`gleam test --target erlang` — **50 passed / 0 failed**, 6.31 s wall);
grout ships javascript-only per O-G4-A, so beam is evidence, not a supported
target. Pre-existing warning unchanged: `entry.eyg` references neither
`eyg_packages/catfact` nor `eyg_packages/spotless` (flagged for the operator
under `invariant.entry-suite-list`).

**Corpus evidence:** buildability sweep over all 32 programs — built=32,
missing-action=0, inherent=0; every built document round-trips to the corpus
IR. Acceptance: `small/06_let_block` built keystrokes-only (47 keys) from
the empty root hole; projected text parses to the corpus IR; `count_holes
== 0`.

**Tried and rejected:** the right-nested acceptance script (the wrap kinds'
nesting direction matches `gleam_parser`'s `transform.gleam` and must not
drift — the script changed, not the wire semantics); `head_of` dispatch
(replaced by outermost dispatch, finding iv); weakening the sweep's pass
criterion when the missing-action class was non-empty (kept as written — the
builder was fixed instead, findings iv–v); dispatching `build_app` through
the argument position (the FUNC-nested spine fact, finding ii, is the corpus
shape, and the acceptance script walks it with Expand).

### V3 — delete, grout & repair (2026-12-18) — CLOSED, signal green

The repair layer shipped: clear-on-delete, chain removal with recorded
refusal classes, and the repair pass `grout` proved idempotent at every
corpus position. The milestone's P2 fuzz fired the kill rule on its letter
mid-session (1,477 states violated I4); the cause was located, escalated, and
ruled option A (surface-grammar extension) by the operator, which landed
inside this closure — the fuzz is green at 0 and the kill rule no longer
fires under either clause.

**Shipped — `packages/grout/src/grout/repair.gleam`:** the grouter as `Vacant`
surgery over EYG IR (plan §2, correction 3). `clear` — clear-on-delete: the
node at a path becomes `Vacant` in place; always legal (`Vacant` fits any
slot, I1), including the root (the document returns to its seed) and a
builtin's argument slot (the spine stays intact — the N2 infix rule is this
operation's consequence, not a special case). `remove_member` — removes one
member of a record/list/match/argument spine and rebuilds the spine with the
remaining members and its terminator; the innermost member wins at any depth;
the refusals carry the classes weave W3.5 measured: the `f()` class (removing
a call's sole argument leaves `f()`, which EYG refuses), the empty-match class
(`NoCases` has no arms to remove) and the else-terminated class (no known
terminator to rebuild under). `grout` — the repair pass, identity on every
state the surface produces and a fixed point everywhere. Every operation is
total over `(doc, path)`: an edit that cannot apply returns a
`create.Refusal` and the document is untouched (the holes posture — nothing
is refused halfway).

**Shipped — `packages/grout/src/grout/commands.gleam`:** `Delete` and
`RemoveMember` commands with `KeyDelete` (delete) and `KeyRemoveMember`
(ctrl+alt+minus) bindings on V2's frozen table.

**Signal — P5 (the plan's clause): green.** The sweep over all 32 corpus
programs (small/medium/realistic at EVERY position, large every 64th — the
tier cap, cost): positions=1834, refusals=800 (recorded classes, not
failures), P5 failures=0, project failures=0, grout-identity failures=0. The
391 identity failures of the intermediate state are resolved: they were
finding iii's symptom (malformed surgery results the grouter "repaired",
breaking identity), not a too-strong self-assertion; the identity claim
stands, the assertion kept.

**Signal — P2 fuzz: green, after the grammar extension.** 10,000 random action
sequences over {move, expand, shrink, insert-char, delete, wrap, insertMember}
— 5,000 from the empty root hole, 5,000 corpus-seeded (non-large) — each
leaves a state where classify returns and `parse(to_text(doc)) == doc`:
violations 0. The repair surgery is not in the fuzz's violation path (the
fuzz's Delete routes to `repair.clear`, verified at every corpus position by
P5; remove_member is not in the action set): the violating shapes were
produced by wrap/insertMember/expand/type-char over holes.

**Accept (worked-example table re-cut to EYG shapes): green.**
`worked_example_test` re-cuts the draft §6 rows: the empty-document row is
V2's seed (clear/grout/project on the seed all stay `todo`); the `f(4)` row is
the apply spine (clear the argument → `Vacant` in place, spine intact; remove
the sole argument → the `f()` class refuses); the `[1,2,3]` row is the cons
chain (clear the middle value → `Vacant` in place; remove the middle member →
the chain shrinks to `[1, 3]`); the `{name: "A", age: 31}` row is the extend
chain.

**Kill rule — evaluated; neither clause fires on the final state.** The plan's
V3 kill: *if the grouter is not idempotent at any corpus position, or P2's
fuzz leaves one state violating I1–I5, "every state is legal" fails and the
tylr model does not port to EYG IR; stop.*

- P5 clause: never fired — 0 failures at every corpus position (above).
- P2 clause: fired on its letter 2026-12-18 — 1,477 of 10,000 states violated
  I4 (headline I4b = `parse(to_text) == doc`: 1,295 silent mis-renders + 182
  parse failures + 0 refused + 0 noIR). 1,474 of the 1,477 contain `Vacant`;
  the 3 that do not are the same family. Root-caused the same session: not
  the surgery — every final state was legal IR (I1–I3 held; the failure was
  the TEXT layer). The grammar had no grouping and no `in`, so `Apply(Let, …)`
  and a let-body-then-continuation had NO unambiguous surface form; the
  projection emitted the best flat rendering it could and it could not
  round-trip. Escalated per the operator constraint ("escalate, do not
  guess"). The research agent withdrew their §3 ("B is not executable because
  I5 fails") after the T1/T2 shard-collision probe and the pairwise probe
  refuted its premise (the layout carries the path; `f(x)` sits at
  `(body, Apply)` in T1, `(fn, Apply)` in T2); they re-ruled A as a bounded
  task. The operator ruled option A 2026-12-18, recorded in the task tree's
  ruling annotation, within the three forms the task named (grouping / `in` /
  block form).
- After the extension: I4b violations **0**; I5-T text collisions **21 → 0**
  (distinct IRs 5563 == distinct texts 5563 — `to_text` is injective over the
  whole fuzz-reachable set); genuine ambiguity 0; the 175 layout-sharing groups
  are benign (the layout excludes leaf text; their texts differ). The clause
  no longer fires. The feared failure — the model does not port — was absent
  from the first principles (the IR states were always well-formed), and the
  surface gap that hid it is closed, not papered over.

**Surface-grammar extension (the kill-rule fix, option A).** Two of the three
ruled forms landed; the block form was not needed:

1. **Grouping parens** (`packages/gleam_parser`): `expression`'s LeftParen
   case is now lambda-or-grouping — `do_patterns` fails → grouping fallback
   (the group error is masked by the pattern error unless a `->` follows the
   group, so `(todo) -> { todo }` still blames the binder). Closed the
   func/argument-position family: 1,477 → 230.
2. **`in` let-continuation delimiter** (gleam_parser lexer/token/parser +
   grout printer): `let x = v in b` — an OPTIONAL delimiter; the value stops
   at the keyword (`t.In` is not a `(`/`.`/infix continuation) and the
   continuation is one expression. The layout spelling `let x = v ⏎ b` is
   unchanged, so every existing program parses identically (309 parser tests,
   zero snapshot changes). The printer emits `in` only when the tail region
   opens with `(`/`.` (`opens_with_delimiter`), so corpus text is unchanged.
   Closed the remaining 230: proved printer-unfixable by hand-trace — the
   newline-blind `after_expression` glues a `(` onto the value as an
   application (`V⏎((y) -> …)` still parses `Apply(V, Lambda)`), so no
   rendering of a flat layout-let avoids the glue; only a token that stops
   `after_expression` between value and continuation works. `in` is a new
   keyword; zero `in`-as-identifier uses in corpus/eyg_packages (grep
   verified), so the reserved-word risk is hypothetical. Documented in
   `guides/syntax.md` (Let Bindings).
3. **Printer subject grouping** (`projection.gleam`): `render_subject` groups
   colliding subjects — let-headed subjects get single parens; record/`{}`-
   headed subjects get DOUBLE parens (`({x: z})` would read as a
   destructuring-lambda pattern list; the outer `(` can never open a pattern
   list). Two further families surfaced behind the `(` glue: `match {x: z} {…}`
   (`match {` is the subject-less form) and lowercase match tags.
4. **Constructor-tag refusal** (`create.gleam`): `add_clause` refuses a
   non-constructor tag (first grapheme not uppercase, or empty) as `Inherent`
   — the grammar's clause rule reads an `Uppername`; capitalizing the tag
   would change its identity, so the refusal is the language's own boundary,
   not a missing action. The fuzz's MemberMatch generator draws uppercase tags
   (`tag_at`), the same LCG draw as before, only the label's case differs.

Convergence (logs `grammar_run1-5.log`, `in_run1-4.log`): 1,477 → (grouping)
230 → (`in`) 23 → (tag refusal + subject grouping) 1 → (double parens) **0**.

**Findings.**

i. **`spine_at` misclassification — descend the head, not the argument.**
`create.go_spine` descends the ARGUMENT position, so a call spine whose last
argument ends in Empty/Tail/NoCases was collected as a record spine. Fixed:
`spine_at` gates on `create.chain_kind(node)` — the leftmost head decides (V2
convention).
ii. **Spread records are not calls.** `{age: 31, ..person}` is
`Apply(App(Overwrite(age), 31), person)` — the old peeler read it as a 2-arg
call. Fixed with a `callee_head` gate.
iii. **`go_spine` member-shape gate.** `go_spine` collected the FUNC position
at every level as a member without checking its shape: a record member whose
value is an application chain ending in the terminator (`{admin: True({})}`)
was re-collected as its own spine, and innermost-wins surgery then removed the
MARKER, leaving the value's head in the member slot — "a record chain tail
that is not empty" at projection. Fixed with `proper_member`: a FUNC position
is collected only if it is the terminator's kind member (Extend/Empty,
Cons/Tail, Case/NoCases); anything else stops the walk. This one bug family
accounted for the 2 project refusals AND all 391 grout-identity failures;
refusals went 798 → 800 because two degenerate positions that previously
"succeeded" with malformed output now refuse honestly (inside `True({})`
value internals, not chain members — a well-formed spine's every FUNC is a
proper member by definition, so no legitimate member removal is newly refused).
iv. **Subject-match dispatch.** `App(chain, subject)` is the one node whose
match arms live in the chain part, not the subject: a member removal targeting
the subject's subtree descends into the chain to find the arm that contains it
(`repair.gleam`).
v. **Innermost-wins at any depth, and the count-carry.** `remove_member`
searches the member's subtree first at every spine — a chain inside a let's
definition, a member value or a match subject is reached by descending the
non-chain nodes, and the innermost member containing the path wins. The walk
carries the WHOLE spine's member count through the recursion; an earlier form
carried the subtree's count and the rebuild indexed against the wrong spine.
vi. **Sole-member asymmetry.** Removing a list spine's sole member yields
`Empty` (`[]` — a legal shape); removing a call's sole argument refuses as the
`f()` class (inherent). The asymmetry is the language's; recorded, not fixed.
vii. **Spread-tail refusal.** A spine whose bottom is a spread tail has no
terminator to rebuild under — recorded as a refusal class (weave W3.5's
measurement, re-cut to EYG).
viii. **Surface-grammar expressiveness gap** (the kill-rule antecedent, above).
The fuzz's universe legitimately exceeds both the corpus and the surface's
expressiveness; I4's proof (LR6/LR10) is corpus-scoped by construction. The 182
parse failures classified 182/182 as multi-expression texts with zero
angle-bracket sentinels (the 5 "binary" hits are builtin FUNCTION names —
`!string_to_binary`, `!binary_concat` — legitimate); the research agent's
"printer-only → A is a day" branch was refuted by this classification: A was
a grammar milestone (their expensive-by-necessity branch).
ix. **LCG transcription trap.** Transcribing the fuzz generator into the probe,
one `lcg_next` argument differed from `repair_test.gleam` (`after_roll` vs
`after_kind` in the InsertMember branch) — a single-token divergence that
silently changes the whole downstream LCG stream (measured: parsefail
174≠182, total 1456≠1477). Fix: diff the copied generator against
`repair_test.gleam` line by line before trusting probe counts; the generator
sections are kept byte-identical.
x. **Reverse-accumulator boundary.** The projection emits by prepending and
reverses at the end; a wrap that appended its parens to the combined
accumulator put the `(` at the whole text's start. Fix: render the wrapped
region self-contained (`render_node(head, path, [])`), wrap it, then
`list.append(region, out)`.

**Key map — V3 additions on top of V2's table** (V1/V2 bindings unchanged):

| key | action |
|---|---|
| delete | clear-on-delete: the node at the cursor becomes a hole (always legal) |
| ctrl+alt+minus | remove the chain member containing the cursor (refusals recorded) |

**Gate:** `bin/agent/gate.sh gleam_parser grout` — pass=3 fail=0
unverified=0 uncovered=0 in 304 s wall (2026-12-18): gleam_parser on its beam
AND javascript targets (format check, warnings-as-errors build, tests —
**311/311 on both**), grout on its javascript target with bun (**59/59**), and
the EYG suite (**158/0**), which the gate pulls in because the branch diff
touches `eyg_packages/` (pre-existing, not this work). Beam cross-check for
grout green (`gleam test --target erlang` — **59/59**, 27.6 s wall); grout
ships javascript-only per O-G4-A, so beam is evidence, not a supported target.
Pre-existing warning unchanged: `entry.eyg` references neither
`eyg_packages/catfact` nor `eyg_packages/spotless` (flagged for the operator
under `invariant.entry-suite-list`).

**Corpus evidence:** P5 sweep over all 32 programs — positions=1834,
refusals=800 (recorded classes), 0 failures on all three axes (idempotence,
projectability, grout identity). P2 fuzz — 10,000 sequences, violations 0
(I4b, I5-T, genuine ambiguity). Corpus snapshot — built=32, missing-action=0,
inherent=0; every built document round-trips to the corpus IR. Probes kept in
`test/` for reproducibility (governance note 1): `i4a_classify_probe` (0),
`i4b_roundtrip_probe` (re-pinned to 0 — regression guards), `i5_pairwise_probe`
(I4 re-count 0, shared texts 0, genuine ambiguity 0).

**Tried and rejected:** a printer-only fix for the 230 (proved unfixable by
hand-trace — the newline-blind `after_expression` glues a `(` onto the value;
only a token that stops the continuation works); a mandatory `in` (would churn
every existing program, the corpus and every snapshot — the optional form
keeps the layout spelling identical); capitalizing lowercase match tags
(would change tag identity — the refusal at the action is the language's own
boundary); single parens for record subjects (`({x: z})` reads as a
destructuring-lambda pattern list — double parens, because the outer `(` can
never open a pattern list); the block form (grouping + `in` closed the gap;
the third ruled form stayed unneeded); weakening P2's checked property instead
of fixing the grammar (the fuzz criterion stayed `should.equal(0)` — the
grammar was fixed).

### V3.5 — backpack (2026-12-18) — CLOSED, signal green

The backpack shipped: structure-aware cut-and-paste with the paper's balance
guidance. Pick-up vacates the maximal IR nodes the selection covers (always
legal — I1) and holds the range's shards and cut text; the document stays a
legal IR document at every state (the backpack is EDITOR state, never
document state — the V4 membrane precedent, §7.3). Put-down splices the held
text at the cursor — replacing the focus shard when its node is `Vacant` (the
fill landing), inserting before it otherwise — gated on the partition property
and on the re-parse that produces the new document. The guidance rule is the
paper's, literally: a balanced backpack moves freely; an imbalanced one may
only traverse past balanced ranges, and a refusal is recorded, never silent
(design requirement (b) — the Fig 10 trap made visible). Both paper
categories classify as in the paper (Fig 6a/6b/10 re-tested through the
backpack), the three-category expressibility reproduces over the corpus, and
every successful unload is re-checked externally (projection +
`check_partition == []`, panic otherwise). The D3 expressiveness boundary —
where tylr's tile-sequence document and grout's IR document diverge — is a
recorded FINDING, not a defect.

**Shipped — `packages/grout/src/grout/backpack.gleam` (new):**
`Backpack { contents, text }` — the picked-up shard range in document order
and its cut text (spans address the projection the range was cut from; the
document moves on, the backpack does not). `pick_up` — the surgery: the
maximal IR nodes whose span lies entirely inside the selected range are
cleared to `Vacant` (`repair.clear`; covered nodes are upward-closed, so a
covered node is maximal when its parent is not); the refusals are the empty
selection (`Inherent`). `pick_up_prepared` — the same surgery with the
document's projection and the coverage index already in hand, sharing one core
(`pick_up_range`) with `pick_up` so the two can never diverge: the
expressibility sweep picks up thousands of selections over the SAME document,
and recomputing the projection and coverage per range is `O(shards × depth)`
wasted work per range — it timed the beam cross-check out of the suite
(2026-12-18). `balance` — the held contents' classification in V1's
vocabulary: `Balanced` (no unmatched shards), `Open(n)` / `Stray(n)`
(unmatched delimiters). `can_traverse` — the guidance rule: balanced moves
freely; imbalanced only where the inclusive shard span between the two
cursor positions itself classifies `Balanced`. `put_down` — the splice plus
two gates: `tiles.check_partition == []` (the plan's signal — "unload always
reassembles") and the re-parse that produces the new document; a position
that fails either gate is a recorded refusal, the document untouched.

**Shipped — `packages/grout/src/grout/commands.gleam`:** `PickUp` / `PutDown`
commands; `State` gains `backpack: Option(Backpack)`; motions are
guidance-gated — an imbalanced backpack refuses an imbalanced traversal
(the refusal names "guided motion", never silent); the landings
`land_after_pickup` / `land_after_putdown` and the structural/leaf/rebuild
threads carry the backpack. `KeyPickUp` (ctrl+alt+p) / `KeyPutDown`
(ctrl+alt+l) on V3's frozen table. `cursor.gleam`: `bounds` made public —
pick-up surgery needs the range's index bounds, not just its shards.

**Signal — unload always reassembles: green over the stated universe** (the
32-program corpus plus the P2 fuzz generator, review N5). Two sweeps:

1. **Three-category expressibility** (the tier cap of P5's precedent, cost:
   small/ every range, medium/ every 3rd start, realistic/ every 8th, large/
   every 32nd single-shard; range lengths capped too): term 421,
   balanced-not-term 2685, imbalanced 5285; **picked up 8391 = 421+2685+5285
   — every pick lands** (the sweep panics on any `pick_up` refusal:
   expressibility is asserted, not counted). Every 3rd pick-up is unloaded at
   the first vacated slot (the fill landing): **245 reassembled** — each
   externally re-checked (the result projects and its text partitions cleanly,
   panic otherwise) — and **1369 put-down refusals recorded** (the D3
   boundary's cost, below).
2. **Unload sweep — the corpus + fuzz universe:** 500 fuzz seeds (the P2
   generator, byte-identical transcription — the LCG-trap guard), each final
   state swept at 3 ranges (start, middle, count−2, length ≤ 6): **1344 picked
   up, 150 unloaded (partition-clean, externally re-checked), 1165 refusals
   recorded**.

Put-down attempts land only where the pick-up vacated a slot; the D3
boundary's delimiter-only selections vacate nothing, so no fill landing exists
there. Refusals are recorded evidence of the boundary, never failures.

**Signal — Fig 6a/6b/10 classify as in the paper: green.** `fig_6a` — select
the applied function arguments of `add(3, 4)` (`3, 4`): `Balanced`; pick-up
vacates both arguments exactly (`add(todo, todo)`, the spine intact), the
balanced backpack moves freely where an imbalanced one is refused (Fig 10's
contrast), and put-down at the fill landing reassembles (partition-clean).
`fig_6b` — select `(3`: `Open(1)`; the D3 boundary visible (the covered leaf
vacates, the chain's own `(` stays rendered — the IR has no "chain minus its
bracket"). `fig_10` — over-selecting the opening paren flips the
classification `Balanced` → `Open(1)`, AND the permitted movement flips with
it: the same motion is free under the balanced hold and refused under the
over-selected one ("guided motion").

**Accept — the three tylr limitations each demonstrated absent (§7.2).**
(1) Forms stay insertable with a non-empty backpack: `Wrap` and `Delete` land
with the backpack held, and the hold survives — tylr's limitation 1 designed
out (the document stays legal; the backpack does not block the insert family).
(2) Over-selection is visible, not hidden: the classification flips on
over-selection and the permitted movement with it (the `fig_10` test — design
requirement (b)). (3) Move-past-closing-bracket-by-typing works while
holding: `StepPastDelimiter` steps past the group with the backpack held
(V1's mechanism unchanged — design requirement (c)).

**36/67 reproduction — structural, with the ratio caveat stated.** The
study's positive result: 36 of 67 backpack selections fell into the balanced
or imbalanced category — inexpressible in a term-based editor — and drove the
significant speedups (B-m p<0.05, D-m p<0.001). Here the three-category
STRUCTURE reproduces: all three categories occur, all are pickable, all are
unloadable at guidance-allowed positions. The RATIO does not match literally:
95% of the mechanically swept ranges are non-term (7970/8391) against the
study's 54% (36/67), because a tier-capped mechanical sweep over-samples
delimiter-crossing ranges (small/ every start, length cap 10) where the
study's 67 selections were task-driven and term-biased. What reproduces is
the expressibility result — the categories a term-based editor cannot
specify are expressible and reassemble here — not the study's exact ratio.
Recorded as a caveat, not claimed as a numeric match.

**Kill rule — evaluated; neither clause fires.** The plan's V3.5 kill: *if
the balanced/imbalanced pairs cannot be classified from the layout, or the
36/67 result does not reproduce, the backpack is descoped — tylr's positive
result does not port — and selection stays menu-driven.*

- Clause 1 (classification): cannot fire — V1's `classify` ships green and
  the Fig 6a/6b/10 pairs classify as in the paper through the backpack's own
  vocabulary (above).
- Clause 2 (36/67 reproduction): the expressibility result reproduces — all
  three categories present, every pick lands, every successful unload
  reassembles (partition-clean, externally re-checked). The imbalanced
  category's put-down reassembly is bounded by the D3 expressiveness boundary
  and RECORDED (1369/1614 fill-landing refusals in the corpus sweep) — that
  is the expressiveness cost of grout's IR-first document against tylr's
  tile-sequence document, a finding, not a kill-rule failure. The ratio
  caveat is recorded above. Within the delegated scope (design memo D3 +
  evidence-plan item 4); no operator escalation.

**Findings.**

i. **Drop-first parent/prefixes.** `parent` / `go_prefixes` originally used
`list.drop(path, 1)` — drop-FIRST — but paths are root-first (the child index
is the LAST step; `cursor.gleam`'s `parent_path` documents this as the V1
suite finding). Dropping the first step yields a suffix, and the coverage
filter then admits the wrong nodes: pick-up vacated the wrong nodes (`fig_6a`
vacated only the outer argument). Fixed with a `drop_last` helper. The V1
convention, re-measured in V3.5 — the same trap, a second time.
ii. **`dedup_paths` was quadratic.** The candidate dedup compared deep lists
pairwise — latent until fix (i) removed the early panic that had kept the
sweep away from `large/01_chain`, a 500-deep let chain whose every
single-shard selection makes ~1000 deep-path candidates per range; the
pairwise check was quadratic per range and the sweep ran ~16 minutes. Fixed
with an O(n) dict dedup keyed on the path's string encoding.
iii. **The D3 expressiveness boundary.** A delimiter shard owned by a chain
cannot be vacated alone — the IR has no "chain minus its bracket". An
imbalanced cut vacates the covered leaves and holds the FULL cut text; the
document's projection keeps rendering the chain's own delimiters. This is
where tylr's tile-sequence document and grout's IR document diverge; the
sweep measures what ports through it — expressibility yes (pick up, guided
motion, put down, reassemble), exact surgery only where the cut is
node-aligned or leaf-aligned.
iv. **`step_past_delimiter`'s last-token edge.** In `add(3, 4)` the `)` is
the document's last token, so step-past legitimately returns None (no shard
outside the group to land on) — the V1 mechanism's documented edge. The
limitation-three test's source changed to `let z = add(3, 4)\nz` and the
selection is found by role (`index_of_closer` helper + `Close` import) rather
than by index arithmetic.
v. **`todo` is a Gleam keyword.** A test variable named `todo` does not
compile (keyword); renamed to `vacant_at`. A trap for any Gleam code that
mirrors EYG's `todo` vocabulary.

**Key map — V3.5 additions on top of V3's table** (V1/V2/V3 bindings
unchanged):

| key | action |
|---|---|
| ctrl+alt+p | pick up the selection into the backpack (vacate the covered nodes; refusals recorded) |
| ctrl+alt+l | put the backpack down at the cursor (splice; gated on partition-clean + re-parse) |

**Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 unverified=0
uncovered=0 in 169 s wall (2026-12-18): grout on its javascript target with
bun (**67/67**), and the EYG suite (**158/0**), which the gate pulls in
because the branch diff touches `eyg_packages/` (pre-existing, not this work).
The pre-refactor gate run was 566 s; `pick_up_prepared` cut it to 169 s.
Pre-existing warning unchanged: `entry.eyg` references neither
`eyg_packages/catfact` nor `eyg_packages/spotless` (flagged for the operator
under `invariant.entry-suite-list`). Beam cross-check for grout green
(`gleam test --target erlang` — **67/67**, 48.5 s wall); grout ships
javascript-only per O-G4-A, so beam is evidence, not a supported target.

**Corpus evidence:** three-category table — term 421 / balanced-not-term
2685 / imbalanced 5285; picked 8391 = the sum (every pick lands); unloaded
245; refusals 1369 recorded. Fuzz-universe unload sweep — states 500; picked
1344; unloaded 150; refusals 1165 recorded. Fig 6a/6b/10 workflows green.
Both targets: javascript+bun **67/67** (2 m 23 s wall) and the erlang
cross-check **67/67** (48.5 s wall — the pre-refactor `pick_up` recomputed
projection + coverage per range and timed the beam suite out;
`pick_up_prepared` removes the recomputation and the suite passes). Probes and
`repair_test.gleam` construct `backpack: None` at every State (the fuzz is
unaffected — the backpack is always empty there).

**Tried and rejected:** drop-first prefixes (`list.drop(path, 1)` — the wrong
direction for root-first paths; `drop_last`); pairwise deep-list dedup
(quadratic per range — O(n) dict dedup on string-encoded paths); `add(3, 4)`
for the limitation-three test (the group's `)` is the document's last token —
step-past legitimately returns None; the source changed to a let-then-
continuation); gating the reassembly SIGNAL on parse rather than the
partition property (design D5: well-nested ≠ parseable in EYG — a bare `,` is
well-nested but not grammatical — and the paper's own guarantee is
"reassembled into well-nested tiles", not parse; the plan's signal names the
partition property, and put-down refusals are recorded evidence, not test
failures); a single `pick_up` entry point for the sweep (the sweep calls
`pick_up_prepared` with the projection + coverage it already holds — one
core, `pick_up_range`, shared with the public entry point so the two cannot
diverge).

### V4 — types at holes (2026-12-18) — CLOSED, signal green

The expect map shipped: every `Vacant` in a document carries an EXPECTED type —
what its position requires before the value is supplied — or the honest Unknown
(its position constrains nothing). The map is ONE TABLE OVER CONSTRUCTOR SHAPES
(the kill-rule bet, lattice M0's datum): one run of the ONE checker
(`eyg_analysis` levels-J — the same module `eyg check` and the LSP drive) per
document, then a walk over the inferred tree whose dispatch is the three
constructors `ir.children` gives sub-expression slots to (Apply func/argument,
Let definition/body, Lambda body; chain members ride Apply spines). A hole's
expectation is its inferred Mono resolved against the final bindings: a bound
variable follows to the type the position required; an unbound one is the
honest Unknown, never a fabricated type. NO node carries hand-written per-node
code — the table is the shape and the checker is the data.

Membranes shipped with it (review B2, consequence 2): a fill whose type does
not fit goes INSIDE the hole. `Vacant` has no child slot, so the membrane
record (body + verdict) is EDITOR state beside the document — the hole keeps
its `Vacant` and its expected type, the body and the checker's verdict attach
to the hole, and the error text lives AT the hole, never "the program is
ill-typed" (I3: a mismatch is a membrane, not ⊥). The verdict is attached by
ONE named function — §6's `classifyMembrane`, shipped as
`membrane.classify(doc, hole, body)` (the plan's signature elides the document,
but a hole's requirement comes from its position in the document): fill the
body into a copy, run the ONE checker, read the diagnostic the fill introduced
against the unfilled document's baseline. `classify` over the bare document
would see a membrane-clad hole as `Vacant` and never surface the body's error —
hence the per-membrane call, not a new pass. The document stays raw IR at every
state, so it still classifies after a membrane fill (the signal's second
clause, tested on the command surface).

**Shipped — `packages/grout/src/grout/expect.gleam` (new):** `expect_all` /
`expect_at` / `render` / `is_unknown`. `expect_all` runs `infer.check(pure(),
doc)` once and walks the inferred tree; `child_slots` is the table (Apply
func/argument, Let definition/body, Lambda body — the three constructors
`ir.children` gives sub-expression slots to). A `Vacant`'s expectation is its
annotated Mono `binding.resolve`d: `t.Var` → `Unknown`, anything else →
`Expected(typ)`; `render` is the `? : T` decoration's vocabulary (the same
`debug.render_type` the CLI shows). `Error(ir.Reference)` carries the
`Lookup` an import stops on — the SAME boundary `eyg check` and the LSP carry,
the host's concern to resolve, recorded not hidden.

**Shipped — `packages/grout/src/grout/membrane.gleam` (new):** `Verdict {
Fits, Mismatch(supplied, required), Rejected(reason) }`, `Membrane { body,
verdict }` — ONE state pair, undo removes both together (review B2,
consequence 3) — and `Membranes`, the hole-path-keyed map (V4 depth: HoleId
assignment and remapping under structural edits are V6's D4; the coupling is
recorded, not pretended away). `classify` is the one named function: baseline
non-Todo reports of the unfilled document, fill, re-check, and the verdict
comes from the diagnostic the fill introduced (count delta; the first
`TypeMismatch` → `Mismatch` in the checker's own supplied/required order; any
other introduced diagnostic → `Rejected` with the checker's reason text).
Ephemeral: save writes IR only (review B2, consequence 1 — the `.eyg.json`
format is not ours to extend). `attach`/`get`/`detach`/`is_fit`/`render` are
the editor's handles.

**Shipped — `packages/grout/src/grout/commands.gleam`:** `State` gains
`membranes: Membranes` (editor state, never document state — the §7.3
precedent the backpack already followed); the `FillWith(body)` command — a
body that FITS is accepted (the hole becomes the term, no membrane); a body
that does not fit keeps the document's hole and attaches the membrane record,
the cursor staying on the hole; `KeyFillWith` ctrl+alt+u. Membranes thread
through every helper and every State construction (the V3.5 wiring, a second
time); the refusals are the language's own (fill lands at a hole; the pure
context stops at a reference).

**Shipped — `packages/grout/gleam.toml`:** `eyg_analysis = { path =
"../gleam_analysis" }` — an in-repo path dependency, NOT a new external
dependency (the plan's reuse inventory lists gleam_analysis as provided to
grout; recorded per O-G4-A).

**Signal — every Vacant has an expected type or an honest Unknown: green.**
The corpus sweep (expect_test): 32 programs — 29 checked in the pure context,
3 at the import boundary (realistic/, `Lookup` — the `eyg check`/LSP boundary,
not a defect), 0 parse failures, 0 no-IR; every hole of every checked program
classified (the corpus's own 3 holes are unconstrained → Unknown; the corpus
is complete programs). The mechanism is pinned on shapes: builtin argument →
Expected(Integer); unconstrained hole → Unknown; list element → Expected;
root hole → Unknown.

**Signal — a wrong-typed fill produces a membrane AND the state still
classifies: green** (membrane_test, 8 tests, on the command surface).
`FillWith("hello")` at the Integer hole of `!int_add(todo, 1)`: the membrane
record carries `Mismatch(supplied: "String", required: "Integer")` — the
error names the mismatch, AT the hole (`render`: "type error at hole: supplied
String, hole requires Integer"); the document never moved (the hole keeps its
`Vacant` and its expected type — `expect_at` still returns Expected(Integer)
after the fill); the fitting control (fill `42`) takes the document and
creates no membrane; an unbound-name fill is `Rejected` with the checker's own
reason; fill at a non-hole refuses ("fill lands at a hole"), state untouched.

**Accept — the 12-program golden fixture: green, exact.** The table is
HAND-WRITTEN from the language's semantics (what each position requires), not
read from the map; the map matches it exactly — 12/12 programs, every hole's
path and rendered type (expect_fixture_test). The fixture pins two semantics
that are properties of the ONE checker, not of the map: (1) a `let`-bound
definition hole is the honest Unknown even when the body uses the name as an
integer — the checker's let rule GENERALIZES the definition
(`binding.gen(close(...))`), so the hole's own variable is closed at the let
and every use instantiates a fresh copy; the constraint never flows back into
the hole's annotation. (2) A hole in the CALLEE position expects a partially
constrained function: `todo(1)` requires `(Integer) -> ?` — the position
demands a function taking Integer, the result stays free.

**Accept — the membrane acceptance per the draft M5 (v7-scripts G7): green.**
The error names the mismatch at the hole (above); undo removes BOTH the term
and the membrane — `detach` removes the record (body + verdict, ONE state
pair) and the document never moved, so the state pair (document, membrane
state) is exactly what it was before the fill (membrane_test:
`undo_removes_term_and_membrane_test`). The full history — selection +
membrane state through every edit — is P7/V6's business; V4 demonstrates the
state-pair property at V4 depth.

**Reanalysis — ≤16 ms on the medium tier: green (worst observed 9.05 ms,
ceiling headroom 6.95 ms).** The reanalysis unit is the full edit-end pass:
source text → IR → expect map (the ONE checker, once). Protocol per
editors/perf: warm (one discarded pass), then 20 measured passes, slowest-of-
N, wall time (v4_reanalysis_probe, kept in the suite so the claim stays
re-runnable — governance note 1; it asserts the structural claim — every
medium program reanalyseds — and prints the wall numbers; a timing assertion
under an arbitrary host load would fail the gate on the load, not on the
ceiling). First measurement: worst 9.05 ms (medium/05_string_join — an
outlier, 3× the next-slowest in that run; the gate run measured the same
program at 1.62 ms, so the outlier is a GC/load blip, recorded as finding
(v)); the rest 0.54–3.63 ms across the two runs. Both runs' worsts are under
the ceiling.

**Kill rule — evaluated; does not fire.** The plan's V4 kill: *if the expect
map cannot be built as one table over constructor shapes — i.e. it needs
per-node code — lattice M0's datum is wrong for holes and the typed-hole
surface is descoped to inference-only.* The map IS one table: `child_slots`
dispatches on the three constructors with sub-expression slots, the walk is
~20 lines, and every expectation is read from the checker's own resolved
output — no node, builtin, or shape carries hand-written per-node code
(the golden fixture's 12 shapes include the two surprises — let
generalization, callee-position partial constraint — and the table handled
both without a special case). Lattice M0's datum is right for holes.

**Findings (recorded, not defects):**
(i) **let generalization and hole decorations.** `let x = todo` used as an
integer decorates `? : Unknown`, because the checker's HM let rule closes and
quantifies the definition's variable; uses instantiate copies. Honest to the
checker — but a user reading the decoration would expect `? : Integer`. A
use-constrained decoration for let holes is a checker/let-rule question
(flow-based typing vs HM generalization), not an expect-map fix. Trigger: the
first real-host UAT pass reports it, or a surface milestone needs it.
(ii) **Bare-expression lambda bodies do not parse.** `(x) -> todo` fails
(MissingArrow); the block body `(x) -> { todo }` parses. A surface-grammar
property (the lambda body is a block); the fixture's lambda entries use block
bodies. Recorded because the fixture's 09 candidates hit it.
(iii) **Left-nested curried spines.** `!int_add(!int_add(todo, 1), 2)` puts
the hole at `[0, 1, 0, 1]`, not `[0, 0, 1]` — `f(a, b)` is
`Apply(App(f, a), b)`, so a nested call sits at the func slot's ARGUMENT.
Pinned by the fixture.
(iv) **Membrane attribution on dirty documents.** The verdict reads the
diagnostic the fill introduced via the non-Todo count delta; on a document
that already carries errors, the first report need not be the fill's. The
membrane acceptance and every corpus program are clean (baseline 0), where
attribution is exact; a dirty-document attribution (report-set diff) is
recorded as V6+ work if a surface needs it.
(v) **Reanalysis outlier.** medium/05_string_join measured 9.05 ms slowest-
of-20 in one run and 1.62 ms in the next — under the ceiling either way, but
the 3× spread is a GC/load blip on an otherwise 0.5–3.6 ms tier. Recorded so
a future 9 ms reading is not mistaken for a regression.
(vi) **The gate's javascript branch did not chain build and test.**
`bin/agent/gate.sh` ran `gleam build --warnings-as-errors` and
`gleam test --runtime bun` as separate statements in the js branch (the beam
branch chains them with `&&`), so a build-only failure slipped through as
PASS — the V4 gate's first run caught exactly that (an unused-import warning
failed the build; the test step passed; the summary said PASS). Fixed in this
commit: the js branch chains (`build && test`), matching the beam branch and
the gate's own fail-closed contract. Recorded because the definition-of-done
tool changed.

**Deferred (contract-secondary; triggers named).** The visual surfaces —
`? : T` hole decorations on shards, the holes panel, the cursor info strip,
`suggest` — consume the expect map but are not in the V4 task contract (the
goal's verified contract: fixture, membrane acceptance, reanalysis ceiling,
kill rule, Review entry). The data and text are shipped (`expect_all`,
`render` — the decoration's vocabulary); the panel needs HoleId (V6's
remapping suite), the info strip needs scope from the checker's environment,
`suggest` needs scope enumeration. Trigger: V6's State integration or the
first real-host UAT pass (V7), whichever comes first — whichever needs them
builds them, and the trigger is re-checked here at V7 closure.

**Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 unverified=0
uncovered=0 in ~175 s wall (2026-12-18): grout on its javascript target with
bun (**82/82**), and the EYG suite (**158/0**), which the gate pulls in
because the branch diff touches `eyg_packages/` (pre-existing, not this work).
The first gate run of this milestone exposed finding (vi) — the js branch's
unchained build — and was re-run after the fix. Pre-existing warning unchanged:
`entry.eyg` references neither `eyg_packages/catfact` nor
`eyg_packages/spotless` (flagged for the operator under
`invariant.entry-suite-list`).

**Corpus evidence:** the expect map over all 32 corpus programs (29 checked,
3 at the import boundary, 0 parse failures, 0 no-IR); the 12-program golden
fixture (hand-written table, exact match); the membrane acceptance on the
command surface (8 tests); the reanalysis probe over the medium tier (10
programs × 20 measured passes, slowest-of-N, wall). Suite 82/82 js+bun.

**Tried and rejected:** a structural expect map that reads builtin signatures
per slot (the design memo's D2 sketch — superseded: the checker's resolved
Mono already carries the position's requirement through unification; a second
signature lookup would duplicate the checker's data and re-introduce per-builtin
code, which is exactly what the kill rule forbids); filling the document on a
membrane fill (review B2 — a membrane-clad hole must stay `Vacant` to the
classifier so the body's error never surfaces as a file-level diagnostic; the
hole keeps its expected type and the body lives in editor state); a timing
assertion on the 16 ms ceiling (host load would fail the gate on the load,
not on the ceiling — the probe asserts the structural claim and prints the
wall numbers); a general `Undo` command at V4 (history and the buffer are
V6's; a half undo is worse than none — the acceptance demonstrates the
state-pair property with `membrane.detach`); HoleId at V4 (path keys at V4
depth; the full remapping suite is V6's D4 — recorded, not silent); the
`? : T`/panel/strip/suggest surfaces (contract-secondary; triggers named
above).

### V5 — evaluation around holes (2026-12-19) — CLOSED, signal green

The result panel shipped, option A (O-G3 ruled 2026-12-18: no language
change). `result.run(doc)` evaluates the document through the interpreter's
own pure entry point — `eyg/interpreter/expression`'s `execute`, the same
entry lever's M0 pipeline uses (text → IR → value) — and renders every
outcome for a reader: a value becomes `Completed`; `break.Vacant` becomes
`Stopped` (the stop location, the reason in the interpreter's own vocabulary,
the partial result, and the frame the break's stack names); any other break
becomes `Failed`, named the same way — the LR-L2 posture: an output-directed
editor's failure must teach, never read "evaluation failed". The panel is
DERIVED, never stored — the shard layout's posture carried into evaluation:
the host calls `run` on demand; nothing in `State` moves.

**Shipped — `packages/grout/src/grout/result.gleam` (new):** `Panel {
Completed, Stopped, Failed }`, `Stop { location, reason, hint, partial,
context }`, `Location { TheHole(path), OneOfMany(holes), Unattributed }`,
`Failure { reason, hint }`; `run` and `render` (the headless surface's text —
the E2E harness and the V7 scripts read it). The hole walk is the V4 expect
map's shape: one table over `ir.children` slots (Apply func/argument, Let
definition/body, Lambda body; chain members ride Apply spines), no per-node
code — minus the checker (the walk needs no types, only the constructor
shapes). The partial result is the env at the break: the bindings the run
established before it stopped, in source order, rendered with the
interpreter's own `inspect`. The frame context is the break's stack: the six
continuation frames, each named the way a reader reads it ("the definition
of x", "a call", "an effect handler"); `Empty` names nothing (the root
hole). `Unattributed` is the totality case — unreachable per the
interpreter's own source (the only `break.Vacant` comes from a `Vacant` the
document carries), rendered, never guessed, never crashed.

**Shipped — `packages/grout/test/grout/result_test.gleam` (new):** 10 tests —
the signal stop (reason, hint, location, frame, partial), the partial result
on a mid-run stop (`x = 1` bound when the body's hole broke), the multi-hole
boundary (count + frame, no guessed path), the root hole (the empty document
stops — the panel names it, it is not "no value"), the filled program
evaluating unchanged, the V4+V5 round (fill-then-run completes with the
value), the non-hole stop named in the interpreter's vocabulary, the render
text, the kill rule's datum pinned, and the corpus sweep (every panel
well-formed; counts printed, not asserted — V4's governance note 1).

**Shipped — `packages/grout/gleam.toml`:** `eyg_interpreter = { path =
"../gleam_interpreter" }` — an in-repo path dependency, NOT a new external
dependency (the plan's reuse inventory lists gleam_interpreter as provided to
grout — §7's table: "evaluation of the filled slice; `break.Vacant` as the
stop-at-hole signal"; recorded per O-G4-A, the V4 `eyg_analysis` precedent;
`loam` already carries the same path dep).

**Signal — a meaningful stop reason, not a raw error: green.** The plan's
signal example, in the corpus's spelling (`let x = todo` newline
`!int_add(x, 1)`): the run stops with `reason: "tried to run a todo"` and
`hint: "replace the todo with an expression before running the program"`
(`simple_debug`'s own vocabulary — the same text the CLI's reports carry),
the stop location `TheHole([0])` (the hole's path — the let's definition
slot), the frame "the definition of x" (the break's stack names it), and the
partial result honest: `[]` — the run stopped before any binding. The
filled program evaluates unchanged: `let x = 1\n!int_add(x, 1)` →
`Completed("2")` — the interpreter was not touched (option A's
no-language-change clause; `expression.execute` is the entry lever already
used, so "unchanged" is structural, not asserted).

**Kill rule — evaluated; does not fire.** The plan's V5 kill: *if
`break.Vacant` carries no position that maps back to a hole, option A cannot
show a stop location; O-G3 escalates to option B.* The datum's facts, verified
this session: (1) `break.Vacant`'s ONE source is `state.gleam`'s `eval`
(`ir.Vacant -> Error(break.Vacant)`); (2) the break carrier `state.Debug`
tags the reason with the meta of the node that broke, plus the env and the
stack at the break; (3) grout's document is `ir.Node(Nil)`, so the meta
carries NO position — the literal antecedent holds. But the consequent —
"option A cannot show a stop location" — does not: the location is
attributable. A document with exactly one hole stopped at that hole, soundly
(the break can only come from the one `Vacant` the document carries — the
signal's `TheHole([0])` is exact); a document with several holes reports the
count and the frame rather than guess a path — the recorded boundary, not a
failure to show. The signal shows a stop location; the kill rule's falsum
did not occur, and O-G3 option A stands. The datum is PINNED by a test
(`break_carries_no_position_datum_test`): an interpreter that starts carrying
a position fails the test, and the attribution upgrades with it.

**Findings (recorded, not defects):**
(i) **The break's meta is Nil; attribution is by hole count.** Grout's
document carries no positions, so the stop location is the hole count's
consequence, not the break's datum. A precise multi-hole location needs
positions on the document (a V6+ datum — encode/open is V6's) or O-G3 option
B. Trigger: the first real-host UAT pass that needs it, or a surface
milestone that does.
(ii) **The corpus stops at two programs, not one.** `small/09_hole` (a `todo`
in a lambda body) and `medium/10_extern` — `extern` desugars to a Vacant
binding (the projection's own record), so an extern program type-checks
(the ascription carries the type) yet STOPS at evaluation: the hole is real
at runtime. Honest — the panel says so; binding externs is the host's
concern (the CLI's loam runtime does it; grout's pure slice does not).
(iii) **Node runtime: the sweep joins the existing node-incompatible set.**
`corpus_sweep_test` overflows node's stack on the corpus's deep recursion —
the same class as the 12 pre-existing failures (the V4 state measures 70
passed / 12 failed on node; this commit 79/13, the 13th being the new
sweep). CONTRIBUTING's loop is bun, where the suite is 92/92; node is in no
loop. Recorded so a future node failure is not mistaken for a V5 regression.
(iv) **`gleam test` with no flags runs the package's default target —
javascript, on node** (grout's `gleam.toml` says `target = "javascript"`),
not beam: this session's first "cross-check" was a node run until the
mistake was seen. The beam cross-check needs the explicit
`--target erlang`. Recorded because a misread run is a false claim.

**Deferred (contract-secondary; triggers named).** The panel's VISUAL
surface — where the rendered text lives in the editor — is V7's UX pass (the
text and the data are shipped for the headless surface). Reference resolution
and effect handling in the panel are §10's pure slice — an importing program
stops at `break.UndefinedReference` and a performing program at
`break.UnhandledEffect`, both named honestly; resolving them is the host's
concern. Trigger: V7 UAT or the first surface milestone that needs either.

**Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 unverified=0
uncovered=0 in 169 s wall (2026-12-19): grout on its javascript target with
bun (**92/92**), and the EYG suite (**158/0**), which the gate pulls in
because the branch diff touches `eyg_packages/` (pre-existing, not this
work). Beam cross-check (additional, the V4 precedent): **92/92** on
`--target erlang` — the interpreter compiles and runs on beam (its src
carries no JavaScript FFI). Pre-existing warning unchanged: `entry.eyg`
references neither `eyg_packages/catfact` nor `eyg_packages/spotless`
(flagged for the operator under `invariant.entry-suite-list`).

**Corpus evidence:** the result panel over all 32 corpus programs — 27
completed, 2 stopped (finding ii), 3 failed at the import boundary (realistic/,
`break.UndefinedReference` — the pure slice's boundary, matching V4's three
`Lookup` boundaries), 0 parse failures, 0 well-formedness violations; the
signal + partial + multi-hole + root-hole + datum tests; the fill-then-run
round (V4+V5). Suite 92/92 js+bun.

**Tried and rejected:** option B (`Unknown` propagation in
`gleam_interpreter`) — not taken: A's signal is green, and B is a
language-semantics change requiring a further operator decision (the
escalation path, untriggered); `block.execute` as the panel's entry —
rejected: it special-cases a top-level `Vacant` as "no value" (`Ok(None)`),
hiding the root-hole stop; `expression.execute` (lever's entry) surfaces it;
multi-hole attribution by re-walking in evaluation order — rejected: that
re-implements evaluation and could be wrong under control flow; the honest
count + frame context is shipped instead; storing the panel in `State` (a
`Run` command that mutates) — rejected: the panel is derived from the
document, never stored (the shard layout's posture), and storing it would
couple V5's output to V6's undo (P7 covers document + selection + membranes,
not run output); a `Command.Run` in the vocabulary — rejected for the same
reason: every Command edits or moves, and a non-editing command muddies the
total editing surface; the V7 TUI binds the key to the same pure function; a
node-compatible sweep — rejected: node is in no CONTRIBUTING loop, and the
sweep joining the existing node-incompatible set (finding iii) is the
consistent posture.

### V6 — persistence, history, measurement (2026-12-19) — CLOSED, signal green

The save/load cycle, P7's undo and the measurement pass shipped. History is
the lattice buffer's state machine reused BY PATTERN (O-G5-A: lattice is an
app, not a library), instantiated with WHOLE editor states — the honest
snapshot unit, because `PickUp` moves content into the backpack while vacating
nodes, and an undo that restored document and selection but dropped the
backpack would lose the cut's contents (V4's tried-and-rejected: "a half undo
is worse than none"). Persistence is reuse, not construction: the LR6 pair
(`eyg/ir/document`'s `encode`/`open`, factored out of lattice at V0.0) is the
storage cycle; grout adds the editor's layer (`load_state`) and the honest
refusal vocabulary on top of it. Measurement follows the editors/perf +
LR11 W1.3 shape (warm, slowest-of-10, wall) and asserts structure, never
timing — V4's governance: a ceiling assertion under an arbitrary host load
would fail the gate on the load, not on the ceiling.

**Shipped — `packages/grout/src/grout/history.gleam` (new):** `History(a)`
(undo/redo stacks), `empty`/`push`/`undo`/`redo` — generic over the snapshot
type, so the module carries no dependency on the command surface (acyclic;
`commands` instantiates it with whole states). The buffer rule (lattice's
`buffer.gleam`, L0.4): one edit = one entry; a new edit abandons the undone
future; navigation is not an edit. The strip invariant: a snapshot's own
history is ALWAYS empty (`record` strips before pushing; undo/redo build the
fresh stacks around the restored snapshot) — what keeps the stacks from
nesting. `undo`/`redo` on an empty stack are `Error(Nil)` — the surface
refuses, never guesses. The analysis rule lattice's buffer carries ("only
edits invalidate it") has no object in grout: the state caches no analysis —
the expect map is computed fresh at every query (V4) — so there is nothing to
invalidate (recorded, not reimplemented).

**Shipped — `packages/grout/src/grout/commands.gleam` (modified):**
`State.history` (the sixth field); `Command.Undo`/`Redo`; `KeyUndo` (ctrl+z)
and `KeyRedo` (ctrl+shift+z) — the conventional bindings, recorded because
undo/redo is not an insert-family command and keeps the key every editor
already teaches. The buffer rule lives in `records(cmd)`: the eight motions,
`TypeChar` and `AbandonToken` do NOT record (navigation and token edits are
not landed edits); `CommitToken` does (the leaf lands); `Undo`/`Redo` do not
(they move between stacks, they do not edit). `record`/`strip`/`restore` are
the three helpers; `go`, `guided`, `rebuild` and the structural/leaf family
thread `hist` through every path (the compiler enforces completeness — 20 call
sites, every `State` construction carries the history). A refused command
records nothing: `apply` records on `Ok` only — the state is untouched, and
so is the history.

**Shipped — `packages/grout/src/grout/storage.gleam` (new):** `save`/`load`
(the dag_json cycle — `.eyg.json`'s shape; `encode` is total over the IR, so
saving never refuses), `load_state` (the state a loaded document opens in:
the document at `initial()`'s posture — the cursor on the first shard — every
ephemeral field empty). The ephemeral state is NOT persisted (review B2
consequence 1: save writes IR only) — the token, the backpack, the membranes
and the history are the session's, not the document's; a loaded document is a
document, not a session (undo does not reach back before the load). A
document that decodes but does not project refuses at load (`Unprojectable` —
the projection's own `Unrepresentable` text) rather than opening a state the
surface cannot drive; `NotADocument` is `document.open`'s own reading (a
toolchain change to investigate, not data to drop). NO new factoring: the
encode/open pair exists since V0.0 (the V0.0 record; O-G5-A "do not depend
on lattice") — the earlier handoff's "factor encode/open" item is obsolete.

**Shipped — tests:** `history_test.gleam` (12 tests — the P7 trio: document
via `document.encode` string equality + selection + membrane state read
through `membrane.get` (never dict equality); G3 delete-then-undo; redo; the
empty-stack refusals ("nothing to undo"/"nothing to redo"); motions do not
record while `CommitToken` does; `PickUp` undo restores the backpack (Fig
6a's posture); a new edit abandons the undone future; a refusal records
nothing; the strip invariant pinned on the stack's snapshots; the keystroke
script — `run_script([KeyInteger, KeyUndo, KeyRedo])` lands, and the binding
table carries the keys). `storage_test.gleam` (9 tests — the corpus round
trip over all 32 programs, the signal document, the root hole, six holey
shapes in every slot, the load posture, the loaded state is drivable, the
garbage refusal, the unprojectable refusal). `v6_perf_probe.gleam` (the
measurement pass — stays in the suite so the claim stays re-runnable,
governance note 1). Suite: **114 passed, no failures** (js+bun).

**Signal — P7: undo restores document + selection + membrane state exactly:
green.** The history tests are the clause, one each; the membrane clause runs
on the command surface a user drives (a wrong-typed fill attaches a record,
the undo takes it back out — the pair restored exactly, V4's M5 at full
depth). **Save/load round trips: green** — LR6 over the corpus (32), the
signal document, the root hole and the holey shapes; the `.eyg.json` shape a
session writes is the shape the toolchain reads. **Measurement: the probe
runs**, the numbers are in `grout-v6-perf.md` (the D6 one-page finding).

**Kill rule — evaluated; does NOT fire.** The line (grout.md §8 V6): medium-
tier interaction latency exceeding the V4 ceiling (≤16 ms) by more than 2× =
**32 ms**. Measured medium interaction (the three passes every edit pays —
project + expect + apply, slowest-of-10 after a warm pass): **22.70 ms (run
1), 14.20 ms (run 2), 1.0 ms (beam)** — every run under the line, the
typical medium interaction (0.3–3.7 ms) under the V4 ceiling itself with ~10×
margin. The outliers are host-load blips that MOVE: run 1's worst was an
apply-phase blip (medium/05, 22.23 ms → 0.15 ms in run 2, a 150× swing), run
2's an expect-phase blip (medium/08, 13.65 ms) — V4's 9.05 ms GC/load blip
class. The finding carries the full table, the phase shape (expect dominates
the medium tier; both expect and apply dominate the large tier) and the
budget reading.

**Findings:**
(i) **Whole-state snapshots, not P7's subset.** P7 names document + selection
+ membrane state; the shipped snapshot is the WHOLE state (backpack and token
with them) — `PickUp` moves content, and a half undo loses the cut's contents.
The selection's shard indices stay valid across an undo because the snapshot's
document IS the document the indices were made over.
(ii) **The insert family refuses at non-holes — the history tests feel it.**
After an insert the cursor sits on the leaf, so a second insert is `not a
hole` — the language's own refusal; the buffer-rule tests chain edits through
`Delete` (the always-legal one) instead. Recorded so a future reader does not
read the refusal as a history bug.
(iii) **The large tier is a recorded boundary, not a failure.** Interaction
153–381 ms on the 5 large programs (worst: `large/02_record`, expect 336.6
ms + apply 31.8 ms): the visual surface is not interactive on large
documents. The kill rule is medium-tier by its own letter — evidence, not a
kill. Trigger: the first milestone that needs large-doc interactivity (a V7
UAT task on a large program, or a debouncing surface milestone). The shape is
size-linear in the corpus's worst chain, not quadratic (V3.5's dedup family is
gone: `large/01_chain` projects in 54–69 ms, not the 16 minutes the pre-fix
sweep took).
(iv) **The realistic tier's analysis boundary is fast.** The 3 importing
programs fail `expect_all` at the import Lookup in < 0.06 ms — the surface
shows "cannot analyse" without paying for a check; interaction 0.5–1.0 ms
(project + apply). The same three programs V4 and V5 recorded — the same
honesty, at the same boundary.
(v) **Keystroke metric: 47** — the V2 baseline (small/06_let_block from the
empty root hole, asserted by `create_test`'s acceptance test so the number
cannot drift). Render/analysis timings per tier: `grout-v6-perf.md`.

**Deferred (contract-secondary; triggers named).** V4's deferred visual
surfaces (`? : T` decorations, holes panel, cursor info strip, suggest)
carried the trigger "V6's State integration". V6's State change is the
history field ONLY — the holes panel needs HoleId (the D4 remapping), which
V6 does not build. The trigger is re-checked here and MOVES: the deferral
stands, its trigger is the first real-host UAT pass (V7) — or the first State
integration that demands a panel. No surface ships unruled.

**Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 unverified=0
uncovered=0 in 211 s wall (2026-12-19): grout on its javascript target with
bun (**114/114**), and the EYG suite (**158/0**), which the gate pulls in
because the branch diff touches `eyg_packages/` (pre-existing, not this
work). Beam cross-check (the V4/V5 precedent): **114/114** on `--target
erlang` in 64 s — the probe's timer carries the erlang FFI
(`src/grout_v4_timer_ffi.erl`), so the cross-check stays compilable; beam's
medium worst interaction: 1.0 ms. Pre-existing warning unchanged: `entry.eyg`
references neither `eyg_packages/catfact` nor `eyg_packages/spotless`
(flagged for the operator under `invariant.entry-suite-list`).

**Corpus evidence:** the storage cycle over all 32 corpus programs (save →
load → the same document, encode-string + structural equality) and the six
holey shapes; the perf probe over all 32 programs, two bun runs + the beam
cross-check (the walls in `grout-v6-perf.md`); the history tests over the
command surface (P7 trio, G3, buffer rule, refusals, strip invariant,
keystroke scripts); suite 114/114 js+bun.

**Tried and rejected:** history as P7's subset (doc + selection +
membranes) — rejected: `PickUp` moves backpack contents; a half undo loses
the cut's contents (the whole-state snapshot is the honest unit); `history`
as a commands-internal module — rejected: generic over the snapshot type, no
commands import (acyclic), and the buffer pattern is recorded where the next
editor finds it; a NEW encode/open factoring for grout — rejected: the LR6
pair exists since V0.0 in `eyg/ir/document` (O-G5-A: do not depend on
lattice; the handoff's factoring item is obsolete); persisting the ephemeral
state (token/backpack/membranes/history in the saved document) — rejected:
review B2 consequence 1 — save writes IR only; a loaded document is a
document, not a session; `Undo`/`Redo` as non-command surface functions —
rejected: they are Commands (total, refusing on empty stacks), so keystroke
scripts express undo and the binding table stays the one vocabulary; a timing
assertion in the probe — rejected: V4's governance (the load fails the gate,
not the ceiling) — structure asserted, walls printed and read; a second
measurement pass for the kill datum — rejected in the probe's own shape: the
datum is derived from the main loop's results (one measurement, no double
cost); the node runtime — out of scope (V5 finding iii: node is in no
CONTRIBUTING loop; the corpus sweep joins the existing node-incompatible
set).

### Findings fix F-G1/F-G2 (2026-12-19) — CLOSED (gate green; E2E re-run blocked on provider auth)

**Shipped:** chain edits climb. `create.insert_member` (chain kinds) and
`create.insert_else` retry at the parent path, nearest first, until a spine
edit lands — the cursor's shard path names a member, a marker or a value,
never the spine root once one member exists (F-G1). The resolved variant
(`insert_member_resolved` / `insert_else_resolved` / `insert_sibling_resolved`)
returns the path the edit landed on, and `commands.structural_resolved` lands
the cursor under that path. `add_clause_spine` grows a bare `App(NoCases,
subject)` — the shape `WrapMatch` produces — into a chain with the new clause
(F-G2).

**Signal:** driver builds complete — `empty / member record name / string A /
member record age / int 31` → `{name: "A", age: 31}`, holes 0; `int 42 /
wrap match / member match Ok / int 1 / else` → `match 42 { Ok 1 | todo }`,
holes 1. Regression tests `fg1_*` / `fg2_*` in `create_test` (117/117).

**Kill rule:** not applicable — no new kill datum; the V6 kill line is
untouched (the climb adds one failed spine walk per nested level, bounded by
tree depth). **Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 unverified=0
uncovered=0 in 218 s (grout 117/117 js+bun, EYG suite 158/0). Beam
cross-check: 101 passed / 16 failures vs 98 passed / 16 failures on clean
HEAD — the same 16 pre-existing `//js(RangeError)` failures (beam is not a
grout target in the gate); all 3 new tests pass.

**E2E re-run: green, on a switched model (operator-ruled 2026-12-19).**
Four attempts on the strata model died in 0.6–0.9 s wall before the agent
acted (`401 Invalid API Key`), and deepinfra returned `402` — provider keys
dead host-wide. The operator ruled the E2E moves to
`muse-local/muse-glimmer-1.5` (strata not decommissioned for a bit) and
signed off (A)+(B). Re-run: **PASS in 25.7 s wall**, all 6 graders,
`stopReason: stop`, exit 0; evidence/events-E2E-01-2026-12-19T07:19:39.426Z.
The model change is recorded here so the evidence stays comparable-but-honest:
the last strata-model green remains re-run #2 at `faba8bd4` (76.5 s).

**Tried and rejected:** fixing the landing only (first hole anywhere) —
rejected: it moves the cursor on hole-free edits (abstract) when the doc
has other holes; the resolved-path return is the honest fix. Climbing in
`commands` only — rejected: `create` owns the spine walk, and tests at the
action layer pin the climb there.

### (D) Browser UI depth (2026-12-19) — CLOSED

**Shipped:** the browser shell now surfaces the remaining pure-core state,
host-side only (no editor logic in `web/app.mjs`): a `#holes` panel
rendering per-hole expected types from `expect_all` (the ONE checker,
`Lookup` shown honestly when the pure context stops); a `#membranes`
panel rendering `state.membranes` verdicts, fed by `fill-string` /
`fill-integer` buttons dispatching `KeyFillWith` so a wrong-typed fill
becomes a membrane and the document keeps its hole; `save`/`load` via
localStorage and `export`/`import` via a textarea, both through
`storage.save`/`load_state` (LR6 `encode`/`open`) — ephemeral state is
not persisted. `ui_smoke` covers all three (Integer expectation,
String-vs-Integer membrane verdict, holey-doc save/load with the membrane
dropped, garbage-import refusal).

**Human-like E2E:** `run-ui-e2e.mjs` generalized (`--task`/`--solution`/
`--reference`/`--expected-text`/`--expected-eval`/`--id`; E2E-UI-01
defaults unchanged). E2E-UI-02 (record `{name: "A", age: 31}`) PASS
20.7 s wall; E2E-UI-03 (`let x = 5` / `x`) PASS 34.8 s wall; E2E-UI-01
**pass^k = 2/2** (43.6 s + 61.0 s wall), all on
`muse-local/muse-glimmer-1.5` with all 6 graders by harness re-execution.

**Kill rule / signal:** no new kill datum — (D) moves no core rule; the
V6 medium-tier line is untouched (panels re-run `expect_all` per render,
the same one-checker cost V4 measured). Signal green as above.

**Findings:** (i) a collapsed selection on a hole shard itself does not
resolve to the hole's path in `cursor_path` — the closing-delimiter
shard does; the smoke drives three `right` motions for that reason.
Recorded as a shell finding, not fixed in the core: the motion table is
the one vocabulary, and the delimiter shard is a legitimate landing.
(ii) the `ui-driver`'s fixed port 8125 raced with the previous run's
server shutdown (pass^k trial 2: "local server did not come up"); the
driver now picks `18000 + pid % 900` per run.

**Tried and rejected:** decorating `#canvas` shards with `: T` text —
rejected: the driver's `text:` grading would see decoration, not the
projected text; panels keep grading honest. Persisting membranes —
rejected: `storage.load_state` opens at `initial()` posture by design
(review B2 consequence 1).

**Gate:** `bin/agent/gate.sh grout` — pass=2 fail=0 unverified=0
uncovered=0 in 272 s (grout js+bun, EYG suite 158/0). UI SMOKE PASS.

### (E) Hazel parity + website embedding (2026-12-19) — CLOSED

**Shipped:** observation-only survey of `build.hazel.org/dev` (4
screenshots + measured oklch palette, `demo/hazel-survey.md`); a
gesture-driven screenshot harness (`demo/grout-screenshots.cjs`) with
before/after captures in 5 states; a presentation-only redesign of
`index.html`/`web/app.mjs` (cream paper, hexagon hole badges, pale
selection, red membrane edge, olive status bar, pill controls) that
keeps every ui-driver selector and gesture; and the website embed:
`/grout` teaching page iframes `/grout/editor.html`, with
`website_dev` walking `../grout` into static routes at build time
(directory indexes as Pages, shell entry under `editor` so the
teaching page and shell do not overwrite each other). Verified in a
headless browser: iframe renders `todo`, `empty` click → `{}`.

**Parity:** `demo/parity-diff.md` — feel matches (paper, hexagons,
pale selection, red error edges, live evaluation); named remaining
gaps: `? : T` hole decorations and a selection-kind status line
(trigger: first real-host UAT pass). No Hazel code was read or copied.

**QA:** keyboard-only `"hello world"` build completes (`holes: 0`)
with no clicks; 400 px viewport renders and wraps; E2E-UI-01 re-run
PASS 11.3 s wall after the redesign; `bin/agent/gate.sh grout`
pass=2 fail=0 in 184 s (EYG suite 158/0).

**Tried and rejected:** serving the shell at `/grout/index.html` under
the teaching page (Static indexes write at the route's own path and
collide with children; the `editor` subpath + Page indexes fix both).
Embedding Hazel itself — rejected: license gate + reference code is
read-only; parity is by observation only.

**Closure addendum (2026-12-19, auditor rework):** the operator rulings
that gate (C) are recorded verbatim in §12 (sign-off "I sign-off",
browser host, `muse-local/muse-glimmer-1.5` model switch), so the gating
ruling is inspectable in the tree. The verification-contract E2E re-run
`node personas/e2e/run-e2e.mjs --trials 1` was performed at closure
against the committed HEAD (on the operator-ruled model): **PASS in
18.3 s wall**, all 6 graders, evidence `personas/e2e/results/evidence-E2E-01-2026-12-19T08:59:11.496Z.md`.

### (F) Keyboard-only + Hazel invalid-state (2026-12-19, goal mxukws3r-ttzia2) — CLOSED

**UAT delegate half:** G1–G7 re-run green through the headless driver
(HEAD `7dfdea81`) and browser `demo/ui_smoke.cjs` PASS; pre-pass
`eyg script entry.eyg` 158/0 in 21.2 s. Recorded in `v7-scripts.md`
pass table. Clean-install steps 1–4 (build, install overwrite, skew
check, reload) are operator escalations in `clean-install-checklist.md`
— not delegate completions.

**Hazel invalid state:** investigation record
`packages/grout/demo/hazel-invalid-state.md` (screenshots 01–06,
observation only). The core already held in-progress text as the §6b
token buffer; the host rendered nothing until commit. `web/app.mjs`
now renders the token live on the cursor hole, red-dashed when a
display-only lexical preview says it is not yet a committable shape;
motions keep the token, so other holes stay editable. Fixed in
passing: the `hole` shard class never fired (`Expression$isVacant`
was given a node tuple, not the expression).

**Keyboard:** chord bindings (Ctrl+Alt+W/M/F + kind key + label +
Enter) dispatch existing `KeyWrap`/`KeyMember`/`KeyFillWith` only;
`ui-driver.mjs --keyboard-only` performs every verb with keystrokes
by construction. E2E-UI-04 (hello-world) and E2E-UI-05 (record)
pass^k 2/2, all 6 graders, on `muse-local/muse-glimmer-1.5`.

**QA:** `bin/agent/gate.sh grout` pass=2 fail=0 in 173 s (EYG 158/0);
`ui_smoke` PASS including the invalid-token probe; parity diff
gained the invalid-token and pending-gesture states
(`07-invalid-token`, `08-pending-member`).

**Tried and rejected:** new core `Key` constructors for keyboard
gestures — rejected, every gesture already had one; host-side label
buffering is input routing, not editor logic. A separate keyboard
driver file — rejected, one parser with two transports keeps the
script language singular. Making the red preview a refusal — rejected:
the core's `token_commit` stays the arbiter; the preview is a display
hint only.
