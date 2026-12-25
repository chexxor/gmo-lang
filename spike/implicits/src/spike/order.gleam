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

/// Attempt-counting variants, to document the cost of the
/// arguments-first fallback pinned in
/// `notes/implicits-phase1-plan.md` §1: an attempt is one
/// `resolve_outer` call. The fallback costs exactly one
/// extra argument traversal plus one outer retry per
/// ambiguous call — bounded, not a full breadth-first
/// search over candidate combinations.
pub fn resolve_left_to_right_counted(
  expr: Expr,
) -> #(Result(String, OrderError), Int) {
  go_ltr(expr, None, 0)
}

fn go_ltr(
  expr: Expr,
  known: Option(String),
  attempts: Int,
) -> #(Result(String, OrderError), Int) {
  case expr {
    Var(_) ->
      case known {
        Some(t) -> #(Ok(t), attempts)
        None -> #(Error(Ambiguous("variable x")), attempts)
      }
    Call(name, args) ->
      case resolve_outer(name, known) {
        Ok(result_type) -> {
          let #(results, attempts) =
            list_fold(args, #([], attempts), fn(acc, arg) {
              let #(results, attempts) = acc
              let #(result, attempts) = go_ltr(arg, Some(result_type), attempts)
              case result {
                Ok(_) -> #([result, ..results], attempts)
                Error(_) -> #([result, ..results], attempts)
              }
            })
          let _ = results
          #(Ok(result_type), attempts + 1)
        }
        Error(e) -> #(Error(e), attempts + 1)
      }
  }
}

pub fn resolve_breadth_first_counted(
  expr: Expr,
) -> #(Result(String, OrderError), Int) {
  go_bf(expr, None, 0)
}

fn go_bf(
  expr: Expr,
  known: Option(String),
  attempts: Int,
) -> #(Result(String, OrderError), Int) {
  case expr {
    Var(_) ->
      case known {
        Some(t) -> #(Ok(t), attempts)
        None -> #(Error(Ambiguous("variable x")), attempts)
      }
    Call(name, args) ->
      case resolve_outer(name, known) {
        Ok(result_type) -> {
          let attempts = attempts + 1
          let #(results, attempts) =
            list_fold(args, #([], attempts), fn(acc, arg) {
              let #(results, attempts) = acc
              let #(result, attempts) = go_bf(arg, Some(result_type), attempts)
              #([result, ..results], attempts)
            })
          let _ = results
          #(Ok(result_type), attempts)
        }
        Error(_) -> {
          // Arguments-first fallback: one extra traversal
          // of the direct arguments, then one retry.
          case args {
            [arg, ..] -> {
              let #(inner, attempts) = go_bf(arg, None, attempts + 1)
              case inner {
                Ok(inner_type) ->
                  case resolve_outer(name, Some(inner_type)) {
                    Ok(result_type) -> #(Ok(result_type), attempts + 1)
                    Error(e) -> #(Error(e), attempts + 1)
                  }
                Error(e) -> #(Error(e), attempts)
              }
            }
            [] -> #(Error(Ambiguous(name)), attempts + 1)
          }
        }
      }
  }
}

fn list_fold(a: List(t), acc: u, f: fn(u, t) -> u) -> u {
  case a {
    [] -> acc
    [x, ..rest] -> list_fold(rest, f(acc, x), f)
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
