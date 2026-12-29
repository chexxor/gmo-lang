@target(erlang)
import seq_compiler/cli
@target(erlang)
import seq_compiler/lsp_main

@target(erlang)
@external(erlang, "seq_compiler_ffi", "argv")
fn argv() -> List(String)

@target(erlang)
@external(erlang, "seq_compiler_ffi", "read_file")
fn read_file(path: String) -> Result(String, String)

@target(erlang)
@external(erlang, "seq_compiler_ffi", "write_file")
fn write_file(path: String, contents: String) -> Result(Nil, String)

@target(erlang)
@external(erlang, "seq_compiler_ffi", "read_stdin")
fn read_stdin() -> String

@target(erlang)
@external(erlang, "seq_compiler_ffi", "halt")
fn halt(code: Int) -> Nil

@target(javascript)
/// Erlang entry point: `gleam run -m seq_compiler/main -- [command] [flags] <file.seq>...`
///
/// Compile/check/parse/elaborate run here; run/eval need the JavaScript
/// build (`seq_compiler/js_main`), which drives `eyg_interpreter`.
pub fn javascript_stub() -> Nil {
  Nil
}

@target(erlang)
pub fn main() -> Nil {
  // `seq lsp` is its own stdio server (seq_compiler/lsp_main); the rest of
  // the CLI goes through cli.main.
  case argv() {
    ["lsp", ..] -> lsp_main.main()
    _ -> Nil
  }
  cli.main(cli.Host(
    argv: argv,
    read_file: read_file,
    write_file: write_file,
    read_stdin: read_stdin,
    halt: halt,
    evaluate: fn(sources, options) {
      cli.defer_evaluation(main_host(), sources, options)
    },
    emit_js: fn(sources, _options) { cli.defer_js(main_host(), sources) },
    // The BEAM build cannot re-exec into a JS engine; defer_evaluation
    // reports that plainly when run/eval is requested.
    ensure_runtime: fn(_) { Ok(Nil) },
  ))
}

@target(erlang)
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
