---
name: seq classes
description: Ad-hoc polymorphism through codata dictionaries - the prelude classes and writing your own instances.
group: Use
order: 50
languages: SEQ
---
# seq classes

Why this page exists: classes are how `seq` shapes ad-hoc
polymorphism — codata declarations whose instances are checked
dictionaries, PureScript style. Operators are not built into the
syntax (see [syntax](../learn/syntax.md)); an operator is an
ordinary user-land function declared with `let infixl`/`infixr`,
and a class instance is a checked codata literal that such a
function may be written against.

## Classes

A class is an ordinary codata declaration with one type parameter,
baked into the compiler (you may shadow a class by declaring your
own codata with the same name):

| Class | Methods |
| --- | --- |
| `Semigroup<T>` | `append(a: T, b: T): T` |
| `Monoid<T>` | `empty(): T`, `append(a: T, b: T): T` |
| `Semiring<T>` | `add(a: T, b: T): T`, `mul(a: T, b: T): T`, `zero(): T`, `one(): T` |
| `Ring<T>` | `add`, `mul`, `zero`, `one`, `sub(a: T, b: T): T` |

`Monoid` and `Ring` include their superclass methods directly:
dictionaries are plain codata values, so there is no inheritance —
a dictionary for a subclass already carries the superclass methods.

## Declaring an instance

An `instance` declaration is a codata literal for the class,
checked against the class declaration:

```seq
let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }
data Num { N(Int) }
instance Semigroup<Num> { append = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(x add y) } } } } } }
N(1)
```

The checker binds each instance under a generated name and wraps
the main expression in `let`s. Instance bodies are checked before
the main expression, so the checker pre-infers the leading infix
`let`s that wrap the main expression and seeds the instance-body
environment with those operator bindings — instance bodies may
use top-level infix operators directly:

```seq
let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }
data Num { N(Int) }
data Box { Of(Num) }
instance Semigroup<Box> { append = (a: Box, b: Box): Box -> { match a { Of(p) -> { match b { Of(q) -> { match p { N(x) -> { match q { N(y) -> { Of(N(x add y)) } } } } } } } } } }
instance Semigroup<Num> { append = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(x add y) } } } } } }
Of(N(1))
```

Instances are checked independently of declaration order. A cycle
between instances (an instance whose body mentions another
instance's dictionary, directly or not) is a check error, not a
runtime surprise.

## No operator dispatch

There is no dispatch from an operator to a class: `N(1) add N(2)`
applies the user-land `add`, which is an `Int` function, so it is
a type error even when a `Semiring<Num>` instance exists:

```seq-fail
let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }
data Num { N(Int) }
instance Semigroup<Num> { append = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(x add y) } } } } } }
N(1) add N(2)
```

To get operator behaviour for a type, write the operator yourself
against the instance's methods — the class is a shape to check
against, not a dispatch table. A type may declare both a
`Semigroup` and a `Monoid` instance with different `append`s;
both simply type-check.

## Limitations

- Zero-argument class methods (`empty`, `zero`, `one`) exist in
  class shapes and instance bodies, but are not reachable from
  user code: dictionary variables are generated names, and no
  operator or syntax names them.
- Generics are shorthands only, so instances are checked for
  concrete types, not for a type parameter `T` in flight.
