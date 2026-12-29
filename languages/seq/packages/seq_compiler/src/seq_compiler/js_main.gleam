@target(javascript)
import eyg/interpreter/expression
@target(javascript)
import eyg/interpreter/simple_debug
@target(javascript)
import gleam/io
@target(javascript)
import gleam/list
@target(javascript)
import seq/pipeline

@target(erlang)
/// This module exists only for the JavaScript target; the BEAM entry
/// point is `seq_compiler/main`. The stub keeps the module non-empty
/// under a BEAM build so `--warnings-as-errors` passes.
pub fn js_entrypoint() -> Nil {
  Nil
}

@target(javascript)
import seq_compiler/cli

@target(javascript)
@external(javascript, "./ffi.mjs", "argv")
fn argv() -> List(String)

@target(javascript)
@external(javascript, "./ffi.mjs", "readFile")
fn read_file(path: String) -> Result(String, String)

@target(javascript)
@external(javascript, "./ffi.mjs", "writeFile")
fn write_file(path: String, contents: String) -> Result(Nil, String)

@target(javascript)
@external(javascript, "./ffi.mjs", "readStdin")
fn read_stdin() -> String

@target(javascript)
@external(javascript, "./ffi.mjs", "halt")
fn halt(code: Int) -> Nil

@target(javascript)
/// JavaScript entry point: `node|bun build/dev/javascript/seq_compiler/seq_compiler/js_main.mjs ...`
///
/// Same command surface as the Erlang entry point, plus a real
/// run/eval driving `eyg_interpreter`. The runtime (Node, Bun,
/// QuickJS) is selected by the host that invokes this file;
/// `--runtime` is accepted and documented for the launcher scripts.
pub fn main() -> Nil {
  cli.main(
    cli.Host(
      argv: argv,
      read_file: read_file,
      write_file: write_file,
      read_stdin: read_stdin,
      halt: halt,
      evaluate: fn(sources, options) { evaluate(main_host(), sources, options) },
    ),
  )
}

@target(javascript)
fn main_host() -> cli.Host {
  cli.Host(
    argv: argv,
    read_file: read_file,
    write_file: write_file,
    read_stdin: read_stdin,
    halt: halt,
    evaluate: fn(_, _) { Nil },
  )
}

@target(javascript)
/// Compile each source and evaluate it with `eyg_interpreter`,
/// printing the inspected value. Compile errors go through the shared
/// diagnostics renderer; runtime errors print the break reason.
fn evaluate(
  host: cli.Host,
  sources: List(#(String, String)),
  _options: cli.Options,
) -> Nil {
  list.each(sources, fn(pair) {
    let #(name, source) = pair
    case pipeline.compile(source) {
      Error(error) -> {
        // Report through the same channel as compile errors.
        io.println_error(
          "runtime error in " <> name <> ": " <> compile_error_text(error),
        )
        host.halt(1)
      }
      Ok(node) ->
        case expression.execute(node, []) {
          Ok(value) -> io.println(simple_debug.inspect(value))
          Error(#(reason, _location, _env, _k)) -> {
            io.println_error(
              "runtime error in "
              <> name
              <> ": "
              <> simple_debug.describe(reason),
            )
            host.halt(1)
          }
        }
    }
  })
}

@target(javascript)
fn compile_error_text(error: pipeline.CompileError) -> String {
  case error {
    pipeline.ParseError(message) -> "parse error: " <> message
    pipeline.CheckError(message) -> "check error: " <> message
  }
}
