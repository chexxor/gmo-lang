import eyg/analysis/macro_/expand
import eyg/ir/tree as ir
import gleeunit/should

fn var(name: String, at: Int) -> ir.Node(Int) {
  #(ir.Variable(name), at)
}

fn app(func: ir.Node(Int), argument: ir.Node(Int), at: Int) -> ir.Node(Int) {
  #(ir.Apply(func, argument), at)
}

fn merge_call(
  first: ir.Node(Int),
  second: ir.Node(Int),
  at: Int,
) -> ir.Node(Int) {
  app(app(var("merge", at), first, at), second, at)
}

pub fn disabled_is_identity_test() {
  let tree = merge_call(var("a", 1), var("b", 2), 0)
  expand.expand(tree, False) |> should.equal(Ok(tree))
}

pub fn merge_expands_to_merge_records_test() {
  let tree = merge_call(var("a", 1), var("b", 2), 0)
  let expected =
    app(app(var("merge_records", 0), var("a", 1), 0), var("b", 2), 0)
  expand.expand(tree, True) |> should.equal(Ok(expected))
}

pub fn true_false_sugar_expands_test() {
  expand.expand(var("True", 7), True)
  |> should.equal(Ok(var("true", 7)))
  expand.expand(var("False", 9), True)
  |> should.equal(Ok(var("false", 9)))
  expand.expand(var("x", 1), True) |> should.equal(Ok(var("x", 1)))
}

pub fn user_binding_shadows_macro_test() {
  // `let merge = ...` binds the name: the call is the
  // user's function, not the macro.
  let tree = #(
    ir.Let(
      "merge",
      #(ir.Integer(1), 1),
      merge_call(var("a", 2), var("b", 3), 0),
    ),
    0,
  )
  expand.expand(tree, True) |> should.equal(Ok(tree))
}

pub fn nested_merge_expands_inner_and_outer_test() {
  let inner = merge_call(var("a", 1), var("b", 2), 3)
  let tree = merge_call(inner, var("c", 4), 0)
  let expected =
    app(
      app(
        var("merge_records", 0),
        app(app(var("merge_records", 3), var("a", 1), 3), var("b", 2), 3),
        0,
      ),
      var("c", 4),
      0,
    )
  expand.expand(tree, True) |> should.equal(Ok(expected))
}

pub fn expansion_is_deterministic_test() {
  // No scope token reaches the output: two expansions of
  // the same tree are the same tree.
  let tree = merge_call(merge_call(var("a", 1), var("b", 2), 3), var("c", 4), 0)
  let assert Ok(first) = expand.expand(tree, True)
  let assert Ok(second) = expand.expand(tree, True)
  should.equal(first, second)
}

// --- dictionary insertion (literal-keyed) --------------------

fn add_call(
  first: ir.Node(Int),
  second: ir.Node(Int),
  at: Int,
) -> ir.Node(Int) {
  app(app(var("add", at), first, at), second, at)
}

pub fn add_int_literals_insert_add_int_test() {
  let tree = add_call(#(ir.Integer(1), 1), #(ir.Integer(2), 2), 0)
  let expected =
    app(
      app(app(var("add", 0), var("add_int", 0), 0), #(ir.Integer(1), 1), 0),
      #(ir.Integer(2), 2),
      0,
    )
  expand.expand(tree, True) |> should.equal(Ok(expected))
}

pub fn add_string_literals_insert_add_string_test() {
  let tree = add_call(#(ir.String("a"), 1), #(ir.String("b"), 2), 0)
  let expected =
    app(
      app(app(var("add", 0), var("add_string", 0), 0), #(ir.String("a"), 1), 0),
      #(ir.String("b"), 2),
      0,
    )
  expand.expand(tree, True) |> should.equal(Ok(expected))
}

pub fn add_variable_argument_is_an_explicit_error_test() {
  let tree = add_call(var("x", 1), #(ir.Integer(2), 2), 0)
  let assert Error([expand.Failure(at: 0, reason:)]) = expand.expand(tree, True)
  should.equal(
    reason,
    "add(x, y) is only rewritten when both arguments are literals of the same kind (Integer or String); write add(add_int, x, y) or add(add_string, x, y) explicitly",
  )
}

pub fn add_mixed_literal_kinds_is_an_explicit_error_test() {
  let tree = add_call(#(ir.Integer(1), 1), #(ir.String("b"), 2), 0)
  expand.expand(tree, True) |> should.be_error()
}

pub fn user_defined_add_still_inserts_test() {
  // Insertion is for the user's dictionary-first `add`:
  // binding the name does not shadow it (unlike `merge`).
  let tree = #(
    ir.Let(
      "add",
      #(ir.Integer(1), 1),
      add_call(#(ir.Integer(1), 2), #(ir.Integer(2), 3), 0),
    ),
    0,
  )
  let expected = #(
    ir.Let(
      "add",
      #(ir.Integer(1), 1),
      app(
        app(app(var("add", 0), var("add_int", 0), 0), #(ir.Integer(1), 2), 0),
        #(ir.Integer(2), 3),
        0,
      ),
    ),
    0,
  )
  expand.expand(tree, True) |> should.equal(Ok(expected))
}

pub fn add_insertion_only_behind_the_flag_test() {
  let tree = add_call(#(ir.Integer(1), 1), #(ir.Integer(2), 2), 0)
  expand.expand(tree, False) |> should.equal(Ok(tree))
}

pub fn fuel_exhaustion_is_distinct_test() {
  // A chain of 40 nested merges needs 40 rewrites; the
  // fuel bound is 32.
  let tree = nest_merges(40)
  let assert Error([expand.Failure(at: _, reason:)]) = expand.expand(tree, True)
  should.equal(
    reason,
    "macro expansion fuel exhausted (32): macro merge exceeded the expansion bound",
  )
}

fn nest_merges(depth: Int) -> ir.Node(Int) {
  case depth <= 0 {
    True -> var("x", 0)
    False -> merge_call(nest_merges(depth - 1), var("y", 0), 0)
  }
}
