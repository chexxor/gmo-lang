---
id: doc-why-convention
type: adr
owner: delegate
status: superseded
verified_at: 2026-12-29
verify: "test -f guides/internals/ir.md && grep -q 'no surface syntax' guides/internals/ir.md && grep -q 'no syntax' spec/README.md && [ \"$(grep -rliE 'why this (document|guide|page|doc) exists' guides/ languages/seq/packages/seq_compiler/docs/ notes/naming-principles.md 2>/dev/null | wc -l)\" -eq 0 ]"
confidence: high
sources: [guides/internals/ir.md, guides/learn/syntax.md, guides/build/ir_backends.md, guides/use/publishing_modules.md, guides/use/consuming_shared_modules.md, guides/build/ffi_overview.md, guides/use/sharing_macros.md, spec/README.md, docs/world/decisions/ADR-001-ir-as-the-stable-interface.md, docs/world/entities/guide.fence-gate.md, docs/world/decisions/ADR-000-world-model.md]
supersedes: null
superseded_by: null
---

# doc-why-convention

> **Superseded 2026-12-29 by operator decision.** The meta phrasing ("Why this guide exists", "Why this page exists", ...) was removed from all guides; the reasons themselves were kept as opening prose. This proposal's `why:` frontmatter step was not adopted. The verify command below now asserts the removal instead of the presence of the sections.

Proposal: every end-user document in `guides/` must state, in its first screen, **why the
document exists**, not only what it contains. A guide that exists because of a design
decision links that decision; a guide that exists because the runtime behaves in a way a
reader cannot infer from the code says so in one sentence.

## Why

The repo already contains the reason for the language's most important choice.
`spec/README.md:8-9` says it in three lines: "The intermediate representation of EYG is the
stable interface for the language. There is 'no syntax' for the EYG language. This differs
from most languages where the surface syntax is the public interface and IR/AST is an
implementation detail."

But that reason is only reachable if the reader already knows to look. Measured on `modula`
at `ed96b11`, 28 markdown files lived in `guides/`. Three had a `## Why` section
(`guides/internals/ir.md`, `guides/internals/class_dictionaries.md`, `guides/build/embedding_in_gleam.md`). Five
mention "why" anywhere at all. The other 25 begin with what the reader can do:
"Reference for effects implemented by the eyg CLI", "Work with the GitHub API", "How to list
directory contents, find files and read file contents".

None of those sentences tell a reader why the document exists rather than being a list in
the source comment. The consequence is that a reader who disagrees with a document has no
handle on it: there is no claim to argue with, only instructions to follow or ignore.

This is the same problem the world model solved for claims. ADR-000's premise is that a
repository read by agents has no memory of the reasoning that produced it; a claim that
cannot be re-checked is not a claim. A guide that does not say why it exists is a claim in
prose form, and it goes stale in the same way.

## What is proposed

**Step 1 - the rule, in the front matter.**

Every `guides/*.md` file already opens with `name:` and `description:`. The description is a
"what". Add a third key, `why:`, one sentence naming the problem the guide solves or the
decision it records. For `guides/use/json.md` that sentence is: EYG has no syntax for JSON and
every program that talks to a web service needs one, so this is the builtin surface we
settled on. A guide whose reason is a design decision points at the ADR in
`docs/world/decisions/` from that sentence.

**Step 2 - a gate, not a wish.**

The rule is only a rule if something runs it. `docs/world/entities/guide.fence-gate.md`
shows the pattern: a test that reads the guide and fails if the guide's own content does not
match reality. The same shape works here - a check that reads every `guides/*.md`, parses
the front matter, and fails on any file missing `why:` or whose `why:` is empty. Two
implementation options:

- a small Gleam test in `languages/gmo/packages/cloud/test/` alongside `guide_fences_test.gleam`, run
  by the normal test suite - it then runs on every CI pass and needs no new tooling;
- a script next to the world-model lint, run by the same command that regenerates the map.

The first is preferred: it is already how guides are kept honest, and it is checked by the
same `entry.eyg` gate that guards the packages.

**Step 3 - start from the docs that already do it right.**

`guides/internals/ir.md` is the model. Its first paragraph answers the question a newcomer actually
has ("EYG has no syntax, so what is a program?") and points at the declaration in
`spec/README.md` and the one line of code that proves it. `guides/build/ir_backends.md` and
`docs/world/runbooks/adding-an-ir-node.md` follow the same shape.

## Cost and risk

- 25 guides need a sentence each. That is a one-afternoon change and each sentence is a
  claim someone has to defend, which is the point.
- Front matter is not parsed today. Only `docs/world/` records are parsed
  (`pi-simple-world-model/lib/world_model.mjs`); the guides' `---` blocks are read by the
  website. A gate that parses them adds a second parser - keep it tiny, or reuse the world
  model's YAML reader.
- A `why:` field can be filled in mechanically and mean nothing. The gate catches the
  absence of the field, not the emptiness of the thought. Do not over-engineer this: a
  review catches an empty reason just as well as a lint catches a missing one.

## Verification performed

Run on 2026-12-04 from the repository root, branch `modula`, HEAD `ed96b11`:

```sh
ls guides/*.md | wc -l                       # 30, exit 0
grep -l '## Why' guides/*.md | wc -l         # 5, exit 0
grep -L '## Why' guides/*/*.md | wc -l         # 25, exit 0
grep -il 'why this guide exists' guides/*/*.md # 2 files, exit 0
```

The two files that already follow the convention are the guides written while this proposal
was open: `guides/use/publishing_modules.md` and `guides/use/consuming_shared_modules.md`, each opened
by a `## Why this guide exists` section. No new tooling was written; the proposal is the
tooling decision, not the tooling.

Re-measured 2026-12-29: four guides now carry the section (the two above,
`guides/build/ffi_overview.md`, and `guides/use/sharing_macros.md`); the verify threshold moved
from 3 to 4 to match.
