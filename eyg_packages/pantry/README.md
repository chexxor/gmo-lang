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
`records` (equal, identity — the only two record operations expressible
as general functions today; see the note in `index.eyg`),
`string` (append, length, uppercase, lowercase, starts_with, ends_with,
replace, split, split_once, to_binary, from_binary), `result` (ok, error,
is_ok, is_error, map, unwrap_or).

Note `string.split` returns `{head, tail}` (first piece, rest as a flat
list) and `string.split_once` returns `Ok({pre, post})` or `Error({})`.

This replaces the role of the prebuilt `standard` package with source
that is readable and testable in this repo.
