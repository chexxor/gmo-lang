//// Structural-recursion termination check for defs.
////
//// A recursive call is accepted only when every argument is a
//// strict subterm of a corresponding parameter - i.e. bound by
//// pattern-matching a parameter (or a subterm of one) with a
//// constructor or list pattern. This is the same decidable
//// criterion SEQ-style front ends use for structural recursion;
//// it is a frontend property, not an IR one.

import flux/ast
import flux/diagnostics.{type CompileError}
import gleam/list
import gleam/set.{type Set}

pub fn check(program: ast.Program) -> Result(Nil, CompileError) {
  let ast.Program(decls, _main) = program
  let defs =
    list.filter_map(decls, fn(d) {
      case d {
        ast.DefDecl(name, params, _ret, _eff, body) -> Ok(#(name, params, body))
        _ -> Error(Nil)
      }
    })
  list.fold(defs, Ok(Nil), fn(acc, def) {
    case acc {
      Error(_) -> acc
      Ok(_) ->
        case check_def(def.0, def.1, def.2) {
          Ok(_) -> Ok(Nil)
          Error(e) -> Error(e)
        }
    }
  })
}

fn check_def(
  name: String,
  params: List(#(String, ast.Ty)),
  body: ast.Expr,
) -> Result(Nil, CompileError) {
  let roots = set.from_list(list.map(params, fn(p) { p.0 }))
  walk(name, roots, set.new(), body)
}

fn walk(
  def_name: String,
  roots: Set(String),
  smaller: Set(String),
  expr: ast.Expr,
) -> Result(Nil, CompileError) {
  case expr {
    ast.Apply(func, arg) -> {
      let #(head, args) = flatten_app(expr)
      case head, head_is_def(func, def_name) {
        _, False ->
          chain([
            walk(def_name, roots, smaller, func),
            walk(def_name, roots, smaller, arg),
          ])
        _, True ->
          case all_structural(args, smaller) {
            True ->
              chain(list.map(args, fn(a) { walk(def_name, roots, smaller, a) }))
            False ->
              Error(diagnostics.CheckError(
                "non-structural recursion in def "
                <> def_name
                <> ": recursive call arguments must be subterms of parameters",
              ))
          }
      }
    }
    ast.Lambda(_param, body) -> walk(def_name, roots, smaller, body)
    ast.Let(name, value, body) -> {
      use _ <- result_try(walk(def_name, roots, smaller, value))
      let smaller2 = case is_subterm_of(value, smaller) {
        True -> set.insert(smaller, name)
        False -> smaller
      }
      walk(def_name, roots, smaller2, body)
    }
    ast.If(cond, then_, else_) ->
      chain([
        walk(def_name, roots, smaller, cond),
        walk(def_name, roots, smaller, then_),
        walk(def_name, roots, smaller, else_),
      ])
    ast.Match(subject, cases) -> {
      use _ <- result_try(walk(def_name, roots, smaller, subject))
      chain(
        list.map(cases, fn(c) {
          let smaller2 = case is_rootish(subject, roots, smaller) {
            True ->
              list.fold(pattern_subterms(c.0), smaller, fn(acc, v) {
                set.insert(acc, v)
              })
            False -> smaller
          }
          walk(def_name, roots, smaller2, c.1)
        }),
      )
    }
    ast.Record(fields) ->
      chain(list.map(fields, fn(f) { walk(def_name, roots, smaller, f.1) }))
    ast.RecordUpdate(base, fields) ->
      chain([
        walk(def_name, roots, smaller, base),
        ..list.map(fields, fn(f) { walk(def_name, roots, smaller, f.1) })
      ])
    ast.Select(record, _field) -> walk(def_name, roots, smaller, record)
    ast.ListLit(items) ->
      chain(list.map(items, fn(i) { walk(def_name, roots, smaller, i) }))
    ast.Ctor(_name, args) ->
      chain(list.map(args, fn(a) { walk(def_name, roots, smaller, a) }))
    ast.Perform(_effect, _op, args) ->
      chain(list.map(args, fn(a) { walk(def_name, roots, smaller, a) }))
    ast.Handle(body, clauses) ->
      chain([
        walk(def_name, roots, smaller, body),
        ..list.map(clauses, fn(c) { walk(def_name, roots, smaller, c.3) })
      ])
    _ -> Ok(Nil)
  }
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

fn result_try(
  result: Result(Nil, CompileError),
  cont: fn(Nil) -> Result(a, CompileError),
) -> Result(a, CompileError) {
  case result {
    Ok(_) -> cont(Nil)
    Error(e) -> Error(e)
  }
}

/// Is this expression a strict subterm of a parameter (or of an
/// already-known smaller variable)?
fn is_subterm_of(expr: ast.Expr, smaller: Set(String)) -> Bool {
  case expr {
    ast.Var(name) -> set.contains(smaller, name)
    ast.Select(record, _field) -> is_subterm_of(record, smaller)
    _ -> False
  }
}

/// Is the match subject a parameter or a known subterm?
fn is_rootish(
  expr: ast.Expr,
  roots: Set(String),
  smaller: Set(String),
) -> Bool {
  case expr {
    ast.Var(name) -> set.contains(roots, name) || set.contains(smaller, name)
    ast.Select(record, _field) -> is_rootish(record, roots, smaller)
    _ -> False
  }
}

/// Variables a pattern binds from a destructured value: all
/// constructor and list-pattern bindings are strict subterms.
fn pattern_subterms(pattern: ast.Pattern) -> List(String) {
  case pattern {
    ast.PCtor(_name, args) -> args
    ast.PList(items) -> list.flatten(list.map(items, pattern_subterms))
    _ -> []
  }
}

fn flatten_app(expr: ast.Expr) -> #(ast.Expr, List(ast.Expr)) {
  case expr {
    ast.Apply(func, arg) -> {
      let #(head, args) = flatten_app(func)
      #(head, list.append(args, [arg]))
    }
    _ -> #(expr, [])
  }
}

fn head_is_def(func: ast.Expr, def_name: String) -> Bool {
  case func {
    ast.Var(name) -> name == def_name
    _ -> False
  }
}

fn all_structural(args: List(ast.Expr), smaller: Set(String)) -> Bool {
  list.all(args, fn(a) {
    case a {
      ast.Var(name) -> set.contains(smaller, name)
      _ -> False
    }
  })
}
