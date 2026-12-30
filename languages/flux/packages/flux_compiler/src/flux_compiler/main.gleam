@target(erlang)
@external(erlang, "flux_compiler_ffi", "argv")
fn argv() -> List(String)

@target(erlang)
@external(erlang, "flux_compiler_ffi", "read_file")
fn read_file(path: String) -> Result(String, String)

@target(erlang)
@external(erlang, "flux_compiler_ffi", "write_file")
fn write_file(path: String, contents: String) -> Result(Nil, String)

@target(erlang)
@external(erlang, "flux_compiler_ffi", "halt")
fn halt(code: Int) -> Nil

@target(javascript)
@external(javascript, "./ffi.mjs", "argv")
fn argv() -> List(String)

@target(javascript)
@external(javascript, "./ffi.mjs", "read_file")
fn read_file(path: String) -> Result(String, String)

@target(javascript)
@external(javascript, "./ffi.mjs", "write_file")
fn write_file(path: String, contents: String) -> Result(Nil, String)

@target(javascript)
@external(javascript, "./ffi.mjs", "halt")
fn halt(code: Int) -> Nil

import eyg/ir/document
import flux/diagnostics
import flux/pipeline
import gleam/io

/// `fluxc check <file>` - parse, check and lower a flux program,
/// reporting the first failure on stderr. JSON/IR printing commands
/// land with the CLI task; this entry point exists so the pipeline
/// is runnable from day one.
pub fn main() -> Nil {
  case argv() {
    ["check", path] -> {
      case read_file(path) {
        Error(_) -> {
          io.println_error("error: cannot read file: " <> path)
          halt(1)
        }
        Ok(source) ->
          case pipeline.compile(source) {
            Ok(_) -> io.println("ok")
            Error(e) -> {
              io.println_error(diagnostics.render(e))
              halt(1)
            }
          }
      }
    }
    ["emit", input, output] -> {
      case read_file(input) {
        Error(_) -> {
          io.println_error("error: cannot read file: " <> input)
          halt(1)
        }
        Ok(source) ->
          case pipeline.compile(source) {
            Ok(node) ->
              case write_file(output, document.encode(node)) {
                Ok(_) -> io.println("ok")
                Error(e) -> {
                  io.println_error(
                    "error: cannot write " <> output <> ": " <> e,
                  )
                  halt(1)
                }
              }
            Error(e) -> {
              io.println_error(diagnostics.render(e))
              halt(1)
            }
          }
      }
    }
    _ -> {
      io.println_error(
        "usage: fluxc check <file.flux> | fluxc emit <in.flux> <out.packet> | fluxc --help",
      )
      halt(1)
    }
  }
}
