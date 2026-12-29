import eyg/ir/tree as ir
import gleam/result
import seq/ast
import seq/check
import seq/elaborate
import seq/lower
import seq/parser

/// The compiler driver. One function per stage, in the order a
/// traditional pipeline runs them:
///
///     source text
///       -> lexer + parser      (seq/parser)   surface AST
///       -> macro expansion    (seq/check)    hygienic
///       -> type checking      (seq/check)     + linearity
///       -> elaboration        (seq/elaborate) core
///       -> lowering           (seq/lower)     EYG-IR
///
/// Each stage consumes only the previous stage's output, so a stage
/// can be tested, snapshotted and mutated independently.
pub type CompileError {
  ParseError(message: String)
  CheckError(message: String)
}

pub fn compile(source: String) -> Result(ir.Node(Nil), CompileError) {
  use checked <- result.try(elaborate_stage(source))
  Ok(checked |> lower.lower)
}

/// Stage dump: source text -> surface AST.
pub fn parse_stage(source: String) -> Result(ast.Program, CompileError) {
  parser.parse(source) |> result.map_error(ParseError)
}

/// Stage dump: source text -> macro-expanded, checked, elaborated
/// core expression (the input to lowering).
pub fn elaborate_stage(source: String) -> Result(ast.Expr, CompileError) {
  use program <- result.try(parse_stage(source))
  use #(checked, zero_arg) <- result.try(
    check.check_program(program)
    |> result.map_error(fn(e) { CheckError(e.message) }),
  )
  // check_program returns the macro-expanded main expression plus the
  // zero-arg codata method table; elaboration runs on that expanded
  // expression, not on the original text.
  Ok(elaborate.elaborate(checked, zero_arg))
}
