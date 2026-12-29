---
name: macro-feature-interaction-matrix
description: How transformer macros interact with every IR constructor, and the test that pins each row.
date: 2026-12-26
---

# Feature-interaction matrix

A transformer sees an invocation's arguments as
`Tagged(constructor, payload)` Syntax values (see
`notes/syntax-type-design.md`). Multi-field nodes carry a
named-field record payload; single-field nodes carry the
leaf directly; leaves carry the empty record. The decoder
validates the exact field set of every multi-field payload
and the kind of every leaf, stamps invocation meta, and
rejects Tier 2 spellings (`{bind: …}`, `{fresh: …}`,
`mark`) kind-specifically before generic validation.

| IR constructor | Syntax shape | Interaction | Pinned by |
|---|---|---|---|
| `Integer`, `String`, `Binary` | `Int(n)`, `Str(s)`, `Binary(…)` | Dispatch on the constructor; literals are the only values a transformer can inspect without a preceding binding. `Binary` has a surface literal, `b"..."`, lexed with the string escapes and parsed to an `ir.Binary` node (`binary_test`). | `feature_interaction_test.literals_dispatch_on_constructor_test`; `binary_test.*`; `syntax_encoding_test.round_trip_every_constructor_test` |
| `Variable` | `Var("name")` | Returned variables resolve downstream by inference; an unbound name is an inference error, not an expansion error. | `feature_interaction_test.variable_returned_by_a_transformer_test`; `transformer_test.a_returned_unbound_var_is_an_inference_error_test` |
| `Let` | `Let({binder, value, body})` | Binders stay plain `{name: …}` records. A returned binder must already occur as a binder in the invocation arguments (§2.2). | `feature_interaction_test.let_returned_with_a_copied_binder_test`; `transformer_test.an_introduced_binder_is_rejected_test` |
| `Lambda` | `Lambda({binder, body})` | The binder record is carried through verbatim; `Lambda(p)` matching exposes `p.binder`. | `feature_interaction_test.lambda_binder_is_carried_from_the_argument_test` |
| `match` (desugars to `Apply`/`Case`/`Tag`/`NoCases`) | `Apply(...)` chains with `Case("…")` heads | Expansion walks into match bodies; an identity transformer round-trips a match unchanged. | `feature_interaction_test.match_bodies_pass_through_expansion_test` |
| `Extend`, `Select`, `Overwrite` | `Extend("x")`, `Select("x")`, `Overwrite("x")` | Record literals build on `Empty({})`, never `Vacant({})` (which is the `todo` placeholder). | `feature_interaction_test.select_extend_and_overwrite_are_constructible_test` |
| `Apply` | `Apply({func, arg})` | Calls nest through `func`; arguments are expanded before the transformer runs. | `feature_interaction_test.nested_apply_is_constructible_test`; `transformer_test.merge_renames_the_head_test` |
| `Perform`, `Handle` | `Perform("…")`, `Handle("…")` | Bodies may not `perform`; returned trees may, and flow into the normal pipeline. A transformer-returned `Handle("Log")` is executed: the handler resumes the performed value (`a_transformer_returned_handle_is_executed_test`). The body must be a function — `state.deep` calls it with `unit()` — a bare `perform` expression is called instead of handled. | `feature_interaction_test.perform_and_handle_pass_through_expansion_test`; `feature_interaction_test.a_transformer_returned_handle_is_executed_test`; `transformer_test.a_returned_perform_flows_into_the_normal_pipeline_test` |
| `Reference` | `Reference("…")` | Accepted only if structurally present in the expanded arguments or the transformer's own definition; unpinned and relative returns are refused by name. | `feature_interaction_test.a_relative_reference_return_is_refused_test`; `transformer_test.a_returned_unpinned_reference_is_refused_test`; `imported_transformer_test.*` |
| Imports | `Reference` in a top-level let | CID-pinned imports expand offline; unpinned imports are refused before any fetch. | `imported_transformer_test.*` |
| Class dictionaries | `Apply` chains naming a dictionary | Insertion is a rewrite to a dictionary-first call; the instance must be bound in the program. | `feature_interaction_test.dictionary_insertion_by_constructor_test`; `macros_guide_test.*`; `examples/macros/` |
| `True` / `False` | `Variable("True")` / `Variable("False")` | Built-in sugar expanding to `true`/`false` around transformers, not transformers themselves. | `feature_interaction_test.true_and_false_expand_around_transformers_test` |
| Shadowing | — | A value binder of the transformer's name shadows it; the call is left alone. | `transformer_test.a_value_binder_shadows_the_transformer_test` |
| Binder rule | `Lambda` / `Let` payloads | `decode_checked` rejects a returned binder that no invocation argument binds (a sound over-approximation). | `transformer_test.an_introduced_binder_is_rejected_test`; `syntax_encoding_test.introduced_binder_rejected_test` |
| `Builtin` | `Builtin("int_add")` | Constructible like any other single-field node. | `feature_interaction_test.builtin_is_constructible_test` |
| `Tail`, `Cons`, `Vacant`, `Empty`, `NoCases`, `Tag`, `Case` | `Tail({})`, … | Leaves and tag/case heads round-trip through encode/decode. | `syntax_encoding_test.round_trip_every_constructor_test` |

Every row above is exercised by a passing test in
`languages/gmo/packages/` (`gleam test`: 667 passed) or
`languages/gmo/packages/` (182 passed) as of 2026-12-26.
