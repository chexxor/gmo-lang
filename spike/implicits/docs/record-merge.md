---
name: record-merge
description: Docpage for the record-merge and True/False sugar spike — a second, non-add macro use-case, validated.
date: 2026-12-25
---

# Record merge and `True`/`False` sugar

## End-user experience

Building one record from two is an ordinary function in the
core, reached through a macro-shaped surface form:

```eyg
merge({x: 1, y: 2}, {y: 20, z: 30})   // {x: 1, y: 20, z: 30}
```

The second record wins on shared labels; the first record's
field order is kept, and labels only in the second are
appended in the second's order. `True` and `False` are
sugar for the core `true` and `false`. Both forms expand
before analysis, so the checker only ever sees
`merge_records` and `true`/`false` — no new IR node, no
new syntax, no inference change.

Validated by `spike/record_merge.gleam` (6 tests; spike
suite 59 passed 2026-12-25): second-wins, duplicate
labels within one record resolve last-wins, empty records
are identities, argument scopes are preserved through
expansion, and the canonical form does not depend on the
macro's scope token.

## Hygiene

The introduced head `merge_records` carries only the
macro's scope; the arguments keep the scopes they were
written with. A user binding named `merge_records` in the
enclosing scope therefore cannot capture the macro's
reference, and the macro's reference cannot be captured
by a user binding of the same name — resolution is by
scope-set subset, innermost first, as in
`spike/hygiene.gleam`. Expanding the same source twice
with different scope tokens canonicalises to the same
string, so expansion is order-independent and safe for
content addressing: scope tokens never reach a hash.

## Expand-then-analyse

Expansion is a single phase between parsing and the
class-dictionary pass, before `infer.check`. Macro-
introduced bindings are ordinary bindings once expanded;
macros create no class holes. Spans and origin ride
through expansion: a diagnostic for a bad `merge`
argument points at the `merge(...)` the user wrote, not
at the `merge_records(...)` the expander produced.

## Pitfalls

- **Duplicate labels within one record** silently resolve
  last-wins. Prefer records without duplicates; a future
  lint, not a macro, is the right place to flag them.
- **Shadowing the core name.** Binding `merge_records`
  yourself in user scope is legal and visible to your own
  references, but it does not affect macro expansions —
  and macro expansions do not see your binding. That
  asymmetry is hygiene working as intended, not a bug.
- **Non-record arguments** are not rejected by the macro:
  expansion is syntactic. A non-record reaches
  `merge_records` and fails as an ordinary type error
  with the invocation span.
- **No spread syntax.** `{..a, ..b}` stays out: merge is
  an application, so parsing never needs the expander
  and no enforestation is required.
- **`True`/`False` are not types.** They expand to the
  boolean literals `true`/`false`; using `True` where a
  type is expected is a parse error, not a macro error.

## Why this use-case

Dictionary insertion (`add(1, 2)`) is the flagship
consumer, but it is special: it keys on literal types.
Record merge and boolean sugar key on *shape* only, which
is what a general hygienic macro layer is for. If a
macro system only ever did dictionary insertion, the
hygiene machinery would be over-engineering; these two
demonstrate the layer as a surface-convenience tool
(Turnstile-style) over a small core.
