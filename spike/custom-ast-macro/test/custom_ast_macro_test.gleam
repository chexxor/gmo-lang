import ast
import custom_ast_macro
import gleam/result
import gleam/string
import gleeunit
import multiformats/cid/v1

pub fn main() {
  gleeunit.main()
}

fn assert_cid(node, expected_text) {
  let assert Ok(#(expected, <<>>)) = v1.from_string(expected_text)
  let assert True = ast.cid_of(node) == expected
}

fn compile_ok(source: String) -> ast.Expr {
  let assert Ok(expanded) = {
    use parsed <- result.try(custom_ast_macro.parse(source))
    custom_ast_macro.expand(parsed, custom_ast_macro.default_macros())
  }
  expanded
}

// --- interop: CID-identical to spec/ir_suite.json entries ---

pub fn variable_matches_ir_suite_test() {
  assert_cid(
    ast.lower(compile_ok("foo")),
    "baguqeera22cbouedtv3bzhajvp66ib6ichytfrid6osjpskyzthoivta6yyq",
  )
}

pub fn integer_matches_ir_suite_test() {
  assert_cid(
    ast.lower(compile_ok("5")),
    "baguqeerarngaoud7zuapuyu76f2ztzibg6f5kbxczaarackirhdkmtnq7saq",
  )
}

pub fn string_matches_ir_suite_test() {
  assert_cid(
    ast.lower(compile_ok("\"hello\"")),
    "baguqeerazz2zcfcldrht5jkx7z46m42wrz2ewxducbc7o3ctro4c4b42fc5a",
  )
}

pub fn function_matches_ir_suite_test() {
  assert_cid(
    ast.lower(compile_ok("(x) -> x")),
    "baguqeeraup4cqhkgfpykg5bluntkz5q7vs5nmdhru2wlrtylf3bgqvpeog2q",
  )
}

pub fn let_matches_ir_suite_test() {
  assert_cid(
    ast.lower(compile_ok("let x = \"hi\"\nx")),
    "baguqeeraijyrkjvaioixrfdxtpbuhq6h2oqfu33jtuioehjghlqye27uoziq",
  )
}

pub fn empty_record_matches_ir_suite_test() {
  assert_cid(
    ast.lower(compile_ok("{}")),
    "baguqeeras3so3inbxzinxawcwdul4rcfxyl774j6iiw2irfwbfg3n7lllzha",
  )
}

// --- interop: CID-identical to the existing parser's output ---
// Oracle CIDs computed with the installed `eyg bundle` (same loader
// as `eyg cid`) on the equivalent upstream program.

pub fn record_matches_existing_parser_test() {
  assert_cid(
    ast.lower(compile_ok("{name: \"Ada\", age: 36}")),
    "baguqeeragif6gx7jssnu5oryb5c7au6sgos7lelouhaudz2h7mvrrhrx7egq",
  )
}

pub fn macro_program_is_cid_identical_to_expanded_source_test() {
  // Custom syntax with a macro call expands, then lowers, to the
  // same IR the existing parser produces for the hand-expanded
  // program: let get_age = Select("age") / get_age({name: "Ada", age: 36})
  let assert Ok(node) =
    custom_ast_macro.compile(
      "let get_age = field_get(\"age\")\nget_age({name: \"Ada\", age: 36})",
    )
  assert_cid(
    node,
    "baguqeerai4h6i6unh4w4ap5iejqxpjkgyjsr5f5plzc7fqckhsb7l5s2oxtq",
  )
}

// --- expansion semantics ---

pub fn field_get_expands_to_a_select_tag_application_test() {
  let expanded = compile_ok("let get_age = field_get(\"age\")\nget_age(person)")
  let assert True =
    expanded
    == ast.Let(
      "get_age",
      ast.App(ast.Tag("Select"), ast.Str("age")),
      ast.App(ast.Var("get_age"), ast.Var("person")),
    )
}

pub fn field_get_with_a_non_string_argument_is_an_error_test() {
  let result = {
    use parsed <- result.try(custom_ast_macro.parse("field_get(42)"))
    custom_ast_macro.expand(parsed, custom_ast_macro.default_macros())
  }
  case result {
    Ok(_) -> panic as "expected an expansion error"
    Error(reason) -> {
      let assert True = string.contains(reason, "string literal")
    }
  }
}

pub fn unknown_heads_stay_ordinary_applications_test() {
  let expanded = compile_ok("foo(1)")
  let assert True = expanded == ast.App(ast.Var("foo"), ast.Int(1))
}
