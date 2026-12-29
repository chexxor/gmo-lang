@target(javascript)
import eyg/interpreter/expression
@target(javascript)
import eyg/interpreter/simple_debug
@target(javascript)
import gleam/io
@target(javascript)
import gleam/list
@target(javascript)
import gleam/option.{Some}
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
@external(javascript, "./ffi.mjs", "currentRuntime")
fn current_runtime() -> String

@target(javascript)
@external(javascript, "./ffi.mjs", "findRuntime")
fn find_runtime(name: String) -> Result(String, String)

@target(javascript)
@external(javascript, "./ffi.mjs", "reexec")
fn reexec(engine: String, args: List(String)) -> Result(Int, String)

@target(javascript)
/// JavaScript entry point: `node|bun build/dev/javascript/seq_compiler/seq_compiler/js_main.mjs ...`
///
/// Same command surface as the Erlang entry point, plus a real
/// run/eval driving `eyg_interpreter`. `--runtime` re-executes
/// this artifact under the named engine (Node or Bun); QuickJS is
/// served only by the sandboxed runner.
pub fn main() -> Nil {
  cli.main(cli.Host(
    argv: argv,
    read_file: read_file,
    write_file: write_file,
    read_stdin: read_stdin,
    halt: halt,
    evaluate: fn(sources, options) { evaluate(main_host(), sources, options) },
    ensure_runtime: ensure_runtime,
  ))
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
    ensure_runtime: fn(_) { Ok(Nil) },
  )
}

@target(javascript)
/// Honour `--runtime` for run/eval: if it names the engine already
/// running this process, do nothing; otherwise re-execute the
/// artifact under the named engine (found on PATH) and exit with
/// its status. `quickjs` has no standalone ESM-capable CLI, so it
/// is served only by the sandboxed runner; until that lands it
/// reports a clear error instead of a wrong guess. Called before
/// any input is read, so the child still sees stdin and the flags.
fn ensure_runtime(options: cli.Options) -> Result(Nil, String) {
  case options.command, options.runtime {
    cli.Run, Some(wanted) ->
      case wanted == current_runtime() {
        True -> Ok(Nil)
        False ->
          case wanted {
            "quickjs" ->
              Error(
                "--runtime quickjs needs the sandboxed runner, which is not built yet; use --runtime node or --runtime bun",
              )
            _ ->
              case find_runtime(wanted) {
                Error(reason) ->
                  Error(
                    "cannot run under "
                    <> wanted
                    <> ": "
                    <> reason
                    <> "\ninstall "
                    <> wanted
                    <> " or drop --runtime (default: the engine that invoked the artifact)",
                  )
                Ok(engine) ->
                  case reexec(engine, argv()) {
                    Ok(status) -> {
                      halt(status)
                      // halt exits; placeholder only satisfies the type.
                      Ok(Nil)
                    }
                    Error(reason) ->
                      Error("re-exec under " <> wanted <> " failed: " <> reason)
                  }
              }
          }
      }
    _, _ -> Ok(Nil)
  }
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
