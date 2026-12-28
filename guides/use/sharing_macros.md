---
name: Sharing transformer macros with other people
description: Bundle a module of transformer macros, land it in the local block store, and use it from another file by CID import under --macros.
---

# Sharing transformer macros

## Why this guide exists

A transformer macro lives in a module, but a module is only shareable once it
has a content identifier. This guide walks the whole path from "I wrote a
macro" to "someone else expanded it with `--macros`" using only local
commands — no hub, no account. Every command below was run as written; the
CID it prints is the one the consumer imports.

## The path in one paragraph

Write the macro module, `eyg bundle` it (the root CID is printed on
standard output), `eyg add` the bundle (the block lands in the local
store, verified), then import by bare CID and run with `--macros`.

## 1. Write the macro module

Helpers go **above** the transformer that uses them — a transformer sees
only the helpers written above it in its own module. There is no trailing
expression to add: a module whose spine is only `let` declarations
bundles as-is.

```eyg
// field_get.eyg
let str_value = (value) -> {
  match value {
    Str(text) -> { Some(text) }
    | (_) -> { None({}) }
  }
}
let field_get = {transformer: (arg) -> {
  match str_value(arg) {
    Some(text) -> { Ok(Select(text)) }
    | (_) -> { Error("field_get needs a string literal") }
  }
}, effects: []}
```

## 2. Bundle it and take the CID

```sh
eyg bundle --entry field_get.eyg --out field_get.eygpkg
# prints, on standard output, the CID of the root block:
# baguqeeraosfh4x7lxlbu5xjxgnclcxwso5m76jkrzsptmlrtv7aqb2jhkgbq
```

The CID is a hash of the module's bytes: the same source always bundles
to the same CID, and any change makes a new one.

## 3. Land it in the local store

```sh
eyg add field_get.eygpkg --as field_get
# Added field_get baguqeeraosfh4x7lxlbu5xjxgnclcxwso5m76jkrzsptmlrtv7aqb2jhkgbq
```

`add` verifies the bytes against their CID and records the module under
the name you choose. Adding the same name again is refused — pick a
different `--as` name or remove the record first.

## 4. Import by CID and expand

```eyg
// consumer.eyg
let field_get = #baguqeeraosfh4x7lxlbu5xjxgnclcxwso5m76jkrzsptmlrtv7aqb2jhkgbq
let get_age = field_get("age")
get_age({name: "Ada", age: 36})
```

```sh
eyg --macros eval consumer.eyg
# 36
```

Resolution is offline: the block comes from the local store, the
transformer is checked against the helpers that travelled with it, and
nothing is fetched. Named imports (`@packet`, `@packet:version`) are
refused by name instead — only a bare `#<cid>` import carries
transformers today.

## What goes wrong, by name

- **Without `--macros`**: `error: macro import \`field_get\` requires
  --macros; re-run with --macros`. The flag is what turns on expansion;
  without it the import is just an unexpanded binding.
- **Helper below the transformer**: `transformer \`field_get\` does not
  check: missing variable 'str_value'`. Move the helper above the
  transformer.
- **A helper defined in the consumer** does not rescue it: helpers are
  private to the module that defined them. Bundle the helper with the
  transformer, as in step 1.
- **Publishing to a hub is not part of this path yet.** The
  decision (2026-12-28) is that `eyg publish` strips transformer
  lets before the hub gate, so the gate sees the flag-off view;
  that implementation is still pending, so sharing stops at the
  local store.
