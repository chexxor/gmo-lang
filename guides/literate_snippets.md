---
name: Literate snippets
description: Keep runnable examples in a .eyg file next to a .md guide and insert them at build time.
languages: EYG, GMO
group: Tooling
order: 310
---

# Literate snippets

A guide can keep its examples in one runnable place. When a `.eyg` file sits next
to a `.md` file with the same base name, the `.md` can reference named snippets
from the `.eyg` file, and the tooling inserts them at build time. This page is
such a pair: `guides/literate_snippets.eyg` holds the examples, and the fenced
blocks marked `snip` below are filled from it.

The point of the arrangement: the snippets are real code rather than prose
approximations, each is a complete EYG program you can copy into a file and
run, and the `.md` stays an ordinary markdown document that renders anywhere.

## Marking a snippet

In the `.eyg` file a snippet is a region between two comment markers:

```text
//! [name]
... code ...
//! [/name]
```

The markers are comments, so the `.eyg` file stays a valid EYG program on its
own. Snippets may not nest, names must be unique in the file, and a snippet
must not contain a line starting with a triple backtick.

## Referencing a snippet

In the `.md` file a reference is a fenced block whose info string is `snip` and
a snippet name. The build replaces the block body with the snippet text; the
fence line itself is kept, so building twice changes nothing the second time.
The `greet` example from `literate_snippets.eyg`:

```snip greet
let greet = (name) -> {
  let _ = perform StandardOut(!string_append("Hello, ", name))
  {}
}
greet("world")
```

And a second one:

```snip is_eyg
let is_eyg = (path) -> {
  !string_ends_with(path, ".eyg")
}
is_eyg("example.eyg")
```

## Running the tooling

From the repository root:

```text
eyg script eyg_packages/literate/cli.eyg build guides/literate_snippets.md
eyg script eyg_packages/literate/cli.eyg check guides/literate_snippets.md
```

`build` rewrites the `.md` file in place; `check` changes nothing and fails if
a reference does not resolve or the `.md` is stale against the `.eyg`.
Relative paths resolve from the directory the command runs in.

The repository check runs as part of the test suite: the `literate` package
tests check this pair, so a broken reference fails `eyg script entry.eyg`.