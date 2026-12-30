import flux/diagnostics
import flux/pipeline
import gleam/string
import gleeunit

pub fn main() {
  gleeunit.main()
}

fn expect_ok(source: String) -> Nil {
  case pipeline.compile(source) {
    Ok(_) -> Nil
    Error(e) ->
      panic as { "expected compile ok, got: " <> diagnostics.render(e) }
  }
}

fn expect_err(source: String) -> diagnostics.CompileError {
  case pipeline.compile(source) {
    Error(e) -> e
    Ok(_) -> panic as "expected compile error"
  }
}

pub fn structural_recursion_on_tree_is_accepted_test() {
  expect_ok(
    "data Tree { Leaf, Node(Int, Tree) } let sum = (t: Tree): Int -> { match t { Leaf -> { 0 } | Node(v, rest) -> { !int_add(v, sum(rest)) } } }; 1",
  )
}

pub fn recursion_on_parameter_itself_is_rejected_test() {
  let e = expect_err("let loop = (x: Int): Int -> { loop(x) }; 1")
  case e {
    diagnostics.CheckError(msg) -> {
      assert string.contains(msg, "non-structural recursion in def loop")
    }
    _ -> panic as "expected check error"
  }
}

pub fn non_recursive_def_is_unaffected_test() {
  expect_ok("let inc = (x: Int): Int -> { !int_add(x, 1) }; inc(41)")
}
