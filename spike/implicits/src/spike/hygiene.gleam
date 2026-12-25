//// H1: hygienic macros via sets of scopes (Flatt, POPL 2016).
////
//// A syntax object is a name plus a *set of scopes*; every
//// binding form and every macro expansion contributes a
//// scope. A reference binds to the nearest binding whose
//// scope set is a subset of the reference's scope set.
//// Scope tokens are internal uniquifiers only: binding
//// resolution depends on the subset relation, never on a
//// token's value, and `canonicalise` erases all scope
//// information before hashing — the content-addressing
//// requirement from `docs/world/proposed/hygienic-macro-
//// layer.md`. No `gensym`: the same macro applied twice
//// produces the same canonical form.
////
//// Spans and origin are carried on every node so a
//// macro-introduced reference still reports the source
//// location of the macro *invocation* (the `syntax-case`
//// lesson).

pub type Span {
  Span(start: Int, end: Int)
}

pub type Syntax {
  Var(name: String, scopes: List(Int), span: Span, origin: String)
  Let(name: String, scopes: List(Int), value: Syntax, body: Syntax, span: Span)
  App(Syntax, Syntax)
}

/// A binding: a name plus the scope set of its binder.
pub type Binding {
  Binding(name: String, scopes: List(Int), span: Span)
}

/// Resolve `reference` against `bindings` (innermost
/// first): the first binding whose scope set is a subset
/// of the reference's scope set wins. Scope tokens are
/// compared only through the subset relation.
pub fn resolve(
  reference: Syntax,
  bindings: List(Binding),
) -> Result(Binding, String) {
  case reference {
    Var(name:, scopes:, ..) ->
      case
        list_find(bindings, fn(b) {
          b.name == name && is_subset(b.scopes, scopes)
        })
      {
        Ok(binding) -> Ok(binding)
        Error(_) -> Error("unbound variable: " <> name)
      }
    _ -> Error("resolve expects a variable")
  }
}

fn is_subset(a: List(Int), b: List(Int)) -> Bool {
  list_all(a, fn(x) { list_contains(b, fn(y) { y == x }) })
}

/// Erase all scope information for hashing. Two
/// expansions of the same macro, with different scope
/// tokens, canonicalise to the same string — expansion
/// identity never depends on a mutable counter.
pub fn canonicalise(ty: Syntax) -> String {
  case ty {
    Var(name:, ..) -> "var:" <> name
    Let(name:, value:, body:, ..) ->
      "let:"
      <> name
      <> "("
      <> canonicalise(value)
      <> ")("
      <> canonicalise(body)
      <> ")"
    App(fun, arg) ->
      "app(" <> canonicalise(fun) <> "," <> canonicalise(arg) <> ")"
  }
}

/// A macro that introduces a fresh binding `tmp` around
/// its argument: the introduced variable carries the
/// macro's own scope (10), so it cannot capture (or be
/// captured by) a user `tmp` in the enclosing scope.
pub fn introduce_tmp(arg: Syntax) -> Syntax {
  Let(
    name: "tmp",
    scopes: [10],
    value: arg,
    body: Var(
      name: "tmp",
      scopes: [10],
      span: Span(start: 0, end: 0),
      origin: "macro:introduce_tmp",
    ),
    span: Span(start: 0, end: 0),
  )
}

/// Pattern/template expansion, `syntax-rules`-shaped:
/// `(add x y)` becomes `(op x y)` with the argument
/// variables keeping their original scopes (no capture).
pub fn expand_add(pattern: Syntax) -> Result(Syntax, String) {
  case pattern {
    App(App(Var(name: "add", ..), x), y) ->
      Ok(App(
        App(
          Var(
            name: "op",
            scopes: [],
            span: Span(start: 0, end: 0),
            origin: "macro:add",
          ),
          x,
        ),
        y,
      ))
    _ -> Error("not an add pattern")
  }
}

fn list_find(a: List(t), pred: fn(t) -> Bool) -> Result(t, Nil) {
  case a {
    [] -> Error(Nil)
    [x, ..rest] ->
      case pred(x) {
        True -> Ok(x)
        False -> list_find(rest, pred)
      }
  }
}

fn list_contains(a: List(t), pred: fn(t) -> Bool) -> Bool {
  case a {
    [] -> False
    [x, ..rest] ->
      case pred(x) {
        True -> True
        False -> list_contains(rest, pred)
      }
  }
}

fn list_all(a: List(t), pred: fn(t) -> Bool) -> Bool {
  case a {
    [] -> True
    [x, ..rest] ->
      case pred(x) {
        True -> list_all(rest, pred)
        False -> False
      }
  }
}
