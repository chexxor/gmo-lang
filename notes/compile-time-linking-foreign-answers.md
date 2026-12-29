---
name: compile-time-linking-foreign-answers
description: Detailed design (supersedes the 2026-12-20 design-only draft) for linking extern declarations at `eyg compile` time with JS foreign answers, so compiled modules can use browser-native JSON parsing. Approved for implementation by goal mxwydfod-3k78c5.
date: 2026-12-21
---

# Compile-time linking: foreign answers for externs

Status: **detailed design, implementation authorised.** This document
supersedes the 2026-12-20 draft of the same name (which was design-only and
awaiting operator confirmation). Decisions that draft left open are
resolved in §6. Nothing here changes language semantics, the IR, or
`spec/ir_suite.json`; it extends the existing link step (`loam/link`,
`eyg/ir/link`) to the JS target.

## 1. The gap, measured

`extern <name> : <type>` desugars to a `Vacant` binding (parser,
`Change A`). `eyg run` links it: `run.gleam:linked_execute` parses once
for diagnostics, then `loam/link.plan(code, origin, answers)` re-parses,
checks coverage → ascriptions → `link.fill`, and the filled IR goes
through the ordinary run path. Answers are EYG source strings only.

`eyg compile` has no link step at all: `compile.gleam:execute_with_options`
goes parse (`report.try_parse`) → `inline.resolve` → `opt_in.with_classes`
→ `capability.unsupported` → `contract.declare` → `compiler.to_js_with`.
An unfilled `Vacant` reaches `js.gleam:do_render` and renders as a
`NotImplemented` break. So a compiled module cannot declare a dependency
at all, and browser-native `JSON.parse` is unreachable from `rules.js`,
which is why `todos.eyg` hand-rolled a ~640-line JSON codec and why
`@json` (whose `parse` performs `DecodeJSON`, an effect the compiled
runtime refuses) cannot be used there either.

The `--ffi` flag does not close this gap. Certificates declare
*builtins* (`!name`) with a full type; the compiler rewrites
`Builtin(name)` to `Variable(name)` and emits an `eygForeign(...)`
binding (`compiler.gleam:name_foreign`, `js.gleam:foreign_definitions`).
Externs are variables, not builtins, and conflating them would make an
extern look like a builtin in the declaration table. The design below
keeps the two mechanisms visibly distinct while reusing FFI's runtime
plumbing.

## 2. Answer forms: two kinds, one coverage check

An extern is satisfied by exactly one answer, either:

1. **EYG source answer** — `--answer <name>=<source>`, exactly as `run`
   accepts it. Parsed, coverage- and ascription-checked by the existing
   `loam/link` machinery, filled via `eyg/ir/link.fill`.
2. **Foreign answer** — `--extern <name>=<module>:<export>:<arity>`
   (new flag, repeatable). The extern's `Vacant` binding is filled with
   a synthetic `ir.Builtin(name)` node, and the binding is appended to
   the `js.Foreign` list passed to `to_js_with`. `name_foreign` then
   rewrites it to `Variable(name)` and `render_foreign` emits
   `let name = eygForeign(module, export, arity)` — no new IR node, no
   new codegen path. Resolution at runtime is the existing
   `globalThis.__eygFfiHosts` / `require` registry.

A name answered by both forms, or answered twice in either form, is a
refusal naming the duplicate (see §4). `--extern` is **compile-only**:
`run` keeps `--answer`; foreign answers have no meaning for the
reference runtime's registry model, and adding one is out of scope.

## 3. Where linking runs in `compile.gleam`

`execute_with_options` gains a `link` parameter (EYG answers and
foreign answers, both parsed by `args`). Order, mirroring
`run.gleam:linked_execute`:

1. Read the input; parse once for positioned syntax diagnostics
   (`report.try_parse`, as today).
2. Link, **before** `inline.resolve` and `opt_in.with_classes`: a new
   `loam/link.plan_compile(code, origin, eyg_answers, foreign_answers)`
   re-parses for the declaration table (the same double-parse `run`
   accepts, `notes/cli-answer-surface.md`), checks coverage →
   ascriptions → fill, and returns the filled IR. Linking before
   inlining matters: `inline.resolve` may splice imported trees into
   the module, and the declaration table is a property of the source
   string the author wrote, not of the resolved tree.
3. `inline.resolve` runs on the filled node; `opt_in.with_classes`
   as today.
4. `capability.unsupported` runs on the **filled** IR — so effects
   introduced by EYG-source answers are checked, and a filled foreign
   binding is a `Builtin`/`Variable`, never a `Vacant` that slips past
   as `NotImplemented`.
5. `contract.declare` as today (independent `--ffi` grants), with the
   extern foreign bindings appended to the emitted `js.Foreign` list.
   The cache key's `foreign` digest already covers the appended set;
   foreign answers that change the emitted output change the digest,
   so no cache bypass is needed for them (the `module || uncurried`
   skip stays as is).
6. `compiler.to_js_with(filled, refs, js.basic(), emitted, options)`.

Refusals in step 2 travel exactly as in `linked_execute`: `Unreadable`
and `Refused` are `report.words(...)` on the one channel, exit 1,
stdout empty; `link.report` wording is unchanged. With no
`--answer`/`--extern` flags, behaviour changes in one documented way:
a module declaring externs now gets a link refusal
("undefined symbol") instead of a `NotImplemented` break at runtime.

`loam/link.plan` is kept untouched for `run`. `plan_compile` shares its
private `coverage`/`ascriptions` helpers by generalising their answer
representation to `ir.Node` (foreign answers are already nodes — see
§4), and calls the same `link.fill`.

## 4. `--extern` parsing and the foreign answer node

Parsing lives in `args.gleam:compile_args` via the existing
`take_compile_flags` recursion, alongside `--refs`/`--offline`:
repeatable, anywhere among the source words, usage line extended.
Form: `--extern <name>=<module>:<export>:<arity>`.

- Split on the first `=` into name and rest; split rest on `:` into
  exactly three fields, else usage error naming the offending word.
- `arity` must parse as an integer and lie in `1..4`
  (`contract.max_host_arity`, the bound the interpreter's
  `Arity1..Arity4` marshalling ladder enforces). Outside that range the
  refusal uses the same wording `contract.gleam` uses for a
  declaration (`!name declares arity N; a host function declares between
  1 and 4 arguments`), with the hint that the reference runtime builds
  a marshalling ladder for 1..4. This is checked at flag-parse time in
  `args`, before any file is read.
- The foreign answer node is `#(ir.Builtin(name), #(0, 0))` — the
  empty span. `position_of` renders `#(0, 0)` as `""`, so a refusal
  omits the `at` clause, exactly as `link.report` already handles a
  missing position. No answer source exists, so there is no honest
  caret to point at.
- Duplicates (same name twice, or once by each form) refuse with
  `link error: duplicate answer for `<name>`` before coverage runs.

## 5. Ascription checking against a foreign binding

`loam/link.ascribed` already treats `ir.Builtin` as callable with an
opaque arity, and `link.shape` (the fallback for unparseable
ascriptions) likewise. Foreign answers strengthen only the arity:

- Ascription parses to a `Fun` chain: the binding's arity must equal
  the chain depth. Mismatch → `link.ShapeMismatch` with position
  `""`.
- Leaf ascription (no `->`): a foreign binding is a function, so it
  always mismatches.
- Ascription the checker cannot parse (unknown type names, e.g. a
  result type `Json`): fall back to the existing category check
  (`link.shape`) — callable ascription passes, leaf refuses. This is
  the same "ordinary verdict, not a guess" rule `loam/link` already
  applies. Result types stay opaque at link time, exactly as for
  builtin answers; use sites constrain them through ordinary
  inference.

Implementation: `plan_compile`'s ascription pass threads the foreign
answers' arities alongside their nodes; `ascribed` gains a variant
that, for a `Builtin` answer, compares chain depth to the declared
arity instead of accepting opaquely. EYG-source `Builtin` answers
(`!string_append` as an answer) keep the opaque verdict.

## 6. Resolved open questions

1. **Flag name:** `--extern <name>=<module>:<export>:<arity>`.
   `--foreign-answer` rejected: the flag names what it answers (an
   extern), not the mechanism.
2. **Compile-only:** yes. `run` does not accept `--extern`.
3. **`backend_version`:** bumped `basic-1` → `basic-2` in the same
   commit (`compiler/version.gleam`). Linking changes emitted output
   for the same input tree, and the cache-key rule requires the bump.
   The pipeline `version` stays `2`: linking is a pre-pipeline
   transform, like `run`'s `plan`, not a compiler pass.
4. **Foreign answer with `--module`/`--uncurried`:** no interaction.
   `name_foreign` runs after `ir.k()`/`monadic()` in
   `to_js_with_options`, before `render_with`; module/uncurried
   rendering happens inside `render_with`. The `let name =
   eygForeign(...)` bindings are emitted by `foreign_definitions`
   ahead of the program, so the host registry must be populated
   before the module evaluates — the same contract the `--ffi` path
   already imposes.

## 7. TodoMVC migration

`examples/todomvc/todos.eyg` drops the `--ffi` JSON path. The two
functions are declared `extern ffi`, so the loader knows from the
declaration itself that a foreign export must answer them — an
EYG-source `--answer` is refused as a kind mismatch, and a plain
`extern` answered with a `--extern` export is refused the same way:

```eyg
extern ffi json_encode : (Json) -> String
extern ffi json_decode : (String) -> Json
```

Ascription grammar is `name | ( ascription )` with `->` chains, so a
polymorphic `json_encode` cannot be spelled; `Json` is a type the
checker does not know, so the link checks only that each answer is
callable of arity 1, and use sites constrain the result. The host
(`examples/todomvc/js/json_host.mjs`) keeps `jsonEncode`/`jsonDecode`
and their *shape* validation (types and ranges only); the business
rule of which filter names exist is checked in the EYG core's
`decode_state`, not in the host. The sibling
`json_host.eygffi.json` certificate is **deleted** — the grant is now
the `--extern` flag, not a certificate. Build:

```sh
cd examples/todomvc
eyg compile --extern json_encode=./js/json_host.mjs:jsonEncode:1 \
    --extern json_decode=./js/json_host.mjs:jsonDecode:1 \
    --module --uncurried ./todos.eyg > rules.js
```

The `--extern` flags follow `compile` (they are parsed by
`take_compile_flags`); before the command they are read as a source
file.

`smoke.mjs` and `js/app.js` register `__eygFfiHosts` under the exact
`--extern` module string before importing `rules.js`, as they do
today. `encode_state`/`decode_state` keep their names and shapes, so
no transition code changes. The `--ffi` build of the same files
must stop working (no certificate, no `!json_encode` grant) — the
smoke test pins the new path.

## 8. What this does not do

No new effects, no new builtins, no `spec/ir_suite.json` change, no
`@json` decoder semantics change, no async effects, no host profiles
for arbitrary effects, no `--extern` for `run`. A pure-EYG JSON
parser for hostless contexts remains a separate goal.

## 9. Tests and gates

- `languages/gmo/packages/gleam_cli/test/eyg/cli/compile_test.gleam` (or a sibling
  `compile_link_test.gleam`): unfilled extern refuses with empty
  stdout and exit 1; EYG-source answer compiles; foreign answer emits
  `eygForeign` with the declared module/export/arity; arity 0 and 5
  refused at flag parse; arity/depth mismatch refused as
  `ShapeMismatch`; unparseable result type (`Json`) passes the
  category verdict.
- `languages/gmo/packages/loam/test/loam/link_test.gleam` (if present; otherwise
  `languages/gmo/packages/gleam_cli/test/eyg/cli/`) for `plan_compile` coverage
  and foreign-arity ascription.
- `examples/todomvc/smoke.mjs` passes against the `--extern`-built
  `rules.js`; recompile is byte-identical.
- Gates: `bin/agent/gate.sh gleam_cli gleam_compiler` PASS,
  `bin/agent/audit.sh` exit 0; every snapshot diff read line by line.
  The CLI is built only from a clean HEAD worktree, never from the
  dirty main working tree.
