---
name: seq effects: capabilities, not host effects
description: Effects as explicitly passed capability objects, and the with form that scopes them.
group: Effects
order: 200
languages: SEQ
---
# seq effects: capabilities, not host effects

Why this document exists: in `seq`, effects are capability objects
passed explicitly - never host effects. This guide explains the
`with` form so you do not reach for a new effect when one is not
needed.

A capability is a codata value. Handlers are records of functions;
`with` desugars to a plain `let` binding the handler record, so the
capability cannot escape its scope and no handler stack exists.

```seq
codata Counter { get(): Int, inc(): Int }
with c: Counter = Counter { get = fn(): Int { 41 + 1 }, inc = fn(): Int { 42 } } do c.get()
```

(This fence is a verbatim copy of `../../examples/effects.seq`,
exercised by `test/seq/examples_test.gleam`.)

## Resumption

- **Never-resume**: ignore the continuation - the handler returns a
  value directly.
- **Resume-as-last-step**: call the continuation as the final action
  (a tail call).
- **Multi-shot resume**: not supported in v1 - it needs delimited
  continuations, which EYG-IR does not provide.

To reach the outside world from compiled code, capabilities wrap
EYG builtins; `seq` itself adds no effect to the CLI's computer
harness (`languages/gmo/packages/loam/src/loam/platform/computer.gleam`).
