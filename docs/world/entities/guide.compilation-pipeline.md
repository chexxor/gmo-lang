---
id: guide.compilation-pipeline
type: entity
owner: delegate
status: current
verified_at: 2026-12-29
verify: "test -f guides/internals/compilation_pipeline.md && grep -c '^```mermaid' guides/internals/compilation_pipeline.md | grep -qx 4 && grep -oE '(languages/gmo/packages|spec|notes|guides|docs)/[A-Za-z0-9_./-]+\.(gleam|md|json)' guides/internals/compilation_pipeline.md | sort -u | xargs -r -I{} test -f {}"
confidence: high
sources: [guides/internals/compilation_pipeline.md, languages/gmo/packages/gleam_cli/src/gmo_cli.gleam, languages/gmo/packages/loam/src/loam/source.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam, languages/gmo/packages/gleam_parser/src/eyg/parser.gleam]
supersedes: null
superseded_by: null
---

# guide.compilation-pipeline

`guides/internals/compilation_pipeline.md` is the end-to-end map of how an EYG program reaches a result:
argv → read source → parse (dag-json tried before the text parser) → optional class-dictionary
elaboration → optional inference → run, eval or compile. Each stage in the guide names the file
that implements it, and the guide's verify command fails if a named path stops existing or the
diagram count changes.

Two facts the guide rests on, both re-checkable:

- Running does not type-check. `run`, `eval` and `script` never call inference; `check` does, and
  the elaboration pass runs its own inference over the class holes.
- `--classes <table>` is the only dialect switch, and it is read in exactly one place:
  `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam`. The `"""` string blocks are lexed only
  when that flag is present.

## Not this

Not the description of the representation itself - that is `formal.ir-mirror` and
`guides/internals/ir.md`. Not the contract a second runtime must keep, which is
`guides/build/ir_backends.md`. Not the effect surface: see `cli.effect-surface`.
