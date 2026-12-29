---
id: formal.mirror-coverage
type: entity
owner: delegate
status: suspect
verified_at: 2026-12-29
verify: 'C=$(sh formal/lean/census.sh) && [ "$(printf "%s\n" "$C" | grep -c "blob sha current:")" = 14 ] && [ "$(printf "%s\n" "$C" | grep -c "mirrored Gleam files, each blob sha equal to git hash-object 14")" = 1 ] && [ "$(printf "%s\n" "$C" | grep -cE "ir/tree.gleam#Expression constructors, live 22")" = 1 ] && [ "$(printf "%s\n" "$C" | grep -cE "languages/gmo/packages/gleam_parser \(files, lines\) +10 2927")" = 1 ] && [ "$(printf "%s\n" "$C" | grep -cE "of those, mirrored by this file +3 \(no surface-syntax theorem")" = 1 ] && [ "$(printf "%s\n" "$C" | grep -cE "contextual.gleam, report side and do_infer first slice mirrored, not whole \(obligation 9\) 14 of 80 definitions cited here, 1390 lines")" = 1 ] && [ "$(printf "%s\n" "$C" | sed -n "/^  blob sha current:/,/^inference\/levels_j/p" | grep -c .)" = 28 ]'
confidence: high
sources: [formal/lean/census.sh, formal/lean/check.sh, formal/lean/check_citations.sh, formal/lean/Theorems.lean, languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam, guides/internals/understanding_the_formal_proof.md, formal/README.md]
supersedes: null
superseded_by: null
---

# formal.mirror-coverage

Two facts about `formal/lean/Theorems.lean` that are not about its proofs: whether its citations
describe the code that is here, and how much of the repository it does **not** model. Both are
printed by `sh formal/lean/census.sh` on every run, and `sh formal/lean/check.sh` calls that script,
so a run of the formal gate cannot skip them. Measured 2026-12-26.

## The citations are current, and that is machine-checked

Each `/-! ### \`path\` (blob <sha>) -/` section header in the Lean file names one mirrored Gleam
file — fourteen of them. `census.sh` resolves each name against the tracked source tree (`git ls-files`,
so the `build/` copies of the same sources are not candidates; a name matching more than one path
fails outright), and requires the cited sha to equal `git hash-object` of that file as it sits on
disk. Every sha mentioned anywhere in the file must be one of those fourteen. Current set:

| mirrored file | blob sha |
| --- | --- |
| `languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam` | `3cf2f0315c7f78c54ad541e6f556916d9e37955a` |
| `languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/canonical.gleam` | `64684cdde713f38b7a572dac4d87c8d7e7885b36` |
| `languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding.gleam` | `98d9737600511314a069eda363a46943b431ea95` |
| `languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam` | `3c7ad97b8a98471e4c0af23e80fb9b15f34dc813` |
| `languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/error.gleam` | `14af67a93c6867d1ae035c9c475c96ac655ba149` |
| `languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam` | `1fb9a7ad351101cd613d82cf5b2af9ebdf5b3dc5` |
| `languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam` | `5a5b1a6bb96c57b61691edca1a3e3c066db12d2f` |
| `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/value.gleam` | `fd03cd754dc5bf3930d424e4d8bf072376f85f06` |
| `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/state.gleam` | `7835bcb65b0c9d426b716eef67adbf4c9dbb9a73` |
| `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/evaluation.gleam` | `2f4f3c2be4d2fc489caf4abec4b3553abe7986cc` |
| `languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/expression.gleam` | `6b66d2ac173f50a6d3690f92d90f98c92e81a518` |
| `languages/gmo/packages/gleam_parser/src/eyg/parser/token.gleam` | `324189197b1bdbe6599d48031ec839af0010ef9b` |
| `languages/gmo/packages/gleam_parser/src/eyg/parser/lexer.gleam` | `ba553593cfa7a350081096de277ca8a1a11eb829` |
| `languages/gmo/packages/gleam_parser/src/eyg/parser/parser.gleam` | `739caf338d589034e562c8bd04a99064d8f58c7c` |

Reproduced 2026-11-26: changing one character of the `class_/elaborate.gleam` sha made the gate print
`FAIL cited blob 3cf2f0315c7f78c54ad541e6f556916d9e37955f is not the current hash of languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam (it is 3cf2f0315c7f78c54ad541e6f556916d9e37955a): the mirror describes a stale reading of the Gleam code`
and exit 1; restored, green. Because the comparison is with the working tree, an uncommitted edit to a
mirrored Gleam file fails here too.

This kills one failure mode and not the other. A citation can no longer quietly describe a version of
the code nobody has. It can still be a wrong reading of the code that is here — that half stays a
cited faithfulness obligation, see [formal.lean-proof](formal.lean-proof.md).

## The coverage boundary, counted from the live sources

| | live | mirrored | where the gap is written down |
| --- | --- | --- | --- |
| `ir/tree.gleam#Expression` constructors | 22 | `Expr` has 6, one of them the `other` catch-all | obligation 8 |
| `ir/tree.gleam#Reference` constructors | 5 | `Ref` has 5, but a `Cid` stands as a `Nat` | obligation 2 |
| `type_/binding/error.gleam#Reason` constructors | 17 | `Reason` has 6 | obligation 1 |
| `class_/elaborate.gleam#Failure` constructors | 8 | `Failure` has 9 — `stuck` is mirror-only | obligation 3 |
| `languages/gmo/packages/` src files / lines | 9 / 1870 | 1 (`tree.gleam`) | obligations 2 and 8 |
| `languages/gmo/packages/` src files / lines | 10 / 2927 | 3 | [surface-ir-bridge](../proposed/surface-ir-bridge.md) |
| `languages/gmo/packages/` src files / lines | 13 / 5181 | 6 | — |
| `inference/levels_j/contextual.gleam` | 1390 lines, 80 definitions | 14 definitions cited as mirrored | obligation 9 |

So: "the IR is mirrored" means `tree.gleam` and nothing else in `languages/gmo/packages/` — the JSON
encoding (`dag_json.gleam`, 228 lines), the content-addressed container (`car.gleam`, 162), the
identifier itself (`cid.gleam`, 23), `integer.gleam` (17) and `utils.gleam` (8) have no Lean model.
The published form of the IR — what `spec/ir_suite.json` pins with its 21 cases and their content
identifiers — is therefore outside the proved layer, and obligation 2 is the price: nothing here can
say anything about how a content identifier is computed or printed.

"The pass is mirrored" says nothing about syntax beyond a fragment: 2927 lines of parser, 3 files mirrored (token/lexer/parser, fragment forms only). The base inference
pass is split, not absent: `census.sh` counts 14 of its 80 definitions as cited by the mirror — the
context record, the analysis record, reason resolution, the report builder, the expected-type check
and the reference loop — and the remaining 66, headed by `do_infer`, are the code that writes the node
annotations. The grant field of the context record (`builtins`) is one of the un-cited half: it is
handed to `do_infer` and the report side never reads it, so the mirror erases it. Those annotations are still data the theorems are handed, which is why every progress or
preservation statement in the Lean file is conditional on them.

## How it is re-checked

`sh formal/lean/census.sh` (no Lean toolchain needed) prints the block; `check.sh` runs it and stops
on a non-zero exit; `sh formal/lean/check_citations.sh` compares the block quoted in
`guides/internals/understanding_the_formal_proof.md` and `formal/README.md` against the live output in both
directions, so a number that changes in the code and not in the docs fails the
[formal.proof-guide](formal.proof-guide.md) claim. The 28 lines it compares (14 sha lines, 14 census
lines) matched verbatim at this revision, re-run 2026-12-26.

## Not this

- Not a claim that the mirror reads the Gleam code correctly. It checks that the *shas* name the code
  that is here.
- Not a claim that the un-mirrored modules are unimportant or that the gap should stay: the parser
  gap is a proposal in [surface-ir-bridge](../proposed/surface-ir-bridge.md), and the IR encoding gap
  has no proposal yet.
- Not a claim about the EYG suites: `spec/ir_suite.json` and the Gleam package loops are separate,
  independent gates.
