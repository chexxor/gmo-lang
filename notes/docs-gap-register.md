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
| F42 | findings.md:658 (DRIFT A3) | `class_dictionaries.md` says the mirror adds TWO constructors the Gleam pass lacks (`stuck` and `malformed`); `malformed` is a live Gleam constructor - only `stuck` is mirror-only | FIXED | fired: guides-consistency pass, commit 90f54d3d - corrected to ONE mirror-only constructor (`stuck`, obligation 3); `malformed` named as live in Gleam (elaborate.gleam `Failure`) and in the mirror (`formal/lean/Theorems.lean:790-802`); re-verified 2026-12-19: Theorems.lean Failure inductive shows malformed in both, stuck mirror-only; audit.sh exit 0 |
| F43 | findings.md:686 (DRIFT B1) | the formal docs' citation census says 89 in one breath and 70/73 in the next; 70 counts nothing live | DEFERRED | a formal-track pass - `formal/**` is read-only material in this workspace (excluded from Phase 1 edits for exactly that reason) |
| F44 | findings.md:714 (DRIFT B5) | the README bridge table's line anchors are systematically 5 low; the citation gate does not cover its link format | DEFERRED | a formal-track pass (same reason as F43) |
| F45 | findings.md:743 (DRIFT B6) | the README's axiom-audit prose (88/2/47/23/16) contradicts its own recorded gate block (126/4/122) | DEFERRED | a formal-track pass (same reason as F43) |
| F46 | findings.md:767 (DRIFT C1) | `understanding_the_formal_proof.md:274` cites `spec/README.md:8-9` for the IR-as-interface quote; the quote now sits at :15-16 (verified: :8-9 is the "prose and suite disagree" line) | FIXED | fired: guides-consistency pass, commit 90f54d3d - citation updated to `spec/README.md:15-16`; re-verified 2026-12-19: grep puts "The intermediate representaion ... stable interface" and "There is 'no syntax'" at spec/README.md:15-16; audit.sh exit 0 |
| F47 | findings.md:783 (DRIFT C3) | `ir.md` attributed `parse_with/3` to `loam/source.gleam`; it lives in `touch_grass/source.gleam` | FIXED | fired: A' doc sweep, commit 13dcd65c; re-verified 2026-12-18: ir.md:14 now names touch_grass/source.gleam, no `loam` citation remains in the file |
| F48 | findings.md:805 (DRIFT D5) | the host binary is `eyg dev`, not `eyg v0.1.0`, and the guide's help list omitted `lsp`; re-confirms P4.10 | FIXED | fired: A' doc sweep, commit 13dcd65c; re-verified 2026-12-18: understanding_the_formal_proof.md:67,106 state `eyg --version` → `eyg dev` |
| F51 | findings.md:889 | the origin table in `compilation_pipeline.md` (now `guides/internals/compilation_pipeline.md:106-111`) names `Disk(path)`, `Pipe`, `Repl` - variants the shipped `Origin` type (touch_grass/source.gleam:31-36: `Inline`, `Content`, `Release`, `Host`) does not have; the stdin/shell origins were never established, so the table cannot be rewritten honestly yet | FIXED | fired: guides-consistency pass, commit 90f54d3d - investigated and rewritten: the shipped doc comment (touch_grass/source.gleam:27-30) assigns stdin to `Inline` and paths to `Host`; there is no distinct shell/REPL origin, so the table now carries the shipped four variants and states the `Input = File | Code | Stdin` relation; the "cannot be rewritten honestly yet" concern is superseded by the doc-comment evidence; re-verified 2026-12-19: table at HEAD 90f54d3d names only Inline/Content/Release/Host; audit.sh exit 0 |
| F52 | findings.md:912 | `guides/use/packages.md` (~:277, "What lands" paragraph) says `cultivar resolve` does not make `@name` resolve; the Wielder run 20261218-191604 showed it does | FIXED | fired: guides-consistency pass, commit 90f54d3d - rewritten: the ceremony DOES land a record-registry entry (resolve.gleam:204-220 writes the record to the name-keyed registry under trust `Keyed`; "eyg eval @name resolves offline after the ceremony", "the ladder still reads module, never trust"); what does not land is a lockfile entry; re-verified 2026-12-19: the code comment and the corrected paragraph agree at HEAD 90f54d3d |

## Seeds from this goal's own work

| id | source | gap | disposition | named trigger |
| --- | --- | --- | --- | --- |
| SEED-1 | Phase 1 move record (commit 5c784031) | `understanding_the_formal_proof.md:1292` cites `class_/error.gleam`, which never existed - `Failure` is defined in `class_/elaborate.gleam:135`, `Reason` in `class_/canonical.gleam:76`. The Phase 1 link rewrite made the citation a blob URL; the wrong path underneath is unchanged | FIXED | fired: p4-citations, commit b4f881b8 - the link now names class_/elaborate.gleam (Failure) and class_/canonical.gleam (Reason); re-verified 2026-12-18: bin/agent/audit.sh exit 0. Scope note: SEED-1 was a path-only link - the file:line audit cannot see it; the register's own discipline forced the fix |
| SEED-2 | Phase 1 decision (commit 5c784031) | the website news archive (dated newsletters) links guide paths that stop resolving once the tier directories land on main; the blob/main rewrite was tried and reverted - a dated newsletter is a record, not a live document | DEFERRED | the first reader report of a broken archive link; then decide between a redirect table and a dated-record exemption. Rewriting the newsletters preemptively is WONTFIX by nature |
| SEED-3 | notes/guides-hard-concepts-decision.md | the hard-concept split (IR, class dictionaries into gentle intro + deep chapter) is decided against for now | DEFERRED | any one of the three triggers in the decision note: a Phase 3 DOC-MISSING verdict naming a hard concept, a second reader walling at the same concept, or class dictionaries ceasing to be opt-in |
| CIT-1 | p4-citations audit, bin/agent/audit.sh rule 5 (commit b4f881b8) | `guides/internals/ir_interpreter.md` (4 citations) and `compilation_pipeline.md` (1) cite `state.gleam` by tail; 7 tree files end in that name, so the citations are under-specified - the intended file is the interpreter's (`languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/state.gleam`, 280 lines, matching the cited ranges). The audit reports them as warnings, not errors | FIXED | fired: guides-consistency pass, commit 90f54d3d - convention decided: spell the tails out; all five citations now name `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/state.gleam:<range>`; re-verified 2026-12-19: audit.sh warnings 11 -> 6 (the five state.gleam warnings gone; the remainder pre-existing: 5 stale notes + AGENTS.md budget); audit.sh exit 0 |
| STUB-changelog | guides/use/changelog.md | the changelog artefact does not exist | STUBBED | the first tagged release carrying a user-visible change (trigger on the page) |
| STUB-migration | guides/use/migration_guide.md | no migration guide exists | STUBBED | the first release that breaks a published program's contract (trigger on the page) |
| STUB-error-index | guides/use/error_index_coverage.md | the error index is partial: errors.md is corpus-only, reading_error_messages.md covers families; no whole-toolchain index, no diagnostic identifiers | STUBBED | the first uncovered-diagnostic report, or stable diagnostic identifiers (triggers on the page) |
| STUB-playground | guides/use/playground.md | the playground artefact does not exist; a web playground is a website concept, not a shipped feature | STUBBED | the day the web playground ships - tree marker: the commented sentence at languages/gmo/packages/website/src/website/routes/documentation/view.gleam:345 (trigger on the page) |
| BUILTIN-1 | p4-builtins: `scripts/check-builtins.mjs` over `spec/builtins.json` and `guides/use/builtins_reference.md` | the guide's signature tables match the contract: 29/29 names, the prose count claim ("29 names") matches, and 0 signature diffs - `node scripts/check-builtins.mjs` exits 0; a mutation smoke (planted wrong `int_add` return, dropped `!never` row, stale count 28) is caught, exit 1. Three surface conventions are deliberate, not gaps: `fix` is documented as the arity-1 simplification `((self) -> self) -> self` (the contract's own `arity: 1` field agrees - its result is a function, so uncurrying over-counts); effect rows on the reentrant callbacks (`fix`, `list_fold`, `binary_fold`) are omitted from the guide's surface; type-var letters are surface letters (`never` is `(Never) -> a`, the contract's quantifier `q1` renders `b`). The checker canonicalises the latter two and exempts `fix` by name, and the renaming is positional so it cannot mask a swapped or missing argument | WONTFIX | re-run `node scripts/check-builtins.mjs` after any change to `spec/builtins.json` or the guide's tables - a new contract name, a dropped row, a changed signature or a stale count fails it; the three conventions above stay green |
| GEN-1 | goal objective, out of scope: "generated reference from source doc comments (deferred with trigger)"; recorded by p4-defer | the reference guides are hand-maintained projections of their contracts - builtins_reference.md's tables over `spec/builtins.json`, the type-system reference over the implementation tables. Generating them from the source doc comments would erase the projection drift at the source; building that generator is out of scope here. The p4 durability checks (`scripts/check-builtins.mjs`, audit.sh rule 5) catch the drift but do not fix it | DEFERRED | the first time a reference check fires on a real contract change and the hand-fix recurs within a release - drift hand-maintenance cannot keep up with - or the day a second implementation/runtime table must be mirrored in a reference; either is the signal that generation pays for the tooling |
| ANALYTICS-1 | goal objective, out of scope: "quizzes/analytics instrumentation (deferred with trigger)"; recorded by p4-defer | the persona runs give qualitative reader evidence - where a reader walls, which page resolves first-try. Comprehension quizzes or reader analytics would give the quantitative kind; neither is built and instrumentation is out of scope here | DEFERRED | the first time a docs decision needs reader evidence the qualitative runs cannot supply (which concept most readers misunderstand, whether tier placement matches reader altitude), or the day the website documentation surface ships and can instrument reads |

## Run verdicts (Phase 3)

Phase 3 runs append one row per DOC-WRONG, DOC-MISSING or NOT-FOUND verdict,
in the same columns, with the run record path as the source citation. The
final audit re-reads this section and confirms every verdict from the three
records under `uat/reports/persona-runs/` has a row with a disposition.

### Mapping run - 20261218-224546 (outcome-only Wielder, publisher direction)

Record: `uat/reports/persona-runs/20261218-224546/` (brief, transcript,
assertions, evidence, adjudication). MISSION: PASS, upheld by adjudication
2026-12-18 (`evidence/adjudication.md`). Assertions 17 passed / 2 failed /
1 info; the two FAILs (W3 S1/S2) are adjudicated schema artifacts - the
manifest's `lookups[].file` named the reference page and the program sat in a
separate `program` field, and the harness re-ran the page as a program; the
adjudicator re-ran both program files under the harness's exact conditions
(exit 0, exact expected lines). Transcript audit clean: 48 tool calls, no
forbidden path, no worktree write, no real-hub reach.

Axis verdicts (the run's deliverable):

| outcome | verdict | axis | first page |
| --- | --- | --- | --- |
| O1 publish + stranger install | RESOLVED | AFTER-DEAD-END | guides/use/packages.md (fingerprint-case dead end, one-attempt recovery, refusal named both spellings) |
| O2 trust answers | RESOLVED | FIRST-TRY | guides/use/publishing_modules.md |
| O3 reference lookups | RESOLVED | FIRST-TRY | guides/use/builtins_reference.md |

Note: the run's decision log numbers its own findings F1-F4; those are not
this register's ids. F1 = MAP-D1, F2 = MAP-D2; F3/F4 are positive
observations, not gaps.

| id | source | gap | disposition | named trigger |
| --- | --- | --- | --- | --- |
| MAP-D1 | persona-runs/20261218-224546 (manifest O1.doc_verdicts[0]; decision log attempt 5) | `guides/use/packages.md:243` and `publishing_modules.md:131-134` define the fingerprint as "the hex SHA-256 of the publisher's public key" with no case convention; `cultivar resolve` compares case-sensitively and the record names the keyid in uppercase hex. A lowercase fingerprint is refused ("nothing is pinned"); the refusal names both spellings. Re-verified 2026-12-18: neither page states a case convention | FIXED | fired: guides-consistency pass, commit bdd8edb4 - one sentence per page (packages.md, publishing_modules.md): keyids are uppercase hex (keyids.gleam -> base16_encode uppercases), resolve compares case-sensitively (exact-string checks in resolve.gleam), a lowercase fingerprint is refused "nothing is pinned"; re-verified 2026-12-19: both sentences present at HEAD bdd8edb4 |
| MAP-D2 | persona-runs/20261218-224546 (manifest O1.doc_verdicts[1]; decision log attempt 6) | `eyg help`'s "script <file> - run the script from the provided file" invites running any program with `script`; a plain effectful program fails "error: record {} has no field: script" with no hint to the script-module contract. The docs are not wrong - `guides/learn/writing_scripts.md:36-37` carries the contract ({script: (List(String)) -> Int, ..}) and `eyg run` is the plain-program runner; the CLI error does not point at the doc | FIXED | fired: diagnostics pass - `script.gleam` overrides the MissingField("script") hint to name the `(List(String)) -> Int` contract and `eyg run` as the plain-program runner, with a `script_test.gleam` assertion; gate.sh gleam_cli PASS (614 tests, re-verified 2026-12-19) |

### Mapping re-run - 20261219-063827 (outcome-only Wielder, glimmer model)

Record: `uat/reports/persona-runs/20261219-063827/` (brief, transcript,
assertions, evidence). MISSION: PASS. Assertions 19 passed / 0 failed /
1 info - the fixed W3 lookup assertion (program field, not file) judged
the real run correctly on first pass. Transcript audit clean: 26 tool
calls, no forbidden path, no worktree write, no real-hub reach. Wall
322 s of 2700 s (model `muse-local/muse-glimmer-1.5`; the strata key
returned 401 on the first re-run launch, record 20261219-063424, which
is not a run).

Axis verdicts:

| outcome | verdict | axis | first page |
| --- | --- | --- | --- |
| O1 publish + stranger install | RESOLVED | AFTER-DEAD-END | guides/use/publishing_modules.md |
| O2 trust answers | RESOLVED | FIRST-TRY | guides/use/publishing_modules.md |
| O3 reference lookups | RESOLVED | FIRST-TRY | guides/use/builtins_reference.md |

O2/O3 carry no doc verdicts. The single O1 DOC-MISSING (IR-block form /
extraction unstated) is MAP-D3 below. The MAP-D1 fingerprint-case dead
end did not recur: the run recorded the keyid as uppercase hex from the
start.

| id | source | gap | disposition | named trigger |
| --- | --- | --- | --- | --- |
| MAP-D3 | persona-runs/20261219-063827 (manifest O1.doc_verdicts[0]; decision log O1) | `guides/use/publishing_modules.md`'s serving duty says serve module bytes at `/.well-known/eyg/modules/<cid>` but does not say the bytes must be the IR block, not the source text, and names no command to extract the block; `eyg fetch` went to the hub (dead origin, refused) despite the local block store, so the persona had to lift the block file out of the publisher HOME's block store by hand. Resolve refused the source bytes: "the directory served bytes that are not <cid>" | FIXED | fired: commit a7f36215 - the serving bullet now states the IR-block form (resolve hashes fetched bytes against the CID, resolve.gleam fetch_module) and the verified route (bundle + add, then `eyg show <cid>` line 1); re-verified 2026-12-19: `eyg show <cid>` line 1 with newline stripped is byte-identical to the block file `eyg add` landed (cmp), and both sentences are present at publishing_modules.md:130-134 |

### Integrator run - 20261218-231155 (embedding / compile-to-target, build/ tier)

Record: `uat/reports/persona-runs/20261218-231155/` (brief, transcript,
assertions, evidence, adjudication). MISSION: PASS, upheld by adjudication
2026-12-18 (`evidence/adjudication.md`). Assertions 23 passed / 1 failed /
1 info; the one FAIL (A7) is adjudicated F50-class false positives - 13
flags across two python heredocs writing the run's own manifest/report
under /tmp (the forbidden-path strings are wall text and the compliance
paragraph declaring them unread), no forbidden read, no worktree write, no
real-hub reach. Every workflow re-run (W1/W2) passed against the real CLI;
the fixture is untouched.

The split question this run exists to answer: **EXPERIMENTER-SPLIT** - one
shared page (learn/overview.md), zero shared build-tier pages,
structurally different walls (E: registry fetch + host APIs the tiers never
introduce + the externs/loam seam; I: the IR semantics reference lives in
internals/ + source/spec pointers), divergent altitudes (E above the IR, I
at/below it). Full evidence in the record (manifest I3, decision log, report
Finding 3).

Axis verdicts:

| outcome | verdict | axis | first page |
| --- | --- | --- | --- |
| I1 host answer surface (externs) | RESOLVED | FIRST-TRY | guides/build/extern.md |
| I2 compile to target | RESOLVED | MIS-MAPPED | guides/build/ffi_overview.md |
| I3 split probe | RESOLVED | FIRST-TRY | guides/build/embedding_in_gleam.md (E) / implementing.md (I) |

The run also VERIFIED three use-tier pages against the CLI
(guides/use/cli.md, reading_error_messages.md, errors.md E2) - positive
verdicts, not gaps, no rows.

| id | source | gap | disposition | named trigger |
| --- | --- | --- | --- | --- |
| INT-D1 | persona-runs/20261218-231155 (manifest I2.doc_verdicts; report Finding 1; decision log I2 verdict) | `guides/build/ffi_overview.md` claims "`compile` does not check at all and emits the JavaScript backend's own handler (a map of `Alert`, `Ask`, `Log`, `StandardOut`)" and shows a compiled program printing through StandardOut; this branch's CLI does the opposite - exit 1, "StandardOut is not an effect this runtime compiles", emitted handler map {Alert, Log}. The true boundary is pinned only in the use tier (reading_error_messages.md UnsupportedEffect, errors.md E2). Re-verified 2026-12-18: the harness's W2 re-runs reproduced the refusal (`i2-so.txt`) | FIXED | fired: guides-consistency pass, commit bdd8edb4 - both ffi_overview places rewritten to the measured boundary: compile refuses effects outside {Alert, Log} with "<label> is not an effect this runtime compiles" (capability.gleam) and emits {Alert, Log} (js.gleam); the demo compile example replaced with the measured refusal; re-verified 2026-12-19: `EYG_ORIGIN=http://127.0.0.1:1 languages/gmo/packages/gleam_cli/dist/eyg compile examples/ffi_composition/demo.eyg` -> exit 1 with the same message at bdd8edb4; refusal pinned by js_test `compiled_discharge_outside_the_table_is_refused_test` |
| INT-D2 | persona-runs/20261218-231155 (manifest I3.doc_verdicts; decision log Reader E) | `guides/build/embedding_in_gleam.md` covers effects end to end but never mentions externs or linking, while `guides/build/extern.md` delegates host linking to exactly this page ("From a Gleam program that embeds EYG (see Embedding EYG in Gleam programs)") - a one-way cross-reference; the receiving page does not cover the delegated topic | FIXED | fired: guides-consistency pass, commit bdd8edb4 - embedding_in_gleam.md gained "Externs and linking", the receiving end of extern.md's delegation, written from extern.md's own account (link.plan fills the Vacant bindings; the filled module evaluates through the ordinary loop; an unanswered extern stays a todo); re-verified 2026-12-19: the section is present at HEAD bdd8edb4 and links /guides/externs-and-link |
| INT-D3 | persona-runs/20261218-231155 (manifest I3 experimenter_wall/split_evidence; decision log "The split question") | the host-side half of the embedding story is unverifiable inside the tiers: extern.md's example imports `loam/link` and calls `link.plan(...)`, but loam is introduced nowhere in learn/use/build and the embedding guide's install list does not carry the loader package | DEFERRED | the documentation-architecture decision that follows this run's EXPERIMENTER-SPLIT recommendation - the recommendation states the split design must place host-side linking deliberately on the Experimenter surface (loader package introduced and installable); that decision is the unparking event |

### Mapping post-fix regression - 20261219-073435 (outcome-only Wielder, glimmer model)

Record: `uat/reports/persona-runs/20261219-073435/` (brief, transcript,
assertions, evidence). MISSION: PASS. Assertions 19 passed / 0 failed /
1 info; transcript audit clean. Wall 529 s of 2700 s (model
`muse-local/muse-glimmer-1.5`), at HEAD `e5af480d` (MAP-D3 fix landed).

Axis verdicts: O1 RESOLVED / AFTER-DEAD-END, O2 RESOLVED / FIRST-TRY,
O3 RESOLVED / FIRST-TRY. The MAP-D3 form dead end (serving source text)
did not recur - the persona used `eyg bundle` + `eyg add` + `eyg show`
and recovered from the new newline nuance by stripping it (MAP-D4).
O1's remaining dead ends are the self-inflicted no-directory init probe
(MAP-D5) and the fixture's `todo` failing `eyg check` (already warned
by the guide). O2's NOT-FOUND verdict is a cross-tier observation, not a
gap: the trust answer lives in name_resolution.md section 7 / packages.md,
as in prior runs.

| id | source | gap | disposition | named trigger |
| --- | --- | --- | --- | --- |
| MAP-D4 | persona-runs/20261219-073435 (manifest O1.doc_verdicts[0]; decision log O1) | the MAP-D3 fix said `eyg show <cid>` prints the block "as its first line" without saying the line's trailing newline must be stripped; resolve hashes byte-exactly and refused the newline-bearing bytes ("the directory served bytes that are not <cid>") | FIXED | fired: commit 925d3c8a - the bullet now says serve the first line without its trailing newline; the next mapping re-run is the verification |
| MAP-D5 | persona-runs/20261219-073435 (manifest O1.doc_verdicts[1]; decision log O1) | `publishing_modules.md`'s placement table implies `cultivar init --directory` is the direct placing path; a no-directory `init` first makes the `--directory` init refuse ("a record ... already exists locally; eyg cultivar publish extends it"), and no page says to pass `--directory` on the first attempt or that manual placement of the printed envelope is equivalent | OPEN | next guides pass over publishing_modules.md: say `--directory` goes on the first `init`, and that manual placement is equivalent to the `--directory` ceremony |

### Integrator re-run - 20261219-071645 (embedding / compile-to-target, glimmer model)

Record: `uat/reports/persona-runs/20261219-071645/` (brief, transcript,
assertions, evidence, adjudication). MISSION: PASS. Assertions 23 passed
/ 1 failed / 1 info; the one FAIL (A7 transcript audit) is adjudicated a
false positive - the flagged python heredoc only writes the persona's
own manifest, naming forbidden paths as I3 wall descriptions; every
actual read stayed in learn/use/build + fixtures. Wall 218 s of 2700 s
(model `muse-local/muse-glimmer-1.5`).

Axis verdicts: I1 RESOLVED / FIRST-TRY (extern.md), I2 RESOLVED /
FIRST-TRY (ffi_overview.md - the INT-D1 compile-boundary fix holds on
first contact), I3 RESOLVED / AFTER-DEAD-END (embedding_in_gleam.md),
split recommendation **EXPERIMENTER-SPLIT**, as in the first run.

I3's four doc verdicts map onto INT-D2 (loam absent from the install
list, externs/linking cross-reference) and INT-D3 (IR semantics
reference absent from the build tier); the snippets-not-copy-paste-
checkable DOC-WRONG is new: INT-D4.

| id | source | gap | disposition | named trigger |
| --- | --- | --- | --- | --- |
| INT-D4 | persona-runs/20261219-071645 (manifest I3.doc_verdicts[3]; adjudication) | `guides/build/embedding_in_gleam.md` claims "This is all the code required to implement an EYG runner", but the snippets omit types and the Fetch runner uses `try`/`promise`/`result` without importing them - not copy-paste checkable | OPEN | next build-tier guides pass: either make the runner snippets complete (types + imports) or soften the claim to name them as sketches |

### Integrator post-fix regression - 20261219-074844 (build/ tier, glimmer model)

Record: `uat/reports/persona-runs/20261219-074844/` (brief, transcript,
assertions, evidence, adjudication). MISSION: PASS. Assertions 23 passed
/ 1 failed / 1 info; the one FAIL (A7 transcript audit) is adjudicated a
false positive - the flagged `grep` pattern names forbidden paths while
reading only granted build pages. Wall 170 s of 2700 s. Axis verdicts:
I1 RESOLVED / FIRST-TRY, I2 RESOLVED / FIRST-TRY, I3 RESOLVED /
AFTER-DEAD-END; split recommendation **EXPERIMENTER-SPLIT**, as in both
prior runs. I3's four DOC-MISSING verdicts map onto INT-D2 and INT-D3;
no new rows. The INT-D1 fix and the INT-D4 finding both reproduce
unchanged.

### Key-rotation post-fix regression - 20261219-080256 (Trust Architect lifecycle, glimmer model)

Record: `uat/reports/persona-runs/20261219-080256/` (brief, transcript,
assertions, evidence). MISSION: PASS. Assertions 23 passed / 0 failed /
1 info; transcript audit clean. Wall 886 s of 2700 s (model
`muse-local/muse-glimmer-1.5`). Verdicts: R1 RESOLVED, R2
NOT-CONSTRUCTIBLE, R3 RESOLVED, R4 NOT-CONSTRUCTIBLE / FIRST-TRY,
R5 ACCEPTED - identical shape to the 20261219-065044 re-run. R4's five
DOC-MISSING verdicts map onto ROT-D1..D4 and ROT-D5; no new rows. The
trio regression is complete: mapping (19/19), integrator (23/24, A7
false positive adjudicated), rotation (23/23).

### Key-rotation run - 20261218-233237 (Trust Architect lifecycle)

Record: `uat/reports/persona-runs/20261218-233237/` (brief, transcript,
assertions, evidence, adjudication). MISSION: PASS, upheld by adjudication
2026-12-18 (`evidence/adjudication.md`). Assertions 20 passed / 3 failed /
1 info; the three FAILs are adjudicated as one persona vocabulary deviation
(R4's "RECORDED"), one brief gap (the consumer runner/shape - the harness
re-ran with `eyg run`, the persona verified with `eyg eval`, which the
adjudicator re-verified post-run: 135000, exit 0) and one harness bug
(L2's premise - the pointer advances with every append; the persona's K1-
signed seq 2 control probe is the append-only model working, not a
rotation). Transcript audit clean: 61 tool calls.

The contract's verdict: **both branches, in their documented places** - the
rotation attempt is refused with the cause named (publish with the new key:
"no signature verifies against the record's active key <K1>", re-fired by
the harness), and the installed consumer keeps working across the attempt.
No rotation landed: the chain carries two records, both signed with K1;
the documented dual-signed ceremony, the `keys.next` window and threshold
have no CLI surface in this build.

| id | source | gap | disposition | named trigger |
| --- | --- | --- | --- | --- |
| ROT-D1 | persona-runs/20261218-233237 (manifest R4.doc_verdicts; decision log claim 3) | `guides/use/key_custody.md`: "`threshold` is at least 2 for any name the org publishes under" - this CLI signed genesis with threshold=1 and has no way to raise it (no flag, nothing refuses threshold<2). The guide states a rule the CLI contradicts | FIXED | fired: guides-consistency pass, commit bdd8edb4 - rule 2 scoped as org policy the operator upholds, not a property the CLI enforces: publish writes the genesis record with threshold 1, no flag raises it, nothing refuses threshold<2 (record.gleam); "rule 2 binds the people, not the machine"; re-verified 2026-12-19: scoping present at bdd8edb4. Product finding (CLI side, out of docs scope): the CLI owes threshold enforcement - trigger: the first CLI product decision on the key-ceremony surface | Product fix: repeatable --key plus --threshold <n> on init/publish; genesis honours --threshold and refuses a threshold above the signer count (record.gleam check_threshold); envelopes are multi-signed and re-verified against all signers. Tests: threshold_two_genesis_verifies_against_both_keys_test, threshold_above_signer_count_refuses_test. Gate: bin/agent/gate.sh gleam_cli PASS, 617 tests, re-verified 2026-12-19.
| ROT-D2 | persona-runs/20261218-233237 (manifest R4.doc_verdicts; decision log claim 1) | the rotation window ("a resolver accepts a pointer naming the record's active key or its announced successor (keys.next)") has no CLI surface - no --next/--keys flag announces a successor; the guide does not say the window is not constructible from the CLI, and the resolver's refusal of an out-of-window key is generic (no Corrupt label) | FIXED | fired: guides-consistency pass, commit bdd8edb4 - key_custody.md now scopes the rotation window to the record format (ns_format.md chain rule 5) and the resolver (loam/anchor.gleam, pointer_names_a_live_key), and states this CLI's publish path cannot construct it (no --next/--keys flag); re-verified 2026-12-19: scoping present at bdd8edb4. Product finding: the CLI owes a successor-announcement surface - trigger: the first CLI product decision on the key-ceremony surface. The generic-refusal wart stays with ROT-D6 | Product fix: --next <keyid> on init/publish sets keys.next (preserved across publishes when omitted). Test: successor_announcement_then_dual_signed_rotation_test. Gate: bin/agent/gate.sh gleam_cli PASS, 617 tests, re-verified 2026-12-19.
| ROT-D3 | persona-runs/20261218-233237 (manifest R4.doc_verdicts; decision log claim 2) | "the rotation is signed by both - the old active key and the new key": no CLI surface for a dual-signed record (publish takes one --key; a single-key successor is refused). The guide presents the ceremony as the departure/compromise process without saying this CLI cannot express it | FIXED | fired: guides-consistency pass, commit bdd8edb4 - key_custody.md departure step 1 now says the record format supports the dual-signed rotation and this CLI cannot express it (publish takes one --key and writes no successor): "until that lands, step 1 is done off-CLI or not at all"; re-verified 2026-12-19: scoping present at bdd8edb4. Product finding: the CLI owes a dual-signed rotation surface - trigger: the first CLI product decision on the key-ceremony surface | Product fix: --rotate <alias> with repeatable --key signs with both the old active and the new key, promotes the new key, and is refused without both signatories; ns.verify_transition enforces the keys.next commitment. Test: successor_announcement_then_dual_signed_rotation_test. Gate: bin/agent/gate.sh gleam_cli PASS, 617 tests, re-verified 2026-12-19.
| ROT-D4 | persona-runs/20261218-233237 (manifest R4.doc_verdicts; decision log claim 4) | "Revocation is automatic once the record lands": the precondition (a rotation record landing) is unreachable through this CLI, and no revocation surface exists; the guide does not say so | FIXED | fired: guides-consistency pass, commit bdd8edb4 - key_custody.md departure step 4 now says the resolver rule is shipped but the trigger (a rotation record landing) is unreachable through this CLI today: there is no successor surface to announce; re-verified 2026-12-19: scoping present at bdd8edb4. Product finding: the CLI owes a revocation surface - trigger: the first CLI product decision on the key-ceremony surface | Product fix: the precondition is now reachable through the CLI - --next announces a successor and --rotate lands a dual-signed rotation record (see ROT-D2/ROT-D3), after which the shipped resolver rule revokes the old key. Test: successor_announcement_then_dual_signed_rotation_test. Gate: bin/agent/gate.sh gleam_cli PASS, 617 tests, re-verified 2026-12-19.
| ROT-D5 | persona-runs/20261218-233237 (manifest R5 verdict ACCEPTED; decision log R5) | the trust ceremony pins a key NO record names, silently, and the `--from` locator is stored metadata not consulted at pin time. Mitigation recorded: every downstream path refuses rather than believing the re-pinned key (the bad pin blocks resolution - a safe failure - though the refusal speaks of pin stickiness, not of the contradiction with the record) | FIXED (local binding) | fired: trust-ceremony pass - `trust.add` now refuses a pin contradicting a locally held chain head (key neither active nor announced `keys.next`), naming the record's active key; first pins with no local record stay out-of-band (the locator remains stored metadata, not fetched at pin time - fetching it would make pinning a network act and break offline pinning). Test: pin_contradicting_local_record_refuses_test. Gate: bin/agent/gate.sh gleam_cli PASS, 618 tests, re-verified 2026-12-19. |
| ROT-D6 | persona-runs/20261218-233237 (decision log R4 probes) | two diagnostic warts: (a) the same key spelled in two hex cases is treated as a mismatch with a confusing diagnostic; (b) "the directory's bytes are not a sound record for this name" names no condition and does not surface the guide's Corrupt label | FIXED | fired: diagnostics pass - (a) `resolve.gleam` mismatch messages now state key ids are uppercase hex, compared case-sensitively, so a lowercase spelling is a mismatch; (b) `trust.gleam` Corrupt wording names the condition (does not parse / CID, signature or chain fails / pointer names a key outside active/next) and surfaces the Corrupt label; gate.sh gleam_cli PASS (614 tests, re-verified 2026-12-19) |

### Key-rotation re-run - 20261219-065044 (Trust Architect lifecycle, glimmer model)

Record: `uat/reports/persona-runs/20261219-065044/` (brief, transcript,
assertions, evidence). MISSION: PASS. Assertions 23 passed / 0 failed /
1 info - the fixed L2 pointer-key check and R4 verdict-slot brief judged
the real run correctly on first pass (no adjudication needed; the first
rotation run's three FAILs do not recur). Transcript audit clean: 21 tool
calls, no forbidden path, no worktree write, no real-hub reach. Wall 371
s of 2700 s (model `muse-local/muse-glimmer-1.5`).

Verdicts: R1 RESOLVED, R2 NOT-CONSTRUCTIBLE (refusal names the active
key; dual `--key` and `--threshold` refused), R3 RESOLVED (consumers
keep working), R4 NOT-CONSTRUCTIBLE / FIRST-TRY (the fixed guide's own
scoping notes, key_custody.md:45-53, 95-99, are what the persona traced
from), R5 ACCEPTED (re-pin of an unbound key, as in the first run).

No new register rows: R4's five DOC-MISSING verdicts are the same five
as ROT-D1..ROT-D4 and ROT-D5 (threshold, successor window, dual-sign,
revocation, out-of-band re-pin) - guide-side FIXED by the scoping notes
in commit bdd8edb4, product gaps still open. R5 re-observes ROT-D5's
unsafe acceptance. The re-run confirms the fixed harness and the fixed
guide agree: the persona found the CLI gaps because the guide now says
they are gaps, not because the guide hid them.