import gleam/int
import gleeunit
import seq/ast
import seq/diagnostics
import seq/pipeline

pub fn main() {
  gleeunit.main()
}

/// Golden tests for diagnostic rendering: the exact strings the CLI
/// prints on stderr, including source excerpts. If the rendering
/// changes, update this file deliberately.
fn expect_report(
  name: String,
  source: String,
  error: pipeline.CompileError,
  json: Bool,
  expected: String,
) -> Nil {
  let got = diagnostics.report(name, source, error, json)
  case got == expected {
    True -> Nil
    False -> panic as { "diagnostic mismatch for " <> name <> ": got:\n" <> got }
  }
}

pub fn parse_error_text_includes_excerpt_test() {
  expect_report(
    "hello.seq",
    "let x: Int = ;",
    pipeline.ParseError("unexpected ; at 13..14"),
    False,
    "parse error: hello.seq: unexpected ; at 13..14\n"
      <> "  --> hello.seq:1:14\n"
      <> "   |\n"
      <> " 1 | let x: Int = ;\n"
      <> "   |              ^",
  )
}

pub fn parse_error_excerpt_picks_correct_line_test() {
  expect_report(
    "multi.seq",
    "let a: Int = 1;\nlet b: Int = ;",
    pipeline.ParseError("unexpected ; at 29..30"),
    False,
    "parse error: multi.seq: unexpected ; at 29..30\n"
      <> "  --> multi.seq:2:14\n"
      <> "   |\n"
      <> " 2 | let b: Int = ;\n"
      <> "   |              ^",
  )
}

pub fn parse_error_without_span_has_no_excerpt_test() {
  expect_report(
    "<code>",
    "1 + 2",
    pipeline.ParseError("unexpected <eof>"),
    False,
    "parse error: <code>: unexpected <eof>",
  )
}

pub fn parse_error_json_includes_span_test() {
  expect_report(
    "hello.seq",
    "let x: Int = ;",
    pipeline.ParseError("unexpected ; at 13..14"),
    True,
    "{\"kind\":\"parse\",\"input\":\"hello.seq\",\"message\":\"unexpected ; at 13..14\",\"span\":[13,14],\"line\":1,\"column\":14,\"excerpt\":\"let x: Int = ;\"}",
  )
}

pub fn check_error_text_has_no_excerpt_test() {
  expect_report(
    "app.seq",
    "missing add 1",
    pipeline.CheckError("unbound variable missing"),
    False,
    "check error: app.seq: unbound variable missing",
  )
}

pub fn check_error_json_test() {
  expect_report(
    "app.seq",
    "missing add 1",
    pipeline.CheckError("unbound variable missing"),
    True,
    "{\"kind\":\"check\",\"input\":\"app.seq\",\"message\":\"unbound variable missing\"}",
  )
}

pub fn line_and_column_of_multiline_test() {
  case diagnostics.line_of("ab\ncd\nef", 6) {
    3 -> Nil
    other -> panic as { "expected line 3, got " <> int_to_string(other) }
  }
  case diagnostics.column_of("ab\ncd\nef", 7) {
    2 -> Nil
    other -> panic as { "expected column 2, got " <> int_to_string(other) }
  }
  case diagnostics.excerpt_of("ab\ncd\nef", 6) {
    "ef" -> Nil
    other -> panic as { "expected excerpt \"ef\", got " <> other }
  }
}

pub fn parse_stage_returns_ast_test() {
  case pipeline.parse_stage("let x: Int = 1\n x") {
    Ok(_) -> Nil
    Error(e) -> panic as { "parse_stage failed: " <> error_to_string(e) }
  }
}

pub fn parse_stage_rejects_bad_syntax_test() {
  case pipeline.parse_stage("let x: Int = ;") {
    Error(pipeline.ParseError(_)) -> Nil
    _other -> panic as { "expected ParseError" }
  }
}

pub fn elaborate_stage_desugars_with_test() {
  // `with` must become an ordinary let in the elaborated core.
  case
    pipeline.elaborate_stage(
      "codata Logger { log(msg: Str): Unit }\n"
      <> "with log: Logger = Logger { log = (msg: Str): Unit -> { unit } } do unit",
    )
  {
    Ok(expr) ->
      case expr {
        // `with` desugars to an ordinary let in the elaborated core.
        ast.Let(name:, ..) ->
          case name {
            "log" -> Nil
            other -> panic as { "expected let log, got let " <> other }
          }
        _ -> panic as { "expected elaborated core to be a let" }
      }
    Error(e) -> panic as { "elaborate_stage failed: " <> error_to_string(e) }
  }
}

fn int_to_string(n: Int) -> String {
  int.to_string(n)
}

fn error_to_string(e: pipeline.CompileError) -> String {
  case e {
    pipeline.ParseError(m) -> "ParseError(" <> m <> ")"
    pipeline.CheckError(m) -> "CheckError(" <> m <> ")"
  }
}
