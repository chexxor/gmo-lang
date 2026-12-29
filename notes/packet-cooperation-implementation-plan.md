---
name: packet-cooperation-implementation-plan
description: Detailed plan for the three goal items — Q1 re-generalization evidence, Q2 old-reader fixture, and §8 step 1 Part 1 — with gates, order, files, and tests. Written before implementation, per the goal contract.
date: 2026-12-24
---

# Implementation plan — Q1, Q2, §8 step 1 (Part 1)

Goal: establish the two evidence gates and implement
§8 step 1, before any §8 step 3 (attachments) work.
Decisions C1–C5, B1–B5, O1–O6, Q1–Q3 and F1/D1/D2 are
settled and are not re-litigated here. Out of scope:
step 3 attachments, trust-lifecycle implementation,
`eyg/classes/1` tenant, guide paragraph, freshness (v2).

## 0. Order and gates

1. **Q2 fixture first** (cheap, gates step 3). It is an
   experiment against the pre-change parser, not new code.
   Outcome handling is pre-committed (digest-4): reject →
   C1 holds; accept-and-drop → reword C1; accept-then-
   block-fail → fix the error message layer.
2. **Q1 investigation + test** (gates the `eyg/classes/1`
   tenant, not steps 1–3). Pre-committed fallback F1-A:
   monomorphisation-on-import.
3. **§8 step 1 (Part 1)** — no format change. Items
   split below into *build now* vs *already present,
   verify by test* vs *descriptor-dependent, deferred to
   step 3*.

Q1 and Q2 are independent of each other and of step 1;
step 1 can start in parallel with either, but the gates
are run first because they are hours, not days, and
step 3 must not start until Q2 lands.

## 1. Q1 — does the checker re-generalize on import?

**Question.** Two facts, failing differently (digest-4):
(1) generalisation at the definition — is a module-level
binding exported with a type scheme (∀a) or a monomorphic
variable frozen at module-check time? (2) instantiation
at the use site — is a fresh copy of the quantified
variables made per application? Generalisation without
re-instantiation fails even for the explicit form.

**Where to look (verified file existence, behaviour not
yet read).** `languages/gmo/packages/gleam_analysis/src/eyg/analysis/
inference/levels_j/contextual.gleam` (level-based
let-generalisation), `type_/binding/unify.gleam`,
`type_/isomorphic.gleam`, `precondition.gleam`;
class machinery in `class_/elaborate.gleam`,
`class_/canonical.gleam`; CLI entry points
`languages/gmo/packages/gleam_cli/src/eyg/cli/{check,elaborate}.gleam`.

**Method.**
1. Read the generalisation site: where a top-level binding's
   variables are quantified, and whether the exported type
   is copied or shared across the import boundary. Record
   file:line evidence for (1).
2. Read the use-site instantiation path: where an imported
   binding's quantified variables are freshened. Record
   file:line evidence for (2).
3. Write the §8 acceptance test (new, in
   `languages/gmo/packages/gleam_analysis/test/eyg/analysis/class_/
   elaborate_test.gleam` or the CLI test tree, whichever
   the existing elaborate tests use): one imported module
   exporting `total = (d: {add: (a, a) -> a}, x, y) ->
   d.add(x, y)`; an importer calling `total(d_int, 1, 2)`
   and `total(d_string, "a", "b")` in the same file; a
   second importer at a third type. Assert check,
   elaboration, and (int case) evaluation. Explicit-
   dictionary and sugared forms asserted separately —
   explicit-pass/sugar-fail localises the fault to the
   source adapter's desugaring.
4. Record the verdict and evidence in a note
   (`notes/packet-cooperation-q1-evidence.md`). If (2)
   fails, document F1-A (monomorphisation-on-import) as
   the fallback design; do not implement it under this
   goal — the tenant is out of scope.

**Done when:** both facts have file:line evidence and the
test either passes or fails with the failure mode named
(1 vs 2, explicit vs sugared).

## 2. Q2 — old-reader safety (hard gate for step 3)

**Method.**
1. Locate the pre-change manifest parser and its real
   entry point: the path `eyg add`/unpack uses, not a
   decoder unit test. (The `raw_decoder`/`decode.field`
   shape was the inference source; the parser's actual
   entry point must be confirmed from code.)
2. Check in a fixture: a canonical manifest with
   `attachments` and `release` added (per proposal §6.1),
   never regenerated. Place it alongside the existing
   manifest/pack tests.
3. Feed the fixture through the pre-change parser at
   that entry point. Record the outcome **verbatim**
   (exact error text / silent drop / block-verification
   failure, and which block) in a note
   (`notes/packet-cooperation-q2-evidence.md`).
4. Apply the pre-committed handling: reject → C1 holds,
   keep fixture as regression test; accept-and-drop →
   reword C1 in decisions.md and proposal §6.1 ("strictness
   protects readers built from this point on"); accept-
   then-block-fail → fix the message layer only.

**Done when:** verbatim outcome recorded, fixture checked
in, handling applied. This task is the gate: no §8 step 3
work starts before it completes.

## 3. §8 step 1 — Part 1 (no format change)

Proposal §5 items 1–5, audited against the tree:

### 3.1 Build now — open the local store in `elaborate_tree`

**Verified gap:** `languages/gmo/packages/gleam_cli/src/eyg/cli/
internal/opt_in.gleam` `elaborate_tree` constructs
`execute.State(..., store: None, ...)`. Proposal §5.1:
one line — `store: Some(store.open(config.dirs))`.
`lookup_reference` already consults the store before
the hub; the store is a *fetch* mechanism, not discovery.
**Test:** an elaborating command resolves a published
instance from the local store with the hub unreachable
(offline), via `instance_types` in the same file.
**Files:** `opt_in.gleam` (+ test in the CLI test tree).

### 3.2 Verify by test — publish gate rejects free names

`share` is non-elaborating and takes no table; a free
name is always a typo, so the gate is "reject free
names", fail-closed, offline. The class pass already
reports `Ambiguous`/`Undetermined` in
`class_/elaborate.gleam`. **Work:** confirm with tests
that `share`/`pack` (pack.gleam `elaborate_entry`) rejects
a free name with a named error and no hub access; add
tests where missing. Sugar scope (elaborating commands
only, never `share`, spans propagated) is already
decided; verify by the existing elaborate/check tests
rather than rewriting.

### 3.3 Build now — `@packet:version` in instance entries

Resolve names to CIDs at `add`/lock time only, never at
elaborate time; elaborate offline from the lockfile,
pinning requested name, resolved CID, and class-table
CID. `--classes` override CID recorded as a build
input. **Work:** audit `lock.gleam` (H9 lock-time
coherence already exists) and the instance-entry
decoder for whether `@packet:version` is accepted and
pinned; implement the gap, with tests. Acceptance test
must not assume a hub fetch satisfies a v1 bundle-only
payload (bundle-only is a §6.3 rule; the lock-time
pinning itself is Part 1).

### 3.4 Verify by test + docs — precedence rule

In-scope bindings win over published entries; exact
`<class>_<head>` hides catch-all `<class>_any`;
otherwise duplicates are a hard `Ambiguous` error
(already reported in `class_/elaborate.gleam`).
**Work:** confirm by tests; document the rule in the
guide (precedence section) — a lexical/specificity
rule, not a coherence guarantee.

### 3.5 Deferred to step 3 — explicit resolution environment

§5.5 defines "the entry packet's own tables" via the
entry release descriptor (`for` = entry module CID *in
the descriptor*), plus `--classes`. The descriptor does
not exist until step 3. **Do not implement** under this
goal: no store-sweeping by `(for, cid)` index, no
rogue-attachment reachability logic. Record the
boundary in the step-3 plan instead. The provenance
build-report shape (sorted by occurrence address,
elaborator version pinned) is spec'd in §5.5; emitting
it is step-3 tenant work, not Part 1.

**Part 1 status (2026-12-24): recorded only, nothing implemented.** Part 1's
`--classes` override CID is threaded through `read_table`/`elaborate_tree`
(§3.3), which is the `--classes` half of the §5.5 environment; the descriptor
(`for`) half and the `(for, cid)` index are deferred to step 3 as specified.

## 4. Verification (goal contract)

- `bin/agent/audit.sh` exits 0.
- Gleam gate for every touched package:
  `gleam format --check src test && gleam build
  --warnings-as-errors && gleam test`.
- `eyg script entry.eyg` if `eyg_packages/` changed
  (expected: no).
- Every snapshot diff read line by line and explained.
- Notes written today verified today or deleted.
- Commit message states what was tried and rejected,
  if anything was.
