import flux/ast
import flux/diagnostics.{type CompileError}
import flux/infer
import flux/terminate
import gleam/list
import gleam/option.{None, Some}
import gleam/set.{type Set}

/// The check stage: name resolution and effect-row sanity, before any
/// lowering. Deliberately small for v1 - the type checker proper
/// (HM inference over flux types) grows here in later tasks; what
/// must hold at this stage is that every name resolves and every
/// effect performed is declared by an `eff`.
pub fn check(program: ast.Program) -> Result(ast.Program, CompileError) {
  let ast.Program(decls, main) = program
  chain([
    check_constraints(decls),
    check_main(decls, main),
    case infer.infer_program(program) {
      Ok(_) -> Ok(Nil)
      Error(e) -> Error(e)
    },
    case terminate.check(program) {
      Ok(_) -> Ok(Nil)
      Error(e) -> Error(e)
    },
  ])
  |> result_then(program)
}

fn result_then(
  result: Result(Nil, CompileError),
  program: ast.Program,
) -> Result(ast.Program, CompileError) {
  case result {
    Ok(_) -> Ok(program)
    Error(e) -> Error(e)
  }
}

/// Constraint rules: facts are literal-only, every head variable
/// appears in the body (range-restriction, which is what makes the
/// generated fixpoint terminate), and guards only mention bound
/// variables.
fn check_constraints(decls: List(ast.Decl)) -> Result(Nil, CompileError) {
  chain(
    list.filter_map(decls, fn(d) {
      case d {
        ast.ConstraintDecl(c) -> Ok(c)
        _ -> Error(Nil)
      }
    })
    |> list.map(fn(c) { check_constraint(c) }),
  )
}

fn check_constraint(c: ast.Constraint) -> Result(Nil, CompileError) {
  chain([
    check_facts(c.facts),
    check_rules(c.rules),
  ])
}

fn check_facts(facts: List(ast.DAtom)) -> Result(Nil, CompileError) {
  chain(
    list.map(facts, fn(atom) {
      case
        list.any(atom.args, fn(t) {
          case t {
            ast.DVar(_) -> True
            ast.DLit(_) -> False
          }
        })
      {
        True ->
          Error(diagnostics.CheckError(
            "constraint fact must be ground: " <> atom.pred,
          ))
        False -> Ok(Nil)
      }
    }),
  )
}

fn check_rules(rules: List(ast.DRule)) -> Result(Nil, CompileError) {
  chain(
    list.map(rules, fn(rule) {
      let body_vars =
        list.flatten(list.map(rule.body, fn(atom) { atom_vars(atom) }))
        |> list.unique
      case
        list.any(head_vars(rule.head), fn(v) { !list.contains(body_vars, v) })
      {
        True ->
          Error(diagnostics.CheckError(
            "range-restriction violated: head variable not bound by body in rule for "
            <> rule.head.pred,
          ))
        False ->
          case rule.guard {
            Some(guard) ->
              case list.contains(body_vars, guard.var) {
                False ->
                  Error(diagnostics.CheckError(
                    "guard variable not bound by body: " <> guard.var,
                  ))
                True -> Ok(Nil)
              }
            None -> Ok(Nil)
          }
      }
    }),
  )
}

fn head_vars(atom: ast.DAtom) -> List(String) {
  atom_vars(atom)
}

fn atom_vars(atom: ast.DAtom) -> List(String) {
  list.filter_map(atom.args, fn(t) {
    case t {
      ast.DVar(name) -> Ok(name)
      ast.DLit(_) -> Error(Nil)
    }
  })
}

fn check_main(
  decls: List(ast.Decl),
  main: ast.Expr,
) -> Result(Nil, CompileError) {
  let effs =
    list.fold(decls, set.new(), fn(acc, decl) {
      case decl {
        ast.EffDecl(name, _) -> set.insert(acc, name)
        _ -> acc
      }
    })
  check_expr(decls, effs, set.new(), main)
}

fn chain(
  results: List(Result(Nil, CompileError)),
) -> Result(Nil, CompileError) {
  list.fold(results, Ok(Nil), fn(acc, r) {
    case acc, r {
      Ok(_), Ok(_) -> Ok(Nil)
      Ok(_), Error(e) -> Error(e)
      Error(e), _ -> Error(e)
    }
  })
}

fn check_expr(
  decls: List(ast.Decl),
  effs: Set(String),
  locals: Set(String),
  expr: ast.Expr,
) -> Result(Nil, CompileError) {
  case expr {
    ast.Var(name) ->
      case is_known(decls, name, locals) {
        True -> Ok(Nil)
        False -> Error(diagnostics.CheckError("unbound variable: " <> name))
      }
    ast.Apply(func, arg) ->
      chain([
        check_expr(decls, effs, locals, func),
        check_expr(decls, effs, locals, arg),
      ])
    ast.Lambda(param, body) ->
      check_expr(decls, effs, set.insert(locals, param), body)
    ast.Let(name, value, body) ->
      chain([
        check_expr(decls, effs, locals, value),
        check_expr(decls, effs, set.insert(locals, name), body),
      ])
    ast.If(cond, then_, else_) ->
      chain([
        check_expr(decls, effs, locals, cond),
        check_expr(decls, effs, locals, then_),
        check_expr(decls, effs, locals, else_),
      ])
    ast.Match(subject, cases) ->
      chain([
        check_expr(decls, effs, locals, subject),
        check_cases(decls, effs, locals, cases),
      ])
    ast.Record(fields) ->
      check_exprs(decls, effs, locals, list.map(fields, fn(f) { f.1 }))
    ast.RecordUpdate(base, fields) ->
      chain([
        check_expr(decls, effs, locals, base),
        check_exprs(decls, effs, locals, list.map(fields, fn(f) { f.1 })),
      ])
    ast.Select(record, _) -> check_expr(decls, effs, locals, record)
    ast.ListLit(items) -> check_exprs(decls, effs, locals, items)
    ast.Ctor(_, args) -> check_exprs(decls, effs, locals, args)
    ast.Perform(effect, _, args) ->
      case set.contains(effs, effect) {
        False ->
          Error(diagnostics.CheckError(
            "perform of undeclared effect: " <> effect,
          ))
        True -> check_exprs(decls, effs, locals, args)
      }
    ast.Handle(body, clauses) ->
      chain([
        check_expr(decls, effs, locals, body),
        check_clauses(decls, effs, locals, clauses),
      ])
    ast.Builtin(_, args) -> check_exprs(decls, effs, locals, args)
    ast.Int(_) | ast.Str(_) | ast.Bool(_) | ast.Unit -> Ok(Nil)
  }
}

fn check_cases(
  decls: List(ast.Decl),
  effs: Set(String),
  locals: Set(String),
  cases: List(#(ast.Pattern, ast.Expr)),
) -> Result(Nil, CompileError) {
  chain(
    list.map(cases, fn(c) {
      let bound = list.fold(pattern_vars(c.0), locals, set.insert)
      check_expr(decls, effs, bound, c.1)
    }),
  )
}

fn check_clauses(
  decls: List(ast.Decl),
  effs: Set(String),
  locals: Set(String),
  clauses: List(#(String, String, String, ast.Expr)),
) -> Result(Nil, CompileError) {
  chain(
    list.map(clauses, fn(c) {
      let bound = set.insert(locals, c.1) |> set.insert(c.2)
      check_expr(decls, effs, bound, c.3)
    }),
  )
}

fn check_exprs(
  decls: List(ast.Decl),
  effs: Set(String),
  locals: Set(String),
  exprs: List(ast.Expr),
) -> Result(Nil, CompileError) {
  chain(list.map(exprs, fn(e) { check_expr(decls, effs, locals, e) }))
}

fn pattern_vars(pattern: ast.Pattern) -> List(String) {
  case pattern {
    ast.PCtor(_, args) -> args
    ast.PVar(name) -> [name]
    ast.PList(items) -> list.flatten(list.map(items, pattern_vars))
    _ -> []
  }
}

fn is_known(decls: List(ast.Decl), name: String, locals: Set(String)) -> Bool {
  set.contains(locals, name)
  || list.any(decls, fn(decl) {
    case decl {
      ast.DefDecl(n, _, _, _, _) -> n == name
      ast.ConstraintDecl(c) -> c.name == name
      _ -> False
    }
  })
}
