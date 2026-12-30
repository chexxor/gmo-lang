import eyg/ir/tree as ir
import flux/ast
import flux/check
import flux/diagnostics
import flux/lower
import flux/parser
import flux/refine
import gleam/result

/// The compiler driver. Stages, in order:
///
///     source text
///       -> lexer + parser      (flux/parser)   surface AST
///       -> check              (flux/check)    names + effect rows
///       -> refine             (flux/refine)  decidable-fragment
///                                              refinement checking,
///                                              erased afterwards
///       -> lowering           (flux/lower)    EYG-IR
///
/// Each stage consumes only the previous stage's output, so a stage
/// can be tested independently.
pub fn compile(
  source: String,
) -> Result(ir.Node(Nil), diagnostics.CompileError) {
  use program <- result.try(case parser.parse(source) {
    Ok(p) -> Ok(p)
    Error(parser.ParseError(message)) -> Error(diagnostics.ParseError(message))
  })
  use _ <- result.try(check.check(program))
  use _ <- result.try(refine.refine(program))
  Ok(lower.lower_program(program))
}

pub fn parse_stage(source: String) -> Result(ast.Program, parser.ParseError) {
  parser.parse(source)
}
