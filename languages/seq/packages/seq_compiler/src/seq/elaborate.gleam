import gleam/dict.{type Dict}
import gleam/int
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
/// * Zero-argument codata methods are written with a dummy
///   parameter — `(_) -> { body }` — which is what makes codata
///   call-by-name: the method body runs only when projected and
///   applied. The convention is reconciled at call sites: an
///   application of a zero-argument method on a value of a known
///   codata type gets the dummy `Unit` argument appended, so
///   definitions and calls agree on arity.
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

/// Desugar one arm's pattern into flat arms plus nested
/// `Case`s. A constructor pattern with a nested constructor
/// subpattern becomes a flat arm binding a fresh variable and a
/// nested `Case` on it; variable and wildcard subpatterns bind
/// or discard that variable directly. Fresh names derive from the
/// enclosing case's span and arm index, so they are stable
/// across runs and never collide with user names.
fn desugar_pattern(
  pattern: ast.Pattern,
  body: ast.Expr,
  span: ast.Span,
  index: Int,
) -> ast.Arm {
  let fresh =
    "__seq_pat_" <> int.to_string(span.start) <> "_" <> int.to_string(index)
  case pattern {
    ast.PCtor(label:, sub:, span:) -> {
      let inner = case sub {
        None -> body
        Some(ast.PVar(name:, ..)) ->
          ast.Let(
            name:,
            linear: False,
            ty: None,
            value: ast.Var(name: fresh, span:),
            body:,
            span:,
            infix: None,
          )
        Some(ast.PWild(..)) -> body
        Some(inner_pat) ->
          ast.Case(
            scrut: ast.Var(name: fresh, span:),
            arms: [desugar_pattern(inner_pat, body, span, index)],
            else_: None,
            span:,
          )
      }
      ast.Arm(
        pattern: ast.PCtor(
          label:,
          sub: Some(ast.PVar(name: fresh, span:)),
          span:,
        ),
        body: inner,
      )
    }
    ast.PVar(name: _, span:) ->
      // A top-level variable pattern is a catch-all; elaborate
      // it as a wildcard arm binding the scrutinee through a
      // fresh variable.
      ast.Arm(
        pattern: ast.PCtor(label: "__catch_all", sub: None, span:),
        body: body,
      )
    ast.PWild(span:) ->
      ast.Arm(pattern: ast.PCtor(label: "__catch_all", sub: None, span:), body:)
  }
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
        ty: Some(ty),
        value: elaborate_in(handler, zero_arg, env),
        body: elaborate_in(body, zero_arg, dict.insert(env, name, ty)),
        span:,
        infix: None,
      )
    ast.Fn(name:, tparams:, params:, ret:, body:, span:) -> {
      // The dummy parameter of a zero-argument method is written `_`
      // and bound internally as `__dummy`, so call sites and the
      // fixpoint encoding see one consistent name.
      let renamed =
        list.map(params, fn(param) {
          case param {
            #("_", ty) -> #("__dummy", ty)
            other -> other
          }
        })
      ast.Fn(
        name:,
        tparams:,
        params: renamed,
        ret:,
        body: elaborate_in(body, zero_arg, bind_params(env, renamed)),
        span:,
      )
    }
    ast.Apply(func:, args:, span:) -> dummy_arg(func, args, span, zero_arg, env)
    ast.Let(name:, linear:, ty:, value:, body:, span:, infix:) ->
      ast.Let(
        name:,
        linear:,
        ty:,
        value: elaborate_in(value, zero_arg, env),
        body: elaborate_in(
          body,
          zero_arg,
          dict.insert(env, name, option.unwrap(ty, ast.TVar("__infer"))),
        ),
        span:,
        infix:,
      )
    ast.If(cond:, then:, else_:, span:) ->
      ast.If(
        cond: elaborate_in(cond, zero_arg, env),
        then: elaborate_in(then, zero_arg, env),
        else_: elaborate_in(else_, zero_arg, env),
        span:,
      )
    ast.Case(scrut:, arms:, else_:, span:) ->
      ast.Case(
        scrut: elaborate_in(scrut, zero_arg, env),
        arms: list.index_map(arms, fn(arm, index) {
          desugar_pattern(
            arm.pattern,
            elaborate_in(arm.body, zero_arg, env),
            span,
            index,
          )
        }),
        else_: option_map(elaborate_in, else_, zero_arg, env),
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
          // Elaborate the method body in the enclosing env: a nested
          // zero-argument projection (state.todos()) needs its dummy
          // argument just like one in a top-level fn.
          #(method.0, elaborate_in(method.1, zero_arg, env))
        }),
        span:,
      )
    ast.RecordUpdate(fields:, base:, span:) ->
      ast.RecordUpdate(
        fields: list.map(fields, fn(field) {
          #(field.0, elaborate_in(field.1, zero_arg, env))
        }),
        base: elaborate_in(base, zero_arg, env),
        span:,
      )
    ast.ListLit(elements:, span:) ->
      ast.ListLit(
        elements: list.map(elements, fn(elem) {
          case elem {
            ast.Elem(expr:) -> ast.Elem(elaborate_in(expr, zero_arg, env))
            ast.Spread(expr:) -> ast.Spread(elaborate_in(expr, zero_arg, env))
          }
        }),
        span:,
      )
    ast.Builtin(name:, args:, span:) ->
      ast.Builtin(name:, args: elaborate_list(args, zero_arg, env), span:)
    ast.CtorLit(label:, arg:, span:) ->
      ast.CtorLit(
        label:,
        arg: option_map(elaborate_in, arg, zero_arg, env),
        span:,
      )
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
