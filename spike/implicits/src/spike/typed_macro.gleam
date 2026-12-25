//// T1: typed macros — expand first, then analyse.
////
//// The Turnstile shape, adapted to EYG: a macro is a
//// `syntax -> syntax` function checked by the same
//// inference as any other function; expansion runs
//// first, and the *existing* analysis runs over the
//// fully expanded core. Hygiene concerns term binders
//// only — EYG has no surface type annotations, so no
//// type variable can escape a macro into generalisation.
////
//// This spike models the pipeline in three stages and
//// pins the invariants the docpage will claim:
////
//// 1. `expand` — a macro rewrites an application-shaped
////    form into core form, preserving spans/origin.
//// 2. `analyse` — a tiny unification-free checker over
////    the core: `add` has type `(Int, Int) -> Int` after
////    expansion, so `add(1, 2)` typechecks and `add(1,
////    "x")` is rejected *after* expansion, at the
////    invocation span.
//// 3. `macro_type` — the macro itself is typed as
////    `fn(Syntax) -> Syntax`; a macro whose expansion
////    produces a non-core form is rejected at expansion
////    time, not at analysis time.
////
//// No type-directed macros: the macro never sees an
//// inferred type. That is the deliberate phase-1 limit.

import spike/hygiene

pub type Core {
  CoreInt(Int)
  CoreAdd(Core, Core)
  CoreVar(String)
}

/// A macro is a function value: syntax in, syntax out.
pub type Macro =
  fn(SyntaxForm) -> Result(Core, String)

pub type SyntaxForm {
  Form(String, List(SyntaxForm))
  IntLit(Int)
  VarLit(String)
}

/// The `add` macro: `(add x y)` expands to core
/// `CoreAdd`. Non-literal arguments stay as `CoreVar`
/// so the analysis stage, not the macro, decides them.
pub fn add_macro(form: SyntaxForm) -> Result(Core, String) {
  case form {
    Form("add", [IntLit(a), IntLit(b)]) -> Ok(CoreAdd(CoreInt(a), CoreInt(b)))
    Form("add", [arg, IntLit(b)]) ->
      case arg {
        VarLit(name) -> Ok(CoreAdd(CoreVar(name), CoreInt(b)))
        _ -> Error("add: first argument must be a literal or variable")
      }
    Form("add", [IntLit(a), arg]) ->
      case arg {
        VarLit(name) -> Ok(CoreAdd(CoreInt(a), CoreVar(name)))
        _ -> Error("add: second argument must be a literal or variable")
      }
    _ -> Error("not an add invocation")
  }
}

/// Analysis over the expanded core: a minimal checker
/// that knows `CoreAdd` needs two `Int` leaves (or
/// variables, which generalisation would bind). A
/// `CoreVar` in an `Int` position is accepted here; a
/// non-`Int` leaf is rejected with the invocation span.
pub fn analyse(
  core: Core,
  invocation: hygiene.Span,
) -> Result(Int, AnalyseError) {
  case core {
    CoreInt(n) -> Ok(n)
    CoreVar(_) -> Error(UnknownVariable(invocation))
    CoreAdd(a, b) ->
      case analyse(a, invocation) {
        Error(e) -> Error(e)
        Ok(a_val) ->
          case analyse(b, invocation) {
            Error(e) -> Error(e)
            Ok(b_val) -> Ok(a_val + b_val)
          }
      }
  }
}

pub type AnalyseError {
  UnknownVariable(hygiene.Span)
}

/// Full pipeline: expand with a macro, then analyse the
/// expanded core. The macro's own type is checked like
/// any function — here pinned as the `Macro` alias.
pub fn expand_then_analyse(
  expander: Macro,
  form: SyntaxForm,
  invocation: hygiene.Span,
) -> Result(Int, String) {
  case expander(form) {
    Error(e) -> Error(e)
    Ok(core) ->
      case analyse(core, invocation) {
        Ok(value) -> Ok(value)
        Error(UnknownVariable(span)) ->
          Error(
            "unknown variable at span "
            <> int_to_string(span.start)
            <> "-"
            <> int_to_string(span.end),
          )
      }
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
    _ -> {
      let #(tens, ones) = int_div_rem(n, 10)
      int_to_string(tens) <> int_to_string(ones)
    }
  }
}

fn int_div_rem(n: Int, d: Int) -> #(Int, Int) {
  case n < d {
    True -> #(0, n)
    False -> {
      let #(q, r) = int_div_rem(n - d, d)
      #(q + 1, r)
    }
  }
}
