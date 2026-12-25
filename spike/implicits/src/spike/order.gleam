//// M2: resolution order vs inference (paper §5.1). Two functions:
//// `sqrt` has exactly one candidate (float only), so it resolves
//// without knowing its argument's type; `double` has two
//// candidates (int, float) and resolves only when the argument
//// type is known. Left-to-right (outer call first) resolves
//// `sqrt(double x)` but not `double(sqrt x)`; the breadth-first
//// variant falls back to resolving arguments first when the
//// outer call is ambiguous, and accepts both.

import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

pub type Expr {
  Var(String)
  Call(String, List(Expr))
}

pub type OrderError {
  Ambiguous(String)
  UnknownFunction(String)
}

pub fn sqrt_double() -> Expr {
  Call("sqrt", [Call("double", [Var("x")])])
}

pub fn double_sqrt() -> Expr {
  Call("double", [Call("sqrt", [Var("x")])])
}

/// Left-to-right: resolve the outer call before its arguments.
pub fn resolve_left_to_right(expr: Expr) -> Result(String, OrderError) {
  go(expr, None)
}

fn go(expr: Expr, known: Option(String)) -> Result(String, OrderError) {
  case expr {
    Var(_) ->
      case known {
        Some(t) -> Ok(t)
        None -> Error(Ambiguous("variable x"))
      }
    Call(name, args) -> {
      case resolve_outer(name, known) {
        Ok(result_type) -> {
          // Outer resolved: propagate its type into the arguments.
          use _ <- result.try(
            list.try_map(args, fn(arg) { go(arg, Some(result_type)) }),
          )
          Ok(result_type)
        }
        Error(_) -> {
          // Outer ambiguous: left-to-right never looks inside first.
          Error(Ambiguous(name))
        }
      }
    }
  }
}

fn resolve_outer(
  name: String,
  known: Option(String),
) -> Result(String, OrderError) {
  case name, known {
    "sqrt", _ -> Ok("float")
    "double", Some(t) -> Ok(t)
    "double", None -> Error(Ambiguous("double"))
    _, _ -> Error(UnknownFunction(name))
  }
}

/// Breadth-first variant: when the outer call is ambiguous,
/// resolve the arguments first; a uniquely-resolvable inner call
/// (sqrt) then determines the outer call's type.
pub fn resolve_breadth_first(expr: Expr) -> Result(String, OrderError) {
  case expr {
    Var(_) -> Error(Ambiguous("variable x"))
    Call(name, args) -> {
      case resolve_outer(name, None) {
        Ok(result_type) -> {
          use _ <- result.try(
            list.try_map(args, fn(arg) { go_breadth(arg, Some(result_type)) }),
          )
          Ok(result_type)
        }
        Error(_) -> {
          // Resolve arguments first, then the outer call with the
          // type the inner call determined.
          case args {
            [arg, ..] -> {
              let inner_type = go_breadth(arg, None)
              use inner_type <- result.try(inner_type)
              resolve_outer(name, Some(inner_type))
            }
            [] -> Error(Ambiguous(name))
          }
        }
      }
    }
  }
}

fn go_breadth(expr: Expr, known: Option(String)) -> Result(String, OrderError) {
  case expr {
    Var(_) ->
      case known {
        Some(t) -> Ok(t)
        None -> Error(Ambiguous("variable x"))
      }
    Call(name, args) -> {
      case resolve_outer(name, known) {
        Ok(result_type) -> {
          use _ <- result.try(
            list.try_map(args, fn(arg) { go_breadth(arg, Some(result_type)) }),
          )
          Ok(result_type)
        }
        Error(_) -> {
          case args {
            [arg, ..] -> {
              let inner_type = go_breadth(arg, None)
              use inner_type <- result.try(inner_type)
              resolve_outer(name, Some(inner_type))
            }
            [] -> Error(Ambiguous(name))
          }
        }
      }
    }
  }
}
