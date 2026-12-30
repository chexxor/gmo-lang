---
name: seq syntax
description: Reference for the seq surface syntax - the constructs the lexer and parser accept.
group: Start here
order: 20
languages: SEQ
---
# seq syntax

`seq` is a sequent-calculus-inspired surface
language that compiles to EYG-IR. This guide is the reference for its
surface syntax - the constructs the lexer and parser accept - before
you read about how they are checked or lowered.

## Expressions

Literals, `let`, `fn`, application, binary operators, `if`, `case`:

```seq
let x: Int = 1 + 2; x * 10
```

`let` bindings need a type annotation (`let name: Type = ...`), and
`fn` is written `fn(params): Ret { body }`.

Binary operators are `== < <> - + *`, loosest to tightest. `<>` is
string concatenation on `Str` (and any other `Semigroup` instance);
`+`, `*` and `-` dispatch through the `Semiring` and `Ring`
dictionaries. See [classes](../use/classes.md) for the classes,
their instances, and how to declare your own.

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

Constructors take at most one argument, and a `case` on a bare
variable needs parentheses — `case (todos) { ... }` — because
`name {` is how a codata literal begins.

Codata types are interfaces of methods; a codata literal is a
record of functions. Zero-argument methods are lazy: they are
elaborated to one-argument functions with a dummy `Unit` parameter,
and call sites on a known codata type pass that dummy automatically.

```seq
codata Stream { head(): Int, tail(): Stream }
let s: Stream = Stream { head = fn(): Int { 1 }, tail = fn(): Stream { s } };
s.head()
```

Codata types may be generic, like data types:

```seq
codata Box<T> { get(): T }
let b: Box = Box { get = fn(): Int { 7 } };
b.get()
```

Instances specialize a class for a type ([classes](../use/classes.md)):

```seq
data Num { N(Int) }
instance Semigroup<Num> { append = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x + y) } } } }
case N(1) <> N(2) { N(z) => z }
```

Foreign handles are opaque types whose accessors the host supplies
on the JavaScript backend ([foreign handles](../use/foreign-handles.md)):

```seq
foreign Counter
host CounterApi { make(): Counter, read(c: Counter): Int }
let c: Counter = CounterApi.make(); CounterApi.read(c)
```

## Effects as capabilities

A `with` installs a capability object (a codata value) lexically.
`with` desugars to a plain `let`, so a capability cannot escape its
scope — effects in `seq` are ordinary values, never host effects:

```seq
codata Counter { get(): Int, inc(): Int }
with c: Counter = Counter { get = fn(): Int { 41 + 1 }, inc = fn(): Int { 42 } } do c.get()
```

## Macros

Macros expand before translation, hygienically: binders *and*
references are renamed, so a macro's internal `let y` cannot capture
your `let y`:

```seq
macro twice(x) = let y: Int = x; y + y
let y: Int = 100; twice(21)
```

Linear bindings (`let linear x: Int = ...`) must be used exactly once.
