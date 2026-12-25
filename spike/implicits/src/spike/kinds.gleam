//// F1: kind-system feasibility (paper §2). A minimal kinding
//// judgment `Γ ⊢ τ : κ` for `κ ::= * | κ → κ` over type
//// operators, with β-reduction via `Lam`/`App`. This is the
//// first-order fragment only: no inference of type variables,
//// no type equivalence beyond substitution. It answers whether
//// the judgment itself is tractable in Gleam before anyone
//// debates whether type binders belong in EYG source.

import gleam/list
import gleam/result

pub type Kind {
  Star
  Arrow(Kind, Kind)
}

pub type Ty {
  Var(String)
  Con(String)
  App(Ty, Ty)
  Lam(String, Kind, Ty)
}

pub fn kind_of(ty: Ty, env: List(#(String, Kind))) -> Result(Kind, String) {
  case ty {
    Var(name) ->
      case list.find(env, fn(pair) { pair.0 == name }) {
        Ok(#(_, kind)) -> Ok(kind)
        Error(_) -> Error("unbound type variable: " <> name)
      }
    Con(name) ->
      case name {
        "Integer" | "String" -> Ok(Star)
        "List" | "Option" -> Ok(Arrow(Star, Star))
        _ -> Error("unknown type constructor: " <> name)
      }
    App(fun, arg) -> {
      use fun_kind <- result.try(kind_of(fun, env))
      case fun_kind {
        Arrow(arg_kind, result_kind) -> {
          use arg_kind_actual <- result.try(kind_of(arg, env))
          case arg_kind_actual == arg_kind {
            True -> Ok(result_kind)
            False -> Error("type application: argument kind mismatch")
          }
        }
        Star -> Error("type application: constructor is not a type operator")
      }
    }
    Lam(name, kind, body) -> {
      use body_kind <- result.try(kind_of(body, [#(name, kind), ..env]))
      Ok(Arrow(kind, body_kind))
    }
  }
}

pub fn int() -> Ty {
  Con("Integer")
}

pub fn list_of(ty: Ty) -> Ty {
  App(Con("List"), ty)
}
