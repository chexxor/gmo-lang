//// Record merge and True/False sugar — a second macro
//// use-case, non-`add`, for the hygienic macro layer
//// (`docs/world/proposed/hygienic-macro-layer.md`).
////
//// Two layers, mirroring how the shipped feature is
//// meant to work:
////
//// 1. The *core* is an ordinary function `merge` over
////    field lists: the second record's fields win, the
////    first record's field order is kept, and fields
////    only in the second are appended in its order.
////    No record-extension syntax, no new IR node.
//// 2. The *macro* layer rewrites surface sugar onto
////    that core: `merge(a, b)` becomes
////    `merge_records(a, b)` with a macro scope on the
////    introduced head, and `True`/`False` become the
////    core `true`/`false` with an origin stamp. The
////    arguments keep their original scopes, so user
////    bindings are never captured; scope tokens are
////    erased by `hygiene.canonicalise` before hashing.
////
//// Expansion happens before analysis: `merge_records`
//// is a plain function name by the time inference
//// runs, so no inference change is needed. Pitfalls
//// (duplicate labels within one record, shadowing a
//// core name in user scope, non-record arguments) are
//// pinned in `docs/record-merge.md`.

import spike/hygiene

/// A record as an ordered field list. Field values are
/// plain ints here; the merge rule is about labels.
pub type Record {
  Record(fields: List(#(String, Int)))
}

/// Merge two records: the second record wins on shared
/// labels; the first record's order is preserved and
/// second-only labels are appended in the second's
/// order. Duplicate labels within one record: the last
/// occurrence wins.
pub fn merge(first: Record, second: Record) -> Record {
  Record(fields: merge_fields(first.fields, second.fields))
}

fn merge_fields(
  first: List(#(String, Int)),
  second: List(#(String, Int)),
) -> List(#(String, Int)) {
  let first = dedupe(first)
  let second = dedupe(second)
  let kept =
    list_map(first, fn(field) {
      case find_label(second, field.0) {
        Ok(value) -> #(field.0, value)
        Error(_) -> field
      }
    })
  let appended = list_filter(second, fn(field) { !has_label(first, field.0) })
  list_append(kept, appended)
}

/// Last occurrence wins within one record.
fn dedupe(fields: List(#(String, Int))) -> List(#(String, Int)) {
  case fields {
    [] -> []
    [field, ..rest] ->
      case has_label(rest, field.0) {
        True -> dedupe(rest)
        False -> [field, ..dedupe(rest)]
      }
  }
}

fn find_label(fields: List(#(String, Int)), label: String) -> Result(Int, Nil) {
  case fields {
    [] -> Error(Nil)
    [#(name, value), ..rest] ->
      case name == label {
        True -> Ok(value)
        False -> find_label(rest, label)
      }
  }
}

fn has_label(fields: List(#(String, Int)), label: String) -> Bool {
  case fields {
    [] -> False
    [#(name, _), ..rest] -> name == label || has_label(rest, label)
  }
}

fn list_map(a: List(t), f: fn(t) -> u) -> List(u) {
  case a {
    [] -> []
    [x, ..rest] -> [f(x), ..list_map(rest, f)]
  }
}

fn list_filter(a: List(t), f: fn(t) -> Bool) -> List(t) {
  case a {
    [] -> []
    [x, ..rest] ->
      case f(x) {
        True -> [x, ..list_filter(rest, f)]
        False -> list_filter(rest, f)
      }
  }
}

fn list_append(a: List(t), b: List(t)) -> List(t) {
  case a {
    [] -> b
    [x, ..rest] -> [x, ..list_append(rest, b)]
  }
}

/// Expand `(merge x y)` to `(merge_records x y)`: the
/// introduced head carries `macro_scope`, the arguments
/// keep their original scopes untouched. The scope token
/// is a uniquifier only — resolution and canonical
/// form depend on the subset relation and the name
/// alone.
pub fn expand_merge(
  pattern: hygiene.Syntax,
  macro_scope: Int,
) -> Result(hygiene.Syntax, String) {
  case pattern {
    hygiene.App(hygiene.App(hygiene.Var(name: "merge", ..), x), y) ->
      Ok(hygiene.App(
        hygiene.App(
          hygiene.Var(
            name: "merge_records",
            scopes: [macro_scope],
            span: hygiene.Span(start: 0, end: 0),
            origin: "macro:merge",
          ),
          x,
        ),
        y,
      ))
    _ -> Error("not a merge pattern")
  }
}

/// Expand the `True`/`False` sugar onto the core
/// `true`/`false`. The introduced variable keeps the
/// reference's scopes plus `macro_scope` and is stamped
/// with the invocation's origin, so a diagnostic points
/// at the `True` the user wrote, not at macro output.
pub fn expand_bool(
  pattern: hygiene.Syntax,
  macro_scope: Int,
) -> Result(hygiene.Syntax, String) {
  case pattern {
    hygiene.Var(name: "True", scopes:, span:, ..) ->
      Ok(hygiene.Var(
        name: "true",
        scopes: [macro_scope, ..scopes],
        span: span,
        origin: "macro:True",
      ))
    hygiene.Var(name: "False", scopes:, span:, ..) ->
      Ok(hygiene.Var(
        name: "false",
        scopes: [macro_scope, ..scopes],
        span: span,
        origin: "macro:False",
      ))
    _ -> Error("not a True/False pattern")
  }
}
