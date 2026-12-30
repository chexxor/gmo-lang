import eyg/ir/tree as ir
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import multiformats/cid/v1
import seq/ast

/// Lowering: elaborated core -> EYG-IR.
///
/// This is the only module that knows the IR encoding, and the mapping
/// is deliberately the one from the design discussion:
///
/// * records      -> `ir.record` / `ir.get` (extend / select)
/// * data         -> `ir.tagged` / `ir.match` (tag / case)
/// * codata       -> a record of functions; zero-argument methods got
///   a dummy argument during elaboration, so they stay lazy.
/// * effects      -> capability objects: a handler is a codata value,
///   and "performing" it is an ordinary method call. Resuming as the
///   last step is a tail call of the continuation; never resuming is
///   ignoring it. Multi-shot resume needs delimited continuations and
///   is out of scope for v1 (see notes/seq-design.md).
/// * generics     -> erased; they were shorthands only.
pub fn lower(expr: ast.Expr) -> ir.Node(Nil) {
  case expr {
    ast.IntLit(value, _) -> ir.integer(value)
    ast.StrLit(value, _) -> ir.string(value)
    ast.BoolLit(value, _) ->
      case value {
        True -> ir.true()
        False -> ir.false()
      }
    ast.UnitLit(_) -> ir.unit()
    ast.ContentRef(cid:, ..) ->
      case v1.from_string(cid) {
        Ok(#(parsed, _rest)) -> ir.reference(parsed)
        Error(_) -> panic as { "invalid content identifier (CID): " <> cid }
      }
    ast.Var(name, _) -> ir.variable(name)
    ast.Fn(params:, body:, ..) ->
      ir.func(list.map(params, fn(p) { p.0 }), lower(body))
    ast.Apply(func:, args:, ..) -> ir.call(lower(func), list.map(args, lower))
    ast.Let(name:, value:, body:, ..) ->
      case mentions(name, value) {
        // EYG-IR `let` is strict and non-recursive: the interpreter
        // evaluates the value before binding the name, and closures
        // capture the scope as it was at creation. A self-reference
        // in the value therefore fails with "variable undefined".
        // Encode recursion with a fixpoint combinator built only
        // from `lambda`/`apply`: every occurrence of the name inside
        // the value becomes a call `self(())`, the value is wrapped
        // as `fun self => fun _ => value`, and the bound name is
        // `(fixpoint f) ()`. The dummy call forces the fixpoint at
        // use time, so it works for functions and for plain values
        // alike (a record literal whose methods mention itself).
        True -> {
          let self = "__seq_rec_self"
          let fixed =
            ir.call(fixpoint(), [
              ir.lambda(
                self,
                ir.lambda(
                  "__seq_rec_dummy",
                  lower(subst_self(name, self, value)),
                ),
              ),
            ])
          ir.let_(name, ir.call(fixed, [ir.unit()]), lower(body))
        }
        False -> ir.let_(name, lower(value), lower(body))
      }
    ast.If(cond:, then:, else_:, ..) ->
      // Match handlers are called with the payload, so they must be
      // functions; the payload (unit) is discarded.
      ir.match(lower(cond), [
        #("True", ir.lambda("__seq_if_payload", lower(then))),
        #("False", ir.lambda("__seq_if_payload", lower(else_))),
      ])
    ast.RecordLit(fields:, ..) ->
      ir.record(list.map(fields, fn(f) { #(f.0, lower(f.1)) }))
    ast.RecordUpdate(fields:, base:, ..) ->
      list.fold(fields, lower(base), fn(acc, field) {
        apply2(ir.overwrite(field.0), lower(field.1), acc)
      })
    ast.ListLit(elements:, ..) -> lower_list(elements)
    ast.Select(expr:, field:, ..) -> ir.get(lower(expr), field)
    ast.CodataLit(methods:, ..) ->
      ir.record(list.map(methods, fn(m) { #(m.0, lower(m.1)) }))
    ast.CtorLit(label:, arg:, ..) ->
      ir.tagged(short_label(label), case arg {
        Some(a) -> lower(a)
        None -> ir.unit()
      })
    ast.Case(scrut:, arms:, else_:, ..) ->
      lower_match(lower(scrut), arms, else_)
    ast.Builtin(name:, args:, ..) ->
      ir.call(ir.builtin(name), list.map(args, lower))
    // Elaborated away before lowering; unreachable on a checked core.
    ast.WithCap(..) -> panic as "WithCap reached lowering: elaborate first"
  }
}

/// Apply a two-argument IR head (extend/overwrite/cons) to two
/// already-lowered arguments.
fn apply2(
  head: ir.Node(Nil),
  first: ir.Node(Nil),
  second: ir.Node(Nil),
) -> ir.Node(Nil) {
  ir.call(ir.call(head, [first]), [second])
}

/// Lower a list literal to a `cons` chain over the tail. The parser
/// guarantees at most one spread, as the last element.
fn lower_list(elements: List(ast.ListElem)) -> ir.Node(Nil) {
  list.fold_right(elements, ir.tail(), fn(acc, elem) {
    case elem {
      ast.Elem(expr:) -> apply2(ir.cons(), lower(expr), acc)
      ast.Spread(expr:) -> lower(expr)
    }
  })
}

/// Lower a match, with an optional else arm. Without an else the
/// chain ends in `nocases` (unreachable on a checked core, which
/// enforces exhaustiveness); with one, the chain ends in a lambda
/// returning the else body, so any unmatched tag falls through to
/// it. This mirrors `ir.match` but with a user default branch.
fn lower_match(
  scrut: ir.Node(Nil),
  arms: List(ast.Arm),
  else_: Option(ast.Expr),
) -> ir.Node(Nil) {
  let default = case else_ {
    Some(e) -> ir.lambda("__seq_else_payload", lower(e))
    None -> ir.nocases()
  }
  let chain =
    list.fold_right(arms, default, fn(acc, arm) {
      // By this stage patterns are desugared: every arm is a
      // flat constructor pattern whose subpattern binds at most
      // one variable (or is a wildcard).
      ir.call(ir.case_(pattern_label(arm.pattern)), [
        ir.func([pattern_binder(arm.pattern)], lower(arm.body)),
        acc,
      ])
    })
  ir.call(chain, [scrut])
}

/// The Z combinator, `λf. (λx. f (λv. x x v)) (λx. f (λv. x x v))`,
/// from IR primitives only. This is the strict-evaluation fixpoint:
/// the interpreter demands arguments before applying, so the classic
/// Y combinator diverges on `x x`; deferring the self-application
/// inside the `λv` thunk makes it terminate. Applied to
/// `fun self => value`, it yields a value whose recursive
/// occurrences go through the `self` parameter, bound at
/// application time instead of at construction.
fn fixpoint() -> ir.Node(Nil) {
  let step = fn() {
    ir.lambda(
      "__seq_rec_x",
      ir.call(ir.variable("__seq_rec_f"), [
        ir.lambda(
          "__seq_rec_v",
          ir.call(
            ir.call(ir.variable("__seq_rec_x"), [ir.variable("__seq_rec_x")]),
            [ir.variable("__seq_rec_v")],
          ),
        ),
      ]),
    )
  }
  ir.lambda("__seq_rec_f", ir.call(step(), [step()]))
}

/// The constructor label of a (desugared, flat) arm pattern.
fn pattern_label(pattern: ast.Pattern) -> String {
  case pattern {
    ast.PCtor(label:, ..) -> label
    ast.PVar(name:, ..) -> name
    ast.PWild(..) -> "_"
  }
}

/// The variable a flat arm pattern binds, or the payload
/// placeholder when it binds none.
fn pattern_binder(pattern: ast.Pattern) -> String {
  case pattern {
    ast.PCtor(sub:, ..) ->
      case sub {
        Some(ast.PVar(name:, ..)) -> name
        _ -> "__payload"
      }
    ast.PVar(name:, ..) -> name
    _ -> "__payload"
  }
}

/// Does `pattern` bind `name`?
fn pattern_binds(pattern: ast.Pattern, name: String) -> Bool {
  case pattern {
    ast.PVar(name: bound, ..) -> bound == name
    ast.PWild(..) -> False
    ast.PCtor(sub:, ..) ->
      case sub {
        Some(sub) -> pattern_binds(sub, name)
        None -> False
      }
  }
}

/// Does `expr` mention `name` free (not shadowed by an inner binder)?
fn mentions(name: String, expr: ast.Expr) -> Bool {
  case expr {
    ast.Var(n, _) -> n == name
    ast.Fn(name: fn_name, params:, body:, ..) ->
      case list.contains(list.map(params, fn(p) { p.0 }), name) {
        True -> False
        False ->
          case fn_name {
            Some(n) -> n != name && mentions(name, body)
            None -> mentions(name, body)
          }
      }
    ast.Apply(func:, args:, ..) ->
      mentions(name, func) || list.any(args, fn(a) { mentions(name, a) })
    ast.Let(name: inner, value:, body:, ..) ->
      case inner == name {
        // The value is evaluated before the inner binding shadows.
        True -> mentions(name, value)
        False -> mentions(name, value) || mentions(name, body)
      }
    ast.If(cond:, then:, else_:, ..) ->
      mentions(name, cond) || mentions(name, then) || mentions(name, else_)
    ast.Case(scrut:, arms:, else_:, ..) ->
      mentions(name, scrut)
      || list.any(arms, fn(arm) {
        !pattern_binds(arm.pattern, name) && mentions(name, arm.body)
      })
      || case else_ {
        Some(e) -> mentions(name, e)
        None -> False
      }
    ast.RecordUpdate(fields:, base:, ..) ->
      list.any(fields, fn(f) { mentions(name, f.1) }) || mentions(name, base)
    ast.ListLit(elements:, ..) ->
      list.any(elements, fn(elem) {
        case elem {
          ast.Elem(expr:) | ast.Spread(expr:) -> mentions(name, expr)
        }
      })
    ast.Builtin(_, args:, ..) -> list.any(args, fn(a) { mentions(name, a) })
    ast.RecordLit(fields:, ..) ->
      list.any(fields, fn(f) { mentions(name, f.1) })
    ast.Select(expr:, ..) -> mentions(name, expr)
    ast.CodataLit(methods:, ..) ->
      list.any(methods, fn(m) { mentions(name, m.1) })
    ast.CtorLit(arg:, ..) ->
      case arg {
        Some(a) -> mentions(name, a)
        None -> False
      }
    ast.WithCap(name: inner, handler:, body:, ..) ->
      case inner == name {
        True -> mentions(name, handler)
        False -> mentions(name, handler) || mentions(name, body)
      }
    _ -> False
  }
}

/// Replace free occurrences of `from` with a call `to(())`, leaving
/// occurrences shadowed by an inner binder untouched. The call is
/// what forces the fixpoint thunk at use time.
fn subst_self(from: String, to: String, expr: ast.Expr) -> ast.Expr {
  case expr {
    ast.Var(n, span) ->
      case n == from {
        True -> ast.Apply(ast.Var(to, span), [ast.UnitLit(span)], span)
        False -> expr
      }
    ast.Fn(name: fn_name, params:, body:, ..) ->
      case list.contains(list.map(params, fn(p) { p.0 }), from) {
        True -> expr
        False ->
          case fn_name {
            Some(n) ->
              case n == from {
                True -> expr
                False -> ast.Fn(..expr, body: subst_self(from, to, body))
              }
            None -> ast.Fn(..expr, body: subst_self(from, to, body))
          }
      }
    ast.Apply(func:, args:, span:) ->
      ast.Apply(
        subst_self(from, to, func),
        list.map(args, fn(a) { subst_self(from, to, a) }),
        span,
      )
    ast.Let(name: inner, value:, body:, ..) ->
      case inner == from {
        True -> ast.Let(..expr, value: subst_self(from, to, value))
        False ->
          ast.Let(
            ..expr,
            value: subst_self(from, to, value),
            body: subst_self(from, to, body),
          )
      }
    ast.If(cond:, then:, else_:, span:) ->
      ast.If(
        subst_self(from, to, cond),
        subst_self(from, to, then),
        subst_self(from, to, else_),
        span,
      )
    ast.Case(scrut:, arms:, else_:, span:) ->
      ast.Case(
        subst_self(from, to, scrut),
        list.map(arms, fn(arm) {
          case pattern_binds(arm.pattern, from) {
            True -> arm
            False -> ast.Arm(..arm, body: subst_self(from, to, arm.body))
          }
        }),
        option.map(else_, fn(e) { subst_self(from, to, e) }),
        span,
      )
    ast.RecordUpdate(fields:, base:, span:) ->
      ast.RecordUpdate(
        list.map(fields, fn(f) { #(f.0, subst_self(from, to, f.1)) }),
        subst_self(from, to, base),
        span,
      )
    ast.ListLit(elements:, span:) ->
      ast.ListLit(
        list.map(elements, fn(elem) {
          case elem {
            ast.Elem(expr:) -> ast.Elem(subst_self(from, to, expr))
            ast.Spread(expr:) -> ast.Spread(subst_self(from, to, expr))
          }
        }),
        span,
      )
    ast.Builtin(name:, args:, span:) ->
      ast.Builtin(
        name:,
        args: list.map(args, fn(a) { subst_self(from, to, a) }),
        span:,
      )
    ast.RecordLit(fields:, span:) ->
      ast.RecordLit(
        list.map(fields, fn(f) { #(f.0, subst_self(from, to, f.1)) }),
        span,
      )
    ast.Select(expr:, field:, span:) ->
      ast.Select(subst_self(from, to, expr), field, span)
    ast.CodataLit(name:, methods:, span:) ->
      ast.CodataLit(
        name,
        list.map(methods, fn(m) { #(m.0, subst_self(from, to, m.1)) }),
        span,
      )
    ast.CtorLit(label:, arg:, span:) ->
      ast.CtorLit(
        label,
        case arg {
          Some(a) -> Some(subst_self(from, to, a))
          None -> None
        },
        span,
      )
    ast.WithCap(name: inner, handler:, body:, ..) ->
      case inner == from {
        True -> ast.WithCap(..expr, handler: subst_self(from, to, handler))
        False ->
          ast.WithCap(
            ..expr,
            handler: subst_self(from, to, handler),
            body: subst_self(from, to, body),
          )
      }
    _ -> expr
  }
}

/// Qualified `Decl.Ctor` literals lower to the short tag: case arms
/// (and the IR match they become) key on the bare constructor label.
fn short_label(label: String) -> String {
  case string.split_once(label, ".") {
    Ok(#(_, short)) -> short
    Error(Nil) -> label
  }
}
