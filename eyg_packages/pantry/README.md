# pantry

Named, explicitly imported functions over the language builtins.
Application code should import from `pantry` instead of using
`!builtins` directly, so every capability a program relies on is
visible at its import site.

```eyg
let {integer, list} = import "../eyg_packages/pantry/index.eyg"

integer.add(1, 2)
list.map((x) -> { integer.add(x, 1) })([1, 2, 3])
```

Sub-records: `integer` (add, subtract, to_string), `list` (pop, map,
filter, fold), `boolean` (is_true, is_false, negate), `equality` (equal),
`records` (equal, identity, compose, when, insert, modify, str_value,
need_str; see `records.eyg` — the label-addressed operations that
cannot be runtime functions live as transformers in the sibling
`records_macros.gmo`, always on in the gmo binary and tested by
`dist/gmo script eyg_packages/pantry/records_macros.gmo`),
`string` (append, length, uppercase, lowercase, starts_with, ends_with,
replace, split, split_once, to_binary, from_binary), `result` (ok, error,
is_ok, is_error, map, unwrap_or).

Note `string.split` returns `{head, tail}` (first piece, rest as a flat
list) and `string.split_once` returns `Ok({pre, post})` or `Error({})`.

This replaces the role of the prebuilt `standard` package with source
that is readable and testable in this repo.
