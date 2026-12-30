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
    /// Opaque foreign types (`foreign Handle`), keyed by name.
    foreigns: Dict(String, ast.Decl),
    /// Host capability declarations (`host Host { ... }`), keyed by
    /// name. All host methods flatten onto the single `__seq_host`
    /// record the host installs before evaluation.
    hosts: Dict(String, ast.Decl),
    /// User instances keyed by (class, resolved type args). The
    /// value is the generated dictionary variable name and the decl.
    instances: Dict(#(String, List(ast.Ty)), #(String, ast.Decl)),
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
      ast.ForeignDecl(name:, ..) ->
        Info(..acc, foreigns: dict.insert(acc.foreigns, name, decl))
      ast.HostDecl(name:, ..) ->
        Info(..acc, hosts: dict.insert(acc.hosts, name, decl))
      ast.InstanceDecl(..) -> acc
    }
  }
  let base =
    list.fold(
      decls,
      Info(
        data: dict.new(),
        codata: dict.new(),
        macros: dict.new(),
        foreigns: dict.new(),
        hosts: dict.new(),
        instances: dict.new(),
      ),
      fold,
    )
  // Prelude classes are compiler-baked codata decls. A user-declared
  // class with the same name wins over the baked one.
  let with_prelude =
    list.fold(prelude_classes(), base, fn(acc, decl) {
      case decl {
        ast.CodataDecl(name:, ..) ->
          case dict.has_key(acc.codata, name) {
            True -> acc
            False -> Info(..acc, codata: dict.insert(acc.codata, name, decl))
          }
        _ -> acc
      }
    })
  // Instances: assign each a generated dictionary variable and key
  // it by (class, type args resolved against the declarations).
  let fold_instance = fn(acc: #(Info, Int), decl: ast.Decl) -> #(Info, Int) {
    case decl {
      ast.InstanceDecl(class:, type_args:, ..) -> {
        let dict_name = "__inst_" <> int.to_string(acc.1)
        let key = #(
          class,
          list.map(type_args, fn(ty) { resolve_named_ty(ty, acc.0) }),
        )
        #(
          Info(
            ..acc.0,
            instances: dict.insert(acc.0.instances, key, #(dict_name, decl)),
          ),
          acc.1 + 1,
        )
      }
      _ -> acc
    }
  }
  let #(info, _counter) = list.fold(decls, #(with_prelude, 0), fold_instance)
  info
}

/// The compiler-baked classes, PureScript-Prelude-shaped. Each is
/// ordinary codata: dictionaries are plain codata values, so
/// `Monoid` and `Ring` carry their superclass methods directly
/// rather than inheriting them. `T` is a type parameter like any
/// other generic shorthand.
fn prelude_classes() -> List(ast.Decl) {
  let t = ast.TVar("T")
  let binop = fn(name: String) {
    ast.Method(name:, args: [#("a", t), #("b", t)], ret: t)
  }
  let nullary = fn(name: String) { ast.Method(name:, args: [], ret: t) }
  [
    ast.CodataDecl(name: "Semigroup", params: ["T"], methods: [binop("append")]),
    ast.CodataDecl(name: "Monoid", params: ["T"], methods: [
      nullary("empty"),
      binop("append"),
    ]),
    ast.CodataDecl(name: "Semiring", params: ["T"], methods: [
      binop("add"),
      binop("mul"),
      nullary("zero"),
      nullary("one"),
    ]),
    ast.CodataDecl(name: "Ring", params: ["T"], methods: [
      binop("add"),
      binop("mul"),
      nullary("zero"),
      nullary("one"),
      binop("sub"),
    ]),
  ]
}

/// Whether a class has a primitive (host-built) instance for the
/// given type args, lowered by `lower.builtin_dict`. These are the
/// instances no source declaration can supply.
fn builtin_instance(class: String, type_args: List(ast.Ty)) -> Bool {
  case class {
    "Semigroup" -> type_args == [ast.TInt] || type_args == [ast.TStr]
    "Monoid" -> type_args == [ast.TStr]
    "Semiring" | "Ring" -> type_args == [ast.TInt]
    _ -> False
  }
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
    ast.TForeign(n1), ast.TForeign(n2) if n1 == n2 -> Ok(Nil)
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
    ast.TForeign(name:) -> name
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
  use _ <- result.try(validate_decls(info))
  let #(main, _counter) = expand(program.main, info, 0)
  // Every instance dictionary is pre-bound so instance bodies can
  // dispatch through other instances; the generated lets that give
  // the bindings runtime meaning are wrapped around the checked
  // main expression in dependency order below.
  let base_state =
    State(
      env: dict.fold(info.instances, dict.new(), fn(acc, _key, pair) {
        let #(name, decl) = pair
        let class = case decl {
          ast.InstanceDecl(class:, ..) -> class
          _ -> "?"
        }
        dict.insert(acc, name, #(ast.TCodata(class), False))
      }),
      uses: dict.new(),
      counter: 100,
    )
  use checked_instances <- result.try(check_instance_bodies(info, base_state))
  use ordered <- result.try(order_instances(checked_instances))
  use #(_, _, checked_main) <- result.try(infer(main, info, base_state))
  Ok(#(wrap_instances(ordered, checked_main), zero_arg_methods(info)))
}

/// Host declarations are the one place two declarations can claim
/// the same runtime name: every host method flattens onto the single
/// `__seq_host` record, so method names must be unique across all
/// hosts, and a host or foreign name must not collide with a
/// data/codata declaration (annotations resolve through one table).
fn validate_decls(info: Info) -> Result(Nil, CheckError) {
  let host_methods =
    dict.values(info.hosts)
    |> list.flat_map(fn(decl) {
      case decl {
        ast.HostDecl(methods:, ..) -> list.map(methods, fn(m) { m.name })
        _ -> []
      }
    })
  case
    list.find(list.unique(host_methods), fn(name) {
      list.count(host_methods, fn(other) { other == name }) > 1
    })
  {
    Ok(name) ->
      err(
        "duplicate host method "
          <> name
          <> ": host methods share the __seq_host record",
        ast.span(0, 0),
      )
    Error(_) -> {
      let clash =
        list.find_map(
          list.append(dict.keys(info.foreigns), dict.keys(info.hosts)),
          fn(name) {
            case
              dict.has_key(info.data, name) || dict.has_key(info.codata, name)
            {
              True -> Ok(name)
              False -> Error(Nil)
            }
          },
        )
      case clash {
        Ok(name) ->
          err(
            "foreign/host name " <> name <> " collides with a data/codata type",
            ast.span(0, 0),
          )
        Error(_) -> Ok(Nil)
      }
    }
  }
}

/// Check every user instance as the codata literal it is. The
/// checked literal is the value the generated `let` will bind.
fn check_instance_bodies(
  info: Info,
  base_state: State,
) -> Result(List(#(String, ast.Decl, ast.Expr)), CheckError) {
  list.try_map(dict.values(info.instances), fn(pair) {
    let #(name, decl) = pair
    case decl {
      ast.InstanceDecl(class:, methods:, span:, ..) -> {
        let lit = ast.CodataLit(name: class, methods:, span:)
        let #(expanded, _counter) = expand(lit, info, 0)
        case infer(expanded, info, base_state) {
          Ok(#(_, _, checked)) -> Ok(#(name, decl, checked))
          Error(e) -> Error(e)
        }
      }
      _ -> Error(CheckError("bad instance entry", ast.span(0, 0)))
    }
  })
}

/// Topologically order checked instances so a dictionary is bound
/// before any instance body that dispatches through it. A cycle
/// between instances is a check error, not a runtime surprise.
fn order_instances(
  instances: List(#(String, ast.Decl, ast.Expr)),
) -> Result(List(#(String, ast.Decl, ast.Expr)), CheckError) {
  let by_name =
    dict.from_list(list.map(instances, fn(entry) { #(entry.0, entry) }))
  list.try_fold(dict.keys(by_name), #([], []), fn(acc, name) {
    visit_instance(by_name, name, [], acc.0, acc.1)
  })
  |> result.map(fn(pair) { pair.1 })
}

type InstanceEntry =
  #(String, ast.Decl, ast.Expr)

fn visit_instance(
  by_name: Dict(String, InstanceEntry),
  name: String,
  stack: List(String),
  done: List(String),
  out: List(InstanceEntry),
) -> Result(#(List(String), List(InstanceEntry)), CheckError) {
  case list.contains(done, name) {
    True -> Ok(#(done, out))
    False ->
      case list.contains(stack, name) {
        True -> err("instance cycle involving " <> name, ast.span(0, 0))
        False ->
          case dict.get(by_name, name) {
            Error(_) -> Ok(#(done, out))
            Ok(entry) -> {
              let deps =
                list.filter(dict.keys(by_name), fn(other) {
                  other != name && mentions_var(other, entry.2)
                })
              use #(done, out) <- result.try(
                list.try_fold(deps, #(done, out), fn(acc, dep) {
                  visit_instance(by_name, dep, [name, ..stack], acc.0, acc.1)
                }),
              )
              Ok(#(list.append(done, [name]), list.append(out, [entry])))
            }
          }
      }
  }
}

/// Wrap the checked main expression in one `let` per instance, in
/// dependency order (outermost first).
fn wrap_instances(
  ordered: List(#(String, ast.Decl, ast.Expr)),
  main: ast.Expr,
) -> ast.Expr {
  list.fold_right(ordered, main, fn(acc, entry) {
    let #(name, decl, checked) = entry
    let class = case decl {
      ast.InstanceDecl(class:, ..) -> class
      _ -> "?"
    }
    ast.Let(
      name:,
      linear: False,
      ty: ast.TCodata(class),
      value: checked,
      body: acc,
      span: ast.span(0, 0),
    )
  })
}

/// Does `expr` mention `name` free, respecting inner binders?
fn mentions_var(name: String, expr: ast.Expr) -> Bool {
  case expr {
    ast.Var(n, _) -> n == name
    ast.Fn(name: fn_name, params:, body:, ..) ->
      case list.contains(list.map(params, fn(p) { p.0 }), name) {
        True -> False
        False ->
          case fn_name {
            Some(n) -> n != name && mentions_var(name, body)
            None -> mentions_var(name, body)
          }
      }
    ast.Apply(func:, args:, ..) ->
      mentions_var(name, func)
      || list.any(args, fn(a) { mentions_var(name, a) })
    ast.Let(name: inner, value:, body:, ..) ->
      case inner == name {
        True -> mentions_var(name, value)
        False -> mentions_var(name, value) || mentions_var(name, body)
      }
    ast.If(cond:, then:, else_:, ..) ->
      mentions_var(name, cond)
      || mentions_var(name, then)
      || mentions_var(name, else_)
    ast.Case(scrut:, arms:, ..) ->
      mentions_var(name, scrut)
      || list.any(arms, fn(arm) {
        case arm.binder {
          Some(b) -> b != name && mentions_var(name, arm.body)
          None -> mentions_var(name, arm.body)
        }
      })
    ast.RecordLit(fields:, ..) ->
      list.any(fields, fn(f) { mentions_var(name, f.1) })
    ast.Select(expr:, ..) -> mentions_var(name, expr)
    ast.CodataLit(methods:, ..) ->
      list.any(methods, fn(m) { mentions_var(name, m.1) })
    ast.CtorLit(arg:, ..) ->
      case arg {
        Some(a) -> mentions_var(name, a)
        None -> False
      }
    ast.WithCap(name: inner, handler:, body:, ..) ->
      case inner == name {
        True -> mentions_var(name, handler)
        False -> mentions_var(name, handler) || mentions_var(name, body)
      }
    ast.Bin(left:, right:, ..) ->
      mentions_var(name, left) || mentions_var(name, right)
    ast.BuiltinDict(..) -> False
    _ -> False
  }
}

fn zero_arg_methods(info: Info) -> Dict(String, List(String)) {
  let fold = fn(acc, decl) {
    case decl {
      ast.CodataDecl(name:, methods:, ..) ->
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
  let from_codata = list.fold(program_decls(info), dict.new(), fold)
  // Host methods flatten onto `__seq_host`, and a let-bound alias
  // (`let h: Host = Host`) still annotates as the decl name: key
  // zero-argument host methods under both.
  let host_zero = fn(acc, decl) {
    case decl {
      ast.HostDecl(name:, methods:, ..) -> {
        let zeros =
          list.filter_map(methods, fn(method) {
            case method.args {
              [] -> Ok(method.name)
              _ -> Error(Nil)
            }
          })
        acc
        |> dict.insert(name, zeros)
        |> dict.insert(
          "__seq_host",
          list.unique(list.append(
            case dict.get(acc, "__seq_host") {
              Ok(existing) -> existing
              Error(_) -> []
            },
            zeros,
          )),
        )
      }
      _ -> acc
    }
  }
  list.fold(dict.values(info.hosts), from_codata, host_zero)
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
            False ->
              case dict.has_key(info.foreigns, name) {
                True -> ast.TForeign(name)
                False -> ty
              }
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

/// Check an expression, returning its type, the advanced state and
/// the *rewritten* expression. Rewriting matters for `Bin`:
/// operators dispatch to dictionary method calls, and the caller
/// (elaboration, lowering) only ever sees the desugared form.
fn infer(
  expr: ast.Expr,
  info: Info,
  state: State,
) -> Result(#(ast.Ty, State, ast.Expr), CheckError) {
  case expr {
    ast.IntLit(_, _) -> Ok(#(ast.TInt, state, expr))
    ast.StrLit(_, _) -> Ok(#(ast.TStr, state, expr))
    ast.BoolLit(_, _) -> Ok(#(ast.TBool, state, expr))
    ast.UnitLit(_) -> Ok(#(ast.TUnit, state, expr))
    ast.Var(name, span:) ->
      case dict.get(state.env, name) {
        Ok(#(ty, _linear)) ->
          Ok(#(resolve_named_ty(ty, info), record_use(state, name), expr))
        Error(_) ->
          case dict.has_key(info.hosts, name) {
            // A host name is a constant for the host-supplied
            // record: `Host` and `Host.make()` both go through
            // `__seq_host`, so lowering needs no new IR node.
            True ->
              Ok(#(
                ast.TCodata(name),
                record_use(state, name),
                ast.Var("__seq_host", span),
              ))
            False -> err("unbound variable " <> name, ast.span(0, 0))
          }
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
      use #(body_ty, state, checked_body) <- result.try(infer(body, info, state))
      use _ <- result.try(unify(body_ty, ret, span))
      Ok(#(fold_fn(params, ret), state, ast.Fn(..expr, body: checked_body)))
    }
    ast.Apply(func:, args:, span:) -> {
      use #(func_ty, state, checked_func) <- result.try(infer(func, info, state))
      use #(ty, state, checked_args) <- result.try(apply_many(
        func_ty,
        args,
        info,
        state,
        span,
      ))
      Ok(#(ty, state, ast.Apply(func: checked_func, args: checked_args, span:)))
    }
    ast.Let(name:, linear:, ty:, value:, body:, span:) -> {
      // Bind the name before checking the value so recursive values
      // (e.g. a codata literal mentioning itself) can refer to it.
      let state =
        State(..state, env: dict.insert(state.env, name, #(ty, linear)))
      let uses_before = dict.get(state.uses, name)
      use #(value_ty, state, checked_value) <- result.try(infer(
        value,
        info,
        state,
      ))
      use _ <- result.try(unify(value_ty, ty, span))
      use #(body_ty, state, checked_body) <- result.try(infer(body, info, state))
      let rebuilt =
        ast.Let(
          name:,
          linear:,
          ty:,
          value: checked_value,
          body: checked_body,
          span:,
        )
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
            True -> Ok(#(body_ty, state, rebuilt))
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
        False -> Ok(#(body_ty, state, rebuilt))
      }
    }
    ast.If(cond:, then:, else_:, span:) -> {
      use #(cond_ty, state, checked_cond) <- result.try(infer(cond, info, state))
      use _ <- result.try(unify(cond_ty, ast.TBool, span))
      use #(then_ty, state, checked_then) <- result.try(infer(then, info, state))
      use #(else_ty, state, checked_else) <- result.try(infer(
        else_,
        info,
        state,
      ))
      use _ <- result.try(unify(then_ty, else_ty, span))
      Ok(#(
        then_ty,
        state,
        ast.If(
          cond: checked_cond,
          then: checked_then,
          else_: checked_else,
          span:,
        ),
      ))
    }
    ast.RecordLit(fields:, span:) -> {
      let checked =
        list.fold(fields, Ok(#([], state)), fn(acc, field) {
          case acc {
            Error(e) -> Error(e)
            Ok(#(seen, state)) ->
              case infer(field.1, info, state) {
                Ok(#(ty, state, checked)) ->
                  Ok(#(list.append(seen, [#(field.0, #(ty, checked))]), state))
                Error(e) -> Error(e)
              }
          }
        })
      case checked {
        Ok(#(seen, state)) ->
          Ok(#(
            ast.TRec(list.map(seen, fn(pair) { #(pair.0, pair.1.0) })),
            state,
            ast.RecordLit(
              fields: list.map(seen, fn(pair) { #(pair.0, pair.1.1) }),
              span:,
            ),
          ))
        Error(e) -> Error(e)
      }
    }
    ast.Select(expr:, field:, span:) -> {
      use #(base_ty, state, checked_base) <- result.try(infer(expr, info, state))
      case base_ty {
        ast.TForeign(name:) ->
          err(
            "foreign handle "
              <> name
              <> " is opaque: no field selection; use a host method",
            span,
          )
        ast.TCodata(name:) ->
          case dict.has_key(info.hosts, name) {
            True ->
              result.map(select_host(info, name, field, span, state), fn(pair) {
                #(pair.0, pair.1, ast.Select(expr: checked_base, field:, span:))
              })
            False ->
              result.map(
                select_codata(info, name, field, span, state),
                fn(pair) {
                  #(
                    pair.0,
                    pair.1,
                    ast.Select(expr: checked_base, field:, span:),
                  )
                },
              )
          }
        ast.TRec(fields:) ->
          case list.find(fields, fn(f) { f.0 == field }) {
            Ok(pair) ->
              Ok(#(pair.1, state, ast.Select(expr: checked_base, field:, span:)))
            Error(_) -> err("record has no field " <> field, span)
          }
        ast.TVar(name:) ->
          case dict.has_key(info.hosts, name) {
            True ->
              result.map(select_host(info, name, field, span, state), fn(pair) {
                #(pair.0, pair.1, ast.Select(expr: checked_base, field:, span:))
              })
            False ->
              case dict.get(info.codata, name) {
                Ok(_) ->
                  result.map(
                    select_codata(info, name, field, span, state),
                    fn(pair) {
                      #(
                        pair.0,
                        pair.1,
                        ast.Select(expr: checked_base, field:, span:),
                      )
                    },
                  )
                // A wildcard type parameter (e.g. the payload of
                // `Node(X)`) can be anything, so selecting a field
                // on it stays a wildcard: generics are shorthands,
                // not parametricity.
                Error(_) ->
                  Ok(#(
                    ast.TVar(name),
                    state,
                    ast.Select(expr: checked_base, field:, span:),
                  ))
              }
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
      let checked =
        list.fold(methods, Ok(#([], state)), fn(acc, method) {
          case acc {
            Error(e) -> Error(e)
            Ok(#(seen, state)) ->
              case infer(method.1, info, state) {
                Ok(#(ty, state, checked_method)) ->
                  Ok(#(
                    list.append(seen, [#(method.0, #(ty, checked_method))]),
                    state,
                  ))
                Error(e) -> Error(e)
              }
          }
        })
      use #(seen, state) <- result.try(checked)
      // Each provided method must match the declared signature.
      let check_methods = fn(acc, method: ast.Method) {
        case acc {
          Error(e) -> Error(e)
          Ok(state) ->
            case list.find(seen, fn(t) { t.0 == method.name }) {
              Ok(pair) ->
                case unify(pair.1.0, fold_fn(method.args, method.ret), span) {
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
      use checked_state <- result.try(list.fold(
        decl_methods,
        Ok(state),
        check_methods,
      ))
      Ok(#(
        ast.TCodata(name:),
        checked_state,
        ast.CodataLit(
          name:,
          methods: list.map(seen, fn(pair) { #(pair.0, pair.1.1) }),
          span:,
        ),
      ))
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
        None ->
          // A bare host name (`Host`) parses as a constructor
          // literal; it is the `__seq_host` record constant
          // instead. A host name with arguments (`Host(x)`) keeps
          // the ordinary unknown-constructor diagnostic.
          case arg, dict.get(info.hosts, label) {
            None, Ok(_) ->
              Ok(#(ast.TCodata(label), state, ast.Var("__seq_host", span)))
            _, _ -> err("unknown constructor " <> label, span)
          }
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
              use #(value_ty, state, checked_value) <- result.try(infer(
                value,
                info,
                state,
              ))
              use _ <- result.try(unify(value_ty, expected, span))
              Ok(#(
                ast.TData(decl_name),
                state,
                ast.CtorLit(label:, arg: Some(checked_value), span:),
              ))
            }
            None -> {
              case expected {
                ast.TUnit -> Ok(#(ast.TData(decl_name), state, expr))
                _ ->
                  err("constructor " <> label <> " requires an argument", span)
              }
            }
          }
        }
      }
    }
    ast.Case(scrut:, arms:, span:) -> {
      use #(scrut_ty, state, checked_scrut) <- result.try(infer(
        scrut,
        info,
        state,
      ))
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
      let checked =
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
                    Ok(#(ty, state, checked_body)) ->
                      Ok(#(
                        list.append(seen, [
                          #(ty, ast.Arm(..arm, body: checked_body)),
                        ]),
                        state,
                      ))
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
      case checked {
        Error(e) -> Error(e)
        Ok(#([], _state)) -> err("case with no arms", span)
        Ok(#([first, ..rest], state)) ->
          case
            list.fold(rest, Ok(Nil), fn(acc, entry) {
              case acc {
                Ok(_) ->
                  unify(entry.0, first.0, span)
                  |> result.map(fn(_) { Nil })
                Error(e) -> Error(e)
              }
            })
          {
            Ok(_) ->
              Ok(#(
                first.0,
                state,
                ast.Case(
                  scrut: checked_scrut,
                  arms: list.map([first, ..rest], fn(entry) { entry.1 }),
                  span:,
                ),
              ))
            Error(e) -> Error(e)
          }
      }
    }
    ast.WithCap(name:, ty:, handler:, body:, span:) -> {
      use #(handler_ty, state, checked_handler) <- result.try(infer(
        handler,
        info,
        state,
      ))
      use _ <- result.try(unify(handler_ty, ty, span))
      let state =
        State(..state, env: dict.insert(state.env, name, #(ty, False)))
      use #(body_ty, state, checked_body) <- result.try(infer(body, info, state))
      Ok(#(
        body_ty,
        state,
        ast.WithCap(
          name:,
          ty:,
          handler: checked_handler,
          body: checked_body,
          span:,
        ),
      ))
    }
    ast.Bin(op:, left:, right:, span:) -> {
      use #(left_ty, state, checked_left) <- result.try(infer(left, info, state))
      use #(right_ty, state, checked_right) <- result.try(infer(
        right,
        info,
        state,
      ))
      case op {
        // Arithmetic and concatenation are codata-dictionary
        // dispatches: `+`/`*` go through Semiring, `-` through Ring,
        // `<>` through Semigroup. The checked form is a method call
        // on a dictionary value, so lowering never sees a Bin for
        // these operators.
        ast.Add ->
          dispatch_op(
            "Semiring",
            "add",
            left_ty,
            right_ty,
            checked_left,
            checked_right,
            info,
            state,
            span,
          )
        ast.Sub ->
          dispatch_op(
            "Ring",
            "sub",
            left_ty,
            right_ty,
            checked_left,
            checked_right,
            info,
            state,
            span,
          )
        ast.Mul ->
          dispatch_op(
            "Semiring",
            "mul",
            left_ty,
            right_ty,
            checked_left,
            checked_right,
            info,
            state,
            span,
          )
        ast.Concat ->
          dispatch_op(
            "Semigroup",
            "append",
            left_ty,
            right_ty,
            checked_left,
            checked_right,
            info,
            state,
            span,
          )
        ast.Lt -> {
          use _ <- result.try(unify(left_ty, ast.TInt, span))
          use _ <- result.try(unify(right_ty, ast.TInt, span))
          Ok(#(
            ast.TBool,
            state,
            ast.Bin(op:, left: checked_left, right: checked_right, span:),
          ))
        }
        ast.Eq -> {
          use _ <- result.try(unify(left_ty, right_ty, span))
          Ok(#(
            ast.TBool,
            state,
            ast.Bin(op:, left: checked_left, right: checked_right, span:),
          ))
        }
      }
    }
    ast.BuiltinDict(..) ->
      // Only the checker produces these; a wildcard type keeps any
      // accidental re-inference from failing.
      Ok(#(ast.TVar("__builtin"), state, expr))
  }
}

/// Desugar a binary operator to a dictionary method call. Operand
/// types must unify; then a user instance wins (an exact class
/// match first, then a subclass instance — a `Monoid` dictionary
/// carries `append`, so it answers a `Semigroup` lookup), a
/// primitive instance falls back to `BuiltinDict`, and anything
/// else is a check error naming the missing class.
fn dispatch_op(
  class: String,
  method: String,
  left_ty: ast.Ty,
  right_ty: ast.Ty,
  checked_left: ast.Expr,
  checked_right: ast.Expr,
  info: Info,
  state: State,
  span: ast.Span,
) -> Result(#(ast.Ty, State, ast.Expr), CheckError) {
  use _ <- result.try(unify(left_ty, right_ty, span))
  let operand = resolve_named_ty(left_ty, info)
  let call = fn(dict: ast.Expr) {
    ast.Apply(
      func: ast.Select(expr: dict, field: method, span:),
      args: [checked_left, checked_right],
      span:,
    )
  }
  let find_user = fn(classes: List(String)) -> Result(#(String, ast.Decl), Nil) {
    list.find_map(classes, fn(name) {
      dict.get(info.instances, #(name, [operand]))
    })
  }
  case find_user([class, ..subclasses(class)]) {
    Ok(#(dict_name, _decl)) ->
      Ok(#(operand, state, call(ast.Var(dict_name, span))))
    Error(_) ->
      case builtin_instance(class, [operand]) {
        True ->
          Ok(#(
            operand,
            state,
            call(ast.BuiltinDict(class:, type_args: [operand], span:)),
          ))
        False ->
          err(
            "no "
              <> class
              <> " instance for "
              <> ty_text(operand)
              <> ": declare `instance "
              <> class
              <> "<...>`",
            span,
          )
      }
  }
}

fn apply_many(
  func_ty: ast.Ty,
  args: List(ast.Expr),
  info: Info,
  state: State,
  span: ast.Span,
) -> Result(#(ast.Ty, State, List(ast.Expr)), CheckError) {
  case args {
    [] -> Ok(#(func_ty, state, []))
    [arg, ..rest] ->
      case func_ty {
        ast.TFun(from:, to:) -> {
          use #(arg_ty, state, checked_arg) <- result.try(infer(
            arg,
            info,
            state,
          ))
          use _ <- result.try(unify(arg_ty, from, span))
          use #(ty, state, checked_rest) <- result.try(apply_many(
            to,
            rest,
            info,
            state,
            span,
          ))
          Ok(#(ty, state, [checked_arg, ..checked_rest]))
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

/// Like `select_codata`, but for a `host` declaration: argument and
/// return types resolve against the declarations, so a foreign-handle
/// argument is checked strictly instead of unifying as a wildcard.
fn select_host(
  info: Info,
  name: String,
  field: String,
  span: ast.Span,
  state: State,
) -> Result(#(ast.Ty, State), CheckError) {
  case dict.get(info.hosts, name) {
    Ok(ast.HostDecl(methods:, ..)) ->
      case list.find(methods, fn(m) { m.name == field }) {
        Ok(method) ->
          Ok(#(
            fold_fn(
              list.map(method.args, fn(arg) {
                #(arg.0, resolve_named_ty(arg.1, info))
              }),
              resolve_named_ty(method.ret, info),
            ),
            state,
          ))
        Error(_) -> err("host " <> name <> " has no method " <> field, span)
      }
    _ -> err("unknown host " <> name, span)
  }
}

/// Subclasses whose instances may serve a dispatch for `class`:
/// class shapes are flattened, so a subclass dictionary carries
/// every superclass method, and looking it up under the superclass
/// name is sound. Only the two edges of the prelude hierarchy.
fn subclasses(class: String) -> List(String) {
  case class {
    "Semigroup" -> ["Monoid"]
    "Semiring" -> ["Ring"]
    _ -> []
  }
}

fn fold_fn(params: List(#(String, ast.Ty)), ret: ast.Ty) -> ast.Ty {
  list.fold_right(params, ret, fn(acc, param) {
    ast.TFun(from: param.1, to: acc)
  })
}
