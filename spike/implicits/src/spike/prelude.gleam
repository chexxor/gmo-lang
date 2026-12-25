//// P1: PureScript Prelude classes as record dictionaries.
////
//// Verdict summary (see docpage when written):
////
//// | Class | Shape | Expressible as a record dictionary? |
//// |---|---|---|
//// | Eq a | `{eq: a -> a -> Bool}` | Yes |
//// | Ord a | `{compare: a -> a -> Ordering}` | Yes |
//// | Semigroup a | `{append: a -> a -> a}` | Yes |
//// | Monoid a | `{empty: a, append: a -> a -> a}` | Yes; composes from Semigroup + empty |
//// | Show a | `{show: a -> String}` | Yes (pure) |
//// | Convert a b | `{convert: a -> b}` | Yes (multi-parameter) |
//// | Functor f | `{map: forall b. (a -> b) -> f a -> f b}` | No — quantified method + type operator `f`. Workaround: per-`(a, b)` dictionary, or pass `map` explicitly (no dictionary) |
//// | Applicative f | `{pure, apply}` | No — quantified methods + type operator. Same workarounds |
//// | Monad f | `{pure, bind}` | No — quantified methods + type operator. Same workarounds |
////
//// The dividing line is exactly the one from the
//// specialist review: a method's type must mention only
//// the dictionary's own parameters. `List` is built-in
//// in EYG, so the workaround is ordinary polymorphism.

import gleam/int
import gleam/list

// --- Eq -----------------------------------------------------

pub type EqInt {
  EqInt(eq: fn(Int, Int) -> Bool)
}

pub fn eq_int() -> EqInt {
  EqInt(eq: fn(a, b) { a == b })
}

pub fn eq_with(d: EqInt, a: Int, b: Int) -> Bool {
  d.eq(a, b)
}

// --- Ord ----------------------------------------------------

pub type Ordering {
  LT
  EQ
  GT
}

pub type OrdInt {
  OrdInt(compare: fn(Int, Int) -> Ordering)
}

pub fn ord_int() -> OrdInt {
  OrdInt(compare: fn(a, b) {
    case a < b {
      True -> LT
      False ->
        case a == b {
          True -> EQ
          False -> GT
        }
    }
  })
}

pub fn compare_with(d: OrdInt, a: Int, b: Int) -> Ordering {
  d.compare(a, b)
}

// --- Semigroup / Monoid --------------------------------------

pub type SemigroupInt {
  SemigroupInt(append: fn(Int, Int) -> Int)
}

pub fn semigroup_int() -> SemigroupInt {
  SemigroupInt(append: fn(a, b) { a + b })
}

pub type MonoidInt {
  MonoidInt(empty: Int, append: fn(Int, Int) -> Int)
}

pub fn monoid_int() -> MonoidInt {
  MonoidInt(empty: 0, append: fn(a, b) { a + b })
}

/// Derive a Monoid from a Semigroup plus an empty value by
/// an ordinary function — dictionary algebra is code, not
/// syntax.
pub fn monoid_from_semigroup(s: SemigroupInt, empty: Int) -> MonoidInt {
  MonoidInt(empty:, append: s.append)
}

pub fn append_with(d: MonoidInt, a: Int, b: Int) -> Int {
  d.append(a, b)
}

pub fn empty_of(d: MonoidInt) -> Int {
  d.empty
}

// --- Show ---------------------------------------------------

pub type ShowInt {
  ShowInt(show: fn(Int) -> String)
}

pub fn show_int() -> ShowInt {
  ShowInt(show: fn(n) { int_to_string(n) })
}

pub fn show_with(d: ShowInt, a: Int) -> String {
  d.show(a)
}

// --- Convert a b (multi-parameter) --------------------------

pub type ConvertIntFloat {
  ConvertIntFloat(convert: fn(Int) -> Float)
}

pub fn convert_int_float() -> ConvertIntFloat {
  ConvertIntFloat(convert: fn(n) { int_to_float(n) })
}

pub fn convert_with(d: ConvertIntFloat, a: Int) -> Float {
  d.convert(a)
}

// --- Applicative f -----------------------------------------
//
// Applicative's `pure` and `apply` are quantified over
// both `a` and `b`, so the same per-`(a, b)` workaround
// applies; `pure` here is the Monad's, and `apply` is
// `bind` with a function-valued list. No separate
// Applicative type is needed to prove the point.

// --- Functor / Applicative / Monad: workarounds -------------

/// The honest workaround for a quantified method: a
/// per-`(a, b)` dictionary. It is not a class over `f`
/// alone — `b` is a parameter of the dictionary itself.
pub type FunctorListIntFloat {
  FunctorListIntFloat(map: fn(fn(Int) -> Float, List(Int)) -> List(Float))
}

pub fn functor_list_int_float() -> FunctorListIntFloat {
  FunctorListIntFloat(map: fn(f, xs) { list.map(xs, f) })
}

pub fn map_with(
  d: FunctorListIntFloat,
  f: fn(Int) -> Float,
  xs: List(Int),
) -> List(Float) {
  d.map(f, xs)
}

/// The preferred workaround when the container is
/// built-in: no dictionary at all — ordinary polymorphism.
pub fn map_list(f: fn(a) -> b, xs: List(a)) -> List(b) {
  list.map(xs, f)
}

/// Per-`(a, b)` Monad dictionary over List: `pure` and
/// `bind` with `a` and `b` fixed by the dictionary.
pub type MonadListIntFloat {
  MonadListIntFloat(
    pure: fn(Float) -> List(Float),
    bind: fn(List(Int), fn(Int) -> List(Float)) -> List(Float),
  )
}

pub fn monad_list_int_float() -> MonadListIntFloat {
  MonadListIntFloat(pure: fn(x) { [x] }, bind: fn(xs, f) {
    list.flatten(list.map(xs, f))
  })
}

pub fn bind_with(
  d: MonadListIntFloat,
  xs: List(Int),
  f: fn(Int) -> List(Float),
) -> List(Float) {
  d.bind(xs, f)
}

pub fn pure_with(d: MonadListIntFloat, x: Float) -> List(Float) {
  d.pure(x)
}

fn int_to_string(n: Int) -> String {
  case n {
    0 -> "0"
    1 -> "1"
    2 -> "2"
    3 -> "3"
    4 -> "4"
    5 -> "5"
    6 -> "6"
    7 -> "7"
    8 -> "8"
    9 -> "9"
    _ -> {
      let #(tens, ones) = int_div_rem(n, 10)
      int_to_string(tens) <> int_to_string(ones)
    }
  }
}

fn int_div_rem(n: Int, d: Int) -> #(Int, Int) {
  case n < d {
    True -> #(0, n)
    False -> {
      let #(q, r) = int_div_rem(n - d, d)
      #(q + 1, r)
    }
  }
}

fn int_to_float(n: Int) -> Float {
  int.to_float(n)
}
