import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import seq/ast

/// Elaboration: surface AST -> core.
///
/// The core is the sequent-calculus-flavoured intermediate form: every
/// construct has been desugared exactly once, so lowering never has to
/// know about syntax-level conveniences. Desugarings:
///
/// * `with cap: T = handler do body` becomes an ordinary `let` — a
///   capability is a codata value passed lexically, never a runtime
///   effect, so it cannot escape its scope.
/// * Zero-argument codata methods become one-argument functions with a
///   dummy `Unit` parameter, which is what makes codata call-by-name:
///   the method body runs only when projected and applied. The
///   convention is reconciled at call sites: an application of a
///   zero-argument method on a value of a known codata type gets the
///   dummy `Unit` argument appended, so definitions and calls agree
///   on arity.
/// * Everything else (records, tags, cases) passes through unchanged;
///   data and codata are dual and are lowered by the same shape of
///   code, differing only in which side is strict.
///
/// `zero_arg` maps a codata name to its zero-argument method names
/// (from `check.check_program`). `env` tracks the types of lexically
/// bound names so a `Select` can be recognised as a codata projection.
pub type Env =
  Dict(String, ast.Ty)

pub fn elaborate(
  expr: ast.Expr,
  zero_arg: Dict(String, List(String)),
) -> ast.Expr {
  elaborate_in(expr, zero_arg, dict.new())
}

fn elaborate_in(
  expr: ast.Expr,
  zero_arg: Dict(String, List(String)),
  env: Env,
) -> ast.Expr {
  case expr {
    ast.WithCap(name:, ty:, handler:, body:, span:) ->
      ast.Let(
        name:,
        linear: False,
        ty:,
        value: elaborate_in(handler, zero_arg, env),
        body: elaborate_in(body, zero_arg, dict.insert(env, name, ty)),
        span:,
      )
    ast.Fn(name:, tparams:, params:, ret:, body:, span:) ->
      ast.Fn(
        name:,
        tparams:,
        params:,
        ret:,
        body: elaborate_in(body, zero_arg, bind_params(env, params)),
        span:,
      )
    ast.Apply(func:, args:, span:) -> dummy_arg(func, args, span, zero_arg, env)
    ast.Let(name:, linear:, ty:, value:, body:, span:) ->
      ast.Let(
        name:,
        linear:,
        ty:,
        value: elaborate_in(value, zero_arg, env),
        body: elaborate_in(body, zero_arg, dict.insert(env, name, ty)),
        span:,
      )
    ast.If(cond:, then:, else_:, span:) ->
      ast.If(
        cond: elaborate_in(cond, zero_arg, env),
        then: elaborate_in(then, zero_arg, env),
        else_: elaborate_in(else_, zero_arg, env),
        span:,
      )
    ast.Case(scrut:, arms:, span:) ->
      ast.Case(
        scrut: elaborate_in(scrut, zero_arg, env),
        arms: list.map(arms, fn(arm) {
          ast.Arm(
            label: arm.label,
            binder: arm.binder,
            body: elaborate_in(arm.body, zero_arg, env),
          )
        }),
        span:,
      )
    ast.RecordLit(fields:, span:) ->
      ast.RecordLit(
        fields: list.map(fields, fn(field) {
          #(field.0, elaborate_in(field.1, zero_arg, env))
        }),
        span:,
      )
    ast.Select(expr:, field:, span:) ->
      ast.Select(expr: elaborate_in(expr, zero_arg, env), field:, span:)
    ast.CodataLit(name:, methods:, span:) ->
      ast.CodataLit(
        name:,
        methods: list.map(methods, fn(method) {
          // Elaborate the method body first, in the enclosing env:
          // a nested zero-argument projection (state.todos()) needs
          // its dummy argument just like one in a top-level fn.
          #(method.0, wrap_zero_arg(elaborate_in(method.1, zero_arg, env)))
        }),
        span:,
      )
    ast.Bin(op:, left:, right:, span:) ->
      ast.Bin(
        op:,
        left: elaborate_in(left, zero_arg, env),
        right: elaborate_in(right, zero_arg, env),
        span:,
      )
    ast.CtorLit(label:, arg:, span:) ->
      ast.CtorLit(
        label:,
        arg: option_map(elaborate_in, arg, zero_arg, env),
        span:,
      )
    // A primitive instance produced by the checker: it lowers to
    // a record of IR functions, so there is nothing to desugar.
    ast.BuiltinDict(..) -> expr
    _ -> expr
  }
}

/// Append the dummy `Unit` argument when `func` is a zero-argument
/// codata method selected from a value whose codata type is known.
/// Returns the (possibly augmented) application.
fn dummy_arg(
  func: ast.Expr,
  args: List(ast.Expr),
  span: ast.Span,
  zero_arg: Dict(String, List(String)),
  env: Env,
) -> ast.Expr {
  case func, args {
    ast.Select(expr:, field:, ..), [] ->
      case codata_name_of(expr, env, zero_arg) {
        Some(cod) ->
          case dict.get(zero_arg, cod) {
            Ok(methods) ->
              case list.contains(methods, field) {
                True ->
                  ast.Apply(
                    func: elaborate_in(func, zero_arg, env),
                    args: [ast.UnitLit(span)],
                    span:,
                  )
                False ->
                  ast.Apply(
                    func: elaborate_in(func, zero_arg, env),
                    args: [],
                    span:,
                  )
              }
            Error(_) ->
              ast.Apply(
                func: elaborate_in(func, zero_arg, env),
                args: [],
                span:,
              )
          }
        None ->
          ast.Apply(func: elaborate_in(func, zero_arg, env), args: [], span:)
      }
    _, _ ->
      ast.Apply(
        func: elaborate_in(func, zero_arg, env),
        args: elaborate_list(args, zero_arg, env),
        span:,
      )
  }
}

fn codata_name_of(
  expr: ast.Expr,
  env: Env,
  zero_arg: Dict(String, List(String)),
) -> Option(String) {
  case expr {
    ast.Var("__seq_host", _) -> Some("__seq_host")
    ast.Var(name, _) ->
      case dict.get(env, name) {
        Ok(ast.TCodata(cod)) -> Some(cod)
        // Type annotations naming a codata type parse as TVar;
        // the zero_arg table only contains declared codata names.
        Ok(ast.TVar(cod)) ->
          case dict.get(zero_arg, cod) {
            Ok(_) -> Some(cod)
            Error(_) -> None
          }
        _ -> None
      }
    ast.CodataLit(name:, ..) -> Some(name)
    _ -> None
  }
}

fn bind_params(env: Env, params: List(#(String, ast.Ty))) -> Env {
  list.fold(params, env, fn(acc, param) { dict.insert(acc, param.0, param.1) })
}

fn elaborate_list(
  exprs: List(ast.Expr),
  zero_arg: Dict(String, List(String)),
  env: Env,
) -> List(ast.Expr) {
  list.map(exprs, fn(e) { elaborate_in(e, zero_arg, env) })
}

fn option_map(
  f: fn(ast.Expr, Dict(String, List(String)), Env) -> ast.Expr,
  opt: Option(ast.Expr),
  zero_arg: Dict(String, List(String)),
  env: Env,
) -> Option(ast.Expr) {
  case opt {
    Some(v) -> Some(f(v, zero_arg, env))
    None -> None
  }
}

fn wrap_zero_arg(method: ast.Expr) -> ast.Expr {
  // `fn(): T { body }` becomes `fn(_dummy: Unit): T { body }` so the
  // method stays lazy: nothing runs until the codata value is
  // projected and applied. The body must already be elaborated by
  // the caller (elaborate_in), in the enclosing env.
  case method {
    ast.Fn(name:, tparams:, params:, ret:, body:, span:) if params == [] ->
      ast.Fn(
        name:,
        tparams:,
        params: [#("__dummy", ast.TUnit)],
        ret:,
        body:,
        span:,
      )
    _ -> method
  }
}
