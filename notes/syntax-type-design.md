---
name: syntax-type-design
description: Decision on the dedicated guest-facing Syntax representation for transformer macros, with research findings.
date: 2026-12-26
---

# Dedicated guest-facing Syntax type

## What exists today

`languages/gmo/packages/gleam_analysis/src/eyg/analysis/macro_/syntax_encoding.gleam`
already has an internal typed `Syntax` type (`Record`, `Tagged`,
`LinkedList`, `Integer`, `String`, `Binary`) that mirrors runtime
value shapes. The ergonomic problem is one layer up: guests
receive and return *record encodings* — `{tag: "apply", func: …,
arg: …}` — so dispatch is `match !equal(a.tag, "apply")` and
construction is spelling a record by hand. `gleam_cli`'s
`syntax_to_value` / `value_to_syntax` already convert the internal
`Syntax` type to and from interpreter `Value` generically, so a
new guest representation only needs new `encode`/`decode` shapes
in `syntax_encoding.gleam`, not interpreter or spec changes.

## Research

- **Racket syntax objects** (Dybvig et al.; Flatt's macro
  system): macros take and return syntax objects — a native data
  structure carrying the fragment *plus* lexical context and
  source location. `syntax-case` pattern-matches on structure,
  not on string tags. Lesson for EYG: dispatch should be
  structural/typed, and meta (location, and eventually lexical
  context) is part of the representation, not bolted on.
- **Rust `syn` over `proc-macro2` `TokenStream`**: macros receive
  a flat token stream; `syn` parses it into a *typed* AST
  (`syn::Expr`, `syn::File`, …) with spans on every token.
  Lesson: a two-layer design (flat/low-level in, typed AST for
  the macro author) is standard; EYG's IR is already tree-shaped,
  so the typed layer can be the guest surface directly.
- **Template Haskell** (`Exp`, `Q`, `Quote`): syntax is a typed
  algebraic datatype; quotations lift source into `Q Exp` and
  splices evaluate back. Lesson: constructors are the API —
  guests build syntax with constructors, not by spelling an
  encoding format.
- **Hygiene literature** (Kohlbecker 1986; Dybvig 1992;
  Friedman et al.): hygiene is lexical scoping for expansion.
  Syntax objects carry *lexical context* so identifiers resolve
  as they would at the invocation site. EYG Tier 1 deliberately
  has no lexical context: binders are plain `{name: …}` records
  and the §2.2 binder-introduction check forbids introducing
  labels. That is the Tier 2 boundary — this design keeps it.

## Decision

Guest-facing Syntax values are **`Tagged(constructor, payload)`**
values, built and matched with the guest `match` construct:

- **Multi-field nodes** carry a named-field record payload:
  `Apply({func: …, arg: …})`, `Lambda({binder: …, body: …})`,
  `Let({binder: …, value: …, body: …})`.
- **Single-field nodes** carry the leaf value directly:
  `Var("x")`, `Int(42)`, `Str("hi")`, `Binary(…)`,
  `Extend("x")`, `Select("x")`, `Overwrite("x")`, `Tag("Some")`,
  `Case("Some")`, `Perform("StandardOut")`, `Handle("Abort")`,
  `Builtin("int_add")`, `Reference("@pkg:2")`.
- **Leaves** carry the empty record: `Tail({})`, `Cons({})`,
  `Vacant({})`, `Empty({})`, `NoCases({})`.
- **Binders** stay `{name: "x"}` records inside `Lambda`/`Let`
  payloads. `{bind: …}` / `{fresh: …}` and any `mark` field are
  still rejected kind-specifically, before generic validation.
- Dispatch becomes `match a { Apply(payload) -> { payload.func … } | (_) -> … }` — no `!equal(a.tag, …)`, no `a.tag` field access.
- Construction is the constructor application itself, e.g.
  `Apply({func: Var("merge_records"), arg: a})`.

`encode` produces exactly these shapes; `decode` accepts exactly
these shapes (the `{tag: …}` record form is removed, not kept as
a fallback — no stored transformer depends on it, and two
encodings would reintroduce the dispatch problem). Decoding
keeps every current guarantee: exact field-set validation,
kind-specific Tier 2 rejections first, leaf kind checks,
reference re-parsing, and `decode_checked`'s
binder-introduction check. Meta handling is unchanged:
encoding is meta-free and `decode` stamps every node with the
invocation's meta. The internal `Syntax` type gains no new
variants; `Record`/`Tagged` payloads already express the new
shapes, and `syntax_to_value`/`value_to_syntax` need no change.

## Helpers

No new builtins (that would be a `spec/builtins.json` change).
Ergonomic helpers are userland functions defined *above* the
transformer, as in the current `pick_dict` example — the
preceding-lets scope rule already gives them a home. The
guide teaches two: a tag-dispatch helper and a `call(head, args)`
constructor helper.

## Tier 2 boundary

This design does not implement `bind`/`fresh`/`mark`, lexical
context, or scope stacks. The constructor/payload shape leaves
room for binder metadata later (a binder record could gain a
context field) without changing node constructors, but that
work is a separate decision. Fuel (32) and the 10,000-step
budget are untouched.

## Migration

1. `syntax_encoding.gleam`: rewrite `encode`/`decode*` to the
   constructor shapes; update `syntax_encoding_test.gleam`.
2. Examples and guide fences move to constructor form;
   `macros_guide_test` must run every fence and every example.
3. `transformer_test.gleam` / `imported_transformer_test.gleam`
   programs move to constructor form.
