---
name: syntax-helper-library
description: Decision on how ergonomic syntax helpers are shared with transformer bodies under the preceding-lets scope rule.
date: 2026-12-26
---

# Syntax helper library

`eyg_packages/syntax` holds encoding-only helpers (`var`, `int`, `str`,
`binary`, `apply`, `call`, `lambda`, `let_in`, the single-field and leaf
constructors, and constructor-dispatch predicates/accessors) for the
`Tagged(constructor, payload)` shapes in `notes/syntax-type-design.md`.

## Decision: preceding-let copies, not imports

A transformer body is checked and evaluated in an environment of the
preceding top-level lets only (`guides/use/macros.md`, "What the body
may see"). Imported modules are not part of that environment, so
`import "./eyg_packages/syntax/index.eyg"` inside a transformer body
is not a viable sharing mechanism. The package is therefore the single
source the copies are checked against: authors copy the helpers they
need above the transformer, as `examples/macros/{add,merge,helper}_macros.gmo`
and the Helpers fence in `guides/use/macros.md` now do, and the
package's own tests pin the exact encodings those copies must produce.

Rejected: teaching the expander to prelude imported helpers into the
transformer environment. That would widen §2.6's scope rule for a
convenience, and the preceding-lets rule already gives helpers a
home — the cost is a copy, not a language change.

## Names

`perform` and `handle` are EYG keywords, so the constructors are
`effect` and `handler` (`is_effect`, `is_handler`); `let` is a
keyword too, so the node constructor is `let_in`. All other helpers
keep the constructor name.
