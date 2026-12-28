---
name: record-label-reflection-deferral
description: Why record label reflection (Object.keys-style enumeration, dynamic-label get, heterogeneous fold) is deferred, and what each route would cost.
date: 2026-12-27
---

# Record label reflection — deferral record

Researched 2026-12-27 against the Tier 1 result (rest patterns via
`Remove`, extension spread via `Extend`; commits `a0ae3830`, `95f443fc`).
Operator constraints recorded 2026-12-26/27: **(1) no new builtins;
(4) no type signature on a function to use the functionality, and no
type-level constraints required of the user.** The full builtin-family
design (Phases 0–5, organising principle, `Dynamic` rejected) lives in
`docs/world/proposed/record-reflection.md`; Tier 1–5 sketch in
`docs/world/proposed/row-polymorphism.md`. This note records only the
research that followed: what `Object.keys` is, how other languages do
it, and why the IR-free options do not dissolve the problem.

## What `Object.keys` is typed as, and why

TypeScript: `Object.keys(o: object): string[]` — deliberately not
`(keyof T)[]` (TypeScript FAQ; requested in
https://github.com/microsoft/TypeScript/issues/32321, declined).
Objects are open at runtime, so a `keyof T` promise would lie. The
result is runtime-ordered (insertion order, integer-like keys first,
numerically). Any EYG analogue must therefore specify order itself:
runtime `Dict` order is unspecified, so sort by code point at the API
boundary in both backends.

## How other strongly-typed languages do it

| Language | Mechanism | When names exist |
| --- | --- | --- |
| Rust | `#[derive(Serialize)]` generates visitors passing names as `&'static str`; `serde-reflection` recovers a format description by driving `Serialize` through a tracing serializer; `serde_fields` generates a `const` name array. No `std` reflection over instances. | Compile time (code generation). |
| Zig | `@typeInfo(T)` + `inline for` + `@field(value, name)` with a comptime string name. | Compile time only. |
| Haskell | `Generic` `Rep` carries `M1 Selector` metadata; `HasField` typeclasses dispatch on a type-level name. | Compile time (type-level). |
| AssemblyScript | None: `Object.keys`, `for..in`, dynamic property access unsupported (fixed memory offsets). Codegen/transforms instead. | Not supported. |
| TypeScript | Runtime `Object.keys` → `string[]` (untyped); `keyof`/mapped types are compile-time and erased. `Record<K, T>` is a homogeneous index signature, not a heterogeneous row. | Runtime untyped; typed keys erased. |
| Go / TinyGo | Runtime `reflect`: compiler emits `RawType`/`structType`/`structField` descriptors (kind, field count, per-field type + varint offset + NUL-terminated name) into read-only data; `reflect` decodes them via `unsafe` pointer arithmetic; values wrapped in `reflect.Value` (type pointer + data pointer). | Runtime, via compiler-emitted descriptors. |

Pattern: open-row languages compute keys at the type level
(PureScript `Record.Extra`: `keys :: RowToList row rl => Keys rl =>
g row -> List String`, via `keysImpl :: Proxy xs -> List String`);
nominal-record languages reflect on the *type* (F#, Scala 3 `Mirror`,
Haskell); erased-map languages return runtime string keys (JS, Rust
`serde_json::Map::keys()`, Go). EYG is open-row *and* a runtime
`Dict`, so the JS/Rust runtime shape fits best; the PureScript route
would need kinds, a `RowList`, a proxy and a constraint solver, none
of which EYG has (rows are `RowExtend` chains, `binding/unify.gleam`).

## Why EYG cannot do it in a library or a macro alone

- Runtime values are `Value.Record(fields: Dict(String, Value))`
  (`packages/gleam_interpreter/src/eyg/interpreter/value.gleam:10`).
  Labels exist at runtime, but no existing primitive exposes them:
  `Select`/`Extend`/`Remove` bake one label in at parse time; a pure
  EYG function only gets typed, static access.
- Macros run after parse, before inference, over a syntax-as-data
  encoding with metadata dropped
  (`packages/gleam_analysis/src/eyg/analysis/macro_/syntax_encoding.gleam`).
  They can walk a literal `Extend` chain and expand to explicit
  `Select`s / a string list, but a variable is just `Var(name)` — no
  type, no row, no runtime value. Literal-only, `--macros` opt-in,
  fuel-bounded, no new binders in returned trees.
- A TinyGo-style descriptor layer is not buildable in EYG: runtime
  values carry no type pointer, the IR is values not types, and
  inferred rows are per call site, not named types. EYG reflection
  is *easier* than Go's for labels (the `Dict` already knows them)
  and *harder* for field types (there are no named types to describe).

## The three routes, and their costs

**A. New IR prim `Keys`.** `pure1(t.Record(q(1)), t.List(t.String))` —
no groundness rule needed, since the result mentions no field type.
Touches `gleam_ir/tree.gleam` + `dag_json.gleam` (code `"k"` is free),
`spec/README.md`, `spec/ir_suite.json`, parser (`r.*` desugars to
`Apply(Keys, r)`), analysis, interpreter, JS backend, macro encoding.
**Blocked by the operator's rule that the IR is upstream and stable**:
`guides/build/ir_backends.md` forbids changing a constructor's
meaning, its dag-json code, or a document's CID; adding a constructor
is a permitted-but-compatibility-event amendment requiring upstream
agreement, a `gleam_ir` version bump, and (ideally) the
`docs/world/proposed/ir-version-attribute.md` work first, since
documents carry no dialect version today. `Remove` was added this
way locally (`a0ae3830`) but is unpushed.

**B. `!record_keys` builtin (existing `Builtin(identifier)` node).**
No node codes change; old documents stay valid and old toolchains
refuse by name. Cost moves to `spec/builtins.json`: the open-row
`tail` form in `type_grammar` (Phase 0b) plus parity tables in
analysis, interpreter and JS backend and `builtins_suite.json`.
Builtins are accepted for exactly this reason — a controlled hole in
a closed, content-addressed core — but ADR-003 records them as the
residue of an older design; their behaviour is pinned by tests only
(ADR-002's evidence ladder: "trust-me plus tests"), re-entrant
entries bypass the effect row, and the closed-row grammar is the
specific obstacle here. **Blocked by operator constraint (1).**

**C. Macros.** Literal arguments only; no toolchain change; useful
for literal-heavy config code, not a language feature.

## What `keys` alone does and does not buy

`List(String)` gives labels, not values. It enables validation
(`expected ⊆ actual`), schema listing, logging, and (with a companion
`Has` prim, `Record(q) -> String -> Bool`, also typable with no
field type in the result) presence checks — all signature-free, no
`Dynamic`, no constraints. Acting on *values* of unknown shape still
needs homogeneous pairs (`List({key: String, value: T})`, only when
inference unifies all field types), a ground-row union-typed get, or
a `Dynamic` decision. A reusable arbitrary-shape `merge` likewise
needs a type-level row-union rule or a builtin with a bespoke
ground-row rule (`record-reflection.md` Phase 0b); `{..a, ..b}` is
spelling, not typing.

## The community-package shape (deferred, not rejected)

Go's `reflect` is framework infrastructure: libraries generic over
types they cannot know at compile time — `encoding/json`, ORMs,
validation, binding, DI, mocking. EYG's analogue, if ever wanted, is
a community `Reflect` package built on one toolchain primitive
(`keys`, plus `has`/`get`), exporting `keys`, `has`, `get`, homogeneous
`pairs`, and shape validation — generic JSON encode/decode of
unknown records being the main use case. It is a separate effort,
behind a builtin-contract decision, not a Tier 2 language feature.

## Decision points outstanding

1. Add a builtin (`!record_keys`) — contract change, open-row grammar.
2. Propose a `Keys` IR prim upstream — IR amendment, version bump.
3. Accept `Dynamic` or a row-union rule for value-level reflection.

Until one is chosen, Phases 1–3 of `record-reflection.md` stay on
hold and the achievable set is the structural one: rest patterns,
extension spread, overwrite, destructuring, and named-field
omit/rename by composition.
