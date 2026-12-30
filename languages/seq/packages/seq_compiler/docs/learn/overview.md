---
name: seq overview
description: What seq is, where it fits next to EYG and gmo, and where to go next.
group: Start here
order: 10
languages: SEQ
---
# seq overview

Why this document exists: `seq` is a third sibling language in
this project, next to `eyg` and `gmo`. Before you learn its syntax
you need to know what problem it solves and when to reach for it
instead of EYG directly.

## The idea

`seq` is a sequent-calculus-inspired surface language that compiles
to **EYG-IR** — the same intermediate representation `eyg` runs.
It follows a traditional staged pipeline:

```
source ─▶ lex/parse ─▶ macro expansion ─▶ type check ─▶ elaborate ─▶ lower ─▶ EYG-IR
```

Each stage consumes only the previous stage's output, so each can
be tested and snapshotted on its own.

## What it gives you

- **Data and records** — native. Data becomes tags and case;
  records become empty/extend/select.
- **Codata** — native. A codata value is a record of functions;
  zero-argument methods get a dummy argument so they stay lazy
  (call-by-name codata). Codata values double as dictionaries:
  class instances are codata literals checked against their class
  declaration (see [classes](../use/classes.md)). Operators are
  user-land infix declarations, not dispatch tables.
- **Foreign handles** — opaque types whose accessors the JavaScript
  host supplies on `globalThis.__seq_host` (see
  [foreign handles](../use/foreign-handles.md)).
- **Generics** — standard but extra work. Type parameters are a
  shorthand only, substituted with fresh variables at each use site.
- **Effects as capabilities** — good, with a catch. Handlers are
  capability objects (codata values) passed lexically; never-resume
  and resume-as-last-step work, multi-shot resume needs delimited
  continuations (not in v1).
- **Hygienic macros** — independent. Expanded before translation,
  with hygiene for binders (and, by construction, for labels).

Linear types are supported for `let` bindings (`linear x`, exactly
one use). Dependent types are deliberately excluded from v1.

## What it is not

- Not a replacement for EYG: seq programs compile *to* EYG-IR, and
  the EYG CLI, packet manager and hub are untouched by seq.
- Not a general-purpose language yet: no `eyg seq` subcommand (the
  standalone entry point is the shell route), no publishing story.
  See `notes/seq-design.md` for the honest gaps.

## Where to go next

New here? [Getting started](getting_started_with_seq.md) takes you
from zero to a running program. For the full syntax reference see
[syntax](syntax.md) and [grammar](grammar.md). To run programs,
see [use/cli.md](../use/cli.md).
