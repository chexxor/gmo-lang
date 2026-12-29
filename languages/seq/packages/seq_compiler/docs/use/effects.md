---
name: seq effects: capabilities, not host effects
description: Effects as explicitly passed capability objects, and the with form that scopes them.
group: Effects
order: 200
languages: SEQ
---
# seq effects: capabilities, not host effects

in `seq`, effects are capability objects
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

## Sandboxed runs: host functions

When untrusted input (stdin or `-c`) runs sandboxed in QuickJS
(see `docs/learn/getting_started_with_seq.md` section 7), the guest
inside the sandbox can reach the host only through two host
functions:

- `seq.source()` — hands the program text to the guest.
- `seq.log(message)` — writes one line to the host's standard
  error. The guest has no console or stderr of its own, so
  compile and runtime diagnostics cross the boundary as host
  function calls.

Everything else — filesystem, network, environment, `process`,
`fetch`, `require`, `Bun`, timers — does not exist inside the
sandbox. `node sandbox/runner.mjs --probe` asserts exactly that,
and `scripts/seq-cli-check.sh` keeps the probe green.
