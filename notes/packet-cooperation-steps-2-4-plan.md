---
name: packet-cooperation-steps-2-4-plan
description: Detailed implementation plan for proposal §8 steps 2–4 (source-map keying, attachments, tenants), the literate docpage, and the two persona passes. Written 2026-12-24 before implementation; cites proposal §§5–8.
date: 2026-12-24
---

# Implementation plan — §8 steps 2–4, docpage, persona passes

Goal: finish the packet-cooperation milestone. §8 step 1 Part 1 is done
(Q1/Q2 evidence, local store in `elaborate_tree`, publish gate, lock-time
name resolution, precedence docs). Decisions C1–C5, B1–B5, O1–O6 and
F1/D1/D2 are settled in
`class-elaboration-packet-cooperation-decisions.md` and are not
re-litigated here. Out of scope: Q3 trust lifecycle, freshness (v2),
new effects, `spec/ir_suite.json`, `eyg_packages/overlay/policy.eyg`.

## 0. Working tree and baseline

- Work happens in `/home/chexxor/Git/eyg-land-literate` on branch
  `goal/packet-cooperation`, stacked on local `chexxor` `f4b9964d`
  (literate tooling landed there: cherry-picks `d5751b8d`, `798a3cd7`,
  `8f63a9a0`, `c634ade8`, `d0cb56be`, `ec30fb6c`; `eyg script entry.eyg`
  234 passed, 0 failed). The main checkout `/home/chexxor/Git/eyg-lang`
  keeps its 79 pre-existing dirty files untouched. Baseline for
  `bin/agent/gate.sh` and `world_verify --changed-from` is `f4b9964d`.
- Baseline evidence: `bin/agent/audit.sh` exit 0, `loam` 366,
  `gleam_analysis` 159, `gleam_cli` 575 (previous goal, 2026-12-24).
  Re-run the gate for every package this plan touches before claiming
  done; `gleam`/`erl`/`bun` are installed on this host.
- Anchor files (verified present, sizes at plan time):
  `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/bundle.gleam` (383 lines,
  `Manifest`/`Block`/`Container`, `build`/`parse`/`check_container`),
  `languages/gmo/packages/gleam_cli/src/eyg/cli/pack.gleam` (173, calls
  `bundle.build` at line 82), `add.gleam` (375), `gc.gleam` (686),
  `internal/store.gleam` (151, signatory store — not block store),
  `languages/gmo/packages/loam/src/loam/store.gleam` (242 lines, `open`/`put`/`get`/
  `all`), `languages/gmo/packages/loam/src/loam/execute.gleam:405`
  (`verify_store_block`, requires dag_json terms — §6.3),
  `languages/gmo/packages/gleam_cli/test/eyg/cli/{bundle,store}_test.gleam`,
  `spec/pkg_format.md` (176 lines, no optional fields, three-field
  manifest). Parser spans: `languages/gmo/packages/gleam_parser/src/eyg/parser/
  location.gleam`. Class pass: `languages/gmo/packages/gleam_analysis/src/eyg/analysis/
  class_/elaborate.gleam` (see §8 step 1 plan for Q1 evidence).

## 1. §8 step 2 — source-map keying, locally first

No format change, independent of class-table work. Compute
occurrence-address → span maps by re-parsing local source, before
any format wiring. Occurrence addresses are paths into the
canonical dag-json encoding of the module (§6.2, proposal §2), not
subtree CIDs — the same subterm twice in `f(x, x)` must map to two
distinct occurrences (proposal §7.7).

1. **Keying function.** New module (candidate:
   `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/sourcemap.gleam`, or
   `languages/gmo/packages/` if the elaborator needs it first — decide
   by which package first consumes it; record the decision in the
   commit message). Input: parsed source + module term. Output:
   `List(#(occurrence_path, offset, length))`, byte offsets (§2 of
   proposal; spans are bytes inside the tools, ADR-008).
2. **Tests** (CLI or analysis test tree, whichever hosts the module):
   duplicate subtrees (`f(x, x)`) → two distinct paths; non-ASCII
   source → offsets are byte offsets, not character indices; nested
   sugar-using file → span lands at the bare class name; empty/prose
   edge cases. A map built from local source must be reproducible
   byte-for-byte from the same source bytes.
3. **Gate:** `bin/agent/gate.sh` for the touched package(s). No bundle
   or store changes in this step.

## 2. §8 step 3 — `attachments` field

Order: 3a format, 3b store/lookup, 3c add/GC/hub. No tenant semantics
until step 4; unknown tags are retained and re-hash-verified.

### 3a. Bundle writer/parser (`bundle.gleam`, `pack.gleam`, `spec/pkg_format.md`)

- `Manifest` gains mandatory `attachments` (possibly empty) and
  `release` (descriptor CID), preserving the no-optional-fields
  invariant. `Attachment` record: `{for, tag, cid}`, unique per
  `(for, tag)`, canonically sorted; canonical JSON (fixed key order).
- Descriptor `eyg/release/1`: canonical-JSON `{spec, roots,
  attachments}` + declared name/version + `seq` (strictly
  increasing). It travels as a `blocks/<cid>` tar entry but is **not**
  in the `blocks` inventory; `release` points at it.
- Attachment/descriptor tags allocated from multicodec private-use
  range `0x300000–0x3FFFFF`, append-only, registry in
  `spec/pkg_format.md`: `eyg/classes/1`, `eyg/source/1`,
  `eyg/sourcemap/1`, `eyg/release/1` pre-allocated. Re-check ustar
  name arithmetic (39-byte CIDv1 → 63 base32 chars, 71 with
  `blocks/` prefix, under the 100-char limit).
- `build`: emit descriptor + attachment blocks, normalize tar
  (sorted entries, fixed mtime/mode, zeroed uid/gid, no symlinks or
  traversal), explicit caps (manifest bytes, per-block bytes, entry
  count, total uncompressed bytes) with named errors; refuse
  `blocks/<cid>` names over 100 characters.
- `parse`/`check_container`: agreement both directions, including
  manifest ↔ descriptor (`roots` and `attachments` must agree);
  descriptor missing from a v1 tar → named error. New parser rejects
  unknown top-level manifest fields with named error
  `UnknownManifestField(name)`; unknown *attachment tag* is retained.
- `pack.gleam`: build descriptor from the computed closure;
  attachments opt-in (source is opt-in per publish, §6.2).
- Tests: `languages/gmo/packages/gleam_cli/test/eyg/cli/bundle_test.gleam` —
  pack with/without attachments byte-identical across machines
  (build twice, compare bytes); swapping attachments between two
  manifests refused; duplicate `(for, tag)` refused; manifest/
  descriptor mismatch refused; missing descriptor named error;
  caps refuse with named error; unknown top-level field named error.

### 3b. Tag-aware store verification + `lookup_attachment` + index

- `verify_store_block` (`loam/execute.gleam:405`) becomes tag-aware:
  hash check universal (tag-bound for attachments, i.e. the CID's
  codec must be a registered attachment codec); decode check
  per-tag (dag_json only for module blocks).
- New raw fetch `lookup_attachment(for, cid) -> bytes` in
  `loam/store.gleam` (distinct from `lookup_reference`, which returns
  an evaluated `Module`). Tag is a function of the CID (§2).
- Persisted attachment index keyed by `(for, cid)` (not bare `cid`):
  a bare lookup loses which module an attachment belongs to, and GC
  needs the persisted graph. Storage beside `loam/store.gleam`
  records; index entries written on `put`/`add`, read on lookup.
- Tests: wrong hash refused (attachment and module); unknown tag
  retained *and* verified by re-hash; same bytes under two tags get
  distinct CIDs; unknown codec retained (store) but refused by
  consumers that require a tag.

### 3c. `add`/GC/hub

- `add.gleam`: read descriptor first (pure manifest read). In v1
  (bundle-only), non-empty `attachments` → refuse with a named error
  naming the packet and the offending attachment count, fetching no
  payload. On success, land attachments and their index entries.
- GC root set = lockfile's pinned descriptor CIDs (plus explicitly
  kept entry modules), not "bundles"; unknown tags retained verbatim;
  GC after manifest loss retains indexed attachments.
- Lockfile pins one descriptor CID per release and per dependency
  edge — roots and attachment set derive from it, never pinned
  separately.
- Tests: attachment survives `add` offline (hub unreachable);
  hub refusal names packet + count; GC-after-manifest-loss retains
  indexed attachments; rogue attachment for a foreign module is
  ignored (retained but unreachable); uninstalled packet's table is
  invisible to elaboration; with two releases of the same module in
  the store, only the descriptor's table is consulted.

### 3. Acceptance suite — all 22 §8 step-3 tests (proposal §8.3)

1. pack with/without attachments byte-identical across machines
2. unknown tag retained
3. wrong hash refused
4. attachment survives `add` offline
5. manifest attachment swapping refused
6. duplicate `(for, tag)` refused
7. same bytes under two tags get distinct CIDs
8. uninstalled packet's table invisible to elaboration
9. elaboration reproducible offline from lockfile *and* elaborator version
10. GC after manifest loss retains indexed attachments
11. old-reader-meets-new-manifest refused by name (unknown field)
12. lockfile records only the descriptor CID; roots + attachments derive from it
13. source offsets survive non-ASCII source
14. tar caps refuse with a named error
15. hub refusal names the packet and the offending attachment count
16. manifest/descriptor mismatch refused
17. rogue attachment for a foreign module ignored
18. sugar-using file keeps a span at the bare class name
19. one imported dictionary function used at `int` and at `string` (re-generalization, §3.9)
20. unknown codec retained *and* verified
21. two releases of same module in store → only descriptor's table consulted
22. descriptor missing from a v1 tar is a named error

Assemble as one enumerated suite (test names carry the §8 numbers)
wired into the touched packages' test trees. Tests 8, 9, 19, 21
gate step 4; the rest gate 3a–3c. Do not start step 4 until 1–22
pass.

## 3. §8 step 4 — tenants, in order

### 4a. `eyg/classes/1`

- Canonical encoding of class definitions + instance entries
  (C4, frozen), reproducible CIDs across machines; `@packet:
  version` entries allowed (§5.3), resolved at add/lock time only.
- Elaboration reads only the entry release descriptor's
  `eyg/classes/1` attachments (`for` = entry module CID *in the
  descriptor*) plus explicit `--classes` override (§5.5). No
  whole-store scanning; rogue attachments unreachable.
- Provenance build-report (§5.5 shape): canonical JSON, sorted by
  occurrence address, pins module CIDs, table CIDs, override CID,
  elaborator version. Never written into a bundle.
- Tests: offline elaboration from descriptor table only;
  `--classes` override CID recorded; provenance report shape;
  Q1 re-generalization evidence re-checked (test 19 from §2).

### 4b. `eyg/source/1` + `eyg/sourcemap/1`

- `eyg/source/1`: user-written bytes, unnormalized; `for` is the IR
  module CID. Opt-in per publish, never by default.
- `eyg/sourcemap/1`: occurrence-address → span entries (offset +
  length into the exact bytes of the named `eyg/source/1` block;
  header names the source CID). Maps sanitized (no filesystem
  paths), warned about (leak identifiers/structure), usable
  without source (line/column only).
- Diagnostics render a caret inside an imported module via the
  map; absent map → today's output, exit code unchanged.
- Tests: caret in imported module; absent-map fallback identical
  to pre-change output; duplicate subtrees → distinct occurrences;
  map without source still gives line/column; non-ASCII offsets
  (re-uses step 2 keying).

## 4. Docpage and persona passes

- Docpage as a single `.lit` literate program (weave/tangle,
  landed in step 0): derives `.md` (prose) and `.eyg` (runnable).
  Realistic project using realistic packets exercising classes in
  a variety of ways: declaring, using, polymorphic (structural
  dictionary passing), sugared call sites, imported dictionaries,
  `--classes` override. Derived `.eyg` wired into root `entry.eyg`
  / the literate check (`every .lit file in the repository is in
  sync` + parse-check) so every sample is runnable and behaves as
  described; outputs asserted by tests, not eyeballed.
- Persona pass 1 (textual): read as a new reader; hunt textual
  errors and missing explanatory content (unexplained terms,
  missing context, behaviour claims the samples do not show). Fix,
  re-run literate check.
- Blind CLI UAT: fixture packets (class-using and class-declaring)
  packed and added locally via CLI only — no hub publish by the
  agent. Persona accomplishes a programming goal through the CLI
  alone, without reading implementation code or the docpage's
  answers. Log every blocker, wrong error, or missing
  explanation; fix or escalate.

## 5. Gates (goal contract)

- `bin/agent/gate.sh` PASS for every touched package
  (`gleam format --check src test && gleam build
  --warnings-as-errors && gleam test`, plus JS target where
  CONTRIBUTING.md lists it).
- `eyg script entry.eyg` passes; every `eyg_packages/` change
  tested and wired into root `entry.eyg`.
- `bin/agent/audit.sh` exits 0.
- `node pi-simple-world-model/bin/world_verify.mjs
  --changed-from f4b9964d` clean for touched claims; traps
  appended to `docs/world/traps.md`; tier-0 index regenerated
  if claims moved.
- Every snapshot diff read line by line and explained. Notes
  written today verified today or deleted. Commit messages state
  what was tried and rejected.
