@target(javascript)
import eyg/compiler
@target(javascript)
import eyg/compiler/js
@target(javascript)
import gleam/dict
@target(javascript)
import gleam/list
@target(javascript)
import gleam/result
@target(javascript)
import gleam/string
@target(javascript)
import seq/ast
import seq/pipeline
@target(javascript)
import seq_compiler/bindings

@target(javascript)
/// Compile SEQ source to a self-contained JavaScript file: lower to
/// EYG-IR, then render with the same `eyg/compiler.to_js` call the EYG
/// CLI uses for `eyg compile` (empty reference table, `js.basic()`
/// handler). The output is a plain script whose last expression is the
/// program's value, so a host evaluates its text and adapts curried
/// functions and cons-pair lists at the edge — the
/// `examples/embedding_in_browser` pattern.
///
/// Foreign handles (`host` declarations) are the one exception: the
/// host record reaches the program as the free variable
/// `__seq_host`, which the EYG compiler's alpha pass renders as a
/// `$undefined_variable("__seq_host")` break. Programs declaring a
/// host get that break rewritten to `globalThis.__seq_host`, so the
/// host installs its record of functions there before evaluating
/// the script. No IR node or compiler change is involved.
pub fn emit(source: String) -> Result(String, pipeline.CompileError) {
  case pipeline.compile(source) {
    Error(error) -> Error(error)
    Ok(node) -> {
      let text = compiler.to_js(node, dict.new(), js.basic())
      Ok(case uses_host(source) {
        True ->
          string.replace(
            text,
            "$undefined_variable(\"__seq_host\")",
            "globalThis.__seq_host",
          )
        False -> text
      })
    }
  }
}

@target(javascript)
fn uses_host(source: String) -> Bool {
  case pipeline.parse_stage(source) {
    Ok(program) ->
      list.any(program.decls, fn(decl) {
        case decl {
          ast.HostDecl(..) -> True
          _ -> False
        }
      })
    Error(_) -> False
  }
}

@target(javascript)
/// Render the bindings module for a source: one exported object per
/// declared codata/data type, with uncurried, unboxed accessors
/// derived from the declarations (see `seq_compiler/bindings`).
/// The source is compiled first so a broken program reports through
/// the same diagnostics as `emit`; the declarations themselves are
/// read from the surface AST.
pub fn emit_bindings(source: String) -> Result(String, pipeline.CompileError) {
  case pipeline.compile(source) {
    Error(error) -> Error(error)
    Ok(_) ->
      pipeline.parse_stage(source)
      |> result.map(bindings.render)
  }
}

@target(javascript)
/// Render the TypeScript declaration file for `__seq_host` from a
/// source: one curried entry per method of every `host` declaration,
/// named types declared as opaque interfaces (see
/// `seq_compiler/bindings`). Written next to the bindings module by
/// `seq js --bindings`, so a broken program reports through the
/// same diagnostics as `emit`.
pub fn emit_host_dts(source: String) -> Result(String, pipeline.CompileError) {
  case pipeline.compile(source) {
    Error(error) -> Error(error)
    Ok(_) ->
      pipeline.parse_stage(source)
      |> result.map(bindings.render_host_dts)
  }
}

@target(erlang)
/// The Erlang build cannot render JavaScript: `eyg_compiler` is
/// JavaScript-target only. The `js` command reports this plainly
/// instead of guessing (same deferral as `run`/`eval`).
pub fn emit(_source: String) -> Result(String, pipeline.CompileError) {
  Error(pipeline.CheckError("js needs the JavaScript build"))
}
