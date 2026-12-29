---
name: Classes in packets
description: A realistic pantry-ledger project built from class-using packets - declaring instances, using holes, polymorphic helpers, sugared strings, and imported dictionaries named explicitly.
languages: GMO
group: Language
order: 275
---

# Classes in packets

Class dictionaries are where packets stop being independent: one packet
declares the instances, another packet's program uses them through a hole,
and the two only meet at run time, through a class table. This guide
works one small project end to end - a pantry ledger - so you can see
each role in the same program, and it is written
as a literate program: the code below is not copied into prose, it is
tangled out of this file, and the repository suite checks that the
tangling still matches.

Status, plainly: class dictionaries are experimental and opt-in — and this is a gmo feature. Nothing
here works unless you pass a class table with `--classes <table>`; upstream EYG has no `--classes` flag, so none of this project runs there. The
table is JSON data, because the language has no surface syntax for
declaring a class. The `--classes` flag also switches on `"""` string
blocks; the two experiments share one switch.

## The project: a pantry ledger

The ledger answers two questions about pantry stock: how much of a thing
do we have in total, and how do we write a quantity down? Quantities
come as integers (apples) and as strings (a note like `"2 x flour"`), and
the same two questions apply to both. That is the whole shape of a
class: one name, several kinds of value, one behaviour each.

The project is split the way packets force you to split it:

- A **declaring** packet owns the instances: one dictionary per kind of
  value. It contains no holes - it just defines records.
- The **entry** program owns the holes: it writes the class name where a
  dictionary belongs, and the class table decides which instance the
  values at that call site select.

In this page the declaring packet and the entry program live in one
tangling, so you can run it. In a real project the instances live in
their own packet, published and fetched like any other module; the
entry program imports them by reference, or the table names a
published instance by content id - package names are not accepted in
a table.

## Declaring instances

An instance is a record whose fields are the class's fields. The class
`add` has one field, `add`, taking two values of the same kind and
returning one. For integers that is `!int_add`; for strings,
`!string_append`. Nothing here mentions a hole, and nothing here needs
`--classes` to *define* - the flag only matters when a hole is used.

```eyg
let add_int = {add: (a, b) -> { !int_add(a, b) }}
let add_string = {add: (a, b) -> { !string_append(a, b) }}
let show_int = {show: (a) -> { !int_to_string(a) }}
let show_string = {show: (a) -> { a }}
let show_list = {show: (xs) -> {
  !list_fold(xs, "", (x, acc) -> {
    match !equal(acc, "") {
      True(_) -> { !int_to_string(x) }
      False(_) -> { !string_append(!string_append(acc, ","), !int_to_string(x)) }
    }
  })
}}
```

The class `show` has one field, `show`, taking a value and returning a
string. `show_list` joins a list of integers with commas, using
`!list_fold` - the only list traversal this page needs.

## Using holes: polymorphic helpers

A hole is an unbound name that happens to be a class in the table. The
helpers below never name an instance; they take the dictionary as an
argument `d` and call `d.add` / `d.show`. The *call site* supplies the
class name, and the pass rewrites `add` to `add_int` or `add_string`
according to the types of the values being added:

```eyg
let total = (d, x, y) -> { d.add(x, y) }
let describe = (d, x) -> { d.show(x) }
```

`total(add, 3, 4)` prints `7`; `total(add, "a", "b")` prints `ab`. The
same helper serves both, because the dictionary is data, not code
written twice. If the values' type has no instance - say, adding two
lists when no `add_list` exists - the pass fails instead of guessing.
Without `--classes`, the same program fails earlier and plainer:
`variable undefined: add`.

## The class table

The table names each class, its parameter, and its fields. Field types
are written as data: `["var", 1]` is the class's parameter, `"empty"`
marks the end of a parameter list, and `"string"` is the string type.
`tail` names a fresh type variable (2, distinct from the parameter's 1)
for the dictionary's open row tail, so a dictionary with extra fields
still fits the class.

```json
[
  {
    "label": "add",
    "parameter": 1,
    "tail": 2,
    "fields": [
      ["add", ["fun", ["var", 1], "empty", ["fun", ["var", 1], "empty", ["var", 1]]]]
    ]
  },
  {
    "label": "show",
    "parameter": 1,
    "tail": 2,
    "fields": [
      ["show", ["fun", ["var", 1], "empty", "string"]]
    ]
  }
]
```

Save it as `tables.json` at the repository root, where the run
command below is given from. The candidate name for an instance is
always `<class>_<head>`: `add_int`, `show_string`, `show_list` - the
head is the first word of the value's type (`int`, `string`, `list`,
...). A type with no other head falls through to `<class>_any`.

## Sugared strings

The same flag that turns on holes turns on `"""` blocks, so a ledger
header can be written across lines:

```eyg
let label = """
  Pantry ledger
  week 42
  """
```

The block is an ordinary string the moment it is read: indentation is
removed, and `label` is exactly the string `"Pantry ledger\nweek 42"`.
With the flag off, three quotes in a row are not a block at all - they
are an empty string, a literal, and another empty string, and the
program fails to parse.

## Imported dictionaries: name them

Holes are rewritten only in the file you run. An imported module -
relative or published - is parsed and checked after the entry program
has already been rewritten, so a hole inside an import is never filled.
Imported modules therefore name their dictionary explicitly, as
ordinary EYG always has:

```eyg
let sum_ints = (x, y) -> { add_int.add(x, y) }
```

`sum_ints` is the shape to copy into a packet module: the dictionary is
a plain value, visible in the source, checked like any other call.
What crosses a packet boundary is a named instance, not a hole.

## Running the ledger

```eyg
let _ = perform StandardOut(!string_append(label, "\n"))
let _ = perform StandardOut(!string_append(!int_to_string(total(add, 3, 4)), "\n"))
let _ = perform StandardOut(!string_append(total(add, "a", "b"), "\n"))
let _ = perform StandardOut(!string_append(describe(show, 42), "\n"))
let _ = perform StandardOut(!string_append(describe(show, "hi"), "\n"))
let _ = perform StandardOut(!string_append(describe(show, [1, 2, 3]), "\n"))
perform StandardOut(!string_append(!int_to_string(sum_ints(10, 20)), "\n"))
```

From the repository root, first tangle this page, then run the result:

```sh
eyg script eyg_packages/literate/cli.eyg build guides/use/classes_in_packets.lit
eyg run --classes tables.json guides/use/classes_in_packets.eyg
```

The output is exactly:

```text
Pantry ledger
week 42
7
ab
42
hi
1,2,3
30
```

Each line is one decision above: the sugared header, two hole
selections for `add`, three for `show`, and the explicitly named
dictionary from the imported-module shape. The repository suite runs
the literate check over every `.lit` file, so if a chunk here changes,
the build fails until the derived `.md` and `.eyg` are rebuilt - the
page cannot drift from the program it shows.

## What you just did

You declared instances as plain records in one packet, used holes in
the entry program with a JSON table, let the values at each call site
pick the dictionary, wrote a header as a `"""` block under the same
flag, and named the dictionary explicitly where an import would live.
That is the whole pattern: **instances are data, holes are entry-only,
and the table is the contract between the two.**
