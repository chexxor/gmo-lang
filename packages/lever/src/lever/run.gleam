import eyg/interpreter/expression
import eyg/interpreter/simple_debug
import eyg/interpreter/state
import eyg/ir/tree as ir
import eyg/parser
import gleam/result

/// The M0 pipeline: `.eyg` text -> IR -> interpreter value. Pure; the app
/// shell feeds it corpus sources and renders what comes back (lever.md
/// L0.3). Provenance (value -> IR node paths) is M1's addition.
pub type PipelineError {
  /// The source did not parse.
  ParseFailure(String)
  /// The source parsed but evaluation failed; the message names the failing
  /// construct (LR-L2, critic review 2026-12-16).
  EvalFailure(String)
}

/// Parse `.eyg` text into the IR node the interpreter evaluates. This is the
/// same entry point the CLI's `eval` uses (`packages/gleam_cli/src/eyg/cli/
/// eval.gleam` via `touch_grass/source`): `parser.all_from_string` parses the
/// whole program - including a `let` chain - into one expression node.
pub fn source_to_node(
  text: String,
) -> Result(ir.Node(#(Int, Int)), PipelineError) {
  case parser.all_from_string(text) {
    Ok(node) -> Ok(node)
    Error(reason) -> Error(ParseFailure(describe(reason, text)))
  }
}

/// Evaluate a source: parse, then run it in the empty scope (builtins come
/// from `builtin.default`).
pub fn evaluate(
  text: String,
) -> Result(state.Value(#(Int, Int)), PipelineError) {
  use node <- result.try(source_to_node(text))
  evaluate_node(node)
}

/// Evaluate an IR tree directly, in the empty scope. Lever edits patch the
/// tree (L1.2) rather than the source text, so after a patch the app
/// re-evaluates the new tree through this entry point.
pub fn evaluate_node(
  node: ir.Node(#(Int, Int)),
) -> Result(state.Value(#(Int, Int)), PipelineError) {
  case expression.execute(node, []) {
    Ok(value) -> Ok(value)
    Error(debug) -> Error(EvalFailure(describe_debug(debug)))
  }
}

/// Name the construct that stopped the program (LR-L2). The interpreter's
/// debug carries the reason; `simple_debug.describe` renders it in the
/// vocabulary the CLI's reports use - "variable undefined: x", "record ... has
/// no field: name", "tried to run a todo". An output-directed editor whose
/// failure cannot teach the user anything has lost its feedback loop; before
/// LR-L2 every failure read "evaluation failed" and the corpus sweep could
/// not tell an undefined variable from a missing field.
fn describe_debug(debug: state.Debug(#(Int, Int))) -> String {
  let #(reason, _, _, _) = debug
  simple_debug.describe(reason)
}

/// A one-line description of a parse failure. The parser's reason types are
/// many; M0 only needs the failure to be visible, not precise.
fn describe(reason, text: String) -> String {
  parser.format_error(reason, text)
}
