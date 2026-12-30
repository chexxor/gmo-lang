import flux/ast
import flux/diagnostics.{type CompileError}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string

/// Refinement checking, between `flux/check` and `flux/lower`.
///
/// Liquid-style refinements `{T | pred}` on `def` signatures are
/// checked here and erased afterwards: `flux/lower` unwraps
/// `TRefined` to its base type, and IR has no type nodes at all.
///
/// The fragment is decidable *by construction* (see
/// notes/flux-feature-mapping.md): linear integer arithmetic,
/// uninterpreted-function equality, and structural measures over
/// plain variables. The decision procedure is affine-form abstract
/// interpretation - no search, no fixpoint, no solver call:
///
///   * every Int variable is tracked as an affine form over the
///     def's parameters, so `v >= x` proves for `!int_add(x, 1)`
///     (correlation is preserved, unlike plain intervals);
///   * parameter refinements contribute interval bounds for base
///     variables; a linear form is decided by evaluating its
///     interval and testing the relevant endpoint;
///   * equality over other values uses literal bindings only.
///
/// Anything outside the fragment (nonlinear terms, division,
/// quantifiers, non-structural measures) is rejected with a
/// diagnostic naming the construct. A valid refinement that the
/// abstraction cannot prove is also rejected ("cannot prove") -
/// the checker is sound and total, never hangs, never guesses.
pub fn refine(program: ast.Program) -> Result(ast.Program, CompileError) {
  let ast.Program(decls, _) = program
  use _ <- result.try(validate_types(decls))
  use _ <- result.try(check_defs(decls))
  Ok(program)
}

fn err(message: String) -> Result(Nil, CompileError) {
  Error(diagnostics.RefinementError(message))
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

// ---------------------------------------------------------------------
// Phase 1: fragment validation over every refinement in the program.
// ---------------------------------------------------------------------

fn validate_types(decls: List(ast.Decl)) -> Result(Nil, CompileError) {
  chain(list.map(decls, validate_decl))
}

fn validate_decl(decl: ast.Decl) -> Result(Nil, CompileError) {
  case decl {
    ast.DefDecl(_, params, ret, _, _) ->
      chain(
        list.flatten([
          list.map(params, fn(p) { validate_ty(p.1) }),
          case ret {
            Some(ret_ty) -> [validate_ty(ret_ty)]
            None -> []
          },
        ]),
      )
    ast.DataDecl(_, _, ctors) ->
      chain(list.flatten(list.map(ctors, fn(c) { list.map(c.1, validate_ty) })))
    ast.EffDecl(_, ops) -> validate_ops(ops)
    ast.ClassDecl(_, _, methods) -> validate_ops(methods)
    ast.InstanceDecl(_, for_type, _) -> validate_ty(for_type)
    ast.ConstraintDecl(_) -> Ok(Nil)
  }
}

fn validate_ops(
  ops: List(#(String, List(#(String, ast.Ty)), ast.Ty)),
) -> Result(Nil, CompileError) {
  chain(
    list.flatten(
      list.map(ops, fn(op) {
        list.flatten([
          list.map(op.1, fn(p) { validate_ty(p.1) }),
          [validate_ty(op.2)],
        ])
      }),
    ),
  )
}

fn validate_ty(ty: ast.Ty) -> Result(Nil, CompileError) {
  case ty {
    ast.TRefined(base, pred) ->
      chain([validate_refinement(pred), validate_ty(base)])
    ast.TFun(from, to, _) -> chain([validate_ty(from), validate_ty(to)])
    ast.TRec(fields, _) -> chain(list.map(fields, fn(f) { validate_ty(f.1) }))
    ast.TData(_, params) -> chain(list.map(params, validate_ty))
    _ -> Ok(Nil)
  }
}

fn validate_refinement(pred: ast.Refinement) -> Result(Nil, CompileError) {
  case pred {
    ast.RQuant(quant, _, _, _) ->
      err(
        "refinement outside decidable fragment: quantified refinement "
        <> quant
        <> "; only unquantified linear predicates are supported",
      )
    ast.RDiv(_, _) | ast.RMod(_, _) ->
      err(
        "refinement outside decidable fragment: division/modulo are "
        <> "not supported; use linear integer arithmetic only",
      )
    ast.RMul(a, b) ->
      case is_literal(a), is_literal(b) {
        True, _ -> validate_refinement(b)
        _, True -> validate_refinement(a)
        _, _ ->
          err(
            "refinement outside decidable fragment: nonlinear term "
            <> "(variable multiplied by variable); only linear "
            <> "integer arithmetic is supported",
          )
      }
    ast.RMeasure(name, arg) ->
      case name, arg {
        "len", ast.RVar(_) | "size", ast.RVar(_) -> Ok(Nil)
        _, ast.RVar(_) ->
          err("refinement outside decidable fragment: unknown measure " <> name)
        _, _ ->
          err(
            "refinement outside decidable fragment: measure "
            <> name
            <> " applied to a non-structural term; measures apply to "
            <> "plain variables only",
          )
      }
    ast.RAnd(a, b) | ast.ROr(a, b) ->
      chain([validate_refinement(a), validate_refinement(b)])
    ast.RNot(inner) -> validate_refinement(inner)
    ast.RCmp(_, l, r) -> chain([validate_refinement(l), validate_refinement(r)])
    ast.RAdd(a, b) | ast.RSub(a, b) ->
      chain([validate_refinement(a), validate_refinement(b)])
    ast.RVar(_) | ast.RLit(_) | ast.RStr(_) | ast.RBool(_) | ast.RTrue ->
      Ok(Nil)
  }
}

fn is_literal(ref: ast.Refinement) -> Bool {
  case ref {
    ast.RLit(_) -> True
    _ -> False
  }
}

// ---------------------------------------------------------------------
// Phase 2: check each `def` body against its refinements.
// ---------------------------------------------------------------------

fn check_defs(decls: List(ast.Decl)) -> Result(Nil, CompileError) {
  chain(
    list.filter_map(decls, fn(d) {
      case d {
        ast.DefDecl(name, params, ret, _, body) ->
          Ok(check_def(name, params, ret, body))
        _ -> Error(Nil)
      }
    }),
  )
}

fn check_def(
  name: String,
  params: List(#(String, ast.Ty)),
  ret: Option(ast.Ty),
  body: ast.Expr,
) -> Result(Nil, CompileError) {
  let bounds = bounds_from_params(params)
  let env = list.map(params, fn(p) { #(p.0, Known(form_var(p.0))) })
  let #(result, lits0) = analyze(body, env, [])
  // A literal body binds `v` for uninterpreted-function equality.
  let lits = case body {
    ast.Int(n) -> bind_lit2("v", "int:" <> int.to_string(n), lits0)
    ast.Str(s) -> bind_lit2("v", "str:" <> s, lits0)
    ast.Bool(b) -> bind_lit2("v", "bool:" <> bool_to_string(b), lits0)
    _ -> lits0
  }
  let ret_env = case result {
    Known(form) -> list.append(env, [pair("v", Known(form))])
    Unknown -> env
  }
  case ret {
    Some(ast.TRefined(_, pred)) ->
      case prove(pred, ret_env, bounds, lits) {
        Ok(_) -> Ok(Nil)
        Error(message) ->
          err("refinement on return of '" <> name <> "': " <> message)
      }
    _ -> Ok(Nil)
  }
}

/// Bounds on base variables from top-level conjuncts of parameter
/// refinements (`x >= 0`, `len(xs) < 10`). Other conjuncts are still
/// fragment-validated and may be proved at return-check time; they
/// just do not contribute bounds.
fn bounds_from_params(params: List(#(String, ast.Ty))) -> Bounds {
  list.flatten(
    list.filter_map(params, fn(p) {
      case p.1 {
        ast.TRefined(_, pred) ->
          Ok(list.filter_map(split_conjuncts(pred), bound_from_cmp))
        _ -> Error(Nil)
      }
    }),
  )
}

fn split_conjuncts(pred: ast.Refinement) -> List(ast.Refinement) {
  case pred {
    ast.RAnd(a, b) -> list.append(split_conjuncts(a), split_conjuncts(b))
    _ -> [pred]
  }
}

/// One comparison `var OP lit` (or flipped) -> a bounds entry.
/// Measures appear as `len(x)` and are keyed like that.
fn bound_from_cmp(pred: ast.Refinement) -> Result(#(String, Interval), Nil) {
  case pred {
    ast.RCmp(op, ast.RVar(name), ast.RLit(n)) -> bound_entry(name, op, n)
    ast.RCmp(op, ast.RLit(n), ast.RVar(name)) ->
      bound_from_cmp(ast.RCmp(flip_op(op), ast.RVar(name), ast.RLit(n)))
    ast.RCmp(op, ast.RMeasure(_, ast.RVar(name)), ast.RLit(n)) ->
      bound_entry("len(" <> name <> ")", op, n)
    ast.RCmp(op, ast.RLit(n), ast.RMeasure(_, ast.RVar(name))) ->
      bound_from_cmp(ast.RCmp(
        flip_op(op),
        ast.RMeasure("len", ast.RVar(name)),
        ast.RLit(n),
      ))
    _ -> Error(Nil)
  }
}

fn bound_entry(
  name: String,
  op: String,
  n: Int,
) -> Result(#(String, Interval), Nil) {
  case op {
    ">=" -> Ok(#(name, #(Some(n), None)))
    ">" -> Ok(#(name, #(Some(n + 1), None)))
    "<=" -> Ok(#(name, #(None, Some(n))))
    "<" -> Ok(#(name, #(None, Some(n - 1))))
    "==" -> Ok(#(name, #(Some(n), Some(n))))
    _ -> Error(Nil)
  }
}

fn flip_op(op: String) -> String {
  case op {
    "<" -> ">"
    "<=" -> ">="
    ">" -> "<"
    ">=" -> "<="
    _ -> op
  }
}

// ---------------------------------------------------------------------
// Abstract interpretation over Int-valued expressions.
// ---------------------------------------------------------------------

/// Affine form: `sum coeff * var + const`.
type Form {
  Form(coeffs: List(#(String, Int)), k: Int)
}

type AbsVal {
  Known(Form)
  Unknown
}

/// Variable -> abstract value (Int vars and `len(x)` pseudo-vars).
type Env =
  List(#(String, AbsVal))

/// Variable -> literal key for uninterpreted-function equality.
type Lits =
  List(#(String, String))

/// Interval with None = unbounded on that side.
type Interval =
  #(Option(Int), Option(Int))

/// Variable -> interval bounds for base variables.
type Bounds =
  List(#(String, Interval))

fn pair(a: a, b: b) -> #(a, b) {
  #(a, b)
}

fn form_var(name: String) -> Form {
  Form([#(name, 1)], 0)
}

fn form_const(n: Int) -> Form {
  Form([], n)
}

fn const_of(form: Form) -> Option(Int) {
  case form.coeffs {
    [] -> Some(form.k)
    _ -> None
  }
}

fn analyze(expr: ast.Expr, env: Env, lits: Lits) -> #(AbsVal, Lits) {
  case expr {
    ast.Int(n) -> #(Known(form_const(n)), lits)
    ast.Str(_) -> #(Unknown, lits)
    ast.Bool(_) -> #(Unknown, lits)
    ast.Unit -> #(Unknown, lits)
    ast.Var(name) -> #(env_lookup(env, name), lits)
    ast.Let(name, value, body) -> {
      let #(value_abs, lits1) = analyze(value, env, lits)
      let env1 = list.prepend(env, #(name, value_abs))
      let lits2 = case value {
        ast.Int(n) -> bind_lit2(name, "int:" <> int.to_string(n), lits1)
        ast.Str(s) -> bind_lit2(name, "str:" <> s, lits1)
        ast.Bool(b) -> bind_lit2(name, "bool:" <> bool_to_string(b), lits1)
        _ -> lits1
      }
      analyze(body, env1, lits2)
    }
    ast.If(_, then_, else_) -> {
      let #(then_abs, lits1) = analyze(then_, env, lits)
      let #(else_abs, lits2) = analyze(else_, env, lits1)
      #(join_abs(then_abs, else_abs), lits2)
    }
    ast.Match(subject, cases) -> analyze_match(subject, cases, env, lits)
    ast.Builtin("int_add", [a, b]) ->
      analyze_binop(a, b, env, lits, fn(x, y) { form_add(x, y) })
    ast.Builtin("int_subtract", [a, b]) ->
      analyze_binop(a, b, env, lits, fn(x, y) { form_sub(x, y) })
    ast.Builtin("int_multiply", [a, b]) -> analyze_scale(a, b, env, lits)
    _ -> #(Unknown, lits)
  }
}

fn bind_lit2(name: String, key: String, lits: Lits) -> Lits {
  list.prepend(lits, #(name, key))
}

fn analyze_binop(
  a: ast.Expr,
  b: ast.Expr,
  env: Env,
  lits: Lits,
  op: fn(Form, Form) -> Form,
) -> #(AbsVal, Lits) {
  let #(a_abs, lits1) = analyze(a, env, lits)
  let #(b_abs, lits2) = analyze(b, env, lits1)
  case a_abs, b_abs {
    Known(fa), Known(fb) -> #(Known(op(fa, fb)), lits2)
    _, _ -> #(Unknown, lits2)
  }
}

fn analyze_scale(
  a: ast.Expr,
  b: ast.Expr,
  env: Env,
  lits: Lits,
) -> #(AbsVal, Lits) {
  let #(a_abs, lits1) = analyze(a, env, lits)
  let #(b_abs, lits2) = analyze(b, env, lits1)
  case a_abs, b_abs {
    Known(fa), Known(fb) ->
      case const_of(fa), const_of(fb) {
        Some(k), _ -> #(Known(form_scale(fb, k)), lits2)
        _, Some(k) -> #(Known(form_scale(fa, k)), lits2)
        _, _ -> #(Unknown, lits2)
      }
    _, _ -> #(Unknown, lits2)
  }
}

/// Branch join: identical forms stay, anything else widens to top.
/// Sound - a join that cannot be represented exactly is Unknown.
fn join_abs(a: AbsVal, b: AbsVal) -> AbsVal {
  case a, b {
    Known(fa), Known(fb) ->
      case form_equal(fa, fb) {
        True -> Known(fa)
        False -> Unknown
      }
    _, _ -> Unknown
  }
}

fn analyze_match(
  subject: ast.Expr,
  cases: List(#(ast.Pattern, ast.Expr)),
  env: Env,
  lits: Lits,
) -> #(AbsVal, Lits) {
  let #(subject_abs, lits1) = analyze(subject, env, lits)
  case cases {
    [] -> #(Unknown, lits1)
    [first, ..rest] -> {
      let #(initial, initial_lits) =
        analyze_case(first, subject, subject_abs, env, lits1)
      list.fold(rest, #(initial, initial_lits), fn(acc, c) {
        let #(result, lits2) = analyze_case(c, subject, subject_abs, env, acc.1)
        #(join_abs(acc.0, result), lits2)
      })
    }
  }
}

fn analyze_case(
  c: #(ast.Pattern, ast.Expr),
  subject: ast.Expr,
  subject_abs: AbsVal,
  env: Env,
  lits: Lits,
) -> #(AbsVal, Lits) {
  let #(branch_env, branch_lits) =
    refine_env_by_pattern(c.0, subject, subject_abs, env, lits)
  analyze(c.1, branch_env, branch_lits)
}

/// Path sensitivity for matches on variables: a `PInt` case binds
/// the scrutinee to that constant; literal patterns record EUF
/// bindings; variable patterns adopt the subject's form.
fn refine_env_by_pattern(
  pattern: ast.Pattern,
  subject: ast.Expr,
  subject_abs: AbsVal,
  env: Env,
  lits: Lits,
) -> #(Env, Lits) {
  case subject, pattern {
    ast.Var(name), ast.PInt(n) -> #(
      list.prepend(env, #(name, Known(form_const(n)))),
      lits,
    )
    ast.Var(name), ast.PStr(s) -> #(env, bind_lit2(name, "str:" <> s, lits))
    ast.Var(name), ast.PBool(b) -> #(
      env,
      bind_lit2(name, "bool:" <> bool_to_string(b), lits),
    )
    _, ast.PVar(name) -> #(list.prepend(env, #(name, subject_abs)), lits)
    _, ast.PCtor(_, args) -> #(
      list.fold(args, env, fn(e, arg) { list.prepend(e, #(arg, Unknown)) }),
      lits,
    )
    _, ast.PList(items) -> {
      let names = list.flatten(list.map(items, pattern_vars))
      #(
        list.fold(names, env, fn(e, n) { list.prepend(e, #(n, Unknown)) }),
        lits,
      )
    }
    _, _ -> #(env, lits)
  }
}

fn pattern_vars(pattern: ast.Pattern) -> List(String) {
  case pattern {
    ast.PCtor(_, args) -> args
    ast.PVar(name) -> [name]
    ast.PList(items) -> list.flatten(list.map(items, pattern_vars))
    _ -> []
  }
}

fn env_lookup(env: Env, name: String) -> AbsVal {
  case list.key_find(env, name) {
    Ok(abs) -> abs
    Error(_) -> Unknown
  }
}

// ---------------------------------------------------------------------
// Form arithmetic.
// ---------------------------------------------------------------------

fn form_add(a: Form, b: Form) -> Form {
  Form(list.flatten([a.coeffs, b.coeffs]) |> merge_coeffs, a.k + b.k)
}

fn form_sub(a: Form, b: Form) -> Form {
  form_add(a, form_scale(b, -1))
}

fn form_scale(f: Form, k: Int) -> Form {
  Form(list.map(f.coeffs, fn(c) { #(c.0, c.1 * k) }), f.k * k)
}

fn merge_coeffs(coeffs: List(#(String, Int))) -> List(#(String, Int)) {
  list.fold(coeffs, [], fn(acc, c) {
    case list.key_find(acc, c.0) {
      Ok(existing) ->
        list.map(acc, fn(e) {
          case e.0 == c.0 {
            True -> #(e.0, existing + c.1)
            False -> e
          }
        })
      Error(_) -> list.prepend(acc, c)
    }
  })
  |> list.filter(fn(c) { c.1 != 0 })
}

fn form_equal(a: Form, b: Form) -> Bool {
  a.k == b.k && list.sort(a.coeffs, coeff_cmp) == list.sort(b.coeffs, coeff_cmp)
}

fn coeff_cmp(a: #(String, Int), b: #(String, Int)) -> order.Order {
  string.compare(a.0, b.0)
}

/// Replace each variable in `form` by its affine form; unbound
/// variables stay as themselves (unbounded base variables).
fn subst(form: Form, env: Env) -> Form {
  list.fold(form.coeffs, form_const(form.k), fn(acc, c) {
    case env_lookup(env, c.0) {
      Known(f) -> form_add(acc, form_scale(f, c.1))
      Unknown -> form_add(acc, Form([#(c.0, c.1)], 0))
    }
  })
}

/// Interval of a (substituted) form under base-variable bounds.
/// A negative coefficient flips which bound contributes to the
/// low/high end.
fn form_interval(form: Form, bounds: Bounds) -> Interval {
  list.fold(form.coeffs, #(Some(form.k), Some(form.k)), fn(acc, c) {
    let bound = case list.key_find(bounds, c.0) {
      Ok(b) -> b
      Error(_) -> #(None, None)
    }
    let #(lo_contrib, hi_contrib) = case c.1 >= 0 {
      True -> #(scale_bound(bound.0, c.1), scale_bound(bound.1, c.1))
      False -> #(scale_bound(bound.1, c.1), scale_bound(bound.0, c.1))
    }
    #(add_bound(acc.0, lo_contrib), add_bound(acc.1, hi_contrib))
  })
}

fn scale_bound(bound: Option(Int), k: Int) -> Option(Int) {
  case bound {
    Some(n) -> Some(n * k)
    None -> None
  }
}

fn add_bound(a: Option(Int), b: Option(Int)) -> Option(Int) {
  case a, b {
    Some(x), Some(y) -> Some(x + y)
    _, _ -> None
  }
}

// ---------------------------------------------------------------------
// Proving predicates.
// ---------------------------------------------------------------------

fn prove(
  pred: ast.Refinement,
  env: Env,
  bounds: Bounds,
  lits: Lits,
) -> Result(Nil, String) {
  case pred {
    ast.RTrue -> Ok(Nil)
    ast.RAnd(a, b) ->
      case prove(a, env, bounds, lits) {
        Ok(_) -> prove(b, env, bounds, lits)
        Error(e) -> Error(e)
      }
    ast.ROr(a, b) ->
      case prove(a, env, bounds, lits) {
        Ok(_) -> Ok(Nil)
        Error(_) -> prove(b, env, bounds, lits)
      }
    ast.RNot(inner) ->
      case inner {
        ast.RCmp(op, l, r) -> prove_cmp(flip_op(op), l, r, env, bounds, lits)
        _ -> Error("cannot prove negated predicate: " <> render(pred))
      }
    ast.RCmp(op, l, r) -> prove_cmp(op, l, r, env, bounds, lits)
    ast.RVar(_) | ast.RStr(_) | ast.RBool(_) | ast.RLit(_) ->
      Error(
        "refinement outside decidable fragment: bare value "
        <> render(pred)
        <> " is not a predicate; use a comparison",
      )
    ast.RAdd(_, _)
    | ast.RSub(_, _)
    | ast.RMul(_, _)
    | ast.RDiv(_, _)
    | ast.RMod(_, _)
    | ast.RMeasure(_, _) ->
      Error(
        "refinement outside decidable fragment: term "
        <> render(pred)
        <> " is not a predicate; use a comparison",
      )
    ast.RQuant(_, _, _, _) ->
      Error("refinement outside decidable fragment: quantified refinement")
  }
}

fn prove_cmp(
  op: String,
  lhs: ast.Refinement,
  rhs: ast.Refinement,
  env: Env,
  bounds: Bounds,
  lits: Lits,
) -> Result(Nil, String) {
  case numeric_form(lhs), numeric_form(rhs) {
    Ok(lf), Ok(rf) -> {
      let diff = subst(form_sub(lf, rf), env)
      case holds(op, diff, bounds) {
        True -> Ok(Nil)
        False ->
          Error(
            "cannot prove refinement "
            <> render(ast.RCmp(op, lhs, rhs))
            <> " from the bounds available",
          )
      }
    }
    _, _ ->
      case op {
        "==" -> prove_eq(lhs, rhs, lits)
        "!=" -> prove_ne(lhs, rhs, lits)
        _ ->
          Error(
            "refinement outside decidable fragment: comparison "
            <> op
            <> " on non-integer values "
            <> render(lhs)
            <> " vs "
            <> render(rhs)
            <> "; only == / != are supported off Int",
          )
      }
  }
}

/// Does `diff OP 0` hold for every value in `diff`'s interval?
fn holds(op: String, diff: Form, bounds: Bounds) -> Bool {
  let #(lo, hi) = form_interval(diff, bounds)
  case op {
    ">=" ->
      case lo {
        Some(n) if n >= 0 -> True
        _ -> False
      }
    ">" ->
      case lo {
        Some(n) if n >= 1 -> True
        _ -> False
      }
    "<=" ->
      case hi {
        Some(n) if n <= 0 -> True
        _ -> False
      }
    "<" ->
      case hi {
        Some(n) if n <= -1 -> True
        _ -> False
      }
    "==" -> lo == Some(0) && hi == Some(0)
    "!=" ->
      case lo, hi {
        Some(n), _ if n < 0 -> True
        _, Some(n) if n > 0 -> True
        _, _ -> False
      }
    _ -> False
  }
}

/// Convert an arithmetic refinement term to a linear form.
/// Division/modulo/quantifiers were rejected in phase 1; a
/// non-literal multiplication side is a fragment error here too.
fn numeric_form(ref: ast.Refinement) -> Result(Form, Nil) {
  case ref {
    ast.RVar(name) -> Ok(form_var(name))
    ast.RLit(n) -> Ok(form_const(n))
    ast.RAdd(a, b) -> {
      use fa <- result.try(numeric_form(a))
      use fb <- result.try(numeric_form(b))
      Ok(form_add(fa, fb))
    }
    ast.RSub(a, b) -> {
      use fa <- result.try(numeric_form(a))
      use fb <- result.try(numeric_form(b))
      Ok(form_sub(fa, fb))
    }
    ast.RMul(a, b) ->
      case numeric_form(a), numeric_form(b) {
        Ok(fa), Ok(fb) ->
          case const_of(fa), const_of(fb) {
            Some(k), _ -> Ok(form_scale(fb, k))
            _, Some(k) -> Ok(form_scale(fa, k))
            _, _ -> Error(Nil)
          }
        _, _ -> Error(Nil)
      }
    ast.RMeasure(_, ast.RVar(name)) -> Ok(form_var("len(" <> name <> ")"))
    _ -> Error(Nil)
  }
}

/// EUF equality: provable when both sides are the same variable,
/// or both are bound to the same literal key.
fn prove_eq(
  lhs: ast.Refinement,
  rhs: ast.Refinement,
  lits: Lits,
) -> Result(Nil, String) {
  let fail =
    Error(
      "cannot prove refinement "
      <> render(ast.RCmp("==", lhs, rhs))
      <> " from the bindings available",
    )
  case lit_key(lhs), lit_key(rhs) {
    Some(a), Some(b) if a == b -> Ok(Nil)
    _, _ ->
      case lhs, rhs {
        ast.RVar(x), ast.RVar(y) if x == y -> Ok(Nil)
        ast.RVar(x), _ ->
          case lit_key(rhs), list.key_find(lits, x) {
            Some(k), Ok(bound) if k == bound -> Ok(Nil)
            _, _ -> fail
          }
        _, ast.RVar(y) ->
          case lit_key(lhs), list.key_find(lits, y) {
            Some(k), Ok(bound) if k == bound -> Ok(Nil)
            _, _ -> fail
          }
        _, _ -> fail
      }
  }
}

/// EUF inequality: provable when both sides are bound to different
/// literal keys.
fn prove_ne(
  lhs: ast.Refinement,
  rhs: ast.Refinement,
  lits: Lits,
) -> Result(Nil, String) {
  let fail =
    Error(
      "cannot prove refinement "
      <> render(ast.RCmp("!=", lhs, rhs))
      <> " from the bindings available",
    )
  case lit_key(lhs), lit_key(rhs) {
    Some(a), Some(b) if a != b -> Ok(Nil)
    _, _ ->
      case lhs, rhs {
        ast.RVar(x), ast.RVar(y) ->
          case list.key_find(lits, x), list.key_find(lits, y) {
            Ok(a), Ok(b) if a != b -> Ok(Nil)
            _, _ -> fail
          }
        ast.RVar(x), _ ->
          case lit_key(rhs), list.key_find(lits, x) {
            Some(k), Ok(bound) if k != bound -> Ok(Nil)
            _, _ -> fail
          }
        _, ast.RVar(y) ->
          case lit_key(lhs), list.key_find(lits, y) {
            Some(k), Ok(bound) if k != bound -> Ok(Nil)
            _, _ -> fail
          }
        _, _ -> fail
      }
  }
}

fn lit_key(ref: ast.Refinement) -> Option(String) {
  case ref {
    ast.RLit(n) -> Some("int:" <> int.to_string(n))
    ast.RStr(s) -> Some("str:" <> s)
    ast.RBool(b) -> Some("bool:" <> bool_to_string(b))
    _ -> None
  }
}

fn bool_to_string(b: Bool) -> String {
  case b {
    True -> "true"
    False -> "false"
  }
}

// ---------------------------------------------------------------------
// Rendering, for diagnostics.
// ---------------------------------------------------------------------

pub fn render(pred: ast.Refinement) -> String {
  case pred {
    ast.RTrue -> "true"
    ast.RVar(name) -> name
    ast.RLit(n) -> int.to_string(n)
    ast.RStr(s) -> "\"" <> s <> "\""
    ast.RBool(True) -> "true"
    ast.RBool(False) -> "false"
    ast.RAdd(a, b) -> render(a) <> " + " <> render(b)
    ast.RSub(a, b) -> render(a) <> " - " <> render(b)
    ast.RMul(a, b) -> render(a) <> " * " <> render(b)
    ast.RDiv(a, b) -> render(a) <> " / " <> render(b)
    ast.RMod(a, b) -> render(a) <> " % " <> render(b)
    ast.RMeasure(name, arg) -> name <> "(" <> render(arg) <> ")"
    ast.RCmp(op, l, r) -> render(l) <> " " <> op <> " " <> render(r)
    ast.RAnd(a, b) -> render(a) <> " && " <> render(b)
    ast.ROr(a, b) -> render(a) <> " || " <> render(b)
    ast.RNot(inner) -> "!(" <> render(inner) <> ")"
    ast.RQuant(quant, var, _, body) ->
      quant <> " " <> var <> ", " <> render(body)
  }
}
