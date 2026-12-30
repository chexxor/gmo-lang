---
name: seq foreign handles
description: Opaque handle types whose accessors the host supplies on globalThis.__seq_host (JavaScript backend only).
group: Use
languages: SEQ
---
# Foreign handles

Why this page exists: some values should only ever be created and
inspected by host code — a DOM node, a database connection, a
QuickJS object — but SEQ code should still be able to pass them
around and ask questions. A `foreign` type is opaque: SEQ can name
it and pass it, but only the host's `host` accessors can produce
or consume values of it.

## Declaring a handle and its accessors

```seq
foreign Counter
host CounterApi {
  make(): Counter,
  read(c: Counter): Int,
  increment(c: Counter): Counter,
}
let c: Counter = CounterApi.make();
CounterApi.read(CounterApi.increment(CounterApi.increment(c)))
```

Rules the checker enforces:

- A foreign type has no constructors, no fields and no pattern
  matching: `h.field` on a handle is a check error. Access is only
  through host methods.
- Host method names are unique across all `host` declarations in a
  program: every method flattens onto the one record the host
  installs, so a duplicate is a check error.
- A foreign or host name may not collide with a `data` or `codata`
  type.
- Zero-argument host methods follow the codata call-by-name
  convention: they are one-argument functions at runtime and take a
  dummy unit argument.

## Running a program that uses handles

Handles exist on the JavaScript backend only (`seq js`); `seq run`
goes through the interpreter, which has no host record to consult.

Compile with `seq js`, then install the record on
`globalThis.__seq_host` before evaluating the emitted script.
Methods are plain JavaScript functions; a zero-argument method
takes the dummy argument first:

```js
globalThis.__seq_host = {
  make: () => ({ n: 0 }),
  read: (c) => c.n,
  increment: (c) => ({ n: c.n + 1 }),
};
```

A working pair ships as bundled examples: `foreign.seq` plus
`host_foreign.mjs` (Node/Bun) and `host_foreign_qjs.mjs`
(QuickJS). A check script compiles the example and checks both
engines print `2`.

`seq js --bindings <file>` also generates a TypeScript declaration
file for the record — `<file>` with its extension replaced by
`.d.ts`. Method types are curried, zero-argument methods take the
dummy `void` argument, and handle types are opaque branded
interfaces, so a TypeScript host gets its `__seq_host` checked
against the declarations instead of hand-maintaining the shape:

```ts
export interface SeqHost {
  make: (unit: void) => Counter;
  read: (c: Counter) => number;
  increment: (c: Counter) => Counter;
}
```

## How it works

A `host` name is a constant for the `__seq_host` record: the
checker rewrites `CounterApi` to `__seq_host`, so `CounterApi.read`
lowers to an ordinary record field access. No new IR node or
effect is involved; the only compiler concession is that
`emit_js` rewrites the `$undefined_variable("__seq_host")` break
the EYG compiler's alpha pass emits for the free variable into
`globalThis.__seq_host`.
