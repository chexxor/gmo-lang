//// The stdio shell of the `seq lsp` server (BEAM only): the loop that
//// reads Content-Length framed messages from standard input, feeds them
//// to `seq/lsp.handle`, and writes the replies back with exact framing.
//// All protocol logic lives in `seq/lsp.gleam`; this module owns only
//// the stream operations.
////
//// `seq lsp` is deliberately BEAM-only: the JavaScript build's host is a
//// different stdio shape, and the extension's default serverPath points at
//// the BEAM artifact. A JS-build LSP shell is a follow-up, not a gap in
//// the protocol core.

@target(erlang)
import gleam/bit_array

@target(erlang)
import gleam/int

@target(erlang)
import gleam/list

@target(erlang)
import gleam/option.{type Option, None, Some}

@target(erlang)
import gleam/string

@target(erlang)
import seq/lsp

@target(erlang)
@external(erlang, "seq_compiler_ffi", "argv")
fn argv() -> List(String)

@target(erlang)
@external(erlang, "seq_compiler_ffi", "read_line")
fn read_line() -> Result(String, Nil)

@target(erlang)
@external(erlang, "seq_compiler_ffi", "read_exact")
fn read_exact(n: Int) -> Result(String, Nil)

@target(erlang)
@external(erlang, "seq_compiler_ffi", "write_stdout")
fn write_stdout(text: String) -> Nil

@target(erlang)
@external(erlang, "seq_compiler_ffi", "halt")
fn halt(code: Int) -> Nil

@target(javascript)
/// `seq lsp` runs on the BEAM build; the JavaScript entry point reports
/// that instead of pretending to serve stdio.
pub fn javascript_stub() -> Nil {
  Nil
}

@target(erlang)
pub fn main() -> Nil {
  case argv() {
    ["lsp", ..] -> serve(lsp.initial())
    _ -> halt(2)
  }
}

@target(erlang)
fn serve(state: lsp.State) -> Nil {
  case read_message() {
    None -> halt(0)
    Some(message) -> {
      let #(state, responses, stop) = lsp.handle(state, message)
      list.each(responses, write_framed)
      case stop {
        True -> halt(0)
        False -> serve(state)
      }
    }
  }
}

@target(erlang)
/// One framed message: header lines until the empty line, then exactly
/// `Content-Length` bytes. EOF at any point ends the session (None).
fn read_message() -> Option(String) {
  case read_headers([]) {
    None -> None
    Some(length) ->
      case read_exact(length) {
        Error(Nil) -> None
        Ok(body) -> Some(body)
      }
  }
}

@target(erlang)
fn read_headers(acc: List(String)) -> Option(Int) {
  case read_line() {
    Error(Nil) -> None
    Ok(line) -> {
      let trimmed = string.trim(line)
      case trimmed {
        "" -> content_length_of(list.reverse(acc))
        _ -> read_headers([trimmed, ..acc])
      }
    }
  }
}

@target(erlang)
fn content_length_of(lines: List(String)) -> Option(Int) {
  case lines {
    [] -> None
    [line, ..rest] -> {
      let lowered = string.lowercase(line)
      case string.starts_with(lowered, "content-length:") {
        True ->
          case int.parse(string.trim_start(string.drop_start(lowered, 15))) {
            Ok(value) -> Some(value)
            Error(_) -> None
          }
        False -> content_length_of(rest)
      }
    }
  }
}

@target(erlang)
fn write_framed(message: String) -> Nil {
  write_stdout(
    "Content-Length: "
    <> int.to_string(bit_array.byte_size(bit_array.from_string(message)))
    <> "\r\n\r\n"
    <> message,
  )
}
