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

Literals, `let`, lambdas, application, user-declared infix
operators, builtins, `if`, `match`:

```seq
let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }
let infixl 7 mul = (a: Int, b: Int): Int -> { !int_multiply(a, b) }
let x: Int = 1 add 2
x mul 10
```

A `let` binds on its own line and the body follows on the next
line; the annotation is optional when the type is inferable. A
lambda is `(params)[: Ret] -> { body }`; the return annotation is
optional too, and zero-argument lambdas write their dummy parameter
as `(_)`.

Operators are not built into the syntax: each is a `let infixl`,
`let infixr` or `let infix N name = ...` declaration, desugared to
an ordinary application. Precedence and associativity come from
the declaration, not from a fixed table. `!name(args)` applies an
EYG builtin (`!int_add`, `!string_append`, ...) directly.

Records are literals with field selection:

```seq
{ x: 1, y: 2 }.y
```

## Declarations

Data types with constructors and generics:

```seq
data Option<T> { Some(T), None }
match Some(7) { Some(x) -> { x }, None -> { 0 } }
```

Constructors take at most one argument, and a `match` on a bare
variable needs parentheses — `match (todos) { ... }` — because
`name {` is how a codata literal begins. A `match` ends with an
optional `| (_) -> { ... }` else arm catching any unmatched tag;
exhaustiveness is checked when there is no else arm.

Codata types are interfaces of methods; a codata literal is a
record of functions. Zero-argument methods are lazy: they are
elaborated to one-argument functions with a dummy `Unit` parameter,
and call sites on a known codata type pass that dummy automatically.

```seq
codata Stream { head(): Int, tail(): Stream }
let s: Stream = Stream { head = (_): Int -> { 1 }, tail = (_): Stream -> { s } }
s.head()
```

Codata types may be generic, like data types:

```seq
codata Box<T> { get(): T }
let b: Box = Box { get = (_): Int -> { 7 } }
b.get()
```

Instances specialize a class for a type ([classes](../use/classes.md)):

```seq
let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }
data Num { N(Int) }
instance Semigroup<Num> { append = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(!int_add(x, y)) } } } } } }
N(1)
```

Foreign handles are opaque types whose accessors the host supplies
on the JavaScript backend ([foreign handles](../use/foreign-handles.md)):

```seq
foreign Counter
host CounterApi { make(): Counter, read(c: Counter): Int }
let c: Counter = CounterApi.make()
CounterApi.read(c)
```

## Effects as capabilities

A `with` installs a capability object (a codata value) lexically.
`with` desugars to a plain `let`, so a capability cannot escape its
scope — effects in `seq` are ordinary values, never host effects:

```seq
codata Counter { get(): Int, inc(): Int }
with c: Counter = Counter { get = (_): Int -> { !int_add(41, 1) }, inc = (_): Int -> { 42 } } do c.get()
```

## Macros

Macros expand before translation, hygienically: binders *and*
references are renamed, so a macro's internal `let y` cannot capture
your `let y`:

```seq
let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }
macro twice(x) = let y: Int = x
 y add y
let y: Int = 100
twice(21)
```

Linear bindings (`let linear x: Int = ...`) must be used exactly once.
