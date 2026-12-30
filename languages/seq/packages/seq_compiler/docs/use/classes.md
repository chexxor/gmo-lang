---
name: seq classes
description: Ad-hoc polymorphism through codata dictionaries - the prelude classes, operators, and writing your own instances.
group: Use
order: 50
languages: SEQ
---
# seq classes

Why this page exists: `<>`, `+`, `*` and `-` are not builtins for
every type. They dispatch through *codata dictionaries*, the
compiler's form of ad-hoc polymorphism, shaped after PureScript's
Prelude. This page states the classes, the operators they back,
the primitive instances, and how to declare a new instance.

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

## Operators

| Operator | Dispatches to | Primitive instances |
| --- | --- | --- |
| `<>` | `Semigroup.append` | `Str` (string append) |
| `+` | `Semiring.add` | `Int` |
| `*` | `Semiring.mul` | `Int` |
| `-` | `Ring.sub` | `Int` |

Precedence, loosest to tightest: `==`, `<`, `<>`, `-`, `+`/`*`.

```seq
"hello" <> ", " <> "world"
```

```seq
2 * 3 + 4
```

Operand types must unify. If no instance exists for the operand
type, checking fails with an error naming the class:

```seq-fail
data Num { N(Int) }
N(1) <> N(2)
```

## Declaring an instance

An `instance` declaration is a codata literal for the class,
checked against the class declaration:

```seq
data Num { N(Int) }
instance Semigroup<Num> { append = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x + y) } } } }
case N(1) <> N(2) { N(z) => z }
```

The checker binds each instance under a generated name and wraps
the main expression in `let`s in dependency order, so an instance
body may itself use operators that dispatch through other
instances:

```seq
data Num { N(Int) }
data Box { Of(Num) }
instance Semigroup<Box> { append = fn(a: Box, b: Box): Box { case a { Of(p) => case b { Of(q) => Of(p <> q) } } } }
instance Semigroup<Num> { append = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x + y) } } } }
case Of(N(1)) <> Of(N(2)) { Of(p) => case p { N(z) => z } }
```

A cycle between instances (an instance whose body dispatches
through itself, directly or not) is a check error, not a runtime
surprise.

## Subsumption

`Monoid <: Semigroup` and `Ring <: Semiring`. When dispatch for a
class finds no instance of that class for the operand type, it
falls back to instances of the subclass — so one
`instance Monoid<Num>` satisfies both `<>` and any future
`empty` dispatch, and one `instance Ring<T>` satisfies `+` and `*`
as well as `-`. An exact instance always wins when both exist: a
type may declare a `Semigroup` instance and a `Monoid` instance
with different `append`s, and `<>` uses the `Semigroup` one.

```seq

data Num { N(Int) }
instance Monoid<Num> { empty = fn(): Num { N(0) }, append = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x + y) } } } }
case N(1) <> N(2) { N(z) => z }
```

## Limitations

- Zero-argument class methods (`empty`, `zero`, `one`) exist in
  class shapes and instance bodies, but are not reachable from
  user code in v1: dictionary variables are generated names, and
  no operator or syntax names them.
- Generics are shorthands only, so dispatch works on concrete
  types, not on a type parameter `T` in flight.
