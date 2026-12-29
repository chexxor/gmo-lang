@target(javascript)
import eyg/compiler
@target(javascript)
import eyg/compiler/js
@target(javascript)
import gleam/dict
@target(javascript)
import gleam/result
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
pub fn emit(source: String) -> Result(String, pipeline.CompileError) {
  case pipeline.compile(source) {
    Error(error) -> Error(error)
    Ok(node) -> Ok(compiler.to_js(node, dict.new(), js.basic()))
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

@target(erlang)
/// The Erlang build cannot render JavaScript: `eyg_compiler` is
/// JavaScript-target only. The `js` command reports this plainly
/// instead of guessing (same deferral as `run`/`eval`).
pub fn emit(_source: String) -> Result(String, pipeline.CompileError) {
  Error(pipeline.CheckError("js needs the JavaScript build"))
}
