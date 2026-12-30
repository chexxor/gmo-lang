//// Hindley–Milner type inference over flux surface types.
////
//// Runs after the name/effect sanity pass in `flux/check.gleam` and
//// before refinement checking. Defs carry declared signatures, so a
//// def's body is checked against its signature; the main expression
//// is inferred freely. Type parameters (`T` in `def f[T](x: T)`)
//// are generalised, so one def can be used at several types. IR has
//// no type nodes, so everything here is erased by lowering - the
//// consumer's checker re-derives types from the packet itself.

import flux/ast
import flux/diagnostics.{type CompileError}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

pub type Ty {
  TVar(Int)
  TInt
  TStr
  TBool
  TUnit
  TFun(a: Ty, b: Ty)
  TList(a: Ty)
  TRecord(fields: List(#(String, Ty)))
  TData(name: String, args: List(Ty))
}

pub type Scheme {
  Scheme(vars: List(Int), ty: Ty)
}

type State {
  State(next: Int, subst: Dict(Int, Ty))
}

fn fresh(state: State) -> #(Int, State) {
  #(state.next, State(next: state.next + 1, subst: state.subst))
}

fn fresh_ty(state: State) -> #(Ty, State) {
  let #(id, s) = fresh(state)
  #(TVar(id), s)
}

fn err(message: String) -> Result(a, CompileError) {
  Error(diagnostics.CheckError(message))
}

fn mismatch(_state: State, a: Ty, b: Ty) -> Result(State, CompileError) {
  err("type mismatch: " <> show(a) <> " vs " <> show(b))
}

pub fn show(ty: Ty) -> String {
  case ty {
    TVar(id) -> "T" <> int_to_string(id)
    TInt -> "Int"
    TStr -> "String"
    TBool -> "Bool"
    TUnit -> "Unit"
    TFun(a, b) -> "(" <> show(a) <> " -> " <> show(b) <> ")"
    TList(a) -> "[" <> show(a) <> "]"
    TRecord(fields) ->
      "{"
      <> string.join(list.map(fields, fn(f) { f.0 <> ": " <> show(f.1) }), ", ")
      <> "}"
    TData(name, []) -> name
    TData(name, args) ->
      name <> "(" <> string.join(list.map(args, show), ", ") <> ")"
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

/// The entry point: infer every def against its declared signature,
/// then infer the main expression. Returns Ok(Nil) when the program
/// is well-typed; the inferred type itself is erased afterwards.
/// Defs without a declared return type are inferred freely and
/// generalised; their scheme replaces the placeholder installed
/// by `build_env`.
pub fn infer_program(program: ast.Program) -> Result(Nil, CompileError) {
  let ast.Program(decls, main) = program
  let #(env, state) = build_env(decls, State(next: 0, subst: dict.new()))
  use #(env2, state2) <- result.try(check_defs(decls, env, state))
  use _ <- result.try(infer(decls, env2, state2, main))
  Ok(Nil)
}

/// Build the environment of def schemes. Defs are mutually recursive,
/// so every signature is known before any body is checked.
fn build_env(
  decls: List(ast.Decl),
  state: State,
) -> #(Dict(String, Scheme), State) {
  list.fold(decls, #(dict.new(), state), fn(acc, decl) {
    case decl {
      ast.DefDecl(name, params, ret, _eff, _body) ->
        case ret {
          Some(ret_ty) -> {
            let #(#(_params, ty), state2) =
              signature_types(params, ret_ty, acc.1)
            let scheme = Scheme(vars: free_vars(ty), ty: ty)
            #(dict.insert(acc.0, name, scheme), state2)
          }
          None -> {
            // No declared return type: install a placeholder
            // function type; `check_defs` unifies it with the
            // inferred type and generalises the result.
            let #(self_ty, state2) = fresh_ty(acc.1)
            #(dict.insert(acc.0, name, Scheme(vars: [], ty: self_ty)), state2)
          }
        }
      ast.ConstraintDecl(c) -> {
        let #(elem, state2) = fresh_ty(acc.1)
        let scheme =
          Scheme(
            vars: [],
            ty: TRecord([
              #("facts", TList(TData("fact", []))),
              #("query", TFun(TStr, TList(elem))),
            ]),
          )
        #(dict.insert(acc.0, c.name, scheme), state2)
      }
      _ -> acc
    }
  })
}

/// A def's declared signature as (param bindings, function type).
/// Every call allocates fresh variables, so two defs sharing a
/// type-parameter name stay independent.
fn signature_types(
  params: List(#(String, ast.Ty)),
  ret: ast.Ty,
  state: State,
) -> #(#(List(#(String, Ty)), Ty), State) {
  let #(bindings, s1) =
    list.fold(params, #([], state), fn(acc, p) {
      let #(t, s) = ast_to_ty(p.1, acc.1)
      #(list.append(acc.0, [#(p.0, t)]), s)
    })
  let #(ret_ty, s2) = ast_to_ty(ret, s1)
  let ty =
    list.fold_right(list.map(bindings, fn(b) { b.1 }), ret_ty, fn(acc, p) {
      TFun(p, acc)
    })
  #(#(bindings, ty), s2)
}

/// Convert an AST type to an inference type, allocating one fresh
/// variable per TVar occurrence (generalisation quantifies them).
fn ast_to_ty(ty: ast.Ty, state: State) -> #(Ty, State) {
  case ty {
    ast.TInt -> #(TInt, state)
    ast.TStr -> #(TStr, state)
    ast.TBool -> #(TBool, state)
    ast.TUnit -> #(TUnit, state)
    ast.TVar(_) -> fresh_ty(state)
    ast.TFun(from, to, _eff) -> {
      let #(f, s1) = ast_to_ty(from, state)
      let #(t, s2) = ast_to_ty(to, s1)
      #(TFun(f, t), s2)
    }
    ast.TRec(fields, _tail) -> {
      let #(tys, s) =
        list.fold(fields, #([], state), fn(acc, f) {
          let #(t, s2) = ast_to_ty(f.1, acc.1)
          #(list.append(acc.0, [#(f.0, t)]), s2)
        })
      #(TRecord(sort_fields(tys)), s)
    }
    ast.TData(name, params) -> {
      let #(args, s) =
        list.fold(params, #([], state), fn(acc, p) {
          let #(t, s2) = ast_to_ty(p, acc.1)
          #(list.append(acc.0, [t]), s2)
        })
      #(TData(name, args), s)
    }
    ast.TRefined(base, _) -> ast_to_ty(base, state)
  }
}

fn sort_fields(fields: List(#(String, Ty))) -> List(#(String, Ty)) {
  list.sort(fields, fn(a, b) { string.compare(a.0, b.0) })
}

fn check_defs(
  decls: List(ast.Decl),
  env: Dict(String, Scheme),
  state: State,
) -> Result(#(Dict(String, Scheme), State), CompileError) {
  let defs =
    list.filter_map(decls, fn(d) {
      case d {
        ast.DefDecl(name, params, ret, _eff, body) ->
          Ok(#(name, params, ret, body))
        _ -> Error(Nil)
      }
    })
  list.fold(defs, Ok(#(env, state)), fn(acc, def) {
    use #(env, state) <- result.try(acc)
    let #(name, params, ret, body) = def
    case ret {
      Some(ret_ty) -> {
        let #(#(bindings, _ty), s1) = signature_types(params, ret_ty, state)
        let local_env =
          list.fold(bindings, env, fn(e, b) {
            dict.insert(e, b.0, Scheme(vars: [], ty: b.1))
          })
        use #(body_ty, s2) <- result.try(infer(decls, local_env, s1, body))
        let #(expected, _s3) = ast_to_ty(ret_ty, s2)
        use s4 <- result.try(unify(s2, expected, body_ty))
        Ok(#(env, s4))
      }
      None -> {
        // Infer freely, then unify the placeholder scheme from
        // `build_env` with the inferred function type and
        // generalise - so a recursive unannotated def can call
        // itself while its type is still being derived.
        let #(bindings, s1) = param_bindings(params, state)
        let local_env =
          list.fold(bindings, env, fn(e, b) {
            dict.insert(e, b.0, Scheme(vars: [], ty: b.1))
          })
        use #(body_ty, s2) <- result.try(infer(decls, local_env, s1, body))
        let fn_ty =
          list.fold_right(
            list.map(bindings, fn(b) { b.1 }),
            body_ty,
            fn(acc, p) { TFun(p, acc) },
          )
        let self_ty = case dict.get(env, name) {
          Ok(scheme) -> scheme.ty
          Error(_) -> fn_ty
        }
        use s3 <- result.try(unify(s2, self_ty, fn_ty))
        let scheme = generalize(dict.delete(env, name), fn_ty)
        Ok(#(dict.insert(env, name, scheme), s3))
      }
    }
  })
}

/// Param bindings for a def's declared parameter types, each
/// `TVar` occurrence allocated a fresh variable.
fn param_bindings(
  params: List(#(String, ast.Ty)),
  state: State,
) -> #(List(#(String, Ty)), State) {
  list.fold(params, #([], state), fn(acc, p) {
    let #(t, s) = ast_to_ty(p.1, acc.1)
    #(list.append(acc.0, [#(p.0, t)]), s)
  })
}

fn free_vars(ty: Ty) -> List(Int) {
  case ty {
    TVar(id) -> [id]
    TFun(a, b) -> list.unique(list.flatten([free_vars(a), free_vars(b)]))
    TList(a) -> free_vars(a)
    TRecord(fields) ->
      list.unique(list.flatten(list.map(fields, fn(f) { free_vars(f.1) })))
    TData(_, args) -> list.unique(list.flatten(list.map(args, free_vars)))
    _ -> []
  }
}

fn instantiate(
  scheme: Scheme,
  state: State,
) -> Result(#(Ty, State), CompileError) {
  let #(mapping, s) =
    list.fold(scheme.vars, #(dict.new(), state), fn(acc, v) {
      let #(id, s2) = fresh(acc.1)
      #(dict.insert(acc.0, v, TVar(id)), s2)
    })
  Ok(#(subst_ty(mapping, scheme.ty), s))
}

fn subst_ty(subst: Dict(Int, Ty), ty: Ty) -> Ty {
  case ty {
    TVar(id) ->
      case dict.get(subst, id) {
        Ok(t) -> t
        Error(_) -> TVar(id)
      }
    TFun(a, b) -> TFun(subst_ty(subst, a), subst_ty(subst, b))
    TList(a) -> TList(subst_ty(subst, a))
    TRecord(fields) ->
      TRecord(list.map(fields, fn(f) { #(f.0, subst_ty(subst, f.1)) }))
    TData(name, args) ->
      TData(name, list.map(args, fn(a) { subst_ty(subst, a) }))
    _ -> ty
  }
}

fn generalize(env: Dict(String, Scheme), ty: Ty) -> Scheme {
  let env_free =
    dict.values(env)
    |> list.fold([], fn(acc, scheme) {
      list.unique(list.append(
        acc,
        list.filter(free_vars(scheme.ty), fn(v) {
          !list.contains(scheme.vars, v)
        }),
      ))
    })
  Scheme(
    vars: list.filter(free_vars(ty), fn(v) { !list.contains(env_free, v) }),
    ty: ty,
  )
}

fn prune(state: State, ty: Ty) -> Ty {
  case ty {
    TVar(id) ->
      case dict.get(state.subst, id) {
        Ok(t) -> prune(state, t)
        Error(_) -> ty
      }
    _ -> ty
  }
}

fn unify(state: State, a: Ty, b: Ty) -> Result(State, CompileError) {
  let a = prune(state, a)
  let b = prune(state, b)
  case a, b {
    TVar(x), _ ->
      case occurs(x, state, b) {
        True ->
          err("occurs check failed: infinite type for T" <> int_to_string(x))
        False ->
          Ok(State(next: state.next, subst: dict.insert(state.subst, x, b)))
      }
    _, TVar(y) ->
      case occurs(y, state, a) {
        True ->
          err("occurs check failed: infinite type for T" <> int_to_string(y))
        False ->
          Ok(State(next: state.next, subst: dict.insert(state.subst, y, a)))
      }
    TInt, TInt | TStr, TStr | TBool, TBool | TUnit, TUnit -> Ok(state)
    TFun(a1, a2), TFun(b1, b2) -> {
      use s1 <- result.try(unify(state, a1, b1))
      unify(s1, a2, b2)
    }
    TList(a1), TList(b1) -> unify(state, a1, b1)
    TRecord(f1), TRecord(f2) ->
      unify_records(state, sort_fields(f1), sort_fields(f2))
    TData(n1, args1), TData(n2, args2) ->
      case n1 == n2 && list.length(args1) == list.length(args2) {
        False -> mismatch(state, a, b)
        True ->
          list.fold(list.zip(args1, args2), Ok(state), fn(acc, pair) {
            use s <- result.try(acc)
            unify(s, pair.0, pair.1)
          })
      }
    _, _ -> mismatch(state, a, b)
  }
}

fn unify_records(
  state: State,
  f1: List(#(String, Ty)),
  f2: List(#(String, Ty)),
) -> Result(State, CompileError) {
  case
    list.length(f1) == list.length(f2)
    && list.all(f1, fn(f) { list.any(f2, fn(g) { g.0 == f.0 }) })
  {
    False -> err("record field mismatch")
    True ->
      list.fold(f1, Ok(state), fn(acc, f) {
        use s <- result.try(acc)
        case list.find(f2, fn(g) { g.0 == f.0 }) {
          Error(_) -> err("record field mismatch")
          Ok(g) -> unify(s, f.1, g.1)
        }
      })
  }
}

fn occurs(id: Int, state: State, ty: Ty) -> Bool {
  let ty = prune(state, ty)
  case ty {
    TVar(other) -> id == other
    TFun(a, b) -> occurs(id, state, a) || occurs(id, state, b)
    TList(a) -> occurs(id, state, a)
    TRecord(fields) -> list.any(fields, fn(f) { occurs(id, state, f.1) })
    TData(_, args) -> list.any(args, fn(a) { occurs(id, state, a) })
    _ -> False
  }
}

/// Infer the types of a list of expressions, threading state.
fn infer_many(
  decls: List(ast.Decl),
  env: Dict(String, Scheme),
  state: State,
  exprs: List(ast.Expr),
) -> Result(#(List(Ty), State), CompileError) {
  list.fold(exprs, Ok(#([], state)), fn(acc, expr) {
    use #(tys, s) <- result.try(acc)
    use #(t, s2) <- result.try(infer(decls, env, s, expr))
    Ok(#(list.append(tys, [t]), s2))
  })
}

fn infer(
  decls: List(ast.Decl),
  env: Dict(String, Scheme),
  state: State,
  expr: ast.Expr,
) -> Result(#(Ty, State), CompileError) {
  case expr {
    ast.Int(_) -> Ok(#(TInt, state))
    ast.Str(_) -> Ok(#(TStr, state))
    ast.Bool(_) -> Ok(#(TBool, state))
    ast.Unit -> Ok(#(TUnit, state))
    ast.Var(name) ->
      case dict.get(env, name) {
        Error(_) -> err("unbound variable: " <> name)
        Ok(scheme) -> instantiate(scheme, state)
      }
    ast.Lambda(param, body) -> {
      let #(param_ty, s1) = fresh_ty(state)
      use #(body_ty, s2) <- result.try(infer(
        decls,
        dict.insert(env, param, Scheme(vars: [], ty: param_ty)),
        s1,
        body,
      ))
      Ok(#(TFun(param_ty, body_ty), s2))
    }
    ast.Apply(func, arg) -> {
      use #(func_ty, s1) <- result.try(infer(decls, env, state, func))
      use #(arg_ty, s2) <- result.try(infer(decls, env, s1, arg))
      let #(ret, s3) = fresh_ty(s2)
      use s4 <- result.try(unify(s3, func_ty, TFun(arg_ty, ret)))
      Ok(#(ret, s4))
    }
    ast.Let(name, value, body) -> {
      use #(value_ty, s1) <- result.try(infer(decls, env, state, value))
      let scheme = generalize(env, value_ty)
      infer(decls, dict.insert(env, name, scheme), s1, body)
    }
    ast.If(cond, then_, else_) -> {
      use #(cond_ty, s1) <- result.try(infer(decls, env, state, cond))
      use s2 <- result.try(unify(s1, cond_ty, TBool))
      use #(then_ty, s3) <- result.try(infer(decls, env, s2, then_))
      use #(else_ty, s4) <- result.try(infer(decls, env, s3, else_))
      use s5 <- result.try(unify(s4, then_ty, else_ty))
      Ok(#(then_ty, s5))
    }
    ast.Match(subject, cases) -> {
      use #(subject_ty, s1) <- result.try(infer(decls, env, state, subject))
      infer_cases(decls, env, s1, subject_ty, cases, None)
    }
    ast.Record(fields) -> {
      use #(tys, s) <- result.try(infer_many(
        decls,
        env,
        state,
        list.map(fields, fn(f) { f.1 }),
      ))
      Ok(#(
        TRecord(sort_fields(list.zip(list.map(fields, fn(f) { f.0 }), tys))),
        s,
      ))
    }
    ast.RecordUpdate(base, fields) -> {
      use #(base_ty, s1) <- result.try(infer(decls, env, state, base))
      use #(updated, s2) <- result.try(infer_many(
        decls,
        env,
        s1,
        list.map(fields, fn(f) { f.1 }),
      ))
      let updates = list.zip(list.map(fields, fn(f) { f.0 }), updated)
      case prune(s2, base_ty) {
        TRecord(existing) -> {
          let merged =
            list.fold(updates, existing, fn(acc, f) {
              case list.any(acc, fn(g) { g.0 == f.0 }) {
                True ->
                  list.map(acc, fn(g) {
                    case g.0 == f.0 {
                      True -> f
                      False -> g
                    }
                  })
                False -> list.append(acc, [f])
              }
            })
          Ok(#(TRecord(sort_fields(merged)), s2))
        }
        TVar(_) ->
          // Base fields unknown: the result is at least the
          // updated fields - a known v1 limitation.
          Ok(#(TRecord(sort_fields(updates)), s2))
        _ -> err("record update on a non-record")
      }
    }
    ast.Select(record, field) -> {
      use #(record_ty, s1) <- result.try(infer(decls, env, state, record))
      case prune(s1, record_ty) {
        TRecord(fields) ->
          case list.find(fields, fn(f) { f.0 == field }) {
            Ok(f) -> Ok(#(f.1, s1))
            Error(_) -> err("record has no field: " <> field)
          }
        TVar(_) -> {
          let #(t, s2) = fresh_ty(s1)
          Ok(#(t, s2))
        }
        _ -> err("field access on a non-record")
      }
    }
    ast.ListLit(items) -> {
      use #(tys, s) <- result.try(infer_many(decls, env, state, items))
      case tys {
        [] -> {
          let #(elem, s2) = fresh_ty(s)
          Ok(#(TList(elem), s2))
        }
        [first, ..rest] -> {
          use s2 <- result.try(
            list.fold(rest, Ok(s), fn(acc, t) {
              use s3 <- result.try(acc)
              unify(s3, first, t)
            }),
          )
          Ok(#(TList(first), s2))
        }
      }
    }
    ast.Ctor(_name, args) -> {
      use #(_arg_tys, s) <- result.try(infer_many(decls, env, state, args))
      let #(result, s2) = fresh_ty(s)
      Ok(#(result, s2))
    }
    ast.Perform(effect, op, args) ->
      infer_perform(decls, env, state, effect, op, args)
    ast.Handle(body, clauses) -> {
      use #(body_ty, s1) <- result.try(infer(decls, env, state, body))
      infer_clauses(decls, env, s1, body_ty, clauses)
    }
    ast.Builtin(name, args) -> infer_builtin(decls, env, state, name, args)
  }
}

fn infer_cases(
  decls: List(ast.Decl),
  env: Dict(String, Scheme),
  state: State,
  subject_ty: Ty,
  cases: List(#(ast.Pattern, ast.Expr)),
  result_ty: Option(Ty),
) -> Result(#(Ty, State), CompileError) {
  case cases {
    [] -> err("match with no cases")
    [first, ..rest] -> {
      use #(bindings, s1) <- result.try(infer_pattern(
        decls,
        env,
        state,
        subject_ty,
        first.0,
      ))
      let local_env =
        list.fold(bindings, env, fn(e, b) {
          dict.insert(e, b.0, Scheme(vars: [], ty: b.1))
        })
      use #(case_ty, s2) <- result.try(infer(decls, local_env, s1, first.1))
      case result_ty, rest {
        Some(t), [] -> {
          use s3 <- result.try(unify(s2, t, case_ty))
          Ok(#(t, s3))
        }
        None, [] -> Ok(#(case_ty, s2))
        Some(t), _ -> {
          use s3 <- result.try(unify(s2, t, case_ty))
          infer_cases(decls, env, s3, subject_ty, rest, Some(t))
        }
        None, _ -> infer_cases(decls, env, s2, subject_ty, rest, Some(case_ty))
      }
    }
  }
}

fn infer_pattern(
  _decls: List(ast.Decl),
  _env: Dict(String, Scheme),
  state: State,
  subject_ty: Ty,
  pattern: ast.Pattern,
) -> Result(#(List(#(String, Ty)), State), CompileError) {
  case pattern {
    ast.PCtor(name, args) -> {
      let #(arg_tys, s) =
        list.fold(args, #([], state), fn(acc, _arg) {
          let #(t, s2) = fresh_ty(acc.1)
          #(list.append(acc.0, [t]), s2)
        })
      case prune(s, subject_ty) {
        TData(other, existing) ->
          case other == name {
            // Same constructor: unify the payload types.
            True -> {
              use s2 <- result.try(
                list.fold(list.zip(existing, arg_tys), Ok(s), fn(acc, pair) {
                  use s3 <- result.try(acc)
                  unify(s3, pair.0, pair.1)
                }),
              )
              Ok(#(list.zip(args, arg_tys), s2))
            }
            // A different constructor of the same ADT: the
            // pattern cannot match, but that is a run-time fact,
            // not a type error - bind the payload vars freely.
            False -> Ok(#(list.zip(args, arg_tys), s))
          }
        _ -> {
          use s2 <- result.try(unify(s, subject_ty, TData(name, arg_tys)))
          Ok(#(list.zip(args, arg_tys), s2))
        }
      }
    }
    ast.PVar(name) -> Ok(#([#(name, subject_ty)], state))
    ast.PInt(_) -> {
      use s2 <- result.try(unify(state, subject_ty, TInt))
      Ok(#([], s2))
    }
    ast.PStr(_) -> {
      use s2 <- result.try(unify(state, subject_ty, TStr))
      Ok(#([], s2))
    }
    ast.PBool(_) -> {
      use s2 <- result.try(unify(state, subject_ty, TBool))
      Ok(#([], s2))
    }
    ast.PUnit -> {
      use s2 <- result.try(unify(state, subject_ty, TUnit))
      Ok(#([], s2))
    }
    ast.PList(items) -> {
      let #(elem, s) = fresh_ty(state)
      use s2 <- result.try(unify(s, subject_ty, TList(elem)))
      list.fold(items, Ok(#([], s2)), fn(acc, item) {
        use #(bindings, s3) <- result.try(acc)
        use #(more, s4) <- result.try(infer_pattern(
          [],
          dict.new(),
          s3,
          elem,
          item,
        ))
        Ok(#(list.append(bindings, more), s4))
      })
    }
    ast.PWildcard -> Ok(#([], state))
  }
}

fn infer_perform(
  decls: List(ast.Decl),
  env: Dict(String, Scheme),
  state: State,
  effect: String,
  op: String,
  args: List(ast.Expr),
) -> Result(#(Ty, State), CompileError) {
  // The name/effect sanity pass guarantees the effect is declared.
  let sig = find_op(decls, effect, op)
  case sig {
    None -> err("unknown operation: " <> effect <> "." <> op)
    Some(#(params, ret)) -> {
      use #(arg_tys, s) <- result.try(infer_many(decls, env, state, args))
      let packed = case arg_tys {
        [single] -> single
        _ ->
          TRecord(
            sort_fields(list.zip(indexed_labels(list.length(arg_tys)), arg_tys)),
          )
      }
      // The lowered perform carries one argument: the value for a
      // single-arg op, a `{_0, _1, ...}` record for several.
      use s2 <- result.try(case params {
        [single] -> unify(s, single, packed)
        _ ->
          unify(
            s,
            TRecord(
              sort_fields(list.zip(indexed_labels(list.length(params)), params)),
            ),
            packed,
          )
      })
      Ok(#(ret, s2))
    }
  }
}

fn indexed_labels(count: Int) -> List(String) {
  case count <= 0 {
    True -> []
    False ->
      ["_" <> int_to_string(count - 1), ..indexed_labels(count - 1)]
      |> list.reverse
  }
}

fn find_op(
  decls: List(ast.Decl),
  effect: String,
  op: String,
) -> Option(#(List(Ty), Ty)) {
  list.find_map(decls, fn(decl) {
    case decl {
      ast.EffDecl(name, ops) ->
        case name == effect {
          False -> Error(Nil)
          True ->
            list.find_map(ops, fn(o) {
              case o.0 == op {
                False -> Error(Nil)
                True -> {
                  // Param types and the declared return type,
                  // each converted independently so a zero-arg
                  // op keeps its declared return type.
                  let #(bindings, s1) =
                    list.fold(
                      o.1,
                      #([], State(next: 0, subst: dict.new())),
                      fn(acc, p) {
                        let #(t, s) = ast_to_ty(p.1, acc.1)
                        #(list.append(acc.0, [t]), s)
                      },
                    )
                  let #(ret, _s2) = ast_to_ty(o.2, s1)
                  Ok(#(bindings, ret))
                }
              }
            })
        }
      _ -> Error(Nil)
    }
  })
  |> result.map(fn(x) { Some(x) })
  |> result.unwrap(None)
}

fn infer_clauses(
  decls: List(ast.Decl),
  env: Dict(String, Scheme),
  state: State,
  body_ty: Ty,
  clauses: List(#(String, String, String, ast.Expr)),
) -> Result(#(Ty, State), CompileError) {
  list.fold(clauses, Ok(#(body_ty, state)), fn(acc, clause) {
    use #(bt, s) <- result.try(acc)
    let #(arg_ty, s1) = fresh_ty(s)
    let #(resume_ty, s2) = fresh_ty(s1)
    let local_env =
      env
      |> dict.insert(clause.1, Scheme(vars: [], ty: arg_ty))
      |> dict.insert(clause.2, Scheme(vars: [], ty: TFun(resume_ty, bt)))
    use #(clause_ty, s3) <- result.try(infer(decls, local_env, s2, clause.3))
    use s4 <- result.try(unify(s3, clause_ty, bt))
    Ok(#(bt, s4))
  })
}

fn infer_builtin(
  decls: List(ast.Decl),
  env: Dict(String, Scheme),
  state: State,
  name: String,
  args: List(ast.Expr),
) -> Result(#(Ty, State), CompileError) {
  case builtin_signature(name) {
    Some(#(params, ret)) -> {
      use #(arg_tys, s) <- result.try(
        list.fold(args, Ok(#([], state)), fn(acc, arg) {
          use #(tys, s2) <- result.try(acc)
          use #(t, s3) <- result.try(infer(decls, env, s2, arg))
          Ok(#(list.append(tys, [t]), s3))
        }),
      )
      case list.length(arg_tys) == list.length(params) {
        False ->
          err(
            "builtin "
            <> name
            <> " expects "
            <> int_to_string(list.length(params))
            <> " arguments",
          )
        True -> {
          use s2 <- result.try(
            list.fold(list.zip(params, arg_tys), Ok(s), fn(acc, pair) {
              use s3 <- result.try(acc)
              unify(s3, pair.0, pair.1)
            }),
          )
          Ok(#(ret, s2))
        }
      }
    }
    None -> {
      // Unknown builtin: accept any arguments, return a fresh type.
      use #(_tys, s) <- result.try(
        list.fold(args, Ok(#([], state)), fn(acc, arg) {
          use #(tys, s2) <- result.try(acc)
          use #(t, s3) <- result.try(infer(decls, env, s2, arg))
          Ok(#(list.append(tys, [t]), s3))
        }),
      )
      let #(result, s2) = fresh_ty(s)
      Ok(#(result, s2))
    }
  }
}

fn builtin_signature(name: String) -> Option(#(List(Ty), Ty)) {
  case name {
    "int_add" | "int_sub" | "int_mul" | "int_div" | "int_mod" ->
      Some(#([TInt, TInt], TInt))
    "string_append" -> Some(#([TStr, TStr], TStr))
    "int_to_string" -> Some(#([TInt], TStr))
    "list_fold" -> {
      // list_fold(list, acc, (elem, acc) -> acc)
      let #(elem, s) = fresh_ty(State(next: 0, subst: dict.new()))
      let #(acc, _s) = fresh_ty(s)
      Some(#([TList(elem), acc, TFun(elem, TFun(acc, acc))], acc))
    }
    _ -> None
  }
}
