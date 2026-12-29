//// P2 commands wiring: Shift+Arrow motions through `apply`/`interpret`,
//// with `target_col` refreshed horizontally and preserved vertically.
//// Plain shard motions are covered by the cursor suite; this file pins
//// only the new surface.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/option.{Some}
import gleeunit/should
import grout/commands.{
  type State, CaretBackward, CaretForward, KeyArrowDown, KeyArrowLeft,
  KeyArrowRight, KeyArrowUp, KeySelectTo, KeyShiftArrowDown, KeyShiftArrowLeft,
  KeyShiftArrowRight, KeyShiftArrowUp, MoveVisualDown, MoveVisualUp, SelectTo,
  SetCaret, apply, interpret,
}
import grout/storage

fn loaded(source: String) -> State {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  let assert Ok(state) =
    storage.load_state(storage.save(ir.clear_annotation(node)))
  state
}

pub fn plain_arrow_keys_interpret_to_caret_and_visual_motions_test() {
  // Hazel parity: plain arrows move the grapheme caret / visual row;
  // shard motions (MoveNext/MovePrevious/MoveUp) are Ctrl+Alt+arrows
  // in the host, not plain-arrow bindings.
  interpret(KeyArrowRight) |> should.equal(CaretForward)
  interpret(KeyArrowLeft) |> should.equal(CaretBackward)
  interpret(KeyArrowUp) |> should.equal(MoveVisualUp)
  interpret(KeyArrowDown) |> should.equal(MoveVisualDown)
}

pub fn plain_arrow_right_moves_caret_only_and_down_changes_row_test() {
  let start = loaded("let abc = 1\nabc")
  // `let` is shard 0 at caret 0: one plain Right steps the caret,
  // the selection stays on shard 0.
  let assert Ok(a) = apply(start, interpret(KeyArrowRight))
  a.sel |> should.equal(start.sel)
  a.caret |> should.equal(1)
  // Plain Down moves to the next visual row (a later shard), not
  // the next shard on the same row.
  let assert Ok(down) = apply(start, interpret(KeyArrowDown))
  down.sel.focus |> should.not_equal(0)
}

pub fn shift_arrow_keys_interpret_to_caret_and_visual_motions_test() {
  interpret(KeyShiftArrowRight) |> should.equal(CaretForward)
  interpret(KeyShiftArrowLeft) |> should.equal(CaretBackward)
  interpret(KeyShiftArrowUp) |> should.equal(MoveVisualUp)
  interpret(KeyShiftArrowDown) |> should.equal(MoveVisualDown)
}

pub fn caret_forward_crosses_shards_and_refreshes_target_col_test() {
  let start = loaded("let abc = 1\nabc")
  // `let` is shard 0, three graphemes: 0 -> 1 -> 2 -> 3, then the next
  // shard (`abc`) at caret 0, target column tracking the landing.
  let assert Ok(s1) = apply(start, CaretForward)
  s1.caret |> should.equal(1)
  s1.target_col |> should.equal(1)
  let assert Ok(s2) = apply(s1, CaretForward)
  let assert Ok(s3) = apply(s2, CaretForward)
  s3.caret |> should.equal(3)
  s3.target_col |> should.equal(3)
  let assert Ok(s4) = apply(s3, CaretForward)
  s4.sel.focus |> should.equal(1)
  s4.caret |> should.equal(0)
  s4.target_col |> should.equal(4)
  // Backward returns into `let` at its end.
  let assert Ok(s5) = apply(s4, CaretBackward)
  s5.sel.focus |> should.equal(0)
  s5.caret |> should.equal(3)
}

pub fn move_visual_preserves_target_col_through_apply_test() {
  // Walk `let` to caret 3 (target_col 3), then down: row 1's `abc` at
  // caret 3. Up again with target_col preserved lands back on `let`
  // at caret 3 — a short-row clamp would have dragged the column.
  let start = loaded("let abc = 1\nabc")
  let assert Ok(a) = apply(start, CaretForward)
  let assert Ok(b) = apply(a, CaretForward)
  let assert Ok(c) = apply(b, CaretForward)
  let assert Ok(down) = apply(c, MoveVisualDown)
  should.be_true(down.sel.focus > 0)
  down.caret |> should.equal(3)
  down.target_col |> should.equal(3)
  let assert Ok(up) = apply(down, MoveVisualUp)
  up.sel.focus |> should.equal(0)
  up.caret |> should.equal(3)
  up.target_col |> should.equal(3)
}

pub fn move_visual_down_from_last_row_is_fixed_point_test() {
  let start = loaded("let abc = 1\nabc")
  // Jump to the last shard via SetCaret-free walk: forward until the
  // focus is the last shard is fragile, so use MoveVisualDown from the
  // first row twice: the second is the fixed point.
  let assert Ok(a) = apply(start, MoveVisualDown)
  apply(a, MoveVisualDown) |> should.equal(Ok(a))
}

pub fn select_to_extends_focus_and_keeps_anchor_test() {
  interpret(KeySelectTo(3)) |> should.equal(SelectTo(3))
  let start = loaded("let abc = 1\nabc")
  let assert Ok(a) = apply(start, SelectTo(3))
  a.sel.anchor |> should.equal(0)
  a.sel.focus |> should.equal(3)
  // Out-of-range focus clamps to the last shard, never past it.
  let assert Ok(b) = apply(a, SelectTo(99))
  b.sel.focus |> should.equal(4)
}

pub fn set_caret_preserves_target_col_test() {
  let start = loaded("let abc = 1\nabc")
  let assert Ok(a) = apply(start, CaretForward)
  let assert Ok(b) = apply(a, SetCaret(2))
  b.caret |> should.equal(2)
  b.target_col |> should.equal(1)
}
