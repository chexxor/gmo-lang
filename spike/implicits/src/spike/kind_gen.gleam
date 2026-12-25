//// K2: kinding × level-indexed generalisation.
////
//// A kinded analogue of `eyg/analysis/type_/binding.gleam`:
//// `gen` turns an `Unbound(l)` into a generalised variable
//// exactly when `l > level` (deeper than the `let` being
//// closed), and `instantiate` replaces each generalised
//// variable with a fresh one. Here every type variable
//// additionally carries a *kind*, so the spike measures
//// whether kinds survive that round-trip:
////
//// - does `gen` preserve a variable's kind, and does it
////   distinguish generalised variables from captured ones
////   (created at or above the closing level)?
//// - does `instantiate` give fresh variables the same
////   kinds, so `kind_of` still accepts/rejects correctly?
////
//// Verdict-shaped finding, if the tests hold: with closed
//// kinds (`*` and `κ → κ` only, no kind variables) the
//// interaction is benign — kinds are data carried alongside
//// the level test, never consulted by it. The risk the
//// plans flagged only materialises with kind variables,
//// whose kinds can depend on variables that do not
//// generalise.

import gleam/int
import spike/kinds

pub type VarInfo {
  VarInfo(name: String, level: Int, kind: kinds.Kind)
}

pub type Scheme {
  Scheme(
    quantified: List(#(String, kinds.Kind)),
    free: List(#(String, kinds.Kind)),
    body: kinds.Ty,
  )
}

/// Generalise `body` at `level`, mirroring `binding.gen`:
/// variables created strictly deeper than `level`
/// (`var.level > level`) become quantified; the rest stay
/// free (captured by an enclosing scope). Kinds are
/// preserved either way.
pub fn generalise(body: kinds.Ty, vars: List(VarInfo), level: Int) -> Scheme {
  let quantified =
    vars
    |> list_filter(fn(v) { v.level > level })
    |> list_map(fn(v) { #(v.name, v.kind) })
  let free =
    vars
    |> list_filter(fn(v) { v.level <= level })
    |> list_map(fn(v) { #(v.name, v.kind) })
  Scheme(quantified:, free:, body:)
}

/// Instantiate a scheme at `level`, mirroring
/// `binding.instantiate`: each quantified variable becomes
/// a fresh variable with the same kind. Returns the
/// substituted body, the fresh-variable environment to
/// kind-check it against (free variables included), and
/// the next fresh counter.
pub fn instantiate(
  scheme: Scheme,
  _level: Int,
  fresh: Int,
) -> #(kinds.Ty, List(#(String, kinds.Kind)), Int) {
  let #(body, mapping, fresh) =
    generalise_fold(scheme.body, scheme.quantified, [], fresh)
  let env =
    mapping
    |> list_map(fn(pair) {
      let #(old, new_name) = pair
      let kind =
        list_find(scheme.quantified, fn(q) { q.0 == old })
        |> fn(result) {
          case result {
            Ok(#(_, k)) -> k
            Error(_) -> kinds.Star
          }
        }
      #(new_name, kind)
    })
  #(body, list_append(env, scheme.free), fresh)
}

fn generalise_fold(
  ty: kinds.Ty,
  quantified: List(#(String, kinds.Kind)),
  mapping: List(#(String, String)),
  fresh: Int,
) -> #(kinds.Ty, List(#(String, String)), Int) {
  case ty {
    kinds.Var(name) -> {
      case list_find(mapping, fn(pair) { pair.0 == name }) {
        Ok(#(_, new_name)) -> #(kinds.Var(new_name), mapping, fresh)
        Error(_) ->
          case list_contains(quantified, fn(q) { q.0 == name }) {
            True -> {
              let new_name = name <> "$" <> int_to_string(fresh)
              #(
                kinds.Var(new_name),
                list_append(mapping, [#(name, new_name)]),
                fresh + 1,
              )
            }
            False -> #(ty, mapping, fresh)
          }
      }
    }
    kinds.App(fun, arg) -> {
      let #(fun, mapping, fresh) =
        generalise_fold(fun, quantified, mapping, fresh)
      let #(arg, mapping, fresh) =
        generalise_fold(arg, quantified, mapping, fresh)
      #(kinds.App(fun, arg), mapping, fresh)
    }
    kinds.Lam(name, kind, body) -> {
      let #(body, mapping, fresh) =
        generalise_fold(body, quantified, mapping, fresh)
      #(kinds.Lam(name, kind, body), mapping, fresh)
    }
    kinds.Con(_) -> #(ty, mapping, fresh)
  }
}

// Small local helpers: the spike targets Gleam 1.x with
// gleam_stdlib, but keeping these explicit avoids depending
// on list functions whose signatures vary between versions.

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

fn int_to_string(n: Int) -> String {
  int.to_string(n)
}
