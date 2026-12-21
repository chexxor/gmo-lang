---
name: plan-pantry-growth
description: Detailed plan for pantry growth: string and result sub-records, second app migration
date: 2026-12-21
---

# Plan (A) — pantry growth: `string` + `result` sub-records, second app migration

Status: plan only; no (A) code written until the goal task list is updated from this plan.
Baseline: `chexxor` at `17574d22` (2026-12-21). Pantry at `eyg_packages/pantry/{entry,index,test}.eyg`, wired into root `entry.eyg:18`.

## Why

Pantry today covers `integer`, `list`, `boolean`, `equality` — enough for TodoMVC
(`examples/todomvc/todos.eyg`, zero `!builtins`). Every other EYG program still
reaches for raw `!string_*` / `Ok`/`Error` constructors. (A) closes the two gaps
that block the remaining apps: strings (the only builtin family with no pantry
coverage) and Result plumbing (currently hand-rolled per file).

## Scope

### A1. `string` sub-record (`eyg_packages/pantry/index.eyg`)

One thin wrapper per builtin in `guides/use/builtins_reference.md` (Strings table),
same pass-through style as `integer`:

| pantry name | builtin | notes |
| --- | --- | --- |
| `append` | `!string_append` | |
| `length` | `!string_length` | grapheme count |
| `uppercase` | `!string_uppercase` | |
| `lowercase` | `!string_lowercase` | |
| `starts_with` | `!string_starts_with` | |
| `ends_with` | `!string_ends_with` | |
| `replace` | `!string_replace` | `(input, from, to)` |
| `split` | `!string_split` | returns `{head, tail}` — keep shape, document it |
| `split_once` | `!string_split_once` | `Ok({pre, post}) \| Error({})` |
| `to_binary` | `!string_to_binary` | |
| `from_binary` | `!string_from_binary` | `Ok(String) \| Error({})` |

Constraint (from `index.eyg` header): the module must stay **one record literal** —
no top-level `let`s (JS backend splices imported bodies; intermediate lets
render as nested lets the backend cannot emit).

### A2. `result` sub-record

`Ok`/`Error` are constructors (see `guides/learn/syntax.md:405`). Provide:

- `ok: (value) -> Ok(value)`, `error: (value) -> Error(value)`
- `is_ok` / `is_error`: pattern-match, return `True({})` / `False({})` (match `boolean` style)
- `map`: `!fix` over `Ok(v) -> Ok(f(v))`, `Error(e) -> Error(e)` (mirror `list.map`)
- `unwrap_or: (result, default) -> value` — `Ok(v) -> v`, `Error(_) -> default`

Explicitly out of scope: `and_then`/`flat_map` (needs a second design pass on
error-value typing; defer with a note in pantry README), `binary` sub-record
(A1 covers the binary boundary via `to_binary`/`from_binary` only).

### A3. Tests (`eyg_packages/pantry/test.eyg`)

Add aok tests for every new entry: happy path + the documented error/edge case
(`split` on absent separator, `split_once` absent → `Error`, `from_binary` on
invalid UTF-8, `result.map` over `Error` leaves it untouched). All run through
the existing `entry.eyg` wiring — no new runner. Target: pantry test count
grows from 12 to ~30; root `eyg script entry.eyg` must stay 0-failed.

### A4. Second app migration: `examples/ffi_composition/demo.eyg`

The only remaining EYG app using builtins (grep: `!string_append`,
`!int_to_string`; the `!word_count`/`!most_frequent` calls are foreign FFI,
not builtins — they stay). Replace with pantry `string.append` and a pantry
`integer.to_string` (`!int_to_string` wrapper, added to `integer` in A1 scope
— it is the only integer builtin the demo needs and TodoMVC-style code wants).
Acceptance: `grep -n '![a-z_]*(' demo.eyg` shows only the two foreign FFI
names; demo still runs against `word_stats.mjs` (verify manually with the
built CLI, or at minimum `eyg check` — record which in the commit message).

`examples/my_counters_erlang/` is Gleam/Erlang, not EYG — not a candidate.

### A5. Docs

- `eyg_packages/pantry/README.md`: add `string`, `result`, `integer.to_string`
  to the sub-record list.
- No `docs/world` claim names pantry sub-records (checked 2026-12-21);
  if `eyg-packages.layout` verify mentions pantry shape, re-run
  `world_verify --all` and compare FAIL set against the 22 pre-existing.

## Files touched

`eyg_packages/pantry/{index,test}.eyg`, `eyg_packages/pantry/README.md`,
`examples/ffi_composition/demo.eyg`. Nothing else.

## Gates (definition of done)

`bin/agent/gate.sh gleam_parser gleam_ir loam gleam_cli gleam_compiler` PASS,
`bin/agent/audit.sh` exit 0, `eyg script entry.eyg` 0 failed,
`node examples/todomvc/smoke.mjs` → `smoke ok`, `git grep` audit: no `!builtins`
outside comments in `demo.eyg` except the two declared foreign FFI names.

## Risks

- `!string_split`'s `{head, tail}` shape surprises callers — mitigate by
  documenting it in README and testing it directly.
- One-record-literal constraint: any helper needed inside `result.map` must be
  a `!fix` closure, not a `let` (see `list.map` precedent).
- JS-backend inlining of the larger record: verify with a compile of a program
  importing pantry, not just `eyg script`.
- `string.from_binary` error case needs a Binary literal in EYG — confirm
  construction syntax before writing the test (check `guides/learn/syntax.md`
  Binary section; if awkward, test `to_binary`→`from_binary` round-trip only).

## Rejected alternatives

- Adding `binary` sub-record now: no consumer yet (YAGNI; A1 covers the
  string/binary boundary).
- Migrating `my_counters_erlang`: not EYG.
- `result.and_then`: defer — error-type unification is a design decision, not a wrapper.
