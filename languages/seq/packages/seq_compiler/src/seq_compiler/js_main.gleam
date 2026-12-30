@target(javascript)
import eyg/interpreter/expression
@target(javascript)
import eyg/interpreter/simple_debug
@target(javascript)
import gleam/io
@target(javascript)
import gleam/list
@target(javascript)
import gleam/option.{None, Some}
@target(javascript)
import gleam/string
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
import seq/diagnostics as seq_diagnostics
@target(javascript)
import seq_compiler/cli
@target(javascript)
import seq_compiler/emit_js
@target(javascript)
import seq_compiler/js_lsp_main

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
@external(javascript, "./ffi.mjs", "sandboxRunner")
fn sandbox_runner() -> String

@target(javascript)
@external(javascript, "./ffi.mjs", "hostEngine")
fn host_engine() -> String

@target(javascript)
@external(javascript, "./ffi.mjs", "spawnInput")
fn spawn_input(
  engine: String,
  script: String,
  args: List(String),
  input: String,
) -> Result(Int, String)

@target(javascript)
/// JavaScript entry point: `node|bun build/dev/javascript/seq_compiler/seq_compiler/js_main.mjs ...`
///
/// Same command surface as the Erlang entry point, plus a real
/// run/eval driving `eyg_interpreter`. `--runtime` re-executes
/// this artifact under the named engine (Node or Bun); QuickJS is
/// served only by the sandboxed runner.
pub fn main() -> Nil {
  // `seq lsp` is its own stdio server (seq_compiler/js_lsp_main);
  // the rest of the CLI goes through cli.main.
  case argv() {
    ["lsp", ..] -> js_lsp_main.main()
    _ -> Nil
  }
  cli.main(cli.Host(
    argv: argv,
    read_file: read_file,
    write_file: write_file,
    read_stdin: read_stdin,
    halt: halt,
    evaluate: fn(sources, options) { evaluate(main_host(), sources, options) },
    emit_js: emit_js,
    ensure_runtime: ensure_runtime,
  ))
}

@target(javascript)
/// Emit each source as self-contained JavaScript. With `--out`, write
/// the single result to the file instead of stdout (the CLI already
/// enforced exactly one input). Compile errors report through the
/// shared diagnostics channel and halt 1, as `compile` does.
fn emit_js(sources: List(#(String, String)), options: cli.Options) -> Nil {
  let results =
    list.map(sources, fn(pair) {
      let #(name, source) = pair
      case emit_js.emit(source) {
        Error(error) -> {
          io.println_error(seq_diagnostics.report(
            name,
            source,
            error,
            options.format_json,
          ))
          halt(1)
          Error(Nil)
        }
        Ok(text) -> Ok(text)
      }
    })
  case options.out {
    Some(file) ->
      case results {
        [Ok(text)] ->
          case write_file(file, text) {
            Ok(_) -> Nil
            Error(reason) -> {
              io.println_error("cannot write " <> file <> ": " <> reason)
              halt(1)
            }
          }
        _ -> {
          io.println_error("usage: --out requires exactly one input file")
          halt(2)
        }
      }
    None ->
      list.each(results, fn(result) {
        case result {
          Ok(text) -> io.println(text)
          Error(_) -> Nil
        }
      })
  }
  case options.bindings {
    Some(file) ->
      case sources {
        [#(_, source)] ->
          case emit_js.emit_bindings(source) {
            Error(error) -> {
              io.println_error(seq_diagnostics.report(
                "<bindings>",
                source,
                error,
                options.format_json,
              ))
              halt(1)
            }
            Ok(text) ->
              case write_file(file, text) {
                Ok(_) -> Nil
                Error(reason) -> {
                  io.println_error("cannot write " <> file <> ": " <> reason)
                  halt(1)
                }
              }
          }
        _ -> {
          io.println_error("usage: --bindings requires exactly one input file")
          halt(2)
        }
      }
    None -> Nil
  }
  // `--bindings` also writes the TypeScript declaration file for
  // `__seq_host` alongside the bindings module: `js/bindings.js`
  // becomes `js/bindings.d.ts`.
  case options.bindings {
    Some(file) ->
      case sources {
        [#(_, source)] ->
          case emit_js.emit_host_dts(source) {
            Error(error) -> {
              io.println_error(seq_diagnostics.report(
                "<bindings.d.ts>",
                source,
                error,
                options.format_json,
              ))
              halt(1)
            }
            Ok(text) ->
              case write_file(dts_path(file), text) {
                Ok(_) -> Nil
                Error(reason) -> {
                  io.println_error(
                    "cannot write " <> dts_path(file) <> ": " <> reason,
                  )
                  halt(1)
                }
              }
          }
        _ -> {
          io.println_error("usage: --bindings requires exactly one input file")
          halt(2)
        }
      }
    None -> Nil
  }
}

@target(javascript)
/// The declaration file written next to a bindings module: the
/// `.js` extension becomes `.d.ts`, anything else gains one.
fn dts_path(file: String) -> String {
  case string.ends_with(file, ".js") {
    True -> string.drop_end(file, 3) <> ".d.ts"
    False -> file <> ".d.ts"
  }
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
    emit_js: fn(_, _) { Nil },
    ensure_runtime: fn(_) { Ok(Nil) },
  )
}

@target(javascript)
/// Honour `--runtime` for run/eval: if it names the engine already
/// running this process, do nothing; otherwise re-execute the
/// artifact under the named engine (found on PATH) and exit with
/// its status. `quickjs` is served by the sandboxed runner in
/// `evaluate`, not by re-exec. Called before any input is read, so
/// the child still sees stdin and the flags.
fn ensure_runtime(options: cli.Options) -> Result(Nil, String) {
  case options.command, options.runtime {
    cli.Run, Some(wanted) ->
      case wanted == current_runtime() {
        True -> Ok(Nil)
        False ->
          case wanted {
            "quickjs" -> Ok(Nil)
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
/// Decide whether a run/eval goes through the QuickJS sandbox:
/// always for `--runtime quickjs`; for stdin/`-c` input unless
/// `--trusted` opts out. File inputs run directly. Under direct
/// QuickJS (no host process) nothing can spawn a sandbox runner,
/// and QuickJS itself is already a sandboxed engine with no FS,
/// network or process, so stdin/`-c` run directly there.
fn sandboxed(options: cli.Options) -> Bool {
  case current_runtime() {
    "quickjs" -> False
    _ ->
      case options.runtime {
        Some("quickjs") -> True
        _ ->
          case options.trusted {
            True -> False
            False ->
              case options.code {
                Some(_) -> True
                None -> list.contains(options.inputs, "-")
              }
          }
      }
  }
}

@target(javascript)
/// Run one source through the sandbox host runner, feeding it on
/// stdin. The runner compiles and evaluates inside QuickJS; its
/// exit status becomes ours.
fn evaluate_sandboxed(source: String) -> Nil {
  case
    spawn_input(host_engine(), sandbox_runner(), ["--source-stdin"], source)
  {
    Ok(status) -> halt(status)
    Error(reason) -> {
      io.println_error(
        "sandboxed run failed: "
        <> reason
        <> " (is `npm install` done in the seq_compiler package?)",
      )
      halt(1)
    }
  }
}

@target(javascript)
/// Compile each source and evaluate it with `eyg_interpreter`,
/// printing the inspected value. Sandboxed runs go through the
/// QuickJS host runner instead. Compile errors go through the
/// shared diagnostics renderer; runtime errors print the break
/// reason.
fn evaluate(
  host: cli.Host,
  sources: List(#(String, String)),
  options: cli.Options,
) -> Nil {
  case sandboxed(options) {
    True ->
      list.each(sources, fn(pair) {
        let #(_, source) = pair
        evaluate_sandboxed(source)
      })
    False ->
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
}

@target(javascript)
fn compile_error_text(error: pipeline.CompileError) -> String {
  case error {
    pipeline.ParseError(message) -> "parse error: " <> message
    pipeline.CheckError(message) -> "check error: " <> message
  }
}
