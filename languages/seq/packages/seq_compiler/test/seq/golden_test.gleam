import gleeunit
import seq/pipeline

pub fn main() {
  gleeunit.main()
}

/// Golden error messages: the exact strings a user sees. If a message
/// changes, update this file deliberately - a silent wording drift is
/// how diagnostics rot. Mirrors the birdie-style golden tests in the
/// GMO packages (gleam_parser / gleam_analysis snapshot tests).
fn expect_parse(source: String, message: String) -> Nil {
  case pipeline.compile(source) {
    Error(pipeline.ParseError(m)) ->
      case m == message {
        True -> Nil
        False ->
          panic as { "parse error mismatch for " <> source <> ": got " <> m }
      }
    other ->
      panic as {
        "expected ParseError for " <> source <> ", got " <> debug(other)
      }
  }
}

fn expect_check(source: String, message: String) -> Nil {
  case pipeline.compile(source) {
    Error(pipeline.CheckError(m)) ->
      case m == message {
        True -> Nil
        False ->
          panic as { "check error mismatch for " <> source <> ": got " <> m }
      }
    other ->
      panic as {
        "expected CheckError for " <> source <> ", got " <> debug(other)
      }
  }
}

fn debug(e: Result(a, pipeline.CompileError)) -> String {
  case e {
    Ok(_) -> "Ok"
    Error(pipeline.ParseError(m)) -> "ParseError(" <> m <> ")"
    Error(pipeline.CheckError(m)) -> "CheckError(" <> m <> ")"
  }
}

pub fn parse_unexpected_token_test() {
  expect_parse("let x: Int = ;", "unexpected ; at 13..14")
}

pub fn parse_expected_name_test() {
  expect_parse("fn(1)", "expected a name, found 1 at 3..4")
}

pub fn unbound_variable_test() {
  expect_check("missing + 1", "unbound variable missing")
}

pub fn type_mismatch_test() {
  expect_check(
    "let x: Int = \"no\"; x",
    "type mismatch: expected Int, found Str",
  )
}

pub fn linear_double_use_test() {
  expect_check(
    "let linear x: Int = 1; x + x",
    "linear variable x used 2 times, expected exactly 1",
  )
}

pub fn codata_missing_method_test() {
  expect_check(
    "codata Counter { get(): Int, inc(): Int }\nCounter { get = fn(): Int { 1 } }",
    "codata Counter missing method inc",
  )
}
