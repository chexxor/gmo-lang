---
name: prelude-classes
description: Docpage for the PureScript Prelude classes spike — which classes are record dictionaries, which are not.
date: 2026-12-25
---

# PureScript Prelude classes as record dictionaries

## End-user experience

The classes that matter for everyday code are records:

```eyg
// Eq and Ord
let eq_int = {eq: (a, b) -> { !int_equal(a, b) }}
let ord_int = {compare: (a, b) -> { if !int_lt(a, b) { LT } else if !int_equal(a, b) { EQ } else { GT } }}

// Monoid: empty + append
let monoid_int = {empty: 0, append: (a, b) -> { !int_add(a, b) }}

// Convert a b — multi-parameter, two variables
let convert_int_float = {convert: (n) -> { !int_to_float(n) }}
```

`map` over `List` needs no dictionary at all — it is
ordinary polymorphism:

```eyg
let doubled = (xs) -> { !list_map((n) -> { !int_mul(n, 2) }, xs) }
```

## How it works

`src/spike/prelude.gleam` implements each class as a
record type whose field types mention only the
dictionary's own parameters:

| Class | Verdict |
|---|---|
| Eq, Ord, Semigroup, Monoid, Show, Convert | Record dictionary — yes |
| Functor, Applicative, Monad | No: quantified methods (`∀b`) + type operator `f` |

A `Monoid` is derived from a `Semigroup` plus an `empty`
by an ordinary function (`monoid_from_semigroup`) —
dictionary algebra is code, not syntax.

For quantified classes the spike shows two honest
workarounds: a per-`(a, b)` dictionary
(`FunctorListIntFloat`, `MonadListIntFloat`) with the
quantified variable fixed by the dictionary itself, or —
preferred for built-in containers — no dictionary at all.

## Pitfalls

- A per-`(a, b)` dictionary is not a class over `f`.
  `FunctorListIntFloat` says nothing about
  `FunctorListIntString`. Do not mistake the workaround
  for the real class.
- User-defined type constructors do not exist in EYG
  today, so `Functor f` for a user `f` has no meaning
  until kinds/type operators land (phase 2). `List` and
  `Option` are the only containers.
- `Monoid` derived from `Semigroup` trusts the caller
  that `empty` is a left/right identity. The record
  carries no proof; document it.
- Do not plan `Eq1`/`Ord1` (classes over type
  constructors): they are quantified over the element
  type and fall in the same "no" bucket as `Functor`.

## Validated

`gleam test` in `spike/implicits/` (45 passed,
2026-12-25) exercises Eq, Ord, Monoid-from-Semigroup,
Show, Convert, the per-`(a, b)` Functor/Monad
dictionaries, and dictionary-free `map_list`.
