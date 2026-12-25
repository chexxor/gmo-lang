---
name: macros
description: The --macros flag — hygienic expansion, dictionary insertion, and surface sugar, all off by default.
date: 2026-12-25
---

# Macros (`--macros`)

## Why

Some surface conveniences — `add(1, 2)` picking the integer
dictionary, `merge(a, b)` building one record from two,
`True`/`False` for booleans — are easier to write as small
rewrites of the program than as new language machinery.
`--macros` turns on a single expansion phase between
parsing and checking that performs exactly those rewrites.
The flag is off by default: without it, a program means
exactly what it always meant.

## Turning it on

```sh
eyg --macros eval -c '<code>'   # or check / run / script / compile / parse
eyg eval --macros -c '<code>'   # the flag can sit anywhere
```

Expansion runs after parsing and before the
class-dictionary pass and type checking. If expansion
fails, the command exits 1 and runs nothing — a
half-expanded program is not a program.

## Dictionary insertion

Dictionaries are records of functions, taken as the first
argument. With `--macros`, a call to `add` whose two
arguments are literals of the same kind is rewritten
before checking:

```eyg
let add_int = {op: (x, y) -> { !int_add(x, y) }}
let add = (d, x, y) -> { d.op(x, y) }

add(1, 2)   // expands to add(add_int, 1, 2) — 3
```

`Integer` literals insert `add_int`; `String` literals
insert `add_string`. The instance must be bound in the
program — insertion rewrites the call, it does not
provide the dictionary. The rewrite is keyed on literal
types only, which are observable before inference, so
there is no search and no ambiguity. Anything not
syntactically determinable — a variable argument, mixed
literal kinds — is an error telling you to write the
dictionary explicitly. Without the flag, `add(1, 2)` is
an ordinary call and returns a partial application.

## Record merge and boolean sugar

`merge(a, b)` expands to `merge_records(a, b)`; define
`merge_records` as an ordinary function. `True` and
`False` expand to `true` and `false`. Both are pure
rewrites: no new syntax, no new IR node, and the checker
only ever sees the expanded form.

## Hygiene

Macro names are hygienic: binding `merge`, `True`, or
`False` yourself shadows the macro of that name. The
exception is `add` — insertion is for your dictionary-
first `add`, so binding the name does not shadow it; a
plain two-argument `add` runs without the flag or under
another name. Introduced names carry the invocation's
span, so diagnostics point at the code you wrote, and
expansion is deterministic: the same source always
expands to the same program.

## Pitfalls

- **The flag is per-command.** `eyg check --macros` and
  `eyg eval` without it see different programs. Run the
  same command you ship.
- **Insertion needs the instance in scope.** `add(1, 2)`
  with no `add_int` bound fails with "variable
  undefined: add_int" — define it, or write
  `add(add_int, 1, 2)` explicitly.
- **Non-literal arguments are not rewritten.** `add(x, 2)`
  is an error under `--macros`, not a guess. Write the
  dictionary explicitly for variables.
- **Expansion is syntactic.** `merge` on non-records is
  not rejected by the macro; it fails as an ordinary type
  error at the `merge(...)` call.
- **Fuel.** More than 32 macro rewrites in one program
  fails with a fuel-exhausted error naming the bound and
  the macro — never as a type error.
- **No new operators.** Macro invocations are ordinary
  applications, so macros cannot define infix operators
  and parsing never needs the expander.

## Where the macros live

There is no macro-definition syntax in EYG programs yet.
The macros shipped so far are phase-1 built-ins — a
bootstrap set of fixed rewrites, not the end state.
Userland (guest-authored, CID-pinned) macros are the
intended end state; the capability schema for them is
deferred until the first guest-authored macro is
published. Until then, the macros are built into the
toolchain, in
`packages/gleam_analysis/src/eyg/analysis/macro_/expand.gleam`:
`expand_add` performs dictionary insertion and
`expand_merge` renames `merge` to `merge_records`, with
`True`/`False` rewritten to `true`/`false`. A program
only ever defines the *core* functions those rewrites
target (`add`, `add_int`, `merge_records`) — see the
inline comments in the examples below, which spell out
the before/after form of each rewrite. The built-in
form is what phase 1 could ship without inventing a
macro-definition syntax or a macro table format: the
three rewrites are fixed, and `--macros` itself is the
capability gate.

## Further reading

- `examples/macros/` — the two examples above, runnable
  with and without the flag.
- `notes/macros-flag-design.md` — flag shape and pipeline.
- `spike/implicits/docs/` — spike docpages for record
  merge and dictionary insertion.
