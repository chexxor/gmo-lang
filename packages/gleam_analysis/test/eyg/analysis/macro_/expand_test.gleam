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
