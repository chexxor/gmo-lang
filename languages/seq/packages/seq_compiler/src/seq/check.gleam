import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import seq/ast

/// Type checking and name resolution.
///
/// Stages, in order:
/// 1. Macro expansion with hygiene — macro bodies are renamed so
///    their internal binders can never capture caller variables.
/// 2. Declaration collection — data/codata constructors and methods.
/// 3. Bidirectional-style checking — `infer` for expressions, `check`
///    against an expected type where the language has one (let, if,
///    case arms, codata methods).
/// 4. Linearity — `linear` binders must be used exactly once.
///
/// Generics are *shorthands only*, as in the `Fun` language: a type
/// parameter is substituted with a fresh variable at each use site.
/// There is no inference of type parameters and no polymorphism.
pub type CheckError {
  CheckError(message: String, span: ast.Span)
}

type Info {
  Info(
    data: Dict(String, ast.Decl),
    codata: Dict(String, ast.Decl),
    macros: Dict(String, ast.Decl),
  )
}

type State {
  State(
    env: Dict(String, #(ast.Ty, Bool)),
    uses: Dict(String, Int),
    counter: Int,
  )
}

fn err(message: String, span: ast.Span) -> Result(a, CheckError) {
  Error(CheckError(message, span))
}

fn collect(decls: List(ast.Decl)) -> Info {
  let fold = fn(acc: Info, decl: ast.Decl) {
    case decl {
      ast.DataDecl(name:, ..) ->
        Info(..acc, data: dict.insert(acc.data, name, decl))
      ast.CodataDecl(name:, ..) ->
        Info(..acc, codata: dict.insert(acc.codata, name, decl))
      ast.MacroDecl(name:, ..) ->
        Info(..acc, macros: dict.insert(acc.macros, name, decl))
    }
  }
  list.fold(
    decls,
    Info(data: dict.new(), codata: dict.new(), macros: dict.new()),
    fold,
  )
}

// ---------- macro expansion (hygienic) ----------

/// Expand all macro calls. Every binder introduced by a macro body
/// (let names, fn parameters) is renamed with a fresh `_m<N>` suffix,
/// so a macro's internal `let x` can never capture a caller's `x`.
fn expand(expr: ast.Expr, info: Info, counter: Int) -> #(ast.Expr, Int) {
  case expr {
    ast.Apply(ast.Var(name, _), args, span:) ->
      case dict.get(info.macros, name) {
        Ok(ast.MacroDecl(params:, body:, ..)) -> {
          let #(expanded_args, counter) = expand_args(args, info, counter)
          let substituted = list.zip(params, expanded_args)
          let #(expanded, counter) = substitute(body, substituted, counter)
          #(expanded, counter)
        }
        Ok(_) -> {
          let #(args, counter) = expand_args(expr.args, info, counter)
          #(ast.Apply(func: expr.func, args:, span:), counter)
        }
        Error(_) -> {
          let #(args, counter) = expand_args(expr.args, info, counter)
          #(ast.Apply(func: expr.func, args:, span:), counter)
        }
      }
    ast.Apply(func, args, span:) -> {
      let #(func, counter) = expand(func, info, counter)
      let #(args, counter) = expand_args(args, info, counter)
      #(ast.Apply(func:, args:, span:), counter)
    }
    ast.Fn(name:, tparams: _, params:, ret:, body:, span:) -> {
      let #(body, counter) = expand(body, info, counter)
      #(ast.Fn(name:, tparams: [], params:, ret:, body:, span:), counter)
    }
    ast.Let(name:, linear:, ty:, value:, body:, span:) -> {
      let #(value, counter) = expand(value, info, counter)
      let #(body, counter) = expand(body, info, counter)
      #(ast.Let(name:, linear:, ty:, value:, body:, span:), counter)
    }
    ast.If(cond:, then:, else_:, span:) -> {
      let #(cond, c1) = expand(cond, info, counter)
      let #(then, c2) = expand(then, info, c1)
      let #(else_, c3) = expand(else_, info, c2)
      #(ast.If(cond:, then:, else_:, span:), c3)
    }
    ast.Case(scrut:, arms:, span:) -> {
      let #(scrut, counter) = expand(scrut, info, counter)
      let #(arms, counter) =
        list.fold(arms, #([], counter), fn(acc, arm) {
          let #(body, c) = expand(arm.body, info, acc.1)
          #(list.append(acc.0, [ast.Arm(..arm, body:)]), c)
        })
      #(ast.Case(scrut:, arms:, span:), counter)
    }
    ast.RecordLit(fields:, span:) -> {
      let #(fields, counter) =
        list.fold(fields, #([], counter), fn(acc, field) {
          let #(value, c) = expand(field.1, info, acc.1)
          #(list.append(acc.0, [#(field.0, value)]), c)
        })
      #(ast.RecordLit(fields:, span:), counter)
    }
    ast.Select(expr, field:, span:) -> {
      let #(expr, counter) = expand(expr, info, counter)
      #(ast.Select(expr:, field:, span:), counter)
    }
    ast.CodataLit(name:, methods:, span:) -> {
      let #(methods, counter) =
        list.fold(methods, #([], counter), fn(acc, method) {
          let #(value, c) = expand(method.1, info, acc.1)
          #(list.append(acc.0, [#(method.0, value)]), c)
        })
      #(ast.CodataLit(name:, methods:, span:), counter)
    }
    ast.Bin(op:, left:, right:, span:) -> {
      let #(left, c1) = expand(left, info, counter)
      let #(right, c2) = expand(right, info, c1)
      #(ast.Bin(op:, left:, right:, span:), c2)
    }
    ast.WithCap(name:, ty:, handler:, body:, span:) -> {
      let #(handler, c1) = expand(handler, info, counter)
      let #(body, c2) = expand(body, info, c1)
      #(ast.WithCap(name:, ty:, handler:, body:, span:), c2)
    }
    _ -> #(expr, counter)
  }
}

fn expand_args(
  args: List(ast.Expr),
  info: Info,
  counter: Int,
) -> #(List(ast.Expr), Int) {
  list.fold(args, #([], counter), fn(acc, arg) {
    let #(expanded, c) = expand(arg, info, acc.1)
    #(list.append(acc.0, [expanded]), c)
  })
}

fn substitute(
  expr: ast.Expr,
  bindings: List(#(String, ast.Expr)),
  counter: Int,
) -> #(ast.Expr, Int) {
  case expr {
    ast.Var(name, span: _) ->
      case list.find(bindings, fn(b) { b.0 == name }) {
        Ok(#(_, replacement)) -> #(replacement, counter)
        Error(_) -> #(expr, counter)
      }
    ast.Fn(name:, tparams: _, params:, ret:, body:, span:) -> {
      // Rename every binder AND its references, so no reference inside
      // the macro body can capture a caller variable of the same name.
      let #(renamed, renames, counter) =
        list.fold(params, #([], [], counter), fn(acc, param) {
          let fresh_name = param.0 <> "_m" <> int.to_string(acc.2)
          #(
            list.append(acc.0, [#(fresh_name, param.1)]),
            list.append(acc.1, [#(param.0, fresh_name)]),
            acc.2 + 1,
          )
        })
      let renamed_bindings =
        list.fold(renames, bindings, fn(bs, rename) {
          list.append(list.filter(bs, fn(b) { b.0 != rename.0 }), [
            #(rename.0, ast.Var(rename.1, span)),
          ])
        })
      let #(body, counter) = substitute(body, renamed_bindings, counter)
      #(
        ast.Fn(name:, tparams: [], params: renamed, ret:, body:, span:),
        counter,
      )
    }
    ast.Let(name:, linear:, ty:, value:, body:, span:) -> {
      let #(value, counter) = substitute(value, bindings, counter)
      let fresh_name = name <> "_m" <> int.to_string(counter)
      let body_bindings =
        list.append(list.filter(bindings, fn(b) { b.0 != name }), [
          #(name, ast.Var(fresh_name, span)),
        ])
      let #(body, counter) = substitute(body, body_bindings, counter + 1)
      #(
        ast.Let(name: fresh_name, linear:, ty:, value:, body:, span:),
        counter + 1,
      )
    }
    ast.Apply(func:, args:, span:) -> {
      let #(func, counter) = substitute(func, bindings, counter)
      let #(args, counter) =
        list.fold(args, #([], counter), fn(acc, arg) {
          let #(subbed, c) = substitute(arg, bindings, acc.1)
          #(list.append(acc.0, [subbed]), c)
        })
      #(ast.Apply(func:, args:, span:), counter)
    }
    ast.If(cond:, then:, else_:, span:) -> {
      let #(cond, c1) = substitute(cond, bindings, counter)
      let #(then, c2) = substitute(then, bindings, c1)
      let #(else_, c3) = substitute(else_, bindings, c2)
      #(ast.If(cond:, then:, else_:, span:), c3)
    }
    ast.Case(scrut:, arms:, span:) -> {
      let #(scrut, counter) = substitute(scrut, bindings, counter)
      let #(arms, counter) =
        list.fold(arms, #([], counter), fn(acc, arm) {
          let #(body, c) = case arm.binder {
            Some(binder) -> {
              let fresh = binder <> "_m" <> int.to_string(acc.1)
              let arm_bindings =
                list.append(list.filter(bindings, fn(b) { b.0 != binder }), [
                  #(binder, ast.Var(fresh, span)),
                ])
              let #(body, c) = substitute(arm.body, arm_bindings, acc.1 + 1)
              #(ast.Arm(..arm, binder: Some(fresh), body:), c)
            }
            None -> {
              let #(body, c) = substitute(arm.body, bindings, acc.1)
              #(ast.Arm(..arm, body:), c)
            }
          }
          #(list.append(acc.0, [body]), c)
        })
      #(ast.Case(scrut:, arms:, span:), counter)
    }
    ast.RecordLit(fields:, span:) -> {
      let #(fields, counter) =
        list.fold(fields, #([], counter), fn(acc, field) {
          let #(value, c) = substitute(field.1, bindings, acc.1)
          #(list.append(acc.0, [#(field.0, value)]), c)
        })
      #(ast.RecordLit(fields:, span:), counter)
    }
    ast.Select(expr:, field:, span:) -> {
      let #(expr, counter) = substitute(expr, bindings, counter)
      #(ast.Select(expr:, field:, span:), counter)
    }
    ast.CodataLit(name:, methods:, span:) -> {
      let #(methods, counter) =
        list.fold(methods, #([], counter), fn(acc, method) {
          let #(value, c) = substitute(method.1, bindings, acc.1)
          #(list.append(acc.0, [#(method.0, value)]), c)
        })
      #(ast.CodataLit(name:, methods:, span:), counter)
    }
    ast.Bin(op:, left:, right:, span:) -> {
      let #(left, c1) = substitute(left, bindings, counter)
      let #(right, c2) = substitute(right, bindings, c1)
      #(ast.Bin(op:, left:, right:, span:), c2)
    }
    ast.WithCap(name:, ty:, handler:, body:, span:) -> {
      let #(handler, counter) = substitute(handler, bindings, counter)
      let fresh = name <> "_m" <> int.to_string(counter)
      let body_bindings =
        list.append(list.filter(bindings, fn(b) { b.0 != name }), [
          #(name, ast.Var(fresh, span)),
        ])
      let #(body, counter) = substitute(body, body_bindings, counter + 1)
      #(ast.WithCap(name: fresh, ty:, handler:, body:, span:), counter + 1)
    }
    ast.CtorLit(label:, arg:, span:) -> {
      case arg {
        Some(a) -> {
          let #(a, counter) = substitute(a, bindings, counter)
          #(ast.CtorLit(label:, arg: Some(a), span:), counter)
        }
        None -> #(expr, counter)
      }
    }
    _ -> #(expr, counter)
  }
}

// ---------- checking ----------

fn unify(a: ast.Ty, b: ast.Ty, span: ast.Span) -> Result(Nil, CheckError) {
  case a, b {
    ast.TInt, ast.TInt -> Ok(Nil)
    ast.TStr, ast.TStr -> Ok(Nil)
    ast.TBool, ast.TBool -> Ok(Nil)
    ast.TUnit, ast.TUnit -> Ok(Nil)
    ast.TVar(_), _ -> Ok(Nil)
    _, ast.TVar(_) -> Ok(Nil)
    ast.TFun(f1, t1), ast.TFun(f2, t2) -> {
      use _ <- result.try(unify(f1, f2, span))
      unify(t1, t2, span)
    }
    ast.TRec(f1), ast.TRec(f2) ->
      case
        list.length(f1) == list.length(f2)
        && list.all(f1, fn(field) { list.contains(f2, field) })
      {
        True -> Ok(Nil)
        False -> err("record type mismatch", span)
      }
    ast.TData(n1), ast.TData(n2) if n1 == n2 -> Ok(Nil)
    ast.TCodata(n1), ast.TCodata(n2) if n1 == n2 -> Ok(Nil)
    _, _ ->
      err(
        "type mismatch: expected " <> ty_text(b) <> ", found " <> ty_text(a),
        span,
      )
  }
}

pub fn ty_text(ty: ast.Ty) -> String {
  case ty {
    ast.TInt -> "Int"
    ast.TStr -> "Str"
    ast.TBool -> "Bool"
    ast.TUnit -> "Unit"
    ast.TVar(name:) -> name
    ast.TFun(from:, to:) -> ty_text(from) <> " -> " <> ty_text(to)
    ast.TRec(fields:) ->
      "{"
      <> list.map(fields, fn(f) { f.0 <> ": " <> ty_text(f.1) })
      |> gleam_string_join(", ")
      <> "}"
    ast.TData(name:) -> name
    ast.TCodata(name:) -> name
  }
}

fn gleam_string_join(parts: List(String), sep: String) -> String {
  string.join(parts, sep)
}

/// Check a program. Returns the macro-expanded main expression plus a
/// table from codata name to its zero-argument method names, which
/// elaboration needs to reconcile the dummy-argument convention:
/// zero-arg methods are one-argument functions (call-by-name), so
/// call sites on such methods must pass the dummy `Unit`.
pub fn check_program(
  program: ast.Program,
) -> Result(#(ast.Expr, Dict(String, List(String))), CheckError) {
  let info = collect(program.decls)
  let #(main, _counter) = expand(program.main, info, 0)
  let state = State(env: dict.new(), uses: dict.new(), counter: 100)
  case infer(main, info, state) {
    Ok(_result) -> Ok(#(main, zero_arg_methods(info)))
    Error(e) -> Error(e)
  }
}

fn zero_arg_methods(info: Info) -> Dict(String, List(String)) {
  let fold = fn(acc, decl) {
    case decl {
      ast.CodataDecl(name:, methods:) ->
        dict.insert(
          acc,
          name,
          list.filter_map(methods, fn(method) {
            case method.args {
              [] -> Ok(method.name)
              _ -> Error(Nil)
            }
          }),
        )
      _ -> acc
    }
  }
  list.fold(program_decls(info), dict.new(), fold)
}

/// Annotations naming a declared data/codata type parse as `TVar`
/// (there is no named-type syntax); resolve them to the declaration's
/// type so `case` and codata selection can see what they are matching.
/// Undeclared names stay `TVar`: generics are shorthands that unify
/// with anything.
fn resolve_named_ty(ty: ast.Ty, info: Info) -> ast.Ty {
  case ty {
    ast.TVar(name) ->
      case dict.has_key(info.data, name) {
        True -> ast.TData(name)
        False ->
          case dict.has_key(info.codata, name) {
            True -> ast.TCodata(name)
            False -> ty
          }
      }
    _ -> ty
  }
}

fn program_decls(info: Info) -> List(ast.Decl) {
  dict.values(info.data)
  |> list.append(dict.values(info.codata))
  |> list.append(dict.values(info.macros))
}

fn record_use(state: State, name: String) -> State {
  State(
    ..state,
    uses: dict.upsert(state.uses, name, fn(old) {
      case old {
        Some(n) -> n + 1
        None -> 1
      }
    }),
  )
}

fn infer(
  expr: ast.Expr,
  info: Info,
  state: State,
) -> Result(#(ast.Ty, State), CheckError) {
  case expr {
    ast.IntLit(_, _) -> Ok(#(ast.TInt, state))
    ast.StrLit(_, _) -> Ok(#(ast.TStr, state))
    ast.BoolLit(_, _) -> Ok(#(ast.TBool, state))
    ast.UnitLit(_) -> Ok(#(ast.TUnit, state))
    ast.Var(name, span: _) ->
      case dict.get(state.env, name) {
        Ok(#(ty, _linear)) ->
          Ok(#(resolve_named_ty(ty, info), record_use(state, name)))
        Error(_) -> err("unbound variable " <> name, ast.span(0, 0))
      }
    ast.Fn(name:, tparams: _, params:, ret:, body:, span:) -> {
      let #(params, state) =
        list.fold(params, #([], state), fn(acc, param) {
          let ty = case dict.get(dict.new(), param.0) {
            _ -> param.1
          }
          let env = dict.insert(acc.1.env, param.0, #(ty, False))
          #(list.append(acc.0, [param]), State(..acc.1, env:))
        })
      let env = case name {
        Some(n) -> dict.insert(state.env, n, #(fold_fn(params, ret), False))
        None -> state.env
      }
      let state = State(..state, env:)
      use #(body_ty, state) <- result.try(infer(body, info, state))
      use _ <- result.try(unify(body_ty, ret, span))
      Ok(#(fold_fn(params, ret), state))
    }
    ast.Apply(func:, args:, span:) -> {
      use #(func_ty, state) <- result.try(infer(func, info, state))
      apply_many(func_ty, args, info, state, span)
    }
    ast.Let(name:, linear:, ty:, value:, body:, span:) -> {
      // Bind the name before checking the value so recursive values
      // (e.g. a codata literal mentioning itself) can refer to it.
      let state =
        State(..state, env: dict.insert(state.env, name, #(ty, linear)))
      let uses_before = dict.get(state.uses, name)
      use #(value_ty, state) <- result.try(infer(value, info, state))
      use _ <- result.try(unify(value_ty, ty, span))
      use #(body_ty, state) <- result.try(infer(body, info, state))
      case linear {
        True -> {
          let used =
            case dict.get(state.uses, name) {
              Ok(n) -> n
              Error(_) -> 0
            }
            |> fn(n) {
              n
              - case uses_before {
                Ok(prev) -> prev
                Error(_) -> 0
              }
            }
          case used == 1 {
            True -> Ok(#(body_ty, state))
            False ->
              err(
                "linear variable "
                  <> name
                  <> " used "
                  <> int.to_string(used)
                  <> " times, expected exactly 1",
                span,
              )
          }
        }
        False -> Ok(#(body_ty, state))
      }
    }
    ast.If(cond:, then:, else_:, span:) -> {
      use #(cond_ty, state) <- result.try(infer(cond, info, state))
      use _ <- result.try(unify(cond_ty, ast.TBool, span))
      use #(then_ty, state) <- result.try(infer(then, info, state))
      use #(else_ty, state) <- result.try(infer(else_, info, state))
      use _ <- result.try(unify(then_ty, else_ty, span))
      Ok(#(then_ty, state))
    }
    ast.RecordLit(fields:, ..) -> {
      let tys =
        list.fold(fields, Ok(#([], state)), fn(acc, field) {
          case acc {
            Error(e) -> Error(e)
            Ok(#(seen, state)) ->
              case infer(field.1, info, state) {
                Ok(#(ty, state)) ->
                  Ok(#(list.append(seen, [#(field.0, ty)]), state))
                Error(e) -> Error(e)
              }
          }
        })
      case tys {
        Ok(result) -> Ok(#(ast.TRec(result.0), result.1))
        Error(e) -> Error(e)
      }
    }
    ast.Select(expr:, field:, span:) -> {
      use #(base_ty, state) <- result.try(infer(expr, info, state))
      case base_ty {
        ast.TRec(fields:) ->
          case list.find(fields, fn(f) { f.0 == field }) {
            Ok(pair) -> Ok(#(pair.1, state))
            Error(_) -> err("record has no field " <> field, span)
          }
        ast.TCodata(name:) -> select_codata(info, name, field, span, state)
        ast.TVar(name:) ->
          case dict.get(info.codata, name) {
            Ok(_) -> select_codata(info, name, field, span, state)
            // A wildcard type parameter (e.g. the payload of `Node(X)`)
            // can be anything, so selecting a field on it stays a
            // wildcard: generics are shorthands, not parametricity.
            Error(_) -> Ok(#(ast.TVar(name), state))
          }
        _ -> err("field selection on a non-record", span)
      }
    }
    ast.CodataLit(name:, methods:, span:) -> {
      let decl = case dict.get(info.codata, name) {
        Ok(d) -> Ok(d)
        Error(_) -> err("unknown codata " <> name, span)
      }
      use decl <- result.try(decl)
      let tys =
        list.fold(methods, Ok(#([], state)), fn(acc, method) {
          case acc {
            Error(e) -> Error(e)
            Ok(#(seen, state)) ->
              case infer(method.1, info, state) {
                Ok(#(ty, state)) ->
                  Ok(#(list.append(seen, [#(method.0, ty)]), state))
                Error(e) -> Error(e)
              }
          }
        })
      use #(tys, state) <- result.try(tys)
      // Each provided method must match the declared signature.
      let check_methods = fn(acc, method: ast.Method) {
        case acc {
          Error(e) -> Error(e)
          Ok(state) ->
            case list.find(tys, fn(t) { t.0 == method.name }) {
              Ok(pair) ->
                case unify(pair.1, fold_fn(method.args, method.ret), span) {
                  Ok(_) -> Ok(state)
                  Error(e) -> Error(e)
                }
              Error(_) ->
                err(
                  "codata " <> name <> " missing method " <> method.name,
                  span,
                )
            }
        }
      }
      let decl_methods = case decl {
        ast.CodataDecl(methods:, ..) -> methods
        _ -> []
      }
      use state <- result.try(list.fold(decl_methods, Ok(state), check_methods))
      Ok(#(ast.TCodata(name:), state))
    }
    ast.CtorLit(label:, arg:, span:) -> {
      // Qualified `Decl.Ctor` resolves against that declaration only;
      // a bare label keeps first-match semantics across declarations.
      let #(qualifier, short) = case string.split_once(label, ".") {
        Ok(#(decl, ctor)) -> #(Some(decl), ctor)
        Error(Nil) -> #(None, label)
      }
      let found =
        dict.to_list(info.data)
        |> list.fold(None, fn(acc, entry) {
          case acc {
            Some(_) -> acc
            None ->
              case entry.1 {
                ast.DataDecl(ctors:, ..) ->
                  case qualifier {
                    Some(decl) if entry.0 != decl -> None
                    _ ->
                      case list.find(ctors, fn(c) { c.label == short }) {
                        Ok(c) -> Some(c)
                        Error(_) -> None
                      }
                  }
                _ -> None
              }
          }
        })
      case found {
        None -> err("unknown constructor " <> label, span)
        Some(ctor) -> {
          let decl_params = case found_decl_params(info, label) {
            Ok(p) -> p
            Error(_) -> []
          }
          let #(expected, state) = instantiate(ctor.arg, decl_params, state)
          let decl_name =
            list.find_map(dict.to_list(info.data), fn(entry) {
              case entry.1 {
                ast.DataDecl(ctors:, ..) ->
                  case list.any(ctors, fn(c) { c == ctor }) {
                    True -> Ok(entry.0)
                    False -> Error(Nil)
                  }
                _ -> Error(Nil)
              }
            })
            |> result.unwrap(label)
          case arg {
            Some(value) -> {
              use #(value_ty, state) <- result.try(infer(value, info, state))
              use _ <- result.try(unify(value_ty, expected, span))
              Ok(#(ast.TData(decl_name), state))
            }
            None -> {
              case expected {
                ast.TUnit -> Ok(#(ast.TData(decl_name), state))
                _ ->
                  err("constructor " <> label <> " requires an argument", span)
              }
            }
          }
        }
      }
    }
    ast.Case(scrut:, arms:, span:) -> {
      use #(scrut_ty, state) <- result.try(infer(scrut, info, state))
      let decl = case scrut_ty {
        ast.TData(name:) ->
          case dict.get(info.data, name) {
            Ok(d) -> Ok(d)
            Error(_) -> err("unknown data " <> name, span)
          }
        _ -> err("case scrutinee is not a data type", span)
      }
      use decl <- result.try(decl)
      let decl_name = case decl {
        ast.DataDecl(name:, ..) -> name
        _ -> "?"
      }
      let decl_ctors = case decl {
        ast.DataDecl(ctors:, ..) -> ctors
        _ -> []
      }
      let tys =
        list.fold(arms, Ok(#([], state)), fn(acc, arm) {
          case acc {
            Error(e) -> Error(e)
            Ok(#(seen, state)) ->
              case list.find(decl_ctors, fn(c) { c.label == arm.label }) {
                Ok(ctor) -> {
                  let #(arg_ty, state) =
                    instantiate(
                      ctor.arg,
                      decl_params_of(info, decl_name),
                      state,
                    )
                  let env = case arm.binder {
                    Some(b) -> dict.insert(state.env, b, #(arg_ty, False))
                    None -> state.env
                  }
                  let state = State(..state, env:)
                  case infer(arm.body, info, state) {
                    Ok(#(ty, state)) -> Ok(#(list.append(seen, [ty]), state))
                    Error(e) -> Error(e)
                  }
                }
                Error(_) ->
                  err(
                    "no constructor " <> arm.label <> " on data " <> decl_name,
                    span,
                  )
              }
          }
        })
      case tys {
        Error(e) -> Error(e)
        Ok(#([], _state)) -> err("case with no arms", span)
        Ok(#([first, ..rest], state)) ->
          case
            list.fold(rest, Ok(Nil), fn(acc, ty) {
              case acc {
                Ok(_) ->
                  unify(ty, first, span)
                  |> result.map(fn(_) { Nil })
                Error(e) -> Error(e)
              }
            })
          {
            Ok(_) -> Ok(#(first, state))
            Error(e) -> Error(e)
          }
      }
    }
    ast.WithCap(name:, ty:, handler:, body:, span:) -> {
      use #(handler_ty, state) <- result.try(infer(handler, info, state))
      use _ <- result.try(unify(handler_ty, ty, span))
      let state =
        State(..state, env: dict.insert(state.env, name, #(ty, False)))
      infer(body, info, state)
    }
    ast.Bin(op:, left:, right:, span:) -> {
      use #(left_ty, state) <- result.try(infer(left, info, state))
      use #(right_ty, state) <- result.try(infer(right, info, state))
      case op {
        ast.Add | ast.Sub | ast.Mul -> {
          use _ <- result.try(unify(left_ty, ast.TInt, span))
          use _ <- result.try(unify(right_ty, ast.TInt, span))
          Ok(#(ast.TInt, state))
        }
        ast.Lt -> {
          use _ <- result.try(unify(left_ty, ast.TInt, span))
          use _ <- result.try(unify(right_ty, ast.TInt, span))
          Ok(#(ast.TBool, state))
        }
        ast.Eq -> {
          use _ <- result.try(unify(left_ty, right_ty, span))
          Ok(#(ast.TBool, state))
        }
      }
    }
  }
}

fn apply_many(
  func_ty: ast.Ty,
  args: List(ast.Expr),
  info: Info,
  state: State,
  span: ast.Span,
) -> Result(#(ast.Ty, State), CheckError) {
  case args {
    [] -> Ok(#(func_ty, state))
    [arg, ..rest] ->
      case func_ty {
        ast.TFun(from:, to:) -> {
          use #(arg_ty, state) <- result.try(infer(arg, info, state))
          use _ <- result.try(unify(arg_ty, from, span))
          apply_many(to, rest, info, state, span)
        }
        _ -> err("applying a non-function", span)
      }
  }
}

/// Substitute a declaration's type parameters with fresh variables.
/// Generics are shorthands only: each use site gets its own variables.
fn instantiate(
  ty: ast.Ty,
  params: List(String),
  state: State,
) -> #(ast.Ty, State) {
  case ty {
    ast.TVar(name:) ->
      case list.contains(params, name) {
        True -> {
          let fresh_name = "t" <> int.to_string(state.counter)
          #(ast.TVar(fresh_name), State(..state, counter: state.counter + 1))
        }
        False -> #(ty, state)
      }
    ast.TFun(from:, to:) -> {
      let #(from, state) = instantiate(from, params, state)
      let #(to, state) = instantiate(to, params, state)
      #(ast.TFun(from:, to:), state)
    }
    ast.TRec(fields:) -> {
      let #(fields, state) =
        list.fold(fields, #([], state), fn(acc, field) {
          let #(ty, state) = instantiate(field.1, params, acc.1)
          #(list.append(acc.0, [#(field.0, ty)]), state)
        })
      #(ast.TRec(fields:), state)
    }
    _ -> #(ty, state)
  }
}

fn found_decl_params(info: Info, label: String) -> Result(List(String), Nil) {
  let short = case string.split_once(label, ".") {
    Ok(#(_, ctor)) -> ctor
    Error(Nil) -> label
  }
  dict.to_list(info.data)
  |> list.find_map(fn(entry) {
    case entry.1 {
      ast.DataDecl(params:, ctors:, ..) ->
        case list.any(ctors, fn(c) { c.label == short }) {
          True -> Ok(params)
          False -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

fn decl_params_of(info: Info, name: String) -> List(String) {
  case dict.get(info.data, name) {
    Ok(ast.DataDecl(params:, ..)) -> params
    _ -> []
  }
}

fn select_codata(
  info: Info,
  name: String,
  field: String,
  span: ast.Span,
  state: State,
) -> Result(#(ast.Ty, State), CheckError) {
  case dict.get(info.codata, name) {
    Ok(ast.CodataDecl(methods:, ..)) ->
      case list.find(methods, fn(m) { m.name == field }) {
        Ok(method) ->
          Ok(#(fold_fn(method.args, resolve_named_ty(method.ret, info)), state))
        Error(_) -> err("codata " <> name <> " has no method " <> field, span)
      }
    Ok(_) -> err("unknown codata " <> name, span)
    Error(_) -> err("unknown codata " <> name, span)
  }
}

fn fold_fn(params: List(#(String, ast.Ty)), ret: ast.Ty) -> ast.Ty {
  list.fold_right(params, ret, fn(acc, param) {
    ast.TFun(from: param.1, to: acc)
  })
}
