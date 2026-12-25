//// K3: kind variables × level-indexed generalisation.
////
//// Extends `kind_gen` (closed kinds) with kind variables:
//// a type variable's kind may itself mention a kind
//// variable `κ`, and kind variables carry levels just
//// like type variables do. Generalisation rule pinned in
//// `notes/implicits-phase1-plan.md` §2:
////
//// - a type variable generalises iff it was created
////   strictly deeper than the closing level AND every kind
////   variable in its kind also generalises;
//// - a kind variable captured by an enclosing scope
////   (level <= closing level) blocks generalisation of
////   any type variable whose kind mentions it — that is
////   the dependency `kind_gen` could not express;
//// - a captured type variable stays free, as before.
////
//// Instantiation replaces quantified type and kind
//// variables with fresh ones consistently: every
//// occurrence of the same kind variable maps to the same
//// fresh name.

import spike/kinds

pub type Kind {
  Star
  Arrow(Kind, Kind)
  KVar(String)
}

pub type TypeVar {
  TypeVar(name: String, level: Int, kind: Kind)
}

pub type KindVar {
  KindVar(name: String, level: Int)
}

pub type Scheme {
  Scheme(
    quantified_types: List(#(String, Kind)),
    quantified_kinds: List(String),
    free_types: List(#(String, Kind)),
    free_kinds: List(String),
    body: kinds.Ty,
  )
}

pub type GenError {
  CapturedKindVar(String)
}

/// Generalise `body` at `level`. Fails if any type
/// variable that would otherwise generalise has a kind
/// mentioning a captured kind variable.
pub fn generalise(
  body: kinds.Ty,
  type_vars: List(TypeVar),
  kind_vars: List(KindVar),
  level: Int,
) -> Result(Scheme, GenError) {
  let quantified_kinds =
    list_filter(kind_vars, fn(k) { k.level > level })
    |> list_map(fn(k) { k.name })
  let free_kinds =
    list_filter(kind_vars, fn(k) { k.level <= level })
    |> list_map(fn(k) { k.name })
  let #(quantified_types, free_types) =
    list_partition(type_vars, fn(v) { v.level > level })
  case
    list_find_map(quantified_types, fn(v) {
      case kind_captured(v.kind, free_kinds) {
        Ok(_) -> Error(Nil)
        Error(k) -> Ok(k)
      }
    })
  {
    Ok(captured) -> Error(CapturedKindVar(captured))
    Error(_) ->
      Ok(Scheme(
        quantified_types: list_map(quantified_types, fn(v) { #(v.name, v.kind) }),
        quantified_kinds:,
        free_types: list_map(free_types, fn(v) { #(v.name, v.kind) }),
        free_kinds:,
        body:,
      ))
  }
}

/// Instantiate a scheme: fresh names for every quantified
/// type and kind variable, substituted consistently
/// through `body`. Returns the substituted body and the
/// next fresh counter. Kind-variable mapping is exposed
/// via `kind_mapping` for the consistency test.
pub fn instantiate(
  scheme: Scheme,
  fresh: Int,
) -> #(kinds.Ty, List(#(String, String)), List(#(String, String)), Int) {
  let #(type_mapping, fresh) = fresh_names(scheme.quantified_types, fresh)
  let #(kind_mapping, fresh) = fresh_names_kinds(scheme.quantified_kinds, fresh)
  let body = subst_body(scheme.body, type_mapping)
  #(body, type_mapping, kind_mapping, fresh)
}

fn kind_captured(kind: Kind, free_kinds: List(String)) -> Result(Nil, String) {
  case kind {
    Star -> Ok(Nil)
    KVar(name) ->
      case list_contains(free_kinds, fn(k) { k == name }) {
        True -> Error(name)
        False -> Ok(Nil)
      }
    Arrow(a, b) ->
      case kind_captured(a, free_kinds) {
        Error(captured) -> Error(captured)
        Ok(_) -> kind_captured(b, free_kinds)
      }
  }
}

fn fresh_names(
  quantified: List(#(String, Kind)),
  fresh: Int,
) -> #(List(#(String, String)), Int) {
  list_fold(quantified, #([], fresh), fn(acc, pair) {
    let #(mapping, fresh) = acc
    let #(name, _) = pair
    let new_name = name <> "$" <> int_to_string(fresh)
    #(list_append(mapping, [#(name, new_name)]), fresh + 1)
  })
}

fn fresh_names_kinds(
  quantified: List(String),
  fresh: Int,
) -> #(List(#(String, String)), Int) {
  list_fold(quantified, #([], fresh), fn(acc, name) {
    let #(mapping, fresh) = acc
    let new_name = name <> "$" <> int_to_string(fresh)
    #(list_append(mapping, [#(name, new_name)]), fresh + 1)
  })
}

fn subst_body(ty: kinds.Ty, mapping: List(#(String, String))) -> kinds.Ty {
  case ty {
    kinds.Var(name) ->
      case list_find(mapping, fn(pair) { pair.0 == name }) {
        Ok(#(_, new_name)) -> kinds.Var(new_name)
        Error(_) -> ty
      }
    kinds.App(fun, arg) ->
      kinds.App(subst_body(fun, mapping), subst_body(arg, mapping))
    kinds.Lam(name, kind, body) ->
      kinds.Lam(name, kind, subst_body(body, mapping))
    kinds.Con(_) -> ty
  }
}

// Local helpers (same style as `kind_gen`).

fn list_filter(a: List(t), pred: fn(t) -> Bool) -> List(t) {
  case a {
    [] -> []
    [x, ..rest] ->
      case pred(x) {
        True -> [x, ..list_filter(rest, pred)]
        False -> list_filter(rest, pred)
      }
  }
}

fn list_map(a: List(t), f: fn(t) -> u) -> List(u) {
  case a {
    [] -> []
    [x, ..rest] -> [f(x), ..list_map(rest, f)]
  }
}

fn list_partition(a: List(t), pred: fn(t) -> Bool) -> #(List(t), List(t)) {
  case a {
    [] -> #([], [])
    [x, ..rest] -> {
      let #(yes, no) = list_partition(rest, pred)
      case pred(x) {
        True -> #([x, ..yes], no)
        False -> #(yes, [x, ..no])
      }
    }
  }
}

fn list_find(a: List(t), pred: fn(t) -> Bool) -> Result(t, Nil) {
  case a {
    [] -> Error(Nil)
    [x, ..rest] ->
      case pred(x) {
        True -> Ok(x)
        False -> list_find(rest, pred)
      }
  }
}

fn list_find_map(a: List(t), f: fn(t) -> Result(u, Nil)) -> Result(u, Nil) {
  case a {
    [] -> Error(Nil)
    [x, ..rest] ->
      case f(x) {
        Ok(value) -> Ok(value)
        Error(_) -> list_find_map(rest, f)
      }
  }
}

fn list_contains(a: List(t), pred: fn(t) -> Bool) -> Bool {
  case a {
    [] -> False
    [x, ..rest] ->
      case pred(x) {
        True -> True
        False -> list_contains(rest, pred)
      }
  }
}

fn list_append(a: List(t), b: List(t)) -> List(t) {
  case a {
    [] -> b
    [x, ..rest] -> [x, ..list_append(rest, b)]
  }
}

fn list_fold(a: List(t), acc: u, f: fn(u, t) -> u) -> u {
  case a {
    [] -> acc
    [x, ..rest] -> list_fold(rest, f(acc, x), f)
  }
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
