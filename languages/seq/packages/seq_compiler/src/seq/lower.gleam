import eyg/ir/tree as ir
import gleam/list
import gleam/option.{None, Some}
import gleam/string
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
    ast.Select(expr:, field:, ..) -> ir.get(lower(expr), field)
    ast.CodataLit(methods:, ..) ->
      ir.record(list.map(methods, fn(m) { #(m.0, lower(m.1)) }))
    ast.CtorLit(label:, arg:, ..) ->
      ir.tagged(short_label(label), case arg {
        Some(a) -> lower(a)
        None -> ir.unit()
      })
    ast.Case(scrut:, arms:, ..) ->
      ir.match(
        lower(scrut),
        list.map(arms, fn(arm) {
          #(
            arm.label,
            ir.func(
              [
                case arm.binder {
                  Some(b) -> b
                  None -> "__payload"
                },
              ],
              lower(arm.body),
            ),
          )
        }),
      )
    ast.Bin(op:, left:, right:, ..) -> {
      let l = lower(left)
      let r = lower(right)
      case op {
        ast.Add -> ir.add(l, r)
        ast.Sub -> ir.subtract(l, r)
        ast.Mul -> ir.multiply(l, r)
        // `int_compare` yields an ordering tag, not a Bool; fold it
        // into True/False so `if` and other Bool positions see the
        // tag set the If lowering matches on.
        ast.Lt ->
          ir.match(ir.call(ir.call(ir.builtin("int_compare"), [l]), [r]), [
            #("Lt", ir.lambda("__seq_lt_payload", ir.true())),
            #("Eq", ir.lambda("__seq_lt_payload", ir.false())),
            #("Gt", ir.lambda("__seq_lt_payload", ir.false())),
          ])
        ast.Eq -> ir.call(ir.call(ir.builtin("equal"), [l]), [r])
        // Unreachable on a checked core: the checker desugars `<>`
        // to a Semigroup dictionary call. This fallback keeps lower
        // total if it ever sees a raw Concat.
        ast.Concat -> ir.call(ir.builtin("string_append"), [l, r])
      }
    }
    ast.BuiltinDict(class:, type_args:, ..) -> builtin_dict(class, type_args)
    // Elaborated away before lowering; unreachable on a checked core.
    ast.WithCap(..) -> panic as "WithCap reached lowering: elaborate first"
  }
}

/// Lower a primitive class instance to a record of IR functions:
/// Int arithmetic via `ir.add`/`ir.subtract`/`ir.multiply`, Str
/// concatenation via the `string_append` builtin, and zero/one/empty
/// as nullary (dummy-argument) functions, matching the codata
/// call-by-name convention. No new IR nodes are involved.
fn builtin_dict(class: String, type_args: List(ast.Ty)) -> ir.Node(Nil) {
  let int_binop = fn(op: fn(ir.Node(Nil), ir.Node(Nil)) -> ir.Node(Nil)) {
    ir.func(["a", "b"], op(ir.variable("a"), ir.variable("b")))
  }
  let dummy = fn(value: ir.Node(Nil)) { ir.func(["__dummy"], value) }
  case class {
    "Semigroup" ->
      case type_args {
        [ast.TInt] -> ir.record([#("append", int_binop(ir.add))])
        [ast.TStr] ->
          ir.record([
            #(
              "append",
              ir.func(
                ["a", "b"],
                ir.call(ir.builtin("string_append"), [
                  ir.variable("a"),
                  ir.variable("b"),
                ]),
              ),
            ),
          ])
        other ->
          unsupported(
            "no builtin Semigroup instance for: " <> inspect_ty(other),
          )
      }
    "Monoid" ->
      case type_args {
        [ast.TStr] ->
          ir.record([
            #("empty", dummy(ir.string(""))),
            #(
              "append",
              ir.func(
                ["a", "b"],
                ir.call(ir.builtin("string_append"), [
                  ir.variable("a"),
                  ir.variable("b"),
                ]),
              ),
            ),
          ])
        other ->
          unsupported("no builtin Monoid instance for: " <> inspect_ty(other))
      }
    "Semiring" ->
      case type_args {
        [ast.TInt] ->
          ir.record([
            #("add", int_binop(ir.add)),
            #("mul", int_binop(ir.multiply)),
            #("zero", dummy(ir.integer(0))),
            #("one", dummy(ir.integer(1))),
          ])
        other ->
          unsupported("no builtin Semiring instance for: " <> inspect_ty(other))
      }
    "Ring" ->
      case type_args {
        [ast.TInt] ->
          ir.record([
            #("add", int_binop(ir.add)),
            #("mul", int_binop(ir.multiply)),
            #("zero", dummy(ir.integer(0))),
            #("one", dummy(ir.integer(1))),
            #("sub", int_binop(ir.subtract)),
          ])
        other ->
          unsupported("no builtin Ring instance for: " <> inspect_ty(other))
      }
    other -> unsupported("unknown builtin class: " <> other)
  }
}

/// Unreachable on a checked core: the checker only emits
/// `BuiltinDict` for the primitive instances above.
fn unsupported(message: String) -> ir.Node(Nil) {
  panic as message
}

fn inspect_ty(tys: List(ast.Ty)) -> String {
  list.map(tys, fn(ty) {
    case ty {
      ast.TInt -> "Int"
      ast.TStr -> "Str"
      ast.TBool -> "Bool"
      ast.TUnit -> "Unit"
      ast.TVar(name:) -> name
      ast.TFun(_, _) -> "Fun"
      ast.TRec(_) -> "Record"
      ast.TData(name:) -> name
      ast.TCodata(name:) -> name
      ast.TForeign(name:) -> name
    }
  })
  |> string.join(", ")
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
    ast.Case(scrut:, arms:, ..) ->
      mentions(name, scrut)
      || list.any(arms, fn(arm) {
        case arm.binder {
          Some(b) -> b != name && mentions(name, arm.body)
          None -> mentions(name, arm.body)
        }
      })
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
    ast.Bin(left:, right:, ..) -> mentions(name, left) || mentions(name, right)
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
    ast.Case(scrut:, arms:, span:) ->
      ast.Case(
        subst_self(from, to, scrut),
        list.map(arms, fn(arm) {
          case arm.binder {
            Some(b) ->
              case b == from {
                True -> arm
                False -> ast.Arm(..arm, body: subst_self(from, to, arm.body))
              }
            None -> ast.Arm(..arm, body: subst_self(from, to, arm.body))
          }
        }),
        span,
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
    ast.Bin(op:, left:, right:, span:) ->
      ast.Bin(op, subst_self(from, to, left), subst_self(from, to, right), span)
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
