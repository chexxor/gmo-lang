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

Sub-records: `integer` (add, subtract), `list` (pop, map, filter,
fold), `boolean` (is_true, is_false, negate), `equality` (equal).

This replaces the role of the prebuilt `standard` package with source
that is readable and testable in this repo.
