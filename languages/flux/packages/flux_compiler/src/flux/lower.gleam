import eyg/ir/tree as ir
import flux/ast
import flux/datalog
import gleam/list
import gleam/string

/// Lowering from flux surface AST to EYG-IR. Every construct maps to
/// nodes that already exist in `spec/README.md`; nothing here invents
/// an IR node. The mapping, construct by construct:
///
/// * literals / variables / lambdas / application / let -> direct nodes
/// * `if` -> match on the tagged Bool (`ir.match`)
/// * records -> `ir.record` (extend over empty); select -> `ir.get`
/// * record update `{f: e, ..base}` -> extend each field over base
///   (overwrite semantics; `..` cannot *add* fields, so updates are
///   written out field by field - see notes/classes-as-records.md)
/// * data constructors -> `ir.tagged`; patterns -> `ir.case` chains
/// * effects -> `ir.perform` / `ir.handle` (resume-as-last-step only)
/// * builtins -> `ir.builtin`; lists -> `ir.list`
/// * instances -> dictionary records (class-as-records transform)
pub fn lower_program(program: ast.Program) -> ir.Node(Nil) {
  let ast.Program(decls, main) = program
  let #(constraints, rest) =
    list.fold(decls, #([], []), fn(acc, decl) {
      case decl {
        ast.ConstraintDecl(c) -> #([c, ..acc.0], acc.1)
        _ -> #(acc.0, [decl, ..acc.1])
      }
    })
  let top =
    list.fold(list.reverse(rest), main, fn(acc, decl) { decl_to_let(decl, acc) })
  list.fold(constraints, lower(top), fn(acc, c) {
    ir.let_(c.name, datalog.lower_constraint(c), acc)
  })
}

fn decl_to_let(decl: ast.Decl, body: ast.Expr) -> ast.Expr {
  case decl {
    ast.DefDecl(name, params, _ret, _eff, expr) -> {
      let definition =
        list.fold_right(params, expr, fn(acc, param) {
          ast.Lambda(param.0, acc)
        })
      ast.Let(name, definition, body)
    }
    ast.InstanceDecl(class, for_type, dict) ->
      ast.Let(instance_name(class, for_type), ast.Record(dict), body)
    ast.ConstraintDecl(_)
    | ast.DataDecl(..)
    | ast.EffDecl(..)
    | ast.ClassDecl(..) -> body
  }
}

/// Instance dictionary names follow the convention in
/// `languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam`:
/// `<class>_<head>`, so published dictionaries are findable by name.
fn instance_name(class: String, ty: ast.Ty) -> String {
  class <> "_" <> head_of(ty)
}

fn head_of(ty: ast.Ty) -> String {
  case ty {
    ast.TData(name, ..) -> string.lowercase(name)
    ast.TInt -> "int"
    ast.TStr -> "string"
    ast.TBool -> "bool"
    ast.TUnit -> "unit"
    ast.TVar(name) -> name
    // Refinements are erased before IR; the base type decides.
    ast.TRefined(base, ..) -> head_of(base)
    ast.TFun(..) -> "fun"
    ast.TRec(fields, ..) ->
      "record_" <> string.join(list.map(fields, fn(f) { f.0 }), "_")
  }
}

pub fn lower(expr: ast.Expr) -> ir.Node(Nil) {
  case expr {
    ast.Int(n) -> ir.integer(n)
    ast.Str(s) -> ir.string(s)
    ast.Bool(True) -> ir.true()
    ast.Bool(False) -> ir.false()
    ast.Unit -> ir.unit()
    ast.Var(name) -> ir.variable(name)
    ast.Lambda(param, body) -> ir.lambda(param, lower(body))
    ast.Apply(func, arg) -> ir.apply(lower(func), lower(arg))
    ast.Let(name, value, body) -> ir.let_(name, lower(value), lower(body))
    ast.If(cond, then_, else_) ->
      // Match branches are functions of the payload; if-branches
      // ignore it.
      ir.match(lower(cond), [
        #("True", ir.lambda("_ignored", lower(then_))),
        #("False", ir.lambda("_ignored", lower(else_))),
      ])
    ast.Match(subject, cases) ->
      ir.match(
        lower(subject),
        list.map(cases, fn(c) { #(pattern_label(c.0), lower_pattern(c.0, c.1)) }),
      )
    ast.Record(fields) ->
      ir.record(list.map(fields, fn(f) { #(f.0, lower(f.1)) }))
    ast.RecordUpdate(base, fields) ->
      list.fold(fields, lower(base), fn(acc, f) {
        ir.apply(ir.apply(ir.overwrite(f.0), lower(f.1)), acc)
      })
    ast.Select(record, field) -> ir.get(lower(record), field)
    ast.ListLit(items) -> ir.list(list.map(items, lower))
    ast.Ctor(name, []) -> ir.tagged(name, ir.unit())
    ast.Ctor(name, [arg]) -> ir.tagged(name, lower(arg))
    ast.Ctor(name, args) -> ir.tagged(name, ir.record(zip_index(args, 0)))
    ast.Perform(effect, op, args) -> {
      // `Perform` fires on the first applied argument only, so
      // multi-arg performs pack into a `{_0, _1, ...}` record and
      // zero-arg performs apply `unit` (an unapplied Perform never
      // fires).
      let node = ir.perform(effect <> "." <> op)
      case args {
        [] -> ir.apply(node, ir.unit())
        [single] -> ir.apply(node, lower(single))
        _ -> ir.apply(node, ir.record(zip_index(args, 0)))
      }
    }
    ast.Handle(body, clauses) -> {
      // `Handle(label)` applied to [handler] then the body: the
      // runtime calls the body as a function of `unit` and invokes
      // the handler as `handler(arg)(resume)`. One Delimit per
      // clause, nested innermost-first, each labelled with the
      // clause's full `Effect.op` name. The handler's `resume`
      // must be in tail position to be meaningful (the runtime's
      // resume is a delimited continuation; calling it and then
      // doing more work discards that work).
      let body_fn = ir.lambda("_unit", lower(body))
      list.fold(list.reverse(clauses), body_fn, fn(inner, clause) {
        let #(op, arg_name, resume_name, clause_body) = clause
        let handler =
          ir.lambda(arg_name, ir.lambda(resume_name, lower(clause_body)))
        ir.apply(ir.apply(ir.handle(op), handler), inner)
      })
    }
    ast.Builtin(name, args) ->
      list.fold(args, ir.builtin(name), fn(acc, a) { ir.apply(acc, lower(a)) })
  }
}

/// Bind constructor-pattern arguments left to right as nested
/// `let`s over the payload (single argument: the payload itself;
/// several: record fields `_0`, `_1`, ...).
fn fold_args(args: List(String), body: ast.Expr, index: Int) -> ir.Node(Nil) {
  case args {
    [] -> lower(body)
    [first, ..rest] -> {
      let value = case args {
        [_] -> ir.variable("_payload")
        _ -> ir.get(ir.variable("_payload"), "_" <> int_to_string(index))
      }
      ir.let_(first, value, fold_args(rest, body, index + 1))
    }
  }
}

/// Zip expressions with `_0`, `_1`, ... record labels.
fn zip_index(
  args: List(ast.Expr),
  index: Int,
) -> List(#(String, ir.Node(Nil))) {
  case args {
    [] -> []
    [first, ..rest] -> [
      #("_" <> int_to_string(index), lower(first)),
      ..zip_index(rest, index + 1)
    ]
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
    _ -> "n"
  }
}

// A match branch is called by the runtime with the tag's payload as
// its single argument (state.gleam: `v.Match(label), [branch,
// otherwise]` -> `call(branch, inner, ...)`). So every branch is a
// lambda over `"_payload"`; constructor patterns destructure it
// into named bindings first.
fn pattern_label(pattern: ast.Pattern) -> String {
  case pattern {
    ast.PCtor(name, ..) -> name
    ast.PInt(_) -> "Int"
    ast.PStr(_) -> "Str"
    ast.PBool(_) -> "Bool"
    ast.PUnit -> "Unit"
    ast.PList(_) -> "List"
    ast.PVar(_) | ast.PWildcard -> "_"
  }
}

fn lower_pattern(pattern: ast.Pattern, body: ast.Expr) -> ir.Node(Nil) {
  let destructured = case pattern {
    ast.PCtor(_, args) -> fold_args(args, body, 0)
    ast.PVar(name) -> ir.let_(name, ir.variable("_payload"), lower(body))
    _ -> lower(body)
  }
  ir.lambda("_payload", destructured)
}
