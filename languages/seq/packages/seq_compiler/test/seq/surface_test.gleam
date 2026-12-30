import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit
import seq/ast
import seq/surface

pub fn main() {
  gleeunit.main()
}

fn must_parse(source: String) -> surface.Document {
  case surface.parse(source) {
    Ok(document) -> document
    Error(reason) -> panic as { "parse failed: " <> reason }
  }
}

/// Render a command's result, panicking with the refusal reason.
fn must_render(result: Result(surface.Document, String)) -> String {
  case result {
    Ok(document) -> surface.render(document.program)
    Error(reason) -> panic as { "command refused: " <> reason }
  }
}

fn must_refuse(result: Result(surface.Document, String)) -> String {
  case result {
    Ok(document) ->
      panic as { "expected refusal, got: " <> surface.render(document.program) }
    Error(reason) -> reason
  }
}

// Render reproduces infix declarations and infix uses (the
// `infix` field on the Let node carries the declaration), and
// precedence-aware parenthesisation keeps a nested tighter or
// looser operator from rebinding on reparse. All three keywords
// (`infix`, `infixl`, `infixr`) survive the round trip.
pub fn render_preserves_infix_syntax_test() {
  let source =
    "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\n"
    <> "let infixr 5 cat = (a: String, b: String): String -> { !string_append(a, b) }\n"
    <> "let infix 4 cmp = (a: Int, b: Int): Bool -> { !int_compare(a, b) }\n"
    <> "\"a\" cat \"b\""
  let document = must_parse(source)
  let rendered = surface.render(document.program)
  case rendered == source {
    True -> Nil
    False -> panic as { "render did not reproduce infix source: " <> rendered }
  }
  // Reparse the render: same AST, so the round trip is stable.
  let reparsed = must_parse(rendered)
  case surface.render(reparsed.program) == rendered {
    True -> Nil
    False -> panic as "second render differs"
  }
}

// An infix `let` nested inside the main expression (not in
// declaration position) parses: the infix declaration consumes
// the operator name once.
pub fn render_preserves_extern_test() {
  let source =
    "extern Counter { make(): Counter, read(c: Counter): Int }\nCounter.make()"
  let document = must_parse(source)
  let rendered = surface.render(document.program)
  case rendered == source {
    True -> Nil
    False -> panic as { "render did not reproduce extern source: " <> rendered }
  }
  let reparsed = must_parse(rendered)
  case surface.render(reparsed.program) == rendered {
    True -> Nil
    False -> panic as "second render differs"
  }
}

pub fn nested_infix_let_parses_test() {
  let document =
    must_parse(
      "{ total: let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\nx add 1 }",
    )
  let rendered = surface.render(document.program)
  case
    string.contains(rendered, "let infixl 6 add")
    && string.contains(rendered, "x add 1")
  {
    True -> Nil
    False -> panic as { "nested infix render wrong: " <> rendered }
  }
}

pub fn selection_chain_is_innermost_first_test() {
  let document =
    must_parse(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1",
    )
  // The infix declaration wraps main as a let, so the `1` of
  // `x add 1` sits at [1, 1, 1, 2] and occupies bytes 85..86;
  // the `5` in the let value is at 76..77.
  let chain = surface.selection_chain(document, 85)
  case chain {
    [innermost, ..rest] -> {
      let paths = list.map([innermost, ..rest], fn(shard) { shard.path })
      // Innermost: the literal 1; outermost: main [1].
      case paths {
        [[1, 1, 1, 2], [1, 1, 1], [1, 1], [1]] -> Nil
        _ -> {
          let shown =
            string.join(
              list.map(paths, fn(path) {
                "[" <> string.join(list.map(path, int.to_string), "/") <> "]"
              }),
              " ",
            )
          panic as { "unexpected chain: " <> shown }
        }
      }
    }
    [] -> panic as "expected a chain"
  }
}

pub fn selection_chain_outside_main_is_empty_test() {
  let document = must_parse("let x: Int = 5\n x")
  // Trailing byte past the end of the document: no node contains it.
  case surface.selection_chain(document, 1000) {
    [] -> Nil
    _ -> panic as "expected an empty chain outside the document"
  }
}

pub fn is_node_at_matches_exact_spans_test() {
  let document = must_parse("let x: Int = 5\n x")
  // The literal 5 occupies bytes 13..14.
  case surface.is_node_at(document, 13, 14) {
    True -> Nil
    False -> panic as "expected the literal span to be a node"
  }
  case surface.is_node_at(document, 13, 15) {
    False -> Nil
    True -> panic as "a span one byte wider is not the node"
  }
}

pub fn member_at_resolves_call_arguments_test() {
  let document = must_parse("f(1, 2, 3)")
  case surface.member_at(document, [1, 2]) {
    Ok(surface.MemberRef(parent_path: [1], index: 2, kind: surface.Arg)) -> Nil
    _ -> panic as "second argument should resolve as an Arg member"
  }
  case surface.member_at(document, [1, 0]) {
    Error(_) -> Nil
    Ok(_) -> panic as "the function position is not a member"
  }
}

pub fn remove_member_removes_argument_test() {
  let document = must_parse("f(1, 2, 3)")
  case must_render(surface.remove_member(document, [1, 2])) {
    "f(1, 3)" -> Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn remove_member_refuses_last_argument_test() {
  let document = must_parse("f(1)")
  case must_refuse(surface.remove_member(document, [1, 1])) {
    "a call needs at least one argument" -> Nil
    other -> panic as { "unexpected refusal: " <> other }
  }
}

pub fn remove_member_unwraps_let_test() {
  let document =
    must_parse(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1",
    )
  // The infix declaration wraps main as a let, so the `x` binding
  // is at [1, 1]; unwrapping it leaves the call, which renders in
  // infix form again (render carries the infix declaration on the
  // Let node, so infix syntax survives the round trip).
  case must_render(surface.remove_member(document, [1, 1])) {
    "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nx add 1" ->
      Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn insert_member_into_record_test() {
  let document = must_parse("{ a: 1 }")
  case must_render(surface.insert_member(document, [1], "b")) {
    "{ a: 1, b: _ }" -> Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn insert_member_above_binding_uses_membrane_test() {
  // The lambda body's let sits under the return type, so the new
  // binding above it inherits Int; a top-level let has no membrane.
  // The inner let is at [1, 0, 0]: main let -> lambda -> body.
  let document =
    must_parse("let f = (x: Int): Int -> { let y: Int = 5\n x }\n f(1)")
  case must_render(surface.insert_member(document, [1, 0, 0], "z")) {
    "let f = (x: Int): Int -> { let z: Int = _\nlet y: Int = 5\nx }\nf(1)" ->
      Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn insert_member_above_top_level_binding_refuses_test() {
  let document = must_parse("let x: Int = 5\n x")
  case must_refuse(surface.insert_member(document, [1], "y")) {
    "no annotation gives the new binding a type" -> Nil
    other -> panic as { "unexpected refusal: " <> other }
  }
}

pub fn insert_member_refuses_without_annotation_test() {
  // A bare literal is none of the shapes insert_member accepts.
  let document = must_parse("42")
  case must_refuse(surface.insert_member(document, [1], "y")) {
    "insert member needs a binding, call, record, case or codata value at 1" ->
      Nil
    other -> panic as { "unexpected refusal: " <> other }
  }
}

pub fn insert_sibling_after_argument_test() {
  let document = must_parse("f(1, 2)")
  case must_render(surface.insert_sibling(document, [1, 1])) {
    "f(1, _, 2)" -> Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn insert_sibling_field_gets_fresh_name_test() {
  let document = must_parse("{ hole0: 1 }")
  case must_render(surface.insert_sibling(document, [1, 0])) {
    "{ hole0: 1, hole1: _ }" -> Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn move_member_swaps_arguments_test() {
  let document = must_parse("f(1, 2, 3)")
  case must_render(surface.move_member(document, [1, 2], -1)) {
    "f(2, 1, 3)" -> Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn move_member_refuses_at_edge_test() {
  let document = must_parse("f(1, 2)")
  case must_refuse(surface.move_member(document, [1, 1], -1)) {
    "already at the edge of the chain" -> Nil
    other -> panic as { "unexpected refusal: " <> other }
  }
}

pub fn move_first_argument_up_refuses_test() {
  // The first argument's child index is 1 (0 is the function), so
  // moving it up must refuse rather than collide with the function.
  let document = must_parse("f(1, 2)")
  case must_refuse(surface.move_member(document, [1, 1], -1)) {
    "already at the edge of the chain" -> Nil
    other -> panic as { "unexpected refusal: " <> other }
  }
}

pub fn wrap_record_test() {
  let document = must_parse("add(1, 2)")
  case must_render(surface.wrap(document, [1], "record", "total")) {
    "{ total: add(1, 2) }" -> Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn wrap_let_uses_membrane_test() {
  let document = must_parse("let x: Int = 5\n x")
  // Wrapping the let value: the membrane gives Int to the new binding.
  case must_render(surface.wrap(document, [1, 0], "let", "y")) {
    "let x: Int = let y: Int = _\n5\nx" -> Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn wrap_kinds_lists_record_and_conditional_let_test() {
  let document = must_parse("add(1, 2)")
  let kinds = surface.wrap_kinds(document, [1])
  case kinds {
    [
      surface.WrapKindInfo(name: "record", applicable: True, ..),
      surface.WrapKindInfo(name: "let", applicable: False, ..),
    ] -> Nil
    _ -> panic as "expected record applicable, let refused without annotation"
  }
}

pub fn abstract_uses_enclosing_annotation_test() {
  // The `5` sits under the let's annotation, so the extracted binding
  // takes Int; the body keeps the rest of the program with a reference.
  // The infix declaration wraps main as a let, so `5` is at
  // [1, 1, 0, 1] (outer let -> x let -> application -> first argument).
  let document =
    must_parse(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5 add 1\n x",
    )
  case must_render(surface.abstract(document, [1, 1, 0, 1], "y")) {
    "let y: Int = 5\nlet infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = y add 1\nx" ->
      Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn abstract_in_body_refuses_without_annotation_test() {
  // The body's `x` is not under any annotation, so there is no type
  // for the extracted binding. The operator lambda carries no
  // return annotation, so no membrane reaches the body either.
  // `x` is at [1, 1, 1, 1] (add let -> x let -> application -> argument).
  let document =
    must_parse(
      "let add = (a: Int, b: Int) -> { !int_add(a, b) }\nlet x: Int = 5\nadd(x, 1)",
    )
  case must_refuse(surface.abstract(document, [1, 1, 1, 1], "y")) {
    "no annotation gives the extracted binding a type" -> Nil
    other -> panic as { "unexpected refusal: " <> other }
  }
}

pub fn abstract_refuses_without_annotation_test() {
  let document = must_parse("add(1, 2)")
  case must_refuse(surface.abstract(document, [1], "y")) {
    "no annotation gives the extracted binding a type" -> Nil
    other -> panic as { "unexpected refusal: " <> other }
  }
}

pub fn applicable_table_covers_commands_test() {
  let document = must_parse("f(1, 2)")
  let actions = surface.applicable(document, [1, 1])
  let ids = list.map(actions, fn(action) { action.id })
  case list.contains(ids, "selectNode") {
    True -> Nil
    False -> panic as "table missing selectNode"
  }
  case list.contains(ids, "moveUp") {
    True -> Nil
    False -> panic as "table missing moveUp"
  }
  let move_up = case
    list.filter(actions, fn(action) { action.id == "moveUp" })
  {
    [action] -> action
    _ -> panic as "expected exactly one moveUp row"
  }
  case move_up.enabled {
    False -> Nil
    True -> panic as "first argument must not move up"
  }
}

pub fn expected_type_at_follows_annotations_test() {
  let document = must_parse("let x: Int = 5\n x")
  case surface.expected_type_at(document, [1, 0]) {
    Some(ast.TInt) -> Nil
    _ -> panic as "the let value should carry the Int annotation"
  }
  case surface.expected_type_at(document, [1, 1]) {
    None -> Nil
    _ -> panic as "the body carries no annotation"
  }
}

pub fn span_at_resolves_node_test() {
  let document = must_parse("let x: Int = 5\n x")
  case surface.span_at(document, [1, 0]) {
    Ok(#(13, 14)) -> Nil
    _ -> panic as "the literal 5 should span 13..14"
  }
}

pub fn descend_at_steps_one_child_test() {
  let document =
    must_parse(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1",
    )
  // The infix declaration wraps main as a let, so the application
  // `x add 1` is at [1, 1, 1]; byte 85 is inside its `1`, child 2
  // (child 0 is the function).
  case surface.descend_at(document, [1, 1, 1], 85) {
    [1, 1, 1, 2] -> Nil
    _ -> panic as "expected one step down to the literal"
  }
  // Byte 13 is outside the application: the fixed point is the
  // path itself.
  case surface.descend_at(document, [1, 1, 1], 13) {
    [1, 1, 1] -> Nil
    _ -> panic as "expected the fixed point outside the children"
  }
}

pub fn clear_node_replaces_with_hole_test() {
  let document = must_parse("f(1, 2)")
  case must_render(surface.clear_node(document, [1, 1])) {
    "f(_, 2)" -> Nil
    other -> panic as { "unexpected: " <> other }
  }
}

pub fn membrane_at_requires_hole_test() {
  let document = must_parse("let x: Int = _\n x")
  case surface.membrane_at(document, [1, 0]) {
    Some(ast.TInt) -> Nil
    _ -> panic as "hole under a let annotation should report Int"
  }
  let other = must_parse("let x: Int = 5\n x")
  case surface.membrane_at(other, [1, 0]) {
    None -> Nil
    _ -> panic as "a non-hole has no membrane"
  }
}
