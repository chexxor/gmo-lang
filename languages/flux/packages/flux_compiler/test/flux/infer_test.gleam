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

pub fn polymorphic_def_instantiates_at_multiple_types_test() {
  // One generic let-def, used at Int and at String: generalisation
  // re-instantiates the type variable per use site.
  expect_ok("let id[T] = (x: T): T -> { x }; !string_append(id(41), \"!\")")
  expect_ok(
    "let id[T] = (x: T): T -> { x }; let a = id(41); let b = id(\"hi\"); a",
  )
}

pub fn let_def_without_return_type_generalises_test() {
  // An unannotated let-def is inferred and generalised, so one
  // binding can be used at several types.
  expect_ok("let id = (x: T) -> { x }; !int_add(id(40), id(2))")
}

pub fn recursive_let_def_without_return_type_test() {
  expect_ok(
    "data Tree { Leaf, Node(Int, Tree) } let sum = (t: Tree) -> { match t { Leaf -> { 0 } | Node(v, rest) -> { !int_add(v, sum(rest)) } } }; sum(Node(41, Leaf))",
  )
}

pub fn let_binding_generalises_test() {
  expect_ok("let id = (x) -> { x }; !int_add(id(40), id(2))")
}

pub fn body_checked_against_declared_signature_test() {
  let e = expect_err("let f = (x: Int): String -> { x }; 1")
  assert e == diagnostics.CheckError("type mismatch: String vs Int")
}

pub fn apply_requires_a_function_test() {
  let e = expect_err("let x = 1; x(2)")
  case e {
    diagnostics.CheckError(msg) -> {
      assert string.contains(msg, "type mismatch")
    }
    _ -> panic as "expected check error"
  }
}

pub fn if_branches_must_agree_test() {
  let e = expect_err("if true then 1 else \"no\"")
  case e {
    diagnostics.CheckError(msg) -> {
      assert string.contains(msg, "type mismatch")
    }
    _ -> panic as "expected check error"
  }
}

pub fn record_field_must_exist_test() {
  let e = expect_err("{w: 1}.h")
  assert e == diagnostics.CheckError("record has no field: h")
}

pub fn builtin_argument_types_checked_test() {
  let e = expect_err("!int_add(1, \"two\")")
  case e {
    diagnostics.CheckError(msg) -> {
      assert string.contains(msg, "type mismatch")
    }
    _ -> panic as "expected check error"
  }
}

pub fn occurs_check_rejects_infinite_type_test() {
  let e = expect_err("let f = (x) -> { x(x) }; 1")
  case e {
    diagnostics.CheckError(msg) -> {
      assert string.contains(msg, "occurs check failed")
    }
    _ -> panic as "expected check error"
  }
}
