# P4 docs-vs-formal-mirror drift table — run `p4_uat1_20261218162225`

Persona: The Formalist. Worktree: `/home/chexxor/Git/eyg-pkg-mgr` (branch `feat/package-manager`, read-only;
nothing was written into it). All `$CLI` invocations ran with `EYG_ORIGIN=http://127.0.0.1:1` (dead origin)
and `HOME=/tmp/eyg-uat-p4-20261218-162225/home`. No Lean toolchain was run (operator constraint); every
mirror claim below was decided by reading/grepping `formal/lean/Theorems.lean` (3711 lines, located by
grep, never read whole) and by re-deriving the countable numbers with `wc`/`grep`. `formal/lean/audit/**`
and `uat/reports/**` were not read.

## Mission narrative

The prior review compared guides against the CLI but never tied `formal/lean/Theorems.lean` back to the
guides. This run closes that gap for 23 curated claims: A1-A6 (class_dictionaries.md vs the mirror),
B1-B7 (understanding_the_formal_proof.md + formal/README.md vs Theorems.lean), C1-C5 (ir.md + spec vs the
IR source), D1-D5 (compilation_pipeline.md + CLI behaviour). Method per claim: confirm the guide text
exists, trace it through the mirror (recording `Theorems.lean:<LINE> <name>` tie-backs or NONE), run
`$CLI` where the claim is behavioural, record one verdict, disposition every DRIFT.

Key environment measurements (all re-derived this run, none trusted from the mission text):

- `wc -l formal/lean/Theorems.lean` → 3711; `grep -c '^theorem '` → 126; `grep -c '^#print axioms'` → 126.
- `grep -c 'Mirrors '` → **89** (every one a `-- Mirrors …` comment line, verified); `grep -c 'Measures '` → 3;
  `grep -c 'Rules notes/metatheory-class-dictionaries.md:'` → 6.
- Forbidden-pattern grep `(^|[^[:alnum:]_])(sorry|axiom|variable|native_decide|trust)[^[:alnum:]_]` over the
  whole file including comments → **0 hits** (exit 1).
- `grep -n 'thesis 4' formal/lean/Theorems.lean` → no match. `grep -icE 'pars|source text|fromString'` → 0.
- Gleam `Failure` (`class_/elaborate.gleam:135`) has **8** constructors incl. `Malformed`; Lean `Failure`
  (`Theorems.lean:793`) has **9** = those 8 + mirror-only `stuck`.
- Declaration census live: 109 `def`, 23 `inductive`, 9 `structure`, 7 `abbrev`, 126 `theorem`.
- **Systematic citation shift**: the README's bridge-table line citations are 5 lines below the live
  declarations for every theorem (`candidates_eq` 1324 vs 1329, `t1_exact_hides_blanket` 1416 vs 1421,
  `rewrite_needs_no_fuel` 2885 vs 2890, `solve_needs_no_fuel` 2940 vs 2945, …45 checked), except the last
  three (`dictInsert_replaces` 3567, `nodes_other_is_a_leaf` 3576, `rewrite_other_unchanged` 3578), which
  are correct. The understanding guide's theorem citations match the live file; a minority of its other
  citations (Failure row `:771` vs 793; Head row `:308-317` vs 346-356; FirstPass `:1052-1056` vs 1057;
  Check `:1061-1062` vs 1066; guide_program1 `:1985` vs 1990) are stale the same way.
- `$CLI` = `/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr`, prints `eyg dev`; its
  `--help` names `elaborate` (with `--table <file>`) and `--classes <file>` ("opt in to the
  class-dictionary pass … for run, eval, check, compile, parse and script") — re-derived, not trusted.
- Host binary `/home/chexxor/.local/bin/eyg` (Dec 16 build): `--version` → **`eyg dev`**; `--help` (75 lines)
  lists 16 commands incl. `lsp`, and contains **no** `elaborate`, `--classes` or `--table` (grep count 0).

## Drift table

| # | Claim (source) | Formal tie-back | Actual | Verdict | Disposition |
| --- | --- | --- | --- | --- | --- |
| A1 | exact `c_h` hides blanket `c_any`; a broken exact entry is not rescued by a working blanket (class_dictionaries.md "Every report, as it renders" + "What the pass does, exactly" step 3) | Theorems.lean:1421 t1_exact_hides_blanket; :1438 t1_blanket_only; :1329 candidates_eq; :2165 t0_notAMember_shape | Mirror `candidates` (:890): keeps only exact-named entries when any exact name is present ("the exact name hiding the blanket one"); t1 states exact-beats-blanket in both directions; t0_notAMember_shape ties a failed fit to the single exact candidate (no fallback); corpus `broken-exact-not-rescued` expects not_a_member; both pinned tests exist in elaborate_test.gleam | ACCURATE | |
| A2 | "no new label is invented anywhere"; the rewrite "only ever produces a node that already existed" (class_dictionaries.md step 4 area; understanding_the_formal_proof.md "What the pass does, in four steps", citing elaborate.gleam:752-753) | Theorems.lean:2436 replaceNode_written; :2656 rewrite_new_labels; :2715 no_gensym; :2459 rewrite_shape; :2733 rewrite_no_new_reference (thesis 5) | elaborate.gleam:752-753 verified verbatim (`InScope -> ir.Variable(selection.instance)` / `Published(reference) -> ir.Reference(reference)`); `rewrite` replaces only holed `ir.Variable` nodes, all other kinds pass through; replaceNode_written: only an `Expr.var` changes, into a var or a reference; rewrite_new_labels: every new label is a selection's inst; no_gensym: no fresh symbols; `nothing_is_invented_for_generated_programs_test` exists | ACCURATE | |
| A3 | "The mirror adds two constructors the Gleam pass does not have, `stuck` and `malformed` (obligations 3 and 1)" (class_dictionaries.md:585, "Every report, as it renders") | Theorems.lean:793 inductive Failure (9 ctors) vs languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam:135 pub type Failure (8 ctors) | Gleam Failure = Missing, Ambiguous, Undetermined, ClassMismatch, NotAMember, ClassIllFormed, Unresolved, **Malformed** (8). Lean Failure = those 8 + **stuck** (:790 comment: "`stuck` is mirror-only … obligation 3"). README item 9 (:155, "8 vs 9, the extra one being mirror-only stuck") and the guide's Failure row (understanding :342, "nine constructors … stuck is mirror-only") are right; class_dictionaries.md is wrong — `malformed` is a live Gleam constructor (unreachable by `contextual`'s strict_zip invariant, per the corpus README, but not mirror-only) | DRIFT | DOC |
| A4 | seven-reason report table; "`AmbiguousDictionary` is not reachable from a program today: an exact entry hides the blanket entry, and a class has exactly one entry name per head" (class_dictionaries.md "Every report, as it renders") | Theorems.lean:2058 t2_ambiguous_shape; :2112 t2_missing_shape; :2219 t2_choose_success_singleton; :2165 t0_notAMember_shape | t2_ambiguous_shape: ambiguous ⇒ row unified ∧ `many.length ≥ 2` ∧ reported ids = exactly the survivors; t2_missing_shape: missing ⇒ candidates = []. Gleam's own Ambiguous doc comment (elaborate.gleam:136-141) gives the identical unreachability argument; corpus `two-published-entries` (two published entries under one name → ambiguous) matches the open-list item 4 story ("two published entries under one name are reported Ambiguous, and no program in the current language can print that report"). No contradiction in mirror or code | ACCURATE | |
| A5 | "The pass only accepts a rewrite when the rewritten program type-checks with no errors at all"; Limits: "If any hole fails, nothing is rewritten" (class_dictionaries.md step 4 + Limits row) | Theorems.lean:1141 elaborate (def); :1767 recheck_inl_inv; :1875 elab_preservation_check; Failure.unresolved at :793 | Mirror elaborate: `solve` failure → `.inr failures` with no rewrite at all (all-or-nothing); else rewrite, then `match chk.errorsOf out` — `[]` ⇒ `.inl (out, sels)`, else `.inr [Failure.unresolved errs]`. The `Check` argument is exactly the second-inference-pass data (obligation 9). Gleam tail identical (elaborate.gleam:167+): `case j.all_errors(second) { [] -> Ok(…); errors -> Error([Unresolved(errors: errors)]) }`; `accepted_programs_still_type_check_test` exists | ACCURATE | |
| A6 | "The guide's two programs (`:1942`, 4 theorems): Example 1 and the published-instance run from `guides/class_dictionaries.md`, as `Expr` literals, machine-checked" (formal/README.md block table) | Theorems.lean:1942 section "The guide's two programs, as literals"; :1990 guide_program1_selects_monoid_int; :2016 guide_program2_selects_published_monoid_int; :2023/:2033 …_is_an_elab_derivation | Exactly 4 theorems in the section. Prog 1 = `combine(monoid, 3, 4)` with `monoid_int` in scope → selects `monoid_int`, `Origin.inScope` — Example 1's first call site (class_dictionaries.md:389, verified). Prog 2 = the published-instance run: hole becomes `Expr.reference (Ref.content 42)`, `Origin.published` (the "Instances the program does not have in scope" section, class_dictionaries.md:455, verified; cid 42 is the Nat stand-in per obligation 2). The guide states outright "The second is not Example 2" — the inventory's example_2 framing matches no document claim; both documents agree with the mirror | ACCURATE | |
| B1 | census "3711 lines, 126 theorems … 89 `Mirrors` citations" vs item 11 "read all 70 `Mirrors` citations" (README:187) vs census paragraph "`Mirrors` counts 70 because the gate counts `Mirrors` lines only; the guide's census adds the 3 `Measures` lines … to get 73" (README:377) vs guide:682 "There are 70 lines containing `Mirrors `, 3 containing `Measures ` — 73 code citations" | re-derived: wc -l 3711; `^theorem` 126; `'Mirrors '` 89; `'Measures '` 3; `'^#print axioms'` 126; decls 109/23/9/7 | 3711/126/89 reproduce. "70" reproduces from nothing live: the file has 89 `-- Mirrors ` comment lines; check.sh:86 counts them (`grep -c 'Mirrors '`); the recorded gate block says 89; audit coverage is "1-89". 70 was the count before the contextual.gleam report-side mirror block (:3061-3214) added 19 citations (70+19=89 exactly). The census paragraph's claim that "the gate counts 70" contradicts the gate block in the same README; the guide's 70/73, its awk output "126 68 58" (live: 148 86 62) and its "126 top-level declarations: 90 def, 22 inductive, 7 structure, 7 abbrev" (live: 148; 109/23/9/7) are all stale. What each number counts: 89 = live Mirrors comment lines (the gate's count); 70 = pre-contextual-block count, dead; 73 = 70+3 Measures, dead (live equivalent 92); 126 = theorems, not "top-level declarations" (148) | DRIFT | DOC |
| B2 | "Nothing proves that a particular piece of surface text means the IR you intended … No such theorem exists here" (understanding_the_formal_proof.md "Surface language versus IR"); README "What is not proved" item 3 "There is no bridge theorem from a source string to an `Expr`" | NONE — the claim is an absence, and the absence is real | `grep -in 'parse' Theorems.lean` → 0 hits; no source/text/parser/String→Expr theorem exists anywhere in the file. Both documents' absence claims are true | ACCURATE | |
| B3 | FirstPass = structure with four fields tree/original/bindings/level (cited :1052-1056); Check = structure with one field errorsOf (cited :1061-1062); neither an axiom or variable; faithfulness obligation 9 names this (understanding_the_formal_proof.md "What the base system is") | Theorems.lean:1057 structure FirstPass; :1066 structure Check; header "Faithfulness obligations" at :10, obligation 9 at :48, block ends before :66 | FirstPass (:1057) has exactly `tree : List ANode`, `original : List Expr`, `bindings : Store`, `level : Nat`; Check (:1066) has exactly `errorsOf : Expr -> List (Expr × Reason)`; both are `structure`s and the file contains no axiom/variable (forbidden-pattern grep clean). Obligation 9 says the annotations "stay data the mirror is handed as `FirstPass` and `Check`" and is inside the cited :10-64 header. Cited ranges are ~5 lines low (both docs cite the same stale numbers); substance exact | ACCURATE | |
| B4 | "the file contains no `sorry`, no `axiom`, no `variable`, no `native_decide`, no `trust`"; gate pattern over the whole file INCLUDING comments (formal/README.md "What is proved" + gate section) | hand-run gate pattern: `grep -nE '(^\|[^[:alnum:]_])(sorry\|axiom\|variable\|native_decide\|trust)[^[:alnum:]_]' formal/lean/Theorems.lean` | 0 hits, exit 1 — file clean under the README's own pattern, comments included. The 130 lines containing the substring "axiom" are `#print axioms …` audit lines ("axioms", trailing s — the pattern does not match), which the README itself explains ("the audit block … prints the marker names by describing them, and the file follows its own rule") | ACCURATE | |
| B5 | thesis-6 citations: guide cites `rewrite_needs_no_fuel`:2890 / `solve_needs_no_fuel`:2945 (understanding :342, catalogue, Group C table); README bridge table cites 2885 / 2940 | Theorems.lean:2890 theorem rewrite_needs_no_fuel; :2945 theorem solve_needs_no_fuel | `grep -n '^theorem rewrite_needs_no_fuel'` → 2890; `solve_needs_no_fuel` → 2945. The guide's numbers land on the declarations; the README's are 5 low. The README's whole bridge table is 5 low for every theorem citation (45 checked) except the last three, which are correct | DRIFT | DOC |
| B6 | "of the 88 printed axiom sets 2 depend on no axioms at all while the other 86 name one, two or three … 47 name all …, 23 name two, 16 name exactly one" (README:95) vs the same README's gate block "#print axioms lines printed 126 / printing no axioms at all 4 / listing Lean's built-in axioms only 122" | `grep -c '^#print axioms' formal/lean/Theorems.lean` → 126 (re-derived) | 88 ≠ 126 and 2 ≠ 4: the README contradicts its own recorded gate output, and the live count (126) sides with the gate block. The guide's distribution table (4 none / 61 all-three / 28 two / 32 propext / 1 Quot.sound = 126; "122 of the 126 name something") also sides with the gate block. The live per-theorem split cannot be re-derived without Lean (that half UNVERIFIABLE — no Lean toolchain this run), but the prose-vs-recorded-gate tension is decidable and real. The guide also carries the same stale number once (:1622 "The gate checks that 88 Lean theorems are proved with no sorry and no postulates") | DRIFT | DOC |
| B7 | "the file uses theses 0, 1, 2, 3, 5, 6, 7 and never states a thesis 4"; plan note heads Progress=1, Preservation=2, Determinism=3, Coherence=4, Hygiene=5, Termination=6, Naming=7; "the note's 4 is the file's 2" (formal/README.md "Two numberings are in use") | notes/formal-proof-plan.md:515 "How the numbering lines up"; Theorems.lean `grep -n 'thesis 4'` → no match | Plan note :515 states exactly that mapping: "This note's headings are Progress=1, Preservation=2, Determinism=3, Coherence=4, Hygiene=5, Termination=6, Naming=7 … There is no thesis 4 in the file", with the table row "Theorem 4, Coherence → file thesis 2". The file carries t0_/t1_/t2_/t3_/t7_ prefixes and zero "thesis 4". Crossover holds exactly as stated. Side note: the plan note's "the blocks … count … 123, and `grep -c '^theorem '` prints 123" is stale (live 126; the note omits the last 3-theorem block) — outside this claim's text | ACCURATE | |
| C1 | the IR-as-interface doctrine is "declared as such in `spec/README.md`" (guides/ir.md "Why the IR is the interface"); understanding_the_formal_proof.md quotes `spec/README.md:8-9`: "The intermediate representaion [sic] of EYG is the stable interface for the language. There is 'no syntax' for the EYG language." | n/a (spec, not mirror) | The quote exists verbatim — including the "representaion" typo the guide marks [sic] — but at spec/README.md:**15-16**, not :8-9. Lines 8-9 are now "prose here explains them. Where prose and suite disagree, the suite is right." (the "Normative status" paragraph displaced the quote). The doctrine sentence in ir.md is present and the spec does declare the doctrine; only the line anchor is stale | DRIFT | DOC |
| C2 | "The expression itself has **21 constructors**, defined in `languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam`" vs the JSON code table immediately below listing 23 rows (guides/ir.md "The shape of a node") | n/a (IR source) | `pub type Expression(m)` at tree.gleam:17-43 has exactly **21** constructors (Variable…Reference, counted). The table has 23 rows because `Reference` — one constructor — is written three ways depending on which `Reference` variant it holds: `#` (Content/CID), `@` (published package, by name and release), `.` (relative location). 21 constructors + 2 duplicate Reference rows = 23 encoding rows. The prose means 21 = constructor count, which is what the code has; the table is an encoding table, not a constructor list. No contradiction | ACCURATE | |
| C3 | "`parse_with/3` tries `json.parse(code, dag_json.decoder(...))` **before** it tries the text parser. An IR document is a valid EYG program in exactly the same way a text program is." — ir.md attributes this to `loam/source.gleam`; recorded outputs: both parses print the same JSON, eval prints `1` (guides/ir.md "How text becomes IR" + intro) | n/a (source) | Behaviour confirmed: `$CLI parse -c 'let x = 1 x'` and `$CLI parse -c '{"0":"l","l":"x","v":{"0":"i","v":1},"t":{"0":"v","l":"x"}}'` both print `{"0":"l","l":"x","t":{"0":"v","l":"x"},"v":{"0":"i","v":1}}` (byte-identical, exit 0); `$CLI eval -c '<that JSON>'` prints `1` (exit 0). JSON-before-text confirmed in `parse_checked_with` (touch_grass/source.gleam:122-152: `dag_json.decode_spanned` → `json.parse(code, dag_json.decoder(…))` → `parser.all_from_string_with`). BUT `parse_with/3` lives in `languages/gmo/packages/touch_grass/src/touch_grass/source.gleam:71`, not `loam/source.gleam` — that file is a 39-line input/path helper (`read_input`, `resolve_filepath`) that imports touch_grass/source and defines no parse function | DRIFT | DOC |
| C4 | "Every function in EYG takes one argument. `f(x, y)` in the surface syntax is `Apply(Apply(f, x), y)`"; recorded `eyg parse -c 'total(monoid, steps)'` = `{"0":"a","a":{"0":"v","l":"steps"},"f":{"0":"a","a":{"0":"v","l":"monoid"},"f":{"0":"v","l":"total"}}}` with `"a"` = Apply (guides/ir.md; understanding_the_formal_proof.md "Where the class vocabulary enters") | n/a | `$CLI parse -c 'total(monoid, steps)'` → `{"0":"a","a":{"0":"v","l":"steps"},"f":{"0":"a","a":{"0":"v","l":"monoid"},"f":{"0":"v","l":"total"}}}` (exit 0) — byte-for-byte identical to the recorded JSON. `"a"`=Apply, `"v"`=Variable per ir.md's code table; the shape is Apply(Apply(total, monoid), steps), currying confirmed | ACCURATE | |
| C5 | "`spec/ir_suite.json` pins encoding, decoding and hashing of IR" — checked, not proved (formal/README.md "What is not proved" item 3; understanding_the_formal_proof.md) | n/a | The suite is 22 cases, each `{name, text?, source, cid}` — e.g. `variable`, `apply`, `let`, `vacant`, `cid reference`, `release`, `string with line breaks`. `languages/gmo/packages/gleam_ir/test/eyg/ir/dag_json_test.gleam#ir_suite_test` reads it, runs `codec.decoder(Nil)` on each `source` (decoding) and `helpers.cid_from_tree(source)` against each recorded `cid` (encoding+hashing); `languages/gmo/packages/gleam_parser/test/eyg/spec_conformance_test.gleam` pins the text→source direction. The suite does carry cases for all three. Side note: the guide's coverage-boundary sentence "spec/ir_suite.json pins with its 21 cases" is stale — the file has 22 cases (21 distinct top codes; no `.` relative-reference case) | ACCURATE | |
| D1 | "`eyg run` and `eyg eval` never type-check; `eyg check` does. A program with a type error can still run, and the builtins catch at runtime what inference would have caught statically." (guides/compilation_pipeline.md "The short version" item 3) | n/a | Program `!int_add("a", 1)`: `$CLI eval` → exit 1 `error: unexpected term, expected: Integer got: "a"` (runtime builtin error, not a type-check refusal); `$CLI run` → same runtime error; `$CLI check` → exit 1 `error: type mismatch: Integer required, String supplied` (static). The error wording/hint differ between runtime and check, confirming eval/run did not type-check and the builtin caught the error at runtime | ACCURATE | |
| D2 | the pass is opt-in only: without `--classes` a class hole fails `variable undefined` / `missing variable` in run/eval/check/compile/parse/script; with it, the commands run the pass (class_dictionaries.md "Read this first" + Limits row 1; guide layer map "layer 4 is currently *not* on the path … unless … the opt-in flag") | n/a | Guide's `add` fence program (`total(add, 3, 4)` + add.json table from the guide's json fence, extracted to work/add.json): `eval`/`run` WITHOUT flag → exit 1 `error: variable undefined: add` (hint "check the variable name or add a `let` binding before it is used"); `check` WITHOUT flag → exit 1 `error: missing variable 'add'`; `run --classes add.json` → exit 0, prints `7`; `eval --classes add.json` → the pass ran (hole selected, 7 computed) and then `error: unhandled effect StandardOut("7")` — eval has no effect handler, as designed. Elaboration actually works and is opt-in | ACCURATE | |
| D3 | "`eyg elaborate` … takes a program and a class table as JSON, prints the dictionary selected for every class hole, then the rewritten program as IR JSON"; elaborate fences record `// -> <class> <head> -> <instance>`; "`--classes` is a synonym of `--table` for `elaborate`" (class_dictionaries.md "Read this first" + "How the examples are written") | n/a | `$CLI elaborate --table add.json -c '<add_three_numbers program>'` → exit 0, output exactly: `add int -> add_int`, `add record_imag_real -> add_record_imag_real`, `add record_x_y -> add_record_x_y`, then the rewritten program as one line of IR JSON (4 lines total) — matching the guide's recorded selections verbatim. `$CLI elaborate --classes add.json -c …` → exit 0, byte-identical output: `--classes` works as `--table` for elaborate | ACCURATE | |
| D4 | "Effects are not calls. `perform` produces a break out of the evaluator, and the CLI's host layer decides what to do with it." (guides/compilation_pipeline.md "The short version" item 4) | n/a | `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/break.gleam` defines `Reason(m, c)` incl. `UnhandledEffect(label, value)`; `languages/gmo/packages/loam/src/loam/execute.gleam:151-160` raises `break.UnhandledEffect(label, lift)` at an effect and hands the continuation back (`evaluation.Conclude(#(reason, meta, env, k), resume)` → `evaluation.await(resume_interpreter(value, env, k))`). The host decides, observed: `eyg run` handles StandardOut (printed `7`, D2e) while `eyg eval` refuses it (`unhandled effect StandardOut("7")`, D2b) | ACCURATE | |
| D5 | host binary `~/.local/bin/eyg`: "`eyg --version` → `eyg v0.1.0`", "has neither the flag nor an `elaborate` subcommand, so on this host no command runs the pass at all", help "lists `shell, tui, script, eval, check, run, compile, parse, share, fetch, publish, signatory, overlay` and nothing else"; class_dictionaries.md:27 "`elaborate` is not in a published `eyg` binary yet" | n/a | `/home/chexxor/.local/bin/eyg --version` → **`eyg dev`** (exit 0), not `eyg v0.1.0` — independently re-derived, matching the prior reviewer's note. `--help` (75 lines) lists 16 commands: check, compile, eval, fetch, help, overlay, parse, publish, run, script, share, shell, signatory, tui, version, **lsp** — the guide's 13-name list omits `lsp` (a real command) plus version/help, so "and nothing else" is false. The substantive claim holds: zero hits for `elaborate`/`--classes`/`--table` in the host help, so on this host no command runs the pass; class_dictionaries.md:27's "not in a published binary yet" is consistent | DRIFT | DOC |

## Findings

### A3 — class_dictionaries.md says the mirror adds TWO Failure constructors; it adds one

- Claim (guides/class_dictionaries.md:585, "Every report, as it renders"): "The mirror adds two
  constructors the Gleam pass does not have, `stuck` and `malformed` (obligations 3 and 1)."
- Evidence: `languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam:135` `pub type
  Failure(annotation)` has **8** constructors: Missing, Ambiguous, Undetermined, ClassMismatch,
  NotAMember, ClassIllFormed, Unresolved, **Malformed**. `formal/lean/Theorems.lean:793`
  `inductive Failure` has **9**: those same 8 plus `stuck`, with the comment at :790 "`stuck` is
  mirror-only: it reports fuel exhaustion, which the unbounded Gleam code cannot reach
  (obligation 3)". The other documents already say this correctly: formal/README.md:155 ("`Failure`
  has 8 and Lean's `Failure` has 9, the extra one being mirror-only `stuck`"), the understanding
  guide's Failure row (:342, "nine constructors … `stuck` is mirror-only"), and the recorded gate
  output ("class_/elaborate.gleam#Failure constructors, live vs Lean Failure 8 vs 9 (stuck is
  mirror-only: obligation 3)"). `Malformed` is a live Gleam constructor — the corpus README and
  `corpus_covers_every_reachable_report_test` describe it as unreachable because `contextual`'s
  `strict_zip` invariant prevents it, which is a different statement from "the Gleam pass does not
  have it". The pairing "(obligations 3 and 1)" is also off: obligation 3 is the fuel obligation
  (stuck), obligation 1 is about `Reason`'s six cases, not Failure constructors.
- Disposition: **DOC** — the misleading side is one stale prose sentence in class_dictionaries.md;
  the code, the mirror, the README and the guide's Failure row all agree and are right. A maintainer
  fixes the sentence.
- Severity: **wart** — a real factual error about the pass's report vocabulary, but isolated to one
  sentence that the rest of the documentation (three other places) contradicts correctly.

### B1 — the citation census says 89 in one breath and 70/73 in the next; 70 no longer counts anything

- Claim: formal/README.md "What is in this directory": "89 `Mirrors <file>#<fn>` citations — one per
  *mirrored Gleam function*"; but item 11 (:187): "The mirror-seam audit read all 70 `Mirrors`
  citations in two passes"; and the census paragraph (:377): "`Mirrors` counts 70 because the gate
  counts `Mirrors` lines only; the guide's census adds the 3 `Measures` lines … to get 73 citation
  markers spread over 126 top-level declarations." The guide (:682): "There are 70 lines containing
  `Mirrors `, 3 containing `Measures ` — 73 code citations"; (:1736) "two independent passes over all
  70 `Mirrors` citations".
- Evidence: re-derived — `grep -c 'Mirrors ' formal/lean/Theorems.lean` → **89**, and all 89 lines
  are `-- Mirrors …` comment lines. `check.sh:86` (`citations=$(grep -c 'Mirrors ' Theorems.lean)`)
  is the gate the census paragraph describes, and it counts 89; the README's own recorded gate block
  prints "89 citation lines" and "citation coverage (both roles) 1-89". The contextual.gleam
  report-side mirror block (Theorems.lean:3061-3214) carries exactly 19 `Mirrors` citations — 70+19=89
  — so 70 is the pre-block count, frozen in three documents. The census paragraph's explanation is
  also wrong on its own terms ("the gate counts 70") and on its tail ("126 top-level declarations":
  live declarations are 148 = 109 def + 23 inductive + 9 structure + 7 abbrev; 126 is the theorem
  count). The guide's recorded awk output "126 68 58" does not reproduce either (live: `148 86 62`).
  What each number actually counts: **89** = live `Mirrors` comment lines (what the gate counts, what
  the audit trail indexes 1-89); **70** = dead count, the file before the contextual block; **73** =
  70 + 3 `Measures`, also dead (live equivalent 92); **126** = theorems.
- Disposition: **DOC** — every wrong number is prose in the README and the guide; the gate and its
  recorded output are self-consistent and correct.
- Severity: **substantive** — the census and the audit-coverage story are the formal docs' credibility
  spine ("re-measure, don't trust"), item 11 (70) directly contradicts item 12's recorded "coverage
  1-89", and a reader re-deriving the counts per the documents' own commands cannot reconcile them.

### B5 — the README's bridge-table line numbers are systematically 5 low; the guide's are right

- Claim: understanding_the_formal_proof.md cites `rewrite_needs_no_fuel`:2890 and
  `solve_needs_no_fuel`:2945 (Failure row :342, catalogue Termination row, Group C table);
  formal/README.md's bridge table cites `rewrite_needs_no_fuel` 2885 and `solve_needs_no_fuel` 2940.
- Evidence: `grep -n '^theorem rewrite_needs_no_fuel' formal/lean/Theorems.lean` → **2890**;
  `grep -n '^theorem solve_needs_no_fuel'` → **2945**. The guide lands on the declarations; the README
  does not. This is not a one-off: 45 bridge-table citations checked, every one 5 low except the last
  three (`dictInsert_replaces` 3567, `nodes_other_is_a_leaf` 3576, `rewrite_other_unchanged` 3578 —
  correct), e.g. `candidates_eq` 1324 vs 1329, `t1_exact_hides_blanket` 1416 vs 1421,
  `t2_ambiguous_shape` 2053 vs 2058, `rewrite_new_labels` 2651 vs 2656, `t7_selection_uses_fits_not_names`
  2963 vs 2968. The README's "What is proved" also cites `elaborate` at Theorems.lean:1136 (live def at
  :1141), and the guide's layer map cites "elaborate at 1136, nodes at 974, rewrite at 1000" (live
  :1141/:979/:1005).
- Disposition: **DOC** — the stale side is the README's bridge-table anchors (and a few guide anchors);
  the declarations themselves are fine, and the guide's numbers are the ones that land.
- Severity: **wart** — the bridge table is the README's primary navigation aid and 45 of its 48 anchors
  miss by 5 lines, but every anchor is recoverable by theorem name.

### B6 — the axiom-audit prose (88/2/47/23/16) contradicts the same README's recorded gate (126/4/122)

- Claim: formal/README.md:95 "What is proved": "of the 88 printed axiom sets 2 depend on no axioms at
  all while the other 86 name one, two or three of Lean's own three axioms: 47 name all of `propext`,
  `Classical.choice` and `Quot.sound`, 23 name two, 16 name exactly one." The same README's gate block
  (measured 2026-12-01) prints: "#print axioms lines printed 126 / printing no axioms at all 4 /
  listing Lean's built-in axioms only 122".
- Evidence: `grep -c '^#print axioms' formal/lean/Theorems.lean` → **126** (re-derived this run).
  88 ≠ 126 and 2 ≠ 4 — the README disagrees with its own recorded gate output, and the live file sides
  with the gate. The guide's distribution table (4 none / 61 all-three / 28 two / 32 `[propext]` /
  1 `[Quot.sound]`, "122 of the 126 name something") independently sides with the gate block. The
  guide carries the same stale number once more at :1622 ("The gate checks that 88 Lean theorems are
  proved with no `sorry` and no postulates"). The live per-theorem split (which of the three axioms
  each of the 126 theorems names) is **UNVERIFIABLE** this run — re-deriving it needs Lean to elaborate
  the file and print the audit, and the operator constraint forbids running the toolchain; but the
  prose-vs-recorded-gate tension needs no Lean: it is arithmetic inside one document against a count
  that reproduces by grep.
- Disposition: **DOC** — the wrong side is stale prose in the README (and one stale sentence in the
  guide); the recorded gate output and the live count are the self-consistent pair.
- Severity: **wart** — misleading counts in a headline section; a reader quoting the prose propagates
  numbers the repository's own gate refutes.

### C1 — the spec quote moved from :8-9 to :15-16; the guide's anchor is stale

- Claim: understanding_the_formal_proof.md "Surface language versus IR": "the project says out loud
  which layer is the language ([`spec/README.md:8-9`])" followed by the block quote "The intermediate
  representaion [sic] of EYG is the stable interface for the language. There is 'no syntax' for the
  EYG language."
- Evidence: the quote exists **verbatim** — including the "representaion" typo the guide marks [sic] —
  at `spec/README.md:15-16` (`grep -n 'representaion'` → 15; `grep -n 'no syntax" for the EYG'` → 16).
  Lines 8-9 are now different prose: "prose here explains them. Where prose and suite disagree, the
  suite is right." / "The prose companion - node taxonomy, evaluation rules, effect algebra," — the
  "Normative status" paragraph that opens the file displaced the quote downward. The substance of the
  claim (the doctrine is declared in spec/README.md, word for word) is intact; only the line anchor is
  stale.
- Disposition: **DOC** — the spec's content is fine; the guide's citation is stale.
- Severity: **friction** — a reader following :8-9 lands on unrelated prose, but the quoted text is one
  `grep` away and the section heading ("Why 'no syntax'") is right there.

### C3 — ir.md attributes `parse_with/3` to loam/source.gleam; it lives in touch_grass/source.gleam

- Claim: guides/ir.md intro: "the proof that it is true in code is one line: `loam/source.gleam`'s
  `parse_with/3` tries `json.parse(code, dag_json.decoder(...))` **before** it tries the text parser.
  An IR document is a valid EYG program in exactly the same way a text program is."
- Evidence: `parse_with/3` is defined at `languages/gmo/packages/touch_grass/src/touch_grass/source.gleam:71`.
  `languages/gmo/packages/loam/src/loam/source.gleam` is 39 lines and defines only `read_input` and
  `resolve_filepath`; it imports `touch_grass/source` but defines (or re-exports) no parse function —
  `grep -rn 'parse_with' packages/*/src` hits touch_grass only. The JSON-before-text behaviour itself
  is real and confirmed in `parse_checked_with` (touch_grass/source.gleam:122-152):
  `dag_json.decode_spanned(code, …)` → `json.parse(code, dag_json.decoder(Location(origin, Json)))` →
  `parser.all_from_string_with(code, blocks)`, and the recorded CLI outputs reproduce exactly:
  `$CLI parse -c 'let x = 1 x'` and `$CLI parse -c '{"0":"l","l":"x","v":{"0":"i","v":1},"t":{"0":"v","l":"x"}}'`
  both print `{"0":"l","l":"x","t":{"0":"v","l":"x"},"v":{"0":"i","v":1}}` (exit 0, byte-identical);
  `$CLI eval -c '<that JSON>'` prints `1` (exit 0).
- Disposition: **DOC** — the behaviour and every recorded output are right; the file attribution in the
  prose is wrong (the code moved to touch_grass and the guide never followed).
- Severity: **friction** — the one-line proof is real but a reader sent to loam/source.gleam finds
  nothing there; the correct file is one grep away.

### D5 — the host binary is `eyg dev`, not `eyg v0.1.0`, and its help is not the 13 names "and nothing else"

- Claim: understanding_the_formal_proof.md:67 and :106: "The `eyg` binary installed on this host
  (`~/.local/bin/eyg`, `eyg --version` → `eyg v0.1.0`) has neither the flag nor an `elaborate`
  subcommand"; :106-108: its `--help` "lists `shell, tui, script, eval, check, run, compile, parse,
  share, fetch, publish, signatory, overlay` and nothing else". (The worked example at :1331 also
  builds on the v0.1.0 string.)
- Evidence: `/home/chexxor/.local/bin/eyg --version` → **`eyg dev`** (exit 0) — independently
  re-derived this run, confirming the prior reviewer's note that the host reports something other than
  v0.1.0 (the host binary is a Dec 16 build; this branch's `$CLI` also prints `eyg dev`).
  `--help` (75 lines) lists 16 commands: check, compile, eval, fetch, help, overlay, parse, publish,
  run, script, share, shell, signatory, tui, version, **lsp** — the guide's list omits `lsp` (a real
  runtime command, "start the language server on stdio (weave M1)") as well as version/help, so "and
  nothing else" is false. The substantive claim does hold: `grep -cE 'elaborate|--classes|--table'`
  over the host help → **0**, so on this host no command runs the class pass; and
  class_dictionaries.md:27 ("`elaborate` is not in a published `eyg` binary yet") remains consistent.
  Per the operator constraint the probe stopped at --version/--help; the guide's :1331 claim about
  `eyg elaborate <file>` behaviour was not probed.
- Disposition: **DOC** — the guide's description of the host is stale (the host binary changed builds);
  the binary's behaviour is not contrary to any contract the documents bind it to.
- Severity: **wart** — the version string appears twice and anchors a worked example, and the "and
  nothing else" claim is checkably false, but the run's actual concern (no pass reachable on the host)
  is confirmed.

## What worked well

- **The formal mirror's substance held up everywhere it was probed.** Every thesis tie-back the guides
  claim exists and says what they say: exact-hides-blanket (t1), hygiene (replaceNode_written /
  rewrite_new_labels / no_gensym), report shapes (t2_ambiguous_shape / t2_missing_shape), the re-check
  gate (elaborate's `chk.errorsOf` match + `Failure.unresolved`), the all-or-nothing rule, and the two
  guide programs as machine-checked literals. The mirror is a faithful formal object; the drift is all
  in the documents' *descriptions of* the mirror's bookkeeping.
- **The gate-recorded numbers are trustworthy.** The recorded gate block (126/126/89/4/122, coverage
  1-89, Failure 8-vs-9) reproduced under every hand re-derivation. When prose and gate block conflict,
  the gate block was right every time (B1, B5, B6) — a maintainer can treat it as the source of truth.
- **The CLI is exactly as the guides promise.** `elaborate` prints the selection lines then the IR
  JSON; `--classes` is a genuine synonym of `--table` for elaborate; the pass is genuinely opt-in and
  genuinely works under the flag (`eyg run --classes add.json` printed `7`); IR documents parse and
  evaluate through the same commands as text; eval/run do not type-check while check does; `perform`
  breaks out to the host. The Q5 question — does elaboration work — has a clean yes.
- **The differential corpus is a real bridge.** Reading `formal/lean/corpus/` fixtures (two-published-
  entries, broken-exact-not-rescued) confirmed the mirror's report shapes match the pass's reachable
  outcomes, and each fixture carries its `from_test` provenance.
- The one systematic mechanical issue — the README bridge table's 5-line-stale anchors and the census's
  frozen "70" — is exactly the kind of drift a citation gate should catch, and `check_citations.sh`
  evidently does not cover the bridge table's `` `name [`NNNN`]` `` link format (its own description
  says it greps `name` :NNNN citations); worth extending the gate to that format.
