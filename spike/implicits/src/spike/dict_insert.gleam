//// DI1: automatic dictionary insertion from context.
////
//// Models the dictionary-first take in
//// `notes/implicits-phase1-plan.md` (Revised take):
////
//// - dictionaries are records of functions, taken as the
////   first argument; the field type pins the variable;
//// - insertion is a lookup keyed on the *head* of the
////   literal type, in local scope first, then imported
////   packages' scope — no search, no overlap;
//// - an instance may carry an effect: the field returns
////   the value plus a log marker, and the generic
////   function propagates it (the effect-row analogue);
//// - composite dictionaries (records) are built by
////   ordinary functions, not record-extension syntax.
////
//// The Gleam record types here stand in for EYG record
//// rows; the open-row question (does a wider record
//// satisfy a narrower expected type?) is tested in the
//// `narrow` helper below.

import gleam/list

// --- explicit dictionaries ---------------------------------

pub type AddInt {
  AddInt(op: fn(Int, Int) -> Int)
}

pub type AddFloat {
  AddFloat(op: fn(Float, Float) -> Float)
}

pub fn add_int() -> AddInt {
  AddInt(op: fn(x, y) { x + y })
}

pub fn add_float() -> AddFloat {
  AddFloat(op: fn(x, y) { x +. y })
}

pub fn add_int_with(d: AddInt, x: Int, y: Int) -> Int {
  d.op(x, y)
}

pub fn add_float_with(d: AddFloat, x: Float, y: Float) -> Float {
  d.op(x, y)
}

// --- insertion from context --------------------------------

pub type InsertError {
  NoInstanceForHead(String)
}

/// A context: local instances first, then imported
/// packages' instances, each keyed on a head name.
pub type Context {
  Context(local: List(#(String, String)), imported: List(#(String, String)))
}

/// Insert a dictionary name for `head`, local scope
/// first, then imported packages. Returns the instance
/// name (`add_int`, …) — the desugared form of `add(1, 2)`.
pub fn insert(ctx: Context, head: String) -> Result(String, InsertError) {
  case list.find(ctx.local, fn(pair) { pair.0 == head }) {
    Ok(#(_, name)) -> Ok(name)
    Error(_) ->
      case list.find(ctx.imported, fn(pair) { pair.0 == head }) {
        Ok(#(_, name)) -> Ok(name)
        Error(_) -> Error(NoInstanceForHead(head))
      }
  }
}

/// The standard local context: int and float only.
/// `string` deliberately absent — insertion fails and
/// the caller must write the dictionary explicitly.
pub fn standard_context() -> Context {
  Context(local: [#("int", "add_int"), #("float", "add_float")], imported: [])
}

/// A context extended with an imported package that
/// provides a string instance.
pub fn with_imported_string() -> Context {
  Context(local: [#("int", "add_int"), #("float", "add_float")], imported: [
    #("string", "add_string"),
  ])
}

// --- effect-carrying instance ------------------------------

pub type TraceInt {
  TraceInt(op: fn(Int, Int) -> #(Int, String))
}

pub fn trace_int() -> TraceInt {
  TraceInt(op: fn(x, y) {
    #(x + y, "added " <> int_to_string(x) <> " + " <> int_to_string(y))
  })
}

pub fn traced_add(d: TraceInt, x: Int, y: Int) -> #(Int, String) {
  d.op(x, y)
}

// --- record composition ------------------------------------

pub type PairDict {
  PairDict(first: AddInt, second: AddFloat)
}

/// Build a composite dictionary from two instances by an
/// ordinary function — there is no `{..a, ..b}` syntax.
pub fn pair(a: AddInt, b: AddFloat) -> PairDict {
  PairDict(first: a, second: b)
}

pub fn pair_add_int(d: PairDict, x: Int, y: Int) -> Int {
  d.first.op(x, y)
}

pub fn pair_add_float(d: PairDict, x: Float, y: Float) -> Float {
  d.second.op(x, y)
}

// --- open-row: wider dictionary, narrower expectation ------

pub type WithZero {
  WithZero(op: fn(Int, Int) -> Int, zero: Int)
}

pub fn with_zero() -> WithZero {
  WithZero(op: fn(x, y) { x + y }, zero: 0)
}

/// Narrow a wider dictionary to the shape a generic
/// function expects. If EYG row unification accepts the
/// wider record directly, this projection is the cost
/// of *not* having open rows; the spike pins that the
/// projection itself is trivial.
pub fn narrow(d: WithZero) -> AddInt {
  AddInt(op: d.op)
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
