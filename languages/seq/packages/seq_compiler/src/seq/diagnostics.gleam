import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import seq/pipeline

/// Diagnostic rendering for the CLI: parse and check errors with
/// source excerpts. Parse error messages embed a byte span
/// (`... at N..M`); check error messages do not. This module is kept
/// free of process side effects so the rendering is unit-testable.
pub fn report(
  name: String,
  source: String,
  error: pipeline.CompileError,
  format_json: Bool,
) -> String {
  case error {
    pipeline.ParseError(message) ->
      case format_json {
        True ->
          json.to_string(
            json.object([
              #("kind", json.string("parse")),
              #("input", json.string(name)),
              #("message", json.string(message)),
              #("span", json.array(span_of(message), of: json.int)),
              #("line", json.int(line_of(source, span_start(message)))),
              #("column", json.int(column_of(source, span_start(message)))),
              #("excerpt", json.string(excerpt_of(source, span_start(message)))),
            ]),
          )
        False ->
          "parse error: "
          <> name
          <> ": "
          <> message
          <> excerpt_text(source, name, message)
      }
    pipeline.CheckError(message) ->
      case format_json {
        True ->
          json.to_string(
            json.object([
              #("kind", json.string("check")),
              #("input", json.string(name)),
              #("message", json.string(message)),
            ]),
          )
        False -> "check error: " <> name <> ": " <> message
      }
  }
}

pub fn span_of(message: String) -> List(Int) {
  case string.split(message, " at ") {
    [_, rest] ->
      case string.split(rest, "..") {
        [start, end_] ->
          case int.parse(start), int.parse(end_) {
            Ok(s), Ok(e) -> [s, e]
            _, _ -> []
          }
        _ -> []
      }
    _ -> []
  }
}

fn span_start(message: String) -> Int {
  case span_of(message) {
    [start, ..] -> start
    [] -> 0
  }
}

/// 1-based line containing byte offset `pos` (ASCII sources; offsets
/// are byte-based, matching the lexer's spans).
pub fn line_of(source: String, pos: Int) -> Int {
  1 + count_newlines(string.slice(source, 0, pos))
}

pub fn column_of(source: String, pos: Int) -> Int {
  let before = string.slice(source, 0, pos)
  case last_index(before, "\n") {
    Some(idx) -> pos - idx
    None -> pos + 1
  }
}

/// The source line containing byte offset `pos`, or "" if out of range.
pub fn excerpt_of(source: String, pos: Int) -> String {
  let lines = string.split(source, "\n")
  case list.drop(lines, line_of(source, pos) - 1) {
    [line, ..] -> line
    [] -> ""
  }
}

fn excerpt_text(source: String, name: String, message: String) -> String {
  case span_of(message) {
    [start, _end, ..] ->
      "\n  --> "
      <> name
      <> ":"
      <> int.to_string(line_of(source, start))
      <> ":"
      <> int.to_string(column_of(source, start))
      <> "\n   |\n "
      <> int.to_string(line_of(source, start))
      <> " | "
      <> excerpt_of(source, start)
      <> "\n   | "
      <> string.repeat(" ", column_of(source, start) - 1)
      <> "^"
    _ -> ""
  }
}

fn count_newlines(text: String) -> Int {
  list.length(string.split(text, "\n")) - 1
}

fn last_index(text: String, needle: String) -> Option(Int) {
  case string.split(text, needle) {
    [_, ..rest] ->
      case list.last(rest) {
        Ok(last_part) ->
          Some(string.length(text) - string.length(last_part) - 1)
        Error(_) -> None
      }
    _ -> None
  }
}
