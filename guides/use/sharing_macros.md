---
name: Sharing transformer macros with other people
description: Bundle a module of transformer macros, land it in the local block store, and use it from another file by CID import — gmo binary only; upstream EYG has no expansion phase.
languages: GMO
---

# Sharing transformer macros

## Why this guide exists

A transformer macro lives in a module, but a module is only shareable once it
has a content identifier. This guide walks the whole path from "I wrote a
macro" to "someone else expanded it" using only local commands — no hub,
no account. Every command below was run as written; the CID it prints is the
one the consumer imports.

**Which binary this guide is about.** Everything here is the gmo binary. Upstream EYG has no expansion phase, so a macro-bearing packet reads as ordinary data there — see [Consuming a macro-bearing packet under upstream EYG](#consuming-a-macro-bearing-packet-under-upstream-eyg) for what that means when your packet travels.

## The path in one paragraph

Write the macro module, `gmo bundle` it (the root CID is printed on
standard output), `gmo add` the bundle (the block lands in the local
store, verified), then import by bare CID and run it with `gmo`.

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
gmo bundle --entry field_get.eyg --out field_get.eygpkg
# prints, on standard output, the CID of the root block:
# baguqeeraosfh4x7lxlbu5xjxgnclcxwso5m76jkrzsptmlrtv7aqb2jhkgbq
```

The CID is a hash of the module's bytes: the same source always bundles
to the same CID, and any change makes a new one.

## 3. Land it in the local store

```sh
gmo add field_get.eygpkg --as field_get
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
gmo eval consumer.eyg
# 36
```

Resolution is offline: the block comes from the local store, the
transformer is checked against the helpers that travelled with it, and
nothing is fetched. Named imports (`@packet`, `@packet:version`) are
refused by name instead — only a bare `#<cid>` import carries
transformers today.

## Consuming a macro-bearing packet under upstream EYG

This section is written from the GMO side: you are the author, and you
want to know what happens when a stranger runs your packet with the
upstream `eyg` binary instead of `gmo`. The same IR bytes mean two
different things to the two binaries, and the difference is not an error
in either one.

### What upstream sees

A transformer definition is an ordinary record value to upstream: two
fields, `transformer` and `effects`, holding a lambda and a list.
Calling one fails exactly the way calling any record fails:

```eyg
// upstream_reading.eyg — what upstream EYG sees: no expansion phase
let double_it = {transformer: (a) -> { Ok(a) }, effects: []}
double_it(21)
```

```
error: function expected got: {effects: [], transformer: fn(a) { ... }}
hint: only functions, builtins, and partially applied operations can be called
```

What still works under upstream is everything that never calls a
transformer: the helpers, the core functions, the ordinary lets. A packet
whose consumers only call its plain functions evaluates identically under
both binaries. It is the transformer calls — and only those — that change
meaning.

### Shadowing does not rescue it

Defining a same-named plain function does not make the two readings agree:

```eyg
// shadowed.eyg — same name, plain function below the transformer
let double_it = {transformer: (a) -> { Ok(a) }, effects: []}
let double_it = (n) -> { !int_add(n, n) }
double_it(21)
```

Under upstream the later binding wins, so this evaluates to `42`. Under
gmo expansion runs before checking, on the tree, so the transformer still
expands the call and the result is `21`. The one binder that does shadow
under gmo is a *parameter* named the same inside a function body
(`(double_it) -> { double_it(21) }`); top-level and local `let` bindings
do not. A dual-mode packet therefore cannot be written by shadowing —
either the packet is macro-only (gmo consumers), or its transformers live
in the home module only and the packet itself is plain.

### How GMO features affect shareability

- **Transformers travel by import.** Expansion sees the home module's
  spine, plus transformers resolved from a `#<cid>` import or a
  relatively imported file (followed transitively, with a cycle guard).
  Upstream has no expansion phase at all, so under it neither route
  expands. Sharing means bundle → add → CID import, as above, or a
  relative import inside a gmo project.
- **Helpers travel only if written above the transformer**, in the same
  module. A helper defined in the consumer does not rescue an imported
  transformer; bundle the helper with it.
- **Transformer bodies cannot perform effects**, and `effects: []` is
  required. A packet whose expansion needs the outside world cannot be
  written as a transformer at all.
- **Class holes are gmo-only too.** `--classes` elaboration does not
  exist upstream; a packet that uses class holes needs the flag under gmo
  and does not elaborate at all under upstream.
- **Publishing strips transformers before the gate.** Since
  2026-12-28 the hub gate sees a view of the module with transformer
  lets replaced by arity-matched pass-throughs, so it infers the
  upstream plain-IR shape; storage keeps the raw module, so
  CID-pinned gmo consumers still see the transformers. A malformed
  transformer record is rejected with 422 rather than read as a plain
  record. You may assume stripping when you design a packet's public
  surface — but not when you design its gmo-visible surface, which
  is the raw module.

## What goes wrong, by name

- **On the upstream binary**: see [Consuming a macro-bearing packet under upstream EYG](#consuming-a-macro-bearing-packet-under-upstream-eyg). In short: no expansion phase exists there, so the CID import is just an unexpanded binding and the call fails with `function expected got: {effects: [], transformer: ...}`. Run the consumer with `gmo`.
- **Helper below the transformer**: `transformer \`field_get\` does not
  check: missing variable 'str_value'`. Move the helper above the
  transformer.
- **A helper defined in the consumer** does not rescue it: helpers are
  private to the module that defined them. Bundle the helper with the
  transformer, as in step 1.
- **Publishing to a hub goes through the gate.** The hub strips
  transformer lets before checking and stores the raw module; see the
  publish note in
  [How GMO features affect shareability](#how-gmo-features-affect-shareability).
