# seq UAT report — 2026-12-29 (supersedes 2026-12-28)

Update 2026-12-29: the two "blocked" items below were closed. There is
a standalone shell entry point (`gleam run -m seq_compiler/main --
<file.seq>`), and docs fences are machine-checked by
`scripts/docs-fence-check.mjs`. The getting-started docs-only persona
(`uat/seq/getting-started-uat/`) now compiles the getting-started
program and `examples/todos.seq` through that entry point. What remains
unverified is evaluation: `gleam_interpreter` is JavaScript-target
only, so compiled IR is proven by dag_json round trip, not execution.

Persona: first-time `seq` user, docs-only (see `brief.md`). Harness:
`run_uat.sh`; raw output in `transcript.txt`.

| claim | status | evidence |
| --- | --- | --- |
| All 7 `examples/*.seq` compile and their IR survives a dag_json round trip | done | `bin/agent/gate.sh seq_compiler` → 25 passed (incl. `examples_test` with todos round-trip + structure tests) |
| Golden error messages match the docs' claims | done | `test/seq/golden_test.gleam` (6 exact messages) in the same run |
| Macro hygiene renames binders AND references (regression: `substitute` used to stop at `Bin` etc.) | done | `macro_expands_hygienically_test` + `macro_hygiene_through_binop_test` assert exactly 2 renamed `y_m0` uses |
| Codata dummy-arg convention reconciled at call sites | done | `codata_zero_arg_call_gets_dummy_arg_test` asserts the call passes `Empty` and the method is `Lambda("__dummy", …)` |
| Linearity rule is guarded | done | `node scripts/mutation-check-seq.mjs` → exit 0, "mutation detected" |
| seq appears in the repo gate | done | `bin/agent/gate.sh --dry-run --all` lists `seq_compiler  beam`; CONTRIBUTING.md BEAM loop includes it |

## Blocked / unverified

- **Standalone shell entry point exists (2026-12-29).**
  `gleam run -m seq_compiler/main -- <file.seq>` prints EYG-IR as
  DAG-JSON without touching `gleam_cli`; exercised by
  `scripts/seq-cli-check.sh` and the getting-started UAT harness.
  Still no `eyg seq` subcommand (out of scope). Unverified: behaviour
  of compiled IR under the real interpreter — `gleam_interpreter` is
  JavaScript-target only, so evaluation is proven by dag_json round
  trip, not execution.
- **Docs fences are machine-checked (2026-12-29).**
  `scripts/docs-fence-check.mjs` compiles every `seq` fence in
  `docs/`; drift fails the check rather than waiting for review.
- **Codata call-site reconciliation is annotation-driven.** The dummy
  argument is appended when the receiver's type is a known codata
  name (annotation or direct codata literal); receivers behind
  non-annotated bindings keep the old behaviour. Documented in
  `docs/internals/ir-mapping.md`.
