//// P2-2 spike tests for grout/highlight: the ported Tile/Nib/Mold
//// invariants and the rows -> group -> outline -> svg pipeline, over a
//// multi-row projected text with hand-computed byte spans.
////
//// Text: "let x =\n  x + 1\n"
////   row 0: let(0-3) x(4-5) =(6-7)
////   row 1: x(11-12) +(13-14) 1(15-16)

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import grout/corpus_snapshot.{programs}
import grout/cursor.{Sel}
import grout/highlight as hl
import grout/projection.{project}
import grout/shards.{
  type Role, type Shard, Binder, Equals, KeywordLet, Leaf, Open, Shard,
}

const text = "let x =\n  x + 1\n"

fn shard(index: Int, role: Role, start: Int, end: Int) -> Shard {
  Shard(path: [index], owner: [index], role: role, span: #(start, end))
}

fn shards() -> List(Shard) {
  [
    shard(0, KeywordLet, 0, 3),
    shard(1, Binder("x"), 4, 5),
    shard(2, Equals, 6, 7),
    shard(3, Leaf, 10, 11),
    shard(4, Open, 12, 13),
    shard(5, Leaf, 14, 15),
  ]
}

pub fn tile_invariant_complete_let_test() {
  let tile =
    hl.Tile(
      id: 1,
      form: hl.Compound(label: ["let", "=", "in"]),
      sort: "Exp",
      shards: [0, 1, 2],
      children: [[hl.TilePiece(hl.Tile(2, hl.Tok("x"), "Pat", [0], []))], []],
    )
  hl.valid_tile(tile) |> should.equal(True)
  hl.is_complete(tile) |> should.equal(True)
  hl.arity(tile.form) |> should.equal(3)
}

pub fn tile_invariant_rejects_child_count_mismatch_test() {
  // 3 shards require exactly 2 children; 1 child breaks
  // length(children) == length(shards) - 1.
  let tile =
    hl.Tile(
      id: 1,
      form: hl.Compound(label: ["let", "=", "in"]),
      sort: "Exp",
      shards: [0, 1, 2],
      children: [[]],
    )
  hl.valid_tile(tile) |> should.equal(False)
}

pub fn tile_invariant_rejects_unsorted_and_out_of_range_shards_test() {
  hl.Tile(
    id: 1,
    form: hl.Compound(label: ["(", ")"]),
    sort: "Exp",
    shards: [1, 0],
    children: [[]],
  )
  |> hl.valid_tile
  |> should.equal(False)
  hl.Tile(
    id: 1,
    form: hl.Compound(label: ["(", ")"]),
    sort: "Exp",
    shards: [0, 2],
    children: [[]],
  )
  |> hl.valid_tile
  |> should.equal(False)
}

pub fn rows_of_range_merges_shards_on_a_row_test() {
  // Projected `small/01_arith`: row 0 is `let x = 5`; shards 0..2 are
  // `let`, `x`, `=`, merged into one row spanning cols 0..7.
  let #(text, shards) = projected("small/01_arith")
  let rows = hl.rows_of_range(text, shards, 0, 2)
  rows
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 0,
      right_col: 7,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ])
}

pub fn rows_of_range_spans_rows_test() {
  // From the first `=` through the second `let`: the tail of row 0
  // (including the `5` Leaf, so the right tip is Convex) and the head
  // of row 1, both bounded on the left by a Concave `let`/`=`.
  let #(text, shards) = projected("small/01_arith")
  let eq = nth_index_of_text(text, shards, "=", 0)
  let second_let = nth_index_of_text(text, shards, "let", 1)
  let rows = hl.rows_of_range(text, shards, eq, second_let)
  rows
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 6,
      right_col: 9,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Right),
    ),
    hl.RowData(
      row: 1,
      left_col: 0,
      right_col: 3,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ])
}

pub fn selected_and_indicated_test() {
  // Projected `small/01_arith` has four rows; selecting the whole range
  // (through the final `z`) yields one RowData per row.
  let #(text, shards) = projected("small/01_arith")
  let last = nth_index_of_text(text, shards, "z", 1)
  hl.selected(text, shards, Sel(anchor: 0, focus: last))
  |> list_length_should(4)
  // The `5` in `let x = 5` is a Leaf at row 0, cols 8..9.
  let five = nth_index_of_text(text, shards, "5", 0)
  hl.indicated(text, shards, Sel(anchor: five, focus: five))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 8,
      right_col: 9,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

fn list_length_should(rows: List(hl.RowData), expected: Int) {
  rows |> list_length() |> should.equal(expected)
}

fn list_length(rows: List(a)) -> Int {
  case rows {
    [] -> 0
    [_, ..rest] -> 1 + list_length(rest)
  }
}

pub fn clip_char_selection_clips_and_clears_tips_test() {
  // Projected `small/01_arith`: row 0 is `let x = 5` (graphemes 0..9,
  // newline at 9), row 1 starts at grapheme 10. Clip left to grapheme
  // 4 (the binder `x`) and right to grapheme 13 (row 1, col 3 — the
  // end of the binder `y`). The range includes the `5` Leaf, so row
  // 0's right tip is Convex.
  let #(text, shards) = projected("small/01_arith")
  let y = nth_index_of_text(text, shards, "y", 0)
  let clipped =
    hl.selected_clipped(
      text,
      shards,
      Sel(anchor: 0, focus: y),
      Some(4),
      Some(13),
    )
  clipped
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 4,
      right_col: 9,
      left_tip: None,
      right_tip: Some(hl.Right),
    ),
    hl.RowData(
      row: 1,
      left_col: 0,
      right_col: 3,
      left_tip: Some(hl.Right),
      right_tip: None,
    ),
  ])
}

pub fn highlights_of_each_keeps_consecutive_occurrences_separate_test() {
  // var-highlight rows on adjacent rows are independent occurrences:
  // highlights_of would fuse them into one group spanning both rows,
  // highlights_of_each keeps one group (one row) per occurrence.
  let rows = [
    hl.RowData(
      row: 2,
      left_col: 20,
      right_col: 27,
      left_tip: None,
      right_tip: None,
    ),
    hl.RowData(
      row: 3,
      left_col: 40,
      right_col: 47,
      left_tip: None,
      right_tip: None,
    ),
    hl.RowData(
      row: 3,
      left_col: 60,
      right_col: 67,
      left_tip: None,
      right_tip: None,
    ),
  ]
  // highlights_of fuses the row-2 and first row-3 occurrences into
  // one group spanning both rows (the reported bug).
  hl.highlights_of(rows, ["var-highlight"]) |> list.length |> should.equal(2)
  let groups = hl.highlights_of_each(rows, ["var-highlight"])
  groups |> list.length |> should.equal(3)
  list.all(groups, fn(g) { g.max_row == g.min_row }) |> should.equal(True)
}

pub fn group_consecutive_splits_on_gaps_test() {
  let rows = [
    hl.RowData(
      row: 0,
      left_col: 0,
      right_col: 3,
      left_tip: None,
      right_tip: None,
    ),
    hl.RowData(
      row: 1,
      left_col: 0,
      right_col: 3,
      left_tip: None,
      right_tip: None,
    ),
    hl.RowData(
      row: 3,
      left_col: 0,
      right_col: 3,
      left_tip: None,
      right_tip: None,
    ),
  ]
  hl.group_consecutive(rows) |> should.equal([first_two(rows), last_one(rows)])
}

fn first_two(rows: List(a)) -> List(a) {
  case rows {
    [a, b, ..] -> [a, b]
    _ -> rows
  }
}

fn last_one(rows: List(a)) -> List(a) {
  case rows {
    [_, _, c, ..] -> [c]
    _ -> rows
  }
}

pub fn outline_path_traces_a_closed_outline_test() {
  let rows = [
    hl.RowData(
      row: 0,
      left_col: 0,
      right_col: 3,
      left_tip: None,
      right_tip: None,
    ),
    hl.RowData(
      row: 1,
      left_col: 0,
      right_col: 3,
      left_tip: None,
      right_tip: None,
    ),
  ]
  // A square edge is a zero-run chevron (Hazel chevronf): two
  // half-row Line steps, same geometry as one straight segment.
  // Hazel's closed outline: top edge first, then the chevroned
  // right side, bottom, chevroned left side, and Close.
  hl.outline_path(rows, 0.0, 0)
  |> should.equal([
    hl.Move(0.0, 0.0),
    hl.H(3.0),
    hl.Line(3.0, 0.5),
    hl.Line(3.0, 1.0),
    hl.Line(3.0, 1.5),
    hl.Line(3.0, 2.0),
    hl.H(0.0),
    hl.Line(0.0, 1.5),
    hl.Line(0.0, 1.0),
    hl.Line(0.0, 0.5),
    hl.Line(0.0, 0.0),
    hl.Close,
  ])
}

pub fn outline_path_convex_tips_bulge_outward_test() {
  // A leaf (Convex) outline inverts the bracket: both chevrons step
  // *past* the edge (rx + 0.32 / lx - 0.32), as in Hazel's
  // ShardDec.chevron. A delimiter (Concave) notches inward.
  let leaf = [
    hl.RowData(
      row: 0,
      left_col: 1,
      right_col: 4,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ]
  hl.outline_path(leaf, 0.0, 0)
  |> should.equal([
    hl.Move(1.0, 0.0),
    hl.H(4.0),
    hl.Line(4.32, 0.5),
    hl.Line(4.0, 1.0),
    hl.H(1.0),
    hl.Line(0.6799999999999999, 0.5),
    hl.Line(1.0, 0.0),
    hl.Close,
  ])
  let delimiter = [
    hl.RowData(
      row: 0,
      left_col: 1,
      right_col: 4,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ]
  hl.outline_path(delimiter, 0.0, 0)
  |> should.equal([
    hl.Move(1.0, 0.0),
    hl.H(4.0),
    hl.Line(3.68, 0.5),
    hl.Line(4.0, 1.0),
    hl.H(1.0),
    hl.Line(1.32, 0.5),
    hl.Line(1.0, 0.0),
    hl.Close,
  ])
}

pub fn bbox_and_svg_of_group_test() {
  let rows = [
    hl.RowData(
      row: 1,
      left_col: 2,
      right_col: 3,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ]
  // shape_adjust (0.192 for same-side tips) plus |caret_run| (0.32):
  // left edge 2.192, extended to 1.872; right edge 2.808, extended to 3.128.
  hl.bbox(rows) |> should.equal(Some(#(1.872, 3.1279999999999997, 1, 1)))
  case hl.svg_of_group(rows, ["selected"]) {
    Some(hl.SvgGroup(classes: classes, min_row: min_row, max_row: max_row, ..)) -> {
      classes |> should.equal(["selected"])
      min_row |> should.equal(1)
      max_row |> should.equal(1)
    }
    None -> should.fail()
  }
  hl.highlights_of([], ["selected"]) |> should.equal([])
  hl.svg_of_group([], ["selected"]) |> should.equal(None)
}

pub fn bbox_uses_shape_adjust_not_flat_padding_test() {
  // Same span, different tip shapes: Concave pads by concave_offset
  // (0.256) + caret_run, Convex by convex_offset (0.192) + caret_run.
  // A flat 0.5 pad for both would give identical boxes.
  let concave = [
    hl.RowData(
      row: 1,
      left_col: 2,
      right_col: 3,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ]
  hl.bbox(concave) |> should.equal(Some(#(1.424, 3.576, 1, 1)))
}

pub fn outline_path_equals_apex_test() {
  // A one-character Concave highlight (the `=` at cols 6..7): the two
  // chevrons step 0.32 inward, so the apexes are 6.68 and 6.32 — with a
  // 0.5 run they would both be 6.5 and meet at the midpoint.
  let equals = [
    hl.RowData(
      row: 0,
      left_col: 6,
      right_col: 7,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ]
  hl.outline_path(equals, 0.0, 0)
  |> should.equal([
    hl.Move(6.0, 0.0),
    hl.H(7.0),
    hl.Line(6.68, 0.5),
    hl.Line(7.0, 1.0),
    hl.H(6.0),
    hl.Line(6.32, 0.5),
    hl.Line(6.0, 0.0),
    hl.Close,
  ])
}

pub fn var_highlight_finds_same_spelling_names_test() {
  // Projected `small/01_arith`: focus the `x` inside `!int_add(x, 3)`;
  // the binder `x` on row 0 (cols 4..5) matches.
  let #(text, shards) = projected("small/01_arith")
  let use_index = nth_index_of_text(text, shards, "x", 1)
  hl.var_highlight(text, shards, Sel(anchor: use_index, focus: use_index))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 4,
      right_col: 5,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
  // Focus a non-name delimiter: no var highlight.
  let eq = nth_index_of_text(text, shards, "=", 0)
  hl.var_highlight(text, shards, Sel(anchor: eq, focus: eq))
  |> should.equal([])
}

pub fn var_highlight_field_access_underlines_member_pair_test() {
  // Selecting `years` in `rebuilt.years` dotted-underlines the
  // whole `years: age` pair in the record literal — not just the
  // key, and not the `{years: rebuilt.years}` pair that contains
  // the focus itself.
  let #(text, shards) =
    project_source(
      "let rebuilt = {label: !string_append(name, \"!\"), years: age, home: updated.city, enabled: updated.active}\nlet {label} = rebuilt\n{label: label, years: rebuilt.years}",
    )
  // Occurrences: `years: age` (row 0), `years:` (row 2), then
  // the field access `rebuilt.years` — the third.
  let access = nth_index_of_text(text, shards, "years", 2)
  access |> should.not_equal(-1)
  hl.var_highlight(text, shards, Sel(anchor: access, focus: access))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 49,
      right_col: 59,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn var_highlight_pattern_key_underlines_member_pair_test() {
  // A destructuring pattern key is the binding of the field:
  // selecting `label` in `let {label} = rebuilt` dotted-underlines
  // every `label:` definition as a whole pair: the record above
  // and the `{label: label, …}` on row 2 — and the variable's use
  // as a single token (the `label` value on row 2).
  let #(text, shards) =
    project_source(
      "let rebuilt = {label: !string_append(name, \"!\"), years: age, home: updated.city, enabled: updated.active}\nlet {label} = rebuilt\n{label: label, years: rebuilt.years}",
    )
  let pattern = nth_index_of_text(text, shards, "label", 1)
  pattern |> should.not_equal(-1)
  hl.var_highlight(text, shards, Sel(anchor: pattern, focus: pattern))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 15,
      right_col: 47,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Left),
    ),
    hl.RowData(
      row: 2,
      left_col: 1,
      right_col: 13,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
    hl.RowData(
      row: 2,
      left_col: 8,
      right_col: 13,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn var_highlight_member_definition_underlines_use_sites_test() {
  // The reverse of the field-access case: selecting the `years:`
  // definition in the record literal dotted-underlines just the
  // `years` token of `rebuilt.years` — the use-site, not a pair,
  // and not the other `years:` definition on row 2.
  let #(text, shards) =
    project_source(
      "let rebuilt = {label: !string_append(name, \"!\"), years: age, home: updated.city, enabled: updated.active}\nlet {label} = rebuilt\n{label: label, years: rebuilt.years}",
    )
  let definition = index_of_text(text, shards, "years", 0)
  definition |> should.not_equal(-1)
  hl.var_highlight(text, shards, Sel(anchor: definition, focus: definition))
  |> should.equal([
    hl.RowData(
      row: 2,
      left_col: 30,
      right_col: 35,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn var_highlight_member_definition_underlines_pattern_key_test() {
  // A destructuring pattern key is a use-site of the field it
  // extracts: selecting the `label:` definition underlines the
  // `label` in `let {label} = rebuilt`, not the row-2 member.
  let #(text, shards) =
    project_source(
      "let rebuilt = {label: !string_append(name, \"!\"), years: age}\nlet {label} = rebuilt\n{label: label}",
    )
  let definition = index_of_text(text, shards, "label", 0)
  definition |> should.not_equal(-1)
  hl.var_highlight(text, shards, Sel(anchor: definition, focus: definition))
  |> should.equal([
    hl.RowData(
      row: 1,
      left_col: 5,
      right_col: 10,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn expanded_covers_enclosing_node_only_test() {
  // The whole-document selection has no enclosing node, and an
  // out-of-range selection draws nothing. The positive cases
  // (level header / enclosing member) are covered by the reported-
  // example tests below over a real projection.
  hl.expanded(text, shards(), Sel(anchor: 0, focus: 5)) |> should.equal([])
  hl.expanded(text, shards(), Sel(anchor: 99, focus: 100)) |> should.equal([])
}

pub fn expanded_for_record_key_rings_the_pair_test() {
  // The ring for `age` is the whole `age: 25` pair (both tips
  // outward), not `, age:` — the preceding comma is stamped at
  // `age`'s marker path and must not be the ring's first shard.
  let #(text, shards) = project_source(reported)
  let age = index_of_text(text, shards, "age", 0)
  age |> should.not_equal(-1)
  hl.expanded(text, shards, Sel(anchor: age, focus: age))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 27,
      right_col: 34,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn expanded_for_first_record_key_rings_the_pair_test() {
  // The first member's `Key` rings just `label: <value>`, not the whole
  // record (its marker path is stamped one step shorter, so the climb
  // would land on the record node).
  let #(text, shards) =
    project_source(
      "let rebuilt = {label: !string_append(name, \"!\"), years: age}",
    )
  let label = index_of_text(text, shards, "label", 0)
  label |> should.not_equal(-1)
  hl.expanded(text, shards, Sel(anchor: label, focus: label))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 15,
      right_col: 47,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Left),
    ),
  ])
}

pub fn expanded_for_record_colon_rings_the_pair_test() {
  // The `:` shares the Key's marker path, so it rings the same
  // `age: 31` pair — not the whole `{age: 31, ..person}` record.
  let #(text, shards) = project_source("let updated = {age: 31, ..person}")
  let colon = index_of_text(text, shards, ":", 0)
  colon |> should.not_equal(-1)
  hl.expanded(text, shards, Sel(anchor: colon, focus: colon))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 15,
      right_col: 22,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn expanded_for_spread_rings_the_spread_test() {
  // The `..` of a record overwrite rings `..person` (the tail
  // node's span), not the whole record.
  let #(text, shards) = project_source("let updated = {age: 31, ..person}")
  let spread = index_of_text(text, shards, "..", 0)
  spread |> should.not_equal(-1)
  hl.expanded(text, shards, Sel(anchor: spread, focus: spread))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 24,
      right_col: 32,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn expanded_for_list_spread_rings_the_spread_test() {
  // `..` is not record-only: a list spread rings `..tail`, not the
  // whole list.
  let #(text, shards) = project_source("let xs = [1, ..tail]")
  let spread = index_of_text(text, shards, "..", 0)
  spread |> should.not_equal(-1)
  hl.expanded(text, shards, Sel(anchor: spread, focus: spread))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 13,
      right_col: 19,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn expanded_for_bang_rings_the_builtin_only_test() {
  // The `!` rings just `!string_append`, not `!string_append(name`:
  // the generic climb lands on the inner `Apply`, a partial
  // subrange of the call.
  let #(text, shards) =
    project_source(
      "let rebuilt = {label: !string_append(name, \"'!\"), years: age}",
    )
  let bang = index_of_text(text, shards, "!", 0)
  bang |> should.not_equal(-1)
  hl.expanded(text, shards, Sel(anchor: bang, focus: bang))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 22,
      right_col: 36,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn expanded_for_wrapper_delimiters_rings_nothing_test() {
  // The operator's 2026-12-24 report, over their exact program:
  // clicking `)` in `!string_append(name, "!")` or `}` on the
  // record drew a full border around the whole call/record. A
  // wrapper delimiter is pair-only (the host washes its match at
  // the same path), like `let`/`=` — not a `key: value` pair,
  // which has a hole. The `,` between members is a delimiter
  // too: it indicates itself, with no ring and no underline.
  let #(text, shards) =
    project_source(
      "let rebuilt = {label: !string_append(name, \"'!\"), years: age, home: updated.city, enabled: updated.active}\nlet {label} = rebuilt\n{label: label, years: rebuilt.years}",
    )
  // `)` of the call (first `)`), `}` of the record (first `}`),
  // `{` of the record (first `{`), and a `,` between members
  // (first `,` after the record's `{`).
  let close_paren = index_of_text(text, shards, ")", 0)
  let close_brace = index_of_text(text, shards, "}", 0)
  let open_brace = index_of_text(text, shards, "{", 0)
  let comma = index_of_text(text, shards, ",", 20)
  close_paren |> should.not_equal(-1)
  close_brace |> should.not_equal(-1)
  open_brace |> should.not_equal(-1)
  comma |> should.not_equal(-1)
  hl.expanded(text, shards, Sel(anchor: close_paren, focus: close_paren))
  |> should.equal([])
  hl.expanded(text, shards, Sel(anchor: close_brace, focus: close_brace))
  |> should.equal([])
  hl.expanded(text, shards, Sel(anchor: open_brace, focus: open_brace))
  |> should.equal([])
  hl.expanded(text, shards, Sel(anchor: comma, focus: comma))
  |> should.equal([])
  // No underline either: `member_underline` is `Key`/`Colon` only.
  hl.member_underline(text, shards, Sel(anchor: comma, focus: comma))
  |> should.equal([])
  hl.member_underline(
    text,
    shards,
    Sel(anchor: close_brace, focus: close_brace),
  )
  |> should.equal([])
}

pub fn expanded_for_plain_leaf_rings_nothing_test() {
  // Clicking `name` in `!string_append(name, "!")` must not ring
  // `!string_append(name)`: a plain leaf is not a wrapper, so no
  // context ring is drawn (only the token's own indication).
  let #(text, shards) =
    project_source(
      "let rebuilt = {label: !string_append(name, \"!\"), years: age}",
    )
  let name = index_of_text(text, shards, "name", 0)
  name |> should.not_equal(-1)
  hl.expanded(text, shards, Sel(anchor: name, focus: name))
  |> should.equal([])
}

// The operator's 2026-12-21 report: in a two-`let` program, clicking
// `person` must indicate just `person`, and the `selected-expanded`
// ring for a header shard must be its level header only — not the
// whole node (and, for the root `let`, not the whole program).
fn project_source(source: String) -> #(String, List(Shard)) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed) |> option.map(ir.clear_annotation)
  let assert Ok(projected) = project(node)
  #(projected.text, projected.shards)
}

fn index_of_text(
  text: String,
  shards: List(Shard),
  want: String,
  start_after: Int,
) -> Int {
  list.index_map(shards, fn(shard, i) { #(i, shard) })
  |> list.filter(fn(pair) {
    pair.1.span.0 >= start_after
    && string.slice(text, pair.1.span.0, pair.1.span.1 - pair.1.span.0) == want
  })
  |> list.first
  |> fn(r) {
    case r {
      Ok(#(i, _)) -> i
      _ -> -1
    }
  }
}

/// Project a corpus program by name (parse -> to_ir -> project, as in
/// `corpus_test`'s `source_ir`): the highlight tests below derive their
/// fixtures from a real projection instead of hand-computed spans.
fn projected(name: String) -> #(String, List(Shard)) {
  let assert Ok(#(_, source)) =
    list.find(programs, fn(entry) { entry.0 == name })
  project_source(source)
}

/// The index of the `n`-th shard (0-based) whose spelling is `want`.
fn nth_index_of_text(
  text: String,
  shards: List(Shard),
  want: String,
  n: Int,
) -> Int {
  list.index_map(shards, fn(shard, i) { #(i, shard) })
  |> list.filter(fn(pair) {
    string.slice(text, pair.1.span.0, pair.1.span.1 - pair.1.span.0) == want
  })
  |> list.drop(n)
  |> list.first
  |> fn(r) {
    case r {
      Ok(#(i, _)) -> i
      _ -> -1
    }
  }
}

const reported =
  "let person = {name: \"Bob\", age: 25, admin: True({})}\nlet {name, age} = person\n{name: name}\n"

pub fn reported_example_binder_indicates_just_the_name_test() {
  // Hazel: the cursor on a variable name highlights only the
  // name (`<person>`), not the `let` keywords and not the whole
  // `let person = {...}` line.
  let #(text, shards) = project_source(reported)
  let person = index_of_text(text, shards, "person", 0)
  person |> should.not_equal(-1)
  let sel = Sel(anchor: person, focus: person)
  hl.indicated(text, shards, sel)
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 4,
      right_col: 10,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
  hl.expanded(text, shards, sel) |> should.equal([])
}

pub fn reported_example_second_equals_expanded_is_line_two_only_test() {
  let #(text, shards) = project_source(reported)
  let eq = index_of_text(text, shards, "=", 50)
  eq |> should.not_equal(-1)
  let sel = Sel(anchor: eq, focus: eq)
  // Indicated is the `=` shard alone; no expanded ring. The whole
  // level — `let {name, age} = person`, body line excluded — is a
  // solid underline (`let_underline`), not a border.
  hl.indicated(text, shards, sel)
  |> should.equal([
    hl.RowData(
      row: 1,
      left_col: 16,
      right_col: 17,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ])
  hl.expanded(text, shards, sel) |> should.equal([])
  hl.let_underline(text, shards, sel)
  |> should.equal([
    hl.RowData(
      row: 1,
      left_col: 0,
      right_col: 24,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn reported_example_first_let_underlines_the_level_test() {
  // Clicking `let` draws no full border: the indicated outline is
  // the `let` shard alone, no expanded ring, and a solid underline
  // (`let_underline`) under the whole level — header plus
  // definition, body excluded.
  let #(text, shards) = project_source(reported)
  let let_idx = nth_index_of_text(text, shards, "let", 0)
  let_idx |> should.not_equal(-1)
  let sel = Sel(anchor: let_idx, focus: let_idx)
  hl.indicated(text, shards, sel)
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 0,
      right_col: 3,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ])
  hl.expanded(text, shards, sel) |> should.equal([])
  hl.let_underline(text, shards, sel)
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 0,
      right_col: 52,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ])
}

pub fn member_underline_covers_key_value_pair_test() {
  // Selecting a record member's `:` underlines the whole
  // `key: value` pair (both sides of `:`), with no expanded
  // ring — the same design as the `let` level underline.
  let #(text, shards) = project_source("{name: \"A\", age: 31}")
  let colon = index_of_text(text, shards, ":", 0)
  colon |> should.not_equal(-1)
  let sel = Sel(anchor: colon, focus: colon)
  // `highlights_for` suppresses the expanded ring in favour of
  // the underline; the underline covers `name: "A"` exactly.
  hl.member_underline(text, shards, sel)
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 1,
      right_col: 10,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
  // Selecting the `Key` itself underlines the same pair.
  let key = index_of_text(text, shards, "name", 0)
  let key_sel = Sel(anchor: key, focus: key)
  hl.member_underline(text, shards, key_sel)
  |> should.equal(hl.member_underline(text, shards, sel))
}

pub fn let_underline_covers_spread_record_test() {
  // The reported example: `let updated = {age: 31, ..person}` —
  // selecting `let` underlines the whole wrapper, `..person`
  // included, with no expanded border.
  let #(text, shards) = project_source("let updated = {age: 31, ..person}")
  let let_idx = index_of_text(text, shards, "let", 0)
  let_idx |> should.not_equal(-1)
  let sel = Sel(anchor: let_idx, focus: let_idx)
  hl.expanded(text, shards, sel) |> should.equal([])
  hl.let_underline(text, shards, sel)
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 0,
      right_col: 33,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ])
}

pub fn reported_example_pattern_name_indicates_just_the_name_test() {
  // The `name` in `let {name, age} = person` is a Key shard, not a
  // Binder, but it is still a binding name: indicated covers just
  // it (no `let {name, age} =` header), and no expanded ring
  // underlines the level.
  let #(text, shards) = project_source(reported)
  let name = index_of_text(text, shards, "name", 53)
  name |> should.not_equal(-1)
  let sel = Sel(anchor: name, focus: name)
  hl.indicated(text, shards, sel)
  |> should.equal([
    hl.RowData(
      row: 1,
      left_col: 5,
      right_col: 9,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
  hl.expanded(text, shards, sel) |> should.equal([])
}

pub fn clip_with_no_boundaries_is_identity_test() {
  let #(text, shards) = projected("small/01_arith")
  let rows = hl.rows_of_range(text, shards, 0, list.length(shards) - 1)
  hl.clip_char_selection(text, rows, None, None) |> should.equal(rows)
}

pub fn out_of_range_selection_is_empty_test() {
  let #(text, shards) = projected("small/01_arith")
  hl.selected(text, shards, Sel(anchor: 99, focus: 100)) |> should.equal([])
  hl.indicated(text, [], Sel(anchor: 0, focus: 0)) |> should.equal([])
}

// ---------------------------------------------------------------------------
// Corpus invariants: generated fixtures, not hand-computed spans.
// ---------------------------------------------------------------------------

const invariant_programs = [
  "small/01_arith",
  "small/04_record",
  "small/05_list_pop",
  "small/06_let_block",
]

/// Number of rows in `text`: a trailing newline does not add a row.
fn text_row_count(text: String) -> Int {
  case string.ends_with(text, "\n") {
    True -> list.length(string.split(text, "\n")) - 1
    False -> list.length(string.split(text, "\n"))
  }
}

/// Rows are in strictly increasing row order, each `left_col <= right_col`.
fn rows_well_formed(rows: List(hl.RowData)) -> Bool {
  case rows {
    [] -> True
    [first, ..] ->
      first.left_col <= first.right_col && rows_strictly_increasing(rows)
  }
}

fn rows_strictly_increasing(rows: List(hl.RowData)) -> Bool {
  case rows {
    [] | [_] -> True
    [a, b, ..rest] -> a.row < b.row && rows_strictly_increasing([b, ..rest])
  }
}

pub fn rows_of_range_covers_every_row_once_test() {
  list.each(invariant_programs, fn(name) {
    let #(text, shards) = projected(name)
    let rows = hl.rows_of_range(text, shards, 0, list.length(shards) - 1)
    rows_well_formed(rows) |> should.equal(True)
    list.length(rows) |> should.equal(text_row_count(text))
  })
}

/// Every path coordinate lies within the group's bbox (Hazel `bbox_of`
/// must contain the outline it bounds). `H` keeps the current `y`.
fn path_within_bbox(
  cmds: List(hl.Cmd),
  bbox: #(Float, Float, Int, Int),
) -> Bool {
  let #(min_col, max_col, min_row, max_row) = bbox
  let min_y = int_to_float(min_row)
  let max_y = int_to_float(max_row + 1)
  let step = fn(acc: #(Bool, Float), cmd: hl.Cmd) -> #(Bool, Float) {
    let #(ok, y) = acc
    case cmd {
      hl.Move(x, new_y) -> #(
        ok
          && x >=. min_col
          && x <=. max_col
          && new_y >=. min_y
          && new_y <=. max_y,
        new_y,
      )
      hl.Line(x, new_y) -> #(
        ok
          && x >=. min_col
          && x <=. max_col
          && new_y >=. min_y
          && new_y <=. max_y,
        new_y,
      )
      hl.H(x) -> #(ok && x >=. min_col && x <=. max_col, y)
      hl.Close -> #(ok, y)
    }
  }
  list.fold(cmds, #(True, 0.0), step).0
}

fn int_to_float(n: Int) -> Float {
  int.to_float(n)
}

pub fn outline_path_stays_within_bbox_test() {
  list.each(invariant_programs, fn(name) {
    let #(text, shards) = projected(name)
    let rows = hl.rows_of_range(text, shards, 0, list.length(shards) - 1)
    list.each(hl.group_consecutive(rows), fn(group) {
      let assert Some(bbox) = hl.bbox(group)
      let #(min_col, _, min_row, _) = bbox
      path_within_bbox(hl.outline_path(group, min_col, min_row), bbox)
      |> should.equal(True)
    })
  })
}

pub fn group_consecutive_partitions_rows_test() {
  list.each(invariant_programs, fn(name) {
    let #(text, shards) = projected(name)
    let rows = hl.rows_of_range(text, shards, 0, list.length(shards) - 1)
    let groups = hl.group_consecutive(rows)
    list.all(groups, fn(group) { group != [] }) |> should.equal(True)
    list.flatten(groups) |> should.equal(rows)
    list.each(groups, fn(group) {
      rows_strictly_increasing(group) |> should.equal(True)
    })
  })
}

pub fn shape_of_precedence_by_role_test() {
  // Corpus survey (2026-12-21): no role is Convex in one context and
  // Concave in another, so shape is decidable from the role alone.
  let #(text, shards) = projected("small/01_arith")
  let eq = nth_index_of_text(text, shards, "=", 0)
  hl.shape_of(shards, eq) |> should.equal(hl.Concave(1))
  let five = nth_index_of_text(text, shards, "5", 0)
  hl.shape_of(shards, five) |> should.equal(hl.Convex)
  let binder = nth_index_of_text(text, shards, "x", 0)
  hl.shape_of(shards, binder) |> should.equal(hl.Convex)
  let open = nth_index_of_text(text, shards, "(", 0)
  hl.shape_of(shards, open) |> should.equal(hl.Concave(8))
  // A `Key` is a name/label, not a delimiter: Convex, so a single-key
  // indication bulges outward (`<age>`), not inward (`>, age:<`).
  let #(record_text, record_shards) = project_source(reported)
  let age = index_of_text(record_text, record_shards, "age", 0)
  age |> should.not_equal(-1)
  hl.shape_of(record_shards, age) |> should.equal(hl.Convex)
  hl.indicated(record_text, record_shards, Sel(anchor: age, focus: age))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 27,
      right_col: 30,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn highlights_for_click_indicates_just_the_binder_test() {
  // Plain click on the binder `x` (caret 1 inside it): Hazel
  // highlights only the variable name, not the `let` keywords.
  // `selected` and `indicated` are both empty for a single-shard
  // selection — the host washes just the binder's span (right-edge
  // shadow + bottom border), not a chevron outline. A
  // non-header shard still indicates just itself in the
  // `indicated` function (see selected_and_indicated_test).
  let #(text, shards) = projected("small/01_arith")
  let binder = nth_index_of_text(text, shards, "x", 0)
  let all =
    hl.highlights_for(
      text,
      shards,
      Sel(anchor: binder, focus: binder),
      Some(1),
      False,
    )
  all.1 |> should.equal([])
  all.3 |> should.equal([])
  all.0 |> should.equal([])
}

pub fn highlights_for_smart_rounded_shows_whole_shard_test() {
  // Smart-rounded (Shift+Arrow) on a single shard: `selected` and
  // `indicated` are both empty — a binding name washes its own
  // span in the host, not an outline, caret inside or not.
  let #(text, shards) = projected("small/01_arith")
  let binder = nth_index_of_text(text, shards, "x", 0)
  let all =
    hl.highlights_for(
      text,
      shards,
      Sel(anchor: binder, focus: binder),
      Some(1),
      True,
    )
  all.0 |> should.equal([])
  all.1 |> should.equal([])
}

pub fn highlights_for_pattern_key_has_no_outline_test() {
  // The operator's 2026-12-24 report: clicking `name` in
  // `let {name, age} = updated` drew an indicated outline plus a
  // wash shared with the sibling pattern key. Pattern keys are
  // binding names: no selected/indicated/expanded rows, and the
  // host washes just the clicked key's span.
  let #(text, shards) =
    project_source(
      "let person = {name: \"Alice\", age: 30, city: \"London\", active: True({})}\nlet updated = {age: 31, ..person}\nlet {name, age} = updated",
    )
  let pattern = index_of_text(text, shards, "name", 60)
  pattern |> should.not_equal(-1)
  let all =
    hl.highlights_for(
      text,
      shards,
      Sel(anchor: pattern, focus: pattern),
      Some(0),
      False,
    )
  all.0 |> should.equal([])
  all.1 |> should.equal([])
  all.3 |> should.equal([])
  all.4 |> should.equal([])
}

pub fn highlights_for_let_click_has_only_the_underline_test() {
  // Clicking `let` (or `=`): no selected/indicated border and no
  // expanded ring — the only highlight is the solid underline
  // under the whole level (header + definition, body excluded).
  let #(text, shards) = project_source("let updated = {age: 31, ..person}")
  let let_idx = index_of_text(text, shards, "let", 0)
  let all =
    hl.highlights_for(
      text,
      shards,
      Sel(anchor: let_idx, focus: let_idx),
      Some(0),
      False,
    )
  all.0 |> should.equal([])
  all.1 |> should.equal([])
  all.3 |> should.equal([])
  all.4
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 0,
      right_col: 33,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ])
}

pub fn var_highlight_destructured_use_underlines_definitions_test() {
  // The operator's 2026-12-24 report: clicking `age` in
  // `years: age` (a use of the variable bound by
  // `let {name, age} = updated`) highlighted nothing — the
  // binding pattern key and both `age:` definitions are `Key`
  // shards, invisible to the Leaf/Binder name path. A use of a
  // destructured field underlines its pattern key (single
  // token) and every `age:` definition as a whole pair.
  let #(text, shards) =
    project_source(
      "let person = {name: \"Alice\", age: 30, city: \"London\", active: True({})}\nlet updated = {age: 31, ..person}\nlet {name, age} = updated\nlet rebuilt = {label: !string_append(name, \"'!\"), years: age, home: updated.city, enabled: updated.active}\nlet {label} = rebuilt\n{label: label, years: rebuilt.years}",
    )
  // The `age` Leaf after `years:` on the `let rebuilt` line.
  let use_idx = index_of_text(text, shards, "age", 180)
  use_idx |> should.not_equal(-1)
  hl.var_highlight(text, shards, Sel(anchor: use_idx, focus: use_idx))
  |> should.equal([
    hl.RowData(
      row: 2,
      left_col: 11,
      right_col: 14,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
    hl.RowData(
      row: 0,
      left_col: 29,
      right_col: 36,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
    hl.RowData(
      row: 1,
      left_col: 15,
      right_col: 22,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn var_highlight_pattern_key_underlines_variable_uses_test() {
  // The operator's 2026-12-24 follow-up: clicking `name` in
  // `let {name, age} = updated` underlined its `name:` definition
  // but not the reference to the bound variable on the next line
  // (`name` in `!string_append(name, "'!")`). A pattern key is
  // the binding: it underlines definitions as whole pairs and
  // the variable's uses as single tokens.
  let #(text, shards) =
    project_source(
      "let person = {name: \"Alice\", age: 30, city: \"London\", active: True({})}\nlet updated = {age: 31, ..person}\nlet {name, age} = updated\nlet rebuilt = {label: !string_append(name, \"'!\"), years: age, home: updated.city, enabled: updated.active}\nlet {label} = rebuilt\n{label: label, years: rebuilt.years}",
    )
  let pattern = index_of_text(text, shards, "name", 100)
  pattern |> should.not_equal(-1)
  hl.var_highlight(text, shards, Sel(anchor: pattern, focus: pattern))
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 14,
      right_col: 27,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
    hl.RowData(
      row: 3,
      left_col: 37,
      right_col: 41,
      left_tip: Some(hl.Left),
      right_tip: Some(hl.Right),
    ),
  ])
}

pub fn highlights_for_call_parens_have_no_outlines_test() {
  // The operator's 2026-12-24 follow-up on `let y = !int_add(x, 3)`:
  // clicking `)` did not highlight `(`, and clicking `(` drew a
  // blue indicated outline plus a second wash. A bracket is
  // pair-only: the host's paired wash is the only highlight, so
  // `highlights_for` returns no selected, indicated, expanded or
  // underline rows for either paren. A `,` indicates itself only
  // (indicated, no selected copy).
  let #(text, shards) = project_source("let y = !int_add(x, 3)")
  let open = index_of_text(text, shards, "(", 0)
  let close = index_of_text(text, shards, ")", 0)
  let comma = index_of_text(text, shards, ",", 0)
  open |> should.not_equal(-1)
  close |> should.not_equal(-1)
  comma |> should.not_equal(-1)
  let open_all =
    hl.highlights_for(
      text,
      shards,
      Sel(anchor: open, focus: open),
      Some(0),
      False,
    )
  open_all.0 |> should.equal([])
  open_all.1 |> should.equal([])
  open_all.3 |> should.equal([])
  open_all.4 |> should.equal([])
  let close_all =
    hl.highlights_for(
      text,
      shards,
      Sel(anchor: close, focus: close),
      Some(0),
      False,
    )
  close_all.0 |> should.equal([])
  close_all.1 |> should.equal([])
  close_all.3 |> should.equal([])
  close_all.4 |> should.equal([])
  let comma_all =
    hl.highlights_for(
      text,
      shards,
      Sel(anchor: comma, focus: comma),
      Some(0),
      False,
    )
  comma_all.0 |> should.equal([])
  comma_all.1
  |> should.equal([
    hl.RowData(
      row: 0,
      left_col: 18,
      right_col: 19,
      left_tip: Some(hl.Right),
      right_tip: Some(hl.Left),
    ),
  ])
  comma_all.3 |> should.equal([])
}

pub fn highlights_for_range_selection_is_not_clipped_test() {
  // anchor != focus: no caret clip, even with a caret supplied.
  let #(text, shards) = projected("small/01_arith")
  let last = nth_index_of_text(text, shards, "z", 1)
  let all =
    hl.highlights_for(text, shards, Sel(anchor: 0, focus: last), Some(2), False)
  list.length(all.0) |> should.equal(4)
}

pub fn fits_alternates_convex_concave_test() {
  hl.fits(hl.Convex, hl.Concave(1)) |> should.equal(True)
  hl.fits(hl.Concave(1), hl.Convex) |> should.equal(True)
  hl.fits(hl.Convex, hl.Convex) |> should.equal(False)
  hl.fits(hl.Concave(1), hl.Concave(2)) |> should.equal(False)
}
