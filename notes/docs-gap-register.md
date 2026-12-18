---
name: docs-gap-register
description: The living register of documentation gaps - seeded from the UAT findings (F1, F2, F42-F48, F51, F52 and the Formalist DRIFT rows), the Phase 1/2 seeds of this goal, and the stub artefacts. Every entry carries a source citation, a disposition and a named trigger; Phase 3 run verdicts append here.
date: 2026-12-18
---

# Documentation gap register

Every documentation gap this project knows about lives here, with one line
each. The register is the single place a gap gets a **disposition** and a
**named trigger** - the goal contract requires that every DOC-WRONG,
DOC-MISSING or NOT-FOUND verdict from a persona run enters it, and the final
audit re-reads it to confirm every verdict has a disposition.

## Disposition vocabulary

- **FIXED** — the gap is closed. The entry cites the fixing commit and, where
  cheap, the re-verification. The trigger column names what fired.
- **OPEN** — known, not fixed. The trigger column names the pass or event
  that fixes it.
- **DEFERRED** — deliberately parked, because fixing here is wrong (another
  owner, a dated record) or premature (evidence not in). A deferral without a
  named trigger is not parked, it is lost: every DEFERRED row names the event
  that unparks it.
- **WONTFIX** — will not be fixed; the reason is the entry.
- **STUBBED** — the gap is registered as a stub artefact page under guides/
  with its trigger on the page (the Phase 2 stub pattern).

Entries are updated in place (disposition, evidence, date); new entries are
appended at the bottom of their section. Nothing is deleted - a FIXED row is
the record that the gap was real and closed.

## Seeded from the UAT findings

Sources: `uat/reports/findings.md` (append-only; the findings are the
evidence, this register is the disposition layer). The Formalist run
(`uat/reports/persona-runs/20261218-162225/`) adjudicated 7 DRIFT rows -
A3, B1, B5, B6, C1, C3, D5 - triaged into F42-F48; they are the DRIFT rows
below. Every state claim was re-verified in the tree on 2026-12-18 (the
seed date), cited per row.

| id | source | gap | disposition | named trigger |
| --- | --- | --- | --- | --- |
| F1 | findings.md:6 | top-level help named commands that no longer exist (`record`, `pack`) | FIXED | fired: task-guides-sync, commit 3b4c91d7 ("dead record/pack rows dropped"); STATE.md records the task complete 2026-12-17 |
| F2 | findings.md:29 | `eyg package` usage line omitted `resolve` | FIXED | fired: task-guides-sync, commit 3b4c91d7 ("package resolve named") |
| F42 | findings.md:658 (DRIFT A3) | `class_dictionaries.md` says the mirror adds TWO constructors the Gleam pass lacks (`stuck` and `malformed`); `malformed` is a live Gleam constructor - only `stuck` is mirror-only | OPEN | next guides consistency pass; the p4 citation audit re-verifies every file:line claim |
| F43 | findings.md:686 (DRIFT B1) | the formal docs' citation census says 89 in one breath and 70/73 in the next; 70 counts nothing live | DEFERRED | a formal-track pass - `formal/**` is read-only material in this workspace (excluded from Phase 1 edits for exactly that reason) |
| F44 | findings.md:714 (DRIFT B5) | the README bridge table's line anchors are systematically 5 low; the citation gate does not cover its link format | DEFERRED | a formal-track pass (same reason as F43) |
| F45 | findings.md:743 (DRIFT B6) | the README's axiom-audit prose (88/2/47/23/16) contradicts its own recorded gate block (126/4/122) | DEFERRED | a formal-track pass (same reason as F43) |
| F46 | findings.md:767 (DRIFT C1) | `understanding_the_formal_proof.md:274` cites `spec/README.md:8-9` for the IR-as-interface quote; the quote now sits at :15-16 (verified: :8-9 is the "prose and suite disagree" line) | OPEN | next guides consistency pass |
| F47 | findings.md:783 (DRIFT C3) | `ir.md` attributed `parse_with/3` to `loam/source.gleam`; it lives in `touch_grass/source.gleam` | FIXED | fired: A' doc sweep, commit 13dcd65c; re-verified 2026-12-18: ir.md:14 now names touch_grass/source.gleam, no `loam` citation remains in the file |
| F48 | findings.md:805 (DRIFT D5) | the host binary is `eyg dev`, not `eyg v0.1.0`, and the guide's help list omitted `lsp`; re-confirms P4.10 | FIXED | fired: A' doc sweep, commit 13dcd65c; re-verified 2026-12-18: understanding_the_formal_proof.md:67,106 state `eyg --version` → `eyg dev` |
| F51 | findings.md:889 | the origin table in `compilation_pipeline.md` (now `guides/internals/compilation_pipeline.md:106-111`) names `Disk(path)`, `Pipe`, `Repl` - variants the shipped `Origin` type (touch_grass/source.gleam:31-36: `Inline`, `Content`, `Release`, `Host`) does not have; the stdin/shell origins were never established, so the table cannot be rewritten honestly yet | OPEN | named in the finding itself: the next guides consistency pass, or the first reader who cannot map the table to `Origin`; re-verified 2026-12-18: the three stale variants are still in the table |
| F52 | findings.md:912 | `guides/packages.md` (~:277, "What lands" paragraph) says `cultivar resolve` does not make `@name` resolve; the Wielder run 20261218-191604 showed it does | OPEN | next guides consistency pass; re-verified 2026-12-18: the claim is still present |

## Seeds from this goal's own work

| id | source | gap | disposition | named trigger |
| --- | --- | --- | --- | --- |
| SEED-1 | Phase 1 move record (commit 5c784031) | `understanding_the_formal_proof.md:1292` cites `class_/error.gleam`, which never existed - `Failure` is defined in `class_/elaborate.gleam:135`, `Reason` in `class_/canonical.gleam:76`. The Phase 1 link rewrite made the citation a blob URL; the wrong path underneath is unchanged | OPEN | next guides consistency pass (same pass as F42/F46/F51); the p4 citation audit resolves every file:line claim and would catch it |
| SEED-2 | Phase 1 decision (commit 5c784031) | the website news archive (dated newsletters) links guide paths that stop resolving once the tier directories land on main; the blob/main rewrite was tried and reverted - a dated newsletter is a record, not a live document | DEFERRED | the first reader report of a broken archive link; then decide between a redirect table and a dated-record exemption. Rewriting the newsletters preemptively is WONTFIX by nature |
| SEED-3 | notes/guides-hard-concepts-decision.md | the hard-concept split (IR, class dictionaries into gentle intro + deep chapter) is decided against for now | DEFERRED | any one of the three triggers in the decision note: a Phase 3 DOC-MISSING verdict naming a hard concept, a second reader walling at the same concept, or class dictionaries ceasing to be opt-in |
| STUB-changelog | guides/use/changelog.md | the changelog artefact does not exist | STUBBED | the first tagged release carrying a user-visible change (trigger on the page) |
| STUB-migration | guides/use/migration_guide.md | no migration guide exists | STUBBED | the first release that breaks a published program's contract (trigger on the page) |
| STUB-error-index | guides/use/error_index_coverage.md | the error index is partial: errors.md is corpus-only, reading_error_messages.md covers families; no whole-toolchain index, no diagnostic identifiers | STUBBED | the first uncovered-diagnostic report, or stable diagnostic identifiers (triggers on the page) |
| STUB-playground | guides/use/playground.md | the playground artefact does not exist; a web playground is a website concept, not a shipped feature | STUBBED | the day the web playground ships - tree marker: the commented sentence at packages/website/src/website/routes/documentation/view.gleam:345 (trigger on the page) |

## Run verdicts (Phase 3)

Phase 3 runs append one row per DOC-WRONG, DOC-MISSING or NOT-FOUND verdict,
in the same columns, with the run record path as the source citation. The
final audit re-reads this section and confirms every verdict from the three
records under `uat/reports/persona-runs/` has a row with a disposition.

(empty at seed time - the mapping, Integrator and key-rotation runs have not
executed yet)