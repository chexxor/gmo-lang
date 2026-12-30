import flux/parser
import gleeunit

pub fn main() {
  gleeunit.main()
}

fn expect_ok(source: String) {
  case parser.parse(source) {
    Ok(_) -> Nil
    Error(e) -> panic as { "expected parse ok, got: " <> e.message }
  }
}

fn expect_err(source: String) {
  case parser.parse(source) {
    Error(_) -> Nil
    Ok(_) -> panic as { "expected parse error for: " <> source }
  }
}

// ---------------------------------------------------------------------
// New forms parse.
// ---------------------------------------------------------------------

pub fn colon_records_parse_test() {
  expect_ok("{w: 1, h: 2}")
  expect_ok("{w: 1, ..base}")
}

pub fn match_arrows_with_else_parse_test() {
  expect_ok("match x { Some(v) -> { v } | None -> { 0 } }")
  expect_ok("match x { 0 -> { 42 } | (_) -> { 0 } }")
  expect_ok("match x { | Nil -> { 0 } }")
}

pub fn bare_nullary_constructors_parse_test() {
  expect_ok("data List[T] { Nil, Cons(T, List[T]) } Nil")
  expect_ok("data Tree { Leaf, Node(Int, Tree) } match Leaf { Leaf -> { 0 } }")
}

pub fn slash_comments_parse_test() {
  expect_ok("// a comment\n42 // trailing comment")
}

pub fn arrow_functions_parse_test() {
  expect_ok("(x, y) -> { !int_add(x, y) }")
  expect_ok("(x) -> { x }")
  expect_ok("(_) -> { 42 }")
}

pub fn let_def_forms_parse_test() {
  expect_ok("let f = (x: Int): Int -> { x }; f(41)")
  expect_ok("let f = (x: Int) -> { x }; f(41)")
  expect_ok("let f = (_): Int \\ {Clock} -> { 42 }; f")
  expect_ok("let id[T] = (x: T): T -> { x }; id(41)")
}

pub fn class_declarations_parse_test() {
  expect_ok("class Show[T] { def show(x: T): String } \"x\"")
  expect_ok(
    "class Show[T] { def show(x: T): String } instance Show[Int] { show = (x) -> { \"int\" } } \"done\"",
  )
}

pub fn infix_declarations_parse_test() {
  expect_ok("let infix 5 plus = int_add 40 plus 2")
  expect_ok(
    "let infix 5 plus = int_add let f = (x: Int): {Int | v >= x plus 1} -> { x plus 1 }; f(41)",
  )
}

pub fn handler_clause_arrows_parse_test() {
  expect_ok(
    "eff Echo { def ask(x: Int): Int } handle perform Echo.ask(41) with { Echo.ask(x, k) -> { k(x) } }",
  )
}

// ---------------------------------------------------------------------
// Old forms are rejected.
// ---------------------------------------------------------------------

pub fn old_record_equals_rejected_test() {
  expect_err("{w = 1}")
}

pub fn old_case_arrows_rejected_test() {
  expect_err("match Some(41) { case Some(x) => x; case None() => 0 }")
}

pub fn old_fun_syntax_rejected_test() {
  expect_err("fun x => x")
  expect_err("let f = fun x => x; f(1)")
}

pub fn old_trait_keyword_rejected_test() {
  expect_err("trait Show[T] { def show(x: T): String } \"x\"")
}

pub fn old_def_top_level_rejected_test() {
  expect_err("def f(x: Int): Int = x")
}

pub fn old_dash_comments_rejected_test() {
  expect_err("-- comment\n42")
}

pub fn parenthesised_nullary_ctor_is_still_a_ctor_test() {
  // `None()` remains a constructor application, lowering exactly
  // as before; only the bare form is new.
  expect_ok("match None() { None() -> { 0 } | Some(x) -> { x } }")
}
