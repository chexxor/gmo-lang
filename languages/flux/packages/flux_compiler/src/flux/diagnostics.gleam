/// Diagnostics for the flux frontend: one render function per
/// failure, so messages are written once and pinned by tests.
pub type CompileError {
  ParseError(message: String)
  CheckError(message: String)
  /// A refinement is out of the decidable fragment, mentions an
  /// unbound variable, or cannot be proved from the bounds the
  /// checker can compute. Refinements are erased after this stage,
  /// so these never reach IR.
  RefinementError(message: String)
}

pub fn render(error: CompileError) -> String {
  case error {
    ParseError(message) -> "error: parse error: " <> message
    CheckError(message) -> "error: check error: " <> message
    RefinementError(message) -> "error: refinement error: " <> message
  }
}
