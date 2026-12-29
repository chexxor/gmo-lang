---
name: seq syntax
description: Reference for the seq surface syntax - the constructs the lexer and parser accept.
group: Start here
order: 20
languages: SEQ
---
# seq syntax

Why this document exists: `seq` is a sequent-calculus-inspired surface
language that compiles to EYG-IR. This guide is the reference for its
surface syntax - the constructs the lexer and parser accept - before
you read about how they are checked or lowered.

Every `seq` fence below is a verbatim copy of a file in
`../../examples/`, exercised by `test/seq/examples_test.gleam`.

## Expressions

Literals, `let`, `fn`, application, binary operators, `if`, `case`:

```seq
let x: Int = 1 + 2; x * 10
```

Records are literals with field selection:

```seq
{ x: 1, y: 2 }.y
```

## Declarations

Data types with constructors and generics:

```seq
data Option<T> { Some(T), None }
case Some(7) { Some(x) => x, None => 0 }
```

Codata types are interfaces of methods; a codata literal is a record of
functions:

```seq
codata Stream { head(): Int, tail(): Stream }
let s: Stream = Stream { head = fn(): Int { 1 }, tail = fn(): Stream { s } };
s.head()
```

## Effects as capabilities

A `with` installs a capability object (a codata value) lexically:

```seq
codata Counter { get(): Int, inc(): Int }
with c: Counter = Counter { get = fn(): Int { 41 + 1 }, inc = fn(): Int { 42 } } do c.get()
```

## Macros

Macros expand before translation, with hygiene for binders and
references:

```seq
macro twice(x) = let y: Int = x; y + y
let y: Int = 100; twice(21)
```

Linear bindings (`let linear x: Int = ...`) must be used exactly once.
