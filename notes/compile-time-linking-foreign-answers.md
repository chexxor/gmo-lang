---
name: compile-time linking foreign answers
description: Design for linking extern declarations at `eyg compile` time, with JS foreign bindings as a new answer form, so compiled modules can use browser-native JSON parsing.
date: 2026-12-20
---

# Compile-time linking: foreign answers for externs

Goal `mxvmopg9-bmr65r`, task 1. Status: design only, awaiting
operator confirmation before implementation. Nothing here changes
language semantics; it extends the existing link step (`loam/link`,
`eyg/ir/link`) to the JS target.

## The gap

Externs work for `eyg run` (`--answer`, `run.gleam:linked_execute`
→ `loam/link.plan`) but not for `eyg compile`: `compile.gleam`
goes parse → `capability.unsupported` → `compiler.to_js_with` with
no link step, and `js.gleam` renders an unfilled `Vacant` as a
`NotImplemented` break. The browser-native `JSON.parse` is
unreachable from compiled code today, which is why `todos.eyg`
hand-rolls a 400-line parser and why `@json` (whose `parse`
performs `DecodeJSON`) cannot be used in `rules.js`.

## Answer form: two kinds, one coverage check

An extern is satisfied by exactly one answer, either:

1. **EYG source answer** — `--answer <name>=<source>`, exactly as
   `run` accepts it. Parsed, coverage- and ascription-checked by
   the existing `loam/link` machinery, filled via `eyg/ir/link.fill`.
2. **Foreign answer** — `--extern <name>=<module>:<export>:<arity>`
   (new flag, repeatable). The extern's `Vacant` binding is filled
   with a synthetic `ir.Builtin(name)` node, and the binding is
   appended to the `js.Foreign` list passed to `to_js_with`, so the
   existing `name_foreign` rewrite and `eygForeign` emission turn
   it into a host call with no new IR node and no new codegen path.
   The binding is resolved at runtime through the existing
   `globalThis.__eygFfiHosts` / `require` registry, as foreign
   functions already are.

Rejected alternative: reusing `--ffi` certificate entries as
answers. Certificates declare *builtins* (`!name`), not extern
variables; conflating the two would make an extern look like a
builtin in the declaration table. `--extern` keeps the two
mechanisms visibly distinct, matching `guides/extern.md`'s
"Not FFI" distinction while reusing FFI's runtime plumbing.

Arity is bounded to 1..4, the `max_host_arity` bound the
interpreter's marshalling ladder already enforces
(`guides/ffi_overview.md`), refused with the same wording.

## Ascription checking against a foreign binding

`loam/link.ascribed` already treats a `Builtin` answer as
callable with an opaque arity. A foreign answer is the same shape,
but its arity is known, so the check is stronger:

- Ascription parses to a `Fun` chain: the binding's arity must
  equal the chain depth. Mismatch → `link.ShapeMismatch` with
  position `""` (no answer source exists; the clause is omitted,
  as `link.at_clause` already handles).
- Leaf ascription (no `->`): a foreign binding is a function, so
  it always mismatches.
- Ascription the checker cannot parse (unknown type names, e.g.
  a result type `Json`): fall back to the existing category check
  (`link.shape`) — callable ascription passes, leaf refuses.
  This is the same "ordinary verdict, not a guess" rule
  `loam/link` already applies.

Result types stay opaque at link time, exactly as for builtin
answers; use sites in the module body constrain them through
ordinary inference. The todomvc extern is therefore written
`extern decode_json : (Binary) -> Json` — `Json` is a name the
checker does not know, so the link keeps the category verdict
and the module's `match` on the returned `Ok`/`Error` does the
real work. No ascription-grammar change is needed.

## Where linking runs in `compile.gleam`

Mirror `run.gleam:linked_execute`, in this order:

1. Read the input; parse once for positioned syntax diagnostics
   (`report.try_parse`, as today).
2. Link: `loam/link.plan`-equivalent over the source with EYG
   answers and foreign answers. Coverage → ascriptions → fill.
   A refusal travels as `report.words(link.report(...))` on the
   one channel, exit 1, stdout empty — the same shape `run`
   uses, and `capability.unsupported` never sees a `Vacant`.
3. `capability.unsupported` runs on the **filled** IR (so effects
   introduced by EYG-source answers are checked too, and a
   filled foreign binding is a `Builtin`/`Variable`, not a
   `Vacant`).
4. `contract.declare` as today (independent `--ffi` grants),
   with extern foreign bindings appended to the emitted `js.Foreign`
   list.
5. `compiler.to_js_with(filled, refs, js.basic(), emitted)`.

With no `--answer`/`--extern` flags, behaviour is unchanged except
that a module declaring externs now gets a link refusal
("undefined symbol") instead of a `NotImplemented` break at
runtime — an intentional, documented change.

## Cache and versioning

`compiler/version.gleam` bumps `backend_version` from `basic-1`
to `basic-2` in the same commit: linking changes the emitted
output for the same input tree, and the cache-key rule there
requires the bump. The pipeline `version` stays `2` — linking is
a pre-pipeline transform, like `run`'s `plan`, not a compiler
pass.

## The browser JSON handler

A shipped JS module (e.g. `examples/todomvc/json_host.mjs`, or a
shared `eyg_packages`-adjacent fixture) exporting `decodeJson`
that takes a `Uint8Array`, runs `JSON.parse(new TextDecoder().decode(bytes))`,
and returns the `{term, depth}` flat list `DecodeJSON` returns,
in EYG shape via the `plainToEyg` grammar (`{$T: "Ok", $V: ...}`
for success, `{$T: "Error", $V: "<message>"}` for failure).
Flattening rules mirror `touch_grass/decode_json`: `null` →
`Null`, booleans, integers, `Number` records for non-integers
(same sign/integer/decimal/exponent shape), strings, and
`Array`/`Object`/`Field` markers with nesting depth. Non-integer
numbers are preserved as `Number` records rather than coerced,
so `@json` decoder behaviour does not change.

## What this does not do

- No new effects, no new builtins, no `spec/ir_suite.json` change.
- No async effects; the handler is synchronous (`JSON.parse` is).
- No change to `@json` decoder semantics or to `DecodeJSON`'s
  flat-list contract.
- No host profiles for arbitrary effects (separate goal).
- A pure-EYG JSON parser remains a separate, complementary goal
  for hostless contexts.

## Open questions for the operator

1. Flag name: `--extern <name>=<module>:<export>:<arity>` (chosen
   above) vs a `--foreign-answer` spelling.
2. Should foreign answers be allowed only when the module is
   compiled for JS (they are, by construction — `compile` is the
   only JS emitter), or should `run` also accept them via a
   host registry? Design above says compile-only.
