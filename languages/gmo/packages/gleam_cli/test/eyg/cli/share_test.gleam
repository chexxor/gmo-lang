import eyg/cli/share
import eyg/ir/tree as ir
import gleam/string
import touch_grass/source

/// A module whose spine is only `let` declarations — a transformer-only
/// module — parses without a dummy trailing expression: the entry falls
/// back to the block parse, whose tail is `Vacant`. This is the parse
/// `eyg share` runs, so the share path accepts the same modules the
/// bundle path does.
pub fn share_parse_a_transformer_only_module_without_a_trailing_expression_test() {
  let code =
    "let helper = (x) -> { !int_add(x, 1) }\n"
    <> "let field_get = {transformer: (arg) -> { Ok(Int(helper(1))) }, effects: []}"
  let assert Ok(node) = share.parse_module(code, source.Code(code), False)
  // The block is the two lets over a Vacant tail: no trailing
  // expression was invented, and no binding was dropped.
  let assert #(
    ir.Let("helper", _, #(ir.Let("field_get", _, #(ir.Vacant, _)), _)),
    _,
  ) = node
}

/// A genuinely broken module keeps the expression parse's diagnostic:
/// the block fallback never masks a real syntax error.
pub fn share_parse_keeps_the_original_diagnostic_for_a_broken_module_test() {
  let assert Error(reason) =
    share.parse_module("let x = ", source.Code("let x = "), False)
  assert string.contains(reason, "unexpected end of input")
}
