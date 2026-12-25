---
name: implicits-uat-scenarios
description: UAT scenarios for the dictionary-first / macro-layer spikes, as a human user would meet them.
date: 2026-12-25
---

# UAT scenarios — dictionary-first / macro-layer spikes

Each scenario names the persona, the action, and the
expected result. "Spike evidence" points at the test
that proves the behaviour today; the EYG-side examples
are validated where marked.

## 1. Explicit dictionary specialises the generic function

Persona: a new user writing arithmetic over Int and
Float.

Action:

```eyg
let add_int = {op: (x, y) -> { !int_add(x, y) }}
let add = (d, x, y) -> { d.op(x, y) }
add(add_int, 1, 2)
```

Expected: `3` — validated with `eyg eval` (2026-12-25).
Spike evidence: `explicit_dictionary_specialises_via_field_type_test`.

## 2. Automatic insertion from literals, imported fallback

Persona: a user importing a package that provides
`add_string`.

Action: `add(1, 2)` (literal rewrite) and `add("a", "b")`
(insertion falls back to the imported package).

Expected: Int insertion from local scope; String insertion
from imported scope; a head with no instance is an error
telling the user to write the dictionary explicitly.
Spike evidence: `insertion_finds_local_instance_by_head_test`,
`insertion_falls_back_to_imported_package_test`.

## 3. Prelude classes without a class system

Persona: a user porting PureScript Prelude idioms.

Action: use `Eq`, `Ord`, `Monoid`, `Show`, `Convert`
dictionaries; map over `List` with no dictionary.

Expected: all work as records; `Functor`/`Monad` over a
user type constructor are *not* promised — the
workaround is a per-`(a, b)` dictionary or an explicit
function.
Spike evidence: `eq_int_dictionary_test`,
`monad_per_ab_dictionary_test`, `map_list_needs_no_dictionary_test`.

## 4. A macro cannot capture my `tmp`

Persona: a user writing code that a macro expands over.

Action: bind `tmp` in the enclosing scope, then apply a
macro that introduces its own `tmp`.

Expected: the macro's `tmp` binds only inside the macro
expansion; the user's `tmp` is untouched. Same for
the reverse direction.
Spike evidence: `introduced_binding_does_not_capture_user_tmp_test`,
`macro_introduced_binding_is_not_visible_outside_test`.

## 5. Same source, same hash, regardless of expansion order

Persona: a publisher pinning a packet by CID.

Action: expand the same macro twice, with different
internal scope tokens, and compare canonical forms.

Expected: identical canonical strings.
Spike evidence: `canonicalisation_erases_scope_tokens_test`.

## 6. Macro errors point at my code, not the macro

Persona: a user calling `add(x, 2)` with `x` unbound.

Action: run the expand-then-analyse pipeline.

Expected: an error naming the invocation span
(`unknown variable at span 10-20`), not a macro-internal
location.
Spike evidence: `analysis_rejects_unknown_variable_with_span_test`.

## 7. `--macros` insertion end to end, flag off is unchanged

Persona: a user who has read `guides/use/macros.md`.

Action:

```sh
eyg --macros eval examples/macros/add_macros.eyg
eyg eval examples/macros/add_macros.eyg
```

Expected: `3` with the flag; without it the same file
evaluates to the partial application `fn(y) { ... }`,
byte-for-byte the pre-flag behaviour. Validated
2026-12-25 with the rebuilt CLI (`./bin/compile`).
Evidence: `add_int_literals_insert_add_string_test` (analysis
unit tests) and the two example runs.

## 8. Record merge expands before analysis

Persona: a user combining two records of the same shape.

Action: `eyg --macros eval examples/macros/merge_macros.eyg`.

Expected: `{x: 10, y: 20, z: 30}` — the second record
wins. Without the flag the same file fails with
"variable undefined: merge". Validated 2026-12-25.

## 9. Non-literal `add` is an explicit error under the flag

Persona: a user writing `add(x, 2)` for a variable `x`.

Action: `eyg --macros eval -c 'add(x, 2)'`.

Expected: an error naming the literal-kind requirement
and the explicit form to write, not a type error and
not a guess. Evidence: `add_variable_argument_is_an_explicit_error_test`.
