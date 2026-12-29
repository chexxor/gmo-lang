# seq getting-started UAT report — 2026-12-29

Persona: first-time `seq` user, docs-only (see `brief.md`). Harness:
`run_uat.sh`; raw output in `transcript.txt`.

| claim | status | evidence |
| --- | --- | --- |
| Every `seq` fence in the guides compiles through the real entry point | done | `node scripts/docs-fence-check.mjs` → "all seq fences compile", exit 0 |
| A first-time user can compile from a shell | done | `scripts/seq-cli-check.sh` → PASS (valid dag_json for `examples/basics.seq`; golden parse error + exit 1 for a broken file) |
| Getting-started → next-guide path is green | done | `bin/agent/gate.sh seq_compiler` → 25 passed, PASS (includes `todos_app_structure_test` and `examples_test`) |
| Linearity rule is guarded | done | `node scripts/mutation-check-seq.mjs` → exit 0, "mutation detected" |

## Blocked / unverified

- **No live interpreter execution.** The docs-fence check proves the
  guides' programs compile to well-formed EYG-IR; running that IR
  under `gleam_interpreter` is unverified (JS-target only). Same
  limitation as the previous UAT report.
- **Fences are checked, not included.** `docs-fence-check.mjs` extracts
  fences from the markdown and compiles them, so drift between a
  fence and `examples/*.seq` is now caught by the check — but the two
  copies still exist.
- **No `eyg seq` subcommand.** The entry point is a standalone
  `gleam run -m seq_compiler/main`; integrating it into the main CLI
  is out of scope for this goal.
