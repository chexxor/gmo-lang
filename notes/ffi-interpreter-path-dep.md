---
name: ffi-interpreter-path-dep
description: Why the FFI work had to touch languages/gmo/packages/loam/gleam.toml, and the command that proves the line is load-bearing.
date: 2026-12-07
---

`languages/gmo/packages/loam/gleam.toml` depends on `eyg_interpreter`. Before the grant it was the
Hex package; commit `9bb375d` changed it to `{ path = "../gleam_interpreter" }`.

That one line is not cosmetic. loam pattern-matches on the effect surface
(`languages/gmo/packages/loam/src/loam/platform/computer.gleam:55`), and the effect surface the
interpreter now builds includes `computer.Search(_)`. The published Hex
`eyg_interpreter` does not have it, so loam does not compile against it:

```
$ cd 1 && gleam test
error: Inexhaustive patterns
    ┌─ languages/gmo/packages/loam/src/loam/platform/computer.gleam:55:3
    …
The missing patterns are:
    computer.Search(_)
```

`languages/gmo/packages/` path-depends on loam, so without that line the CLI cannot be
built at all - and the CLI is where `--ffi` lives. `languages/gmo/packages/` is outside the
objective's in-scope list; the deviation is recorded here because the alternative
is a repository that does not compile.

Check it without trusting this note:

```
cd 1 && gleam test
```

If it compiles against a Hex `eyg_interpreter` again (the interpreter releases a
version whose effect surface matches), the path dep can go back to the Hex form.
