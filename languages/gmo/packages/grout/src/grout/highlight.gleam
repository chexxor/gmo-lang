//// The P2-2 highlight/cursor spike: a bounded port of Hazel's decoration
//// layer, over grout's own shard spans instead of Hazel's measured segment.
////
//// Ported from hazelgrove/hazel `dev` (MIT, Copyright (c) Hazel contributors;
//// see LICENSE in the upstream repository), reimplemented in Gleam:
////
//// - `src/haz3lcore/tiles/Base.re` — Tile/Nib/Mold data model and its
////   invariants (docs/segments.md): `length(children) == length(shards) - 1`,
////   shards sorted and within the label arity.
//// - `src/web/app/editors/decoration/Highlight.re` — the outline pipeline
////   `rows_of_segment -> group_consecutive -> outline_path -> svg_of_group`,
////   plus `clip_char_selection` (char-clipped selection boundaries).
////
//// Adaptation: Hazel measures a segment in the browser (`Measured`);
//// grout derives row/column in *grapheme* units from the projected text and
//// a shard's byte span — the same unit as P2-1's `cursor.caret_column`
//// (never bytes). No Hazel statics, dynamics, forms, projectors or zipper
//// code is ported; a tile here is only the data model and its invariant.
////
//// The three highlights of the spike:
////
//// - `selected` — the selection's shard rows, char-clipped at the caret
////   boundaries when the caret is inside a shard.
//// - `indicated` — the focus shard's rows alone (Hazel's indicated piece).
//// - `var_highlight` — every Leaf/Binder shard spelling the focus shard's
////   token (Hazel's VarHighlight, as rows instead of div overlays).
////
//// All functions are total: an out-of-range selection or empty shard list
//// yields `[]`, never a crash.

import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import grout/cursor.{
  type Sel, bounds, is_let_header_shard, level_range, node_range, selection_node,
}
import grout/shards.{
  type Role, type Shard, Arrow, Bang, Bar, Binder, Colon, Dot, Equals, Key,
  KeywordImport, KeywordLet, KeywordMatch, Leaf, Sep, Spread,
}

// ---------------------------------------------------------------------------
// Tile / Nib / Mold — Hazel Base.re / Mold.re, reduced to the data model
// ---------------------------------------------------------------------------

/// A nib shape: how a piece connects to its neighbours (Nib.Shape.t).
pub type Tip {
  /// Operand-like: can be an argument.
  Convex
  /// Operator-like: expects operands at this precedence.
  Concave(prec: Int)
}

/// Which way a tip faces, after converting a shape on a given side
/// (Hazel `Direction.t`, via `Nib.Shape.direction_of`).
pub type Direction {
  Left
  Right
}

/// The direction a nib of shape `shape` on side `side` faces:
/// Convex faces its own side, Concave faces away (Nib.re `direction_of`).
fn direction_of(side: Direction, shape: Tip) -> Direction {
  case shape {
    Convex -> side
    Concave(_) ->
      case side {
        Left -> Right
        Right -> Left
      }
  }
}

/// The horizontal run of a chevron (Hazel `ShardDec.caret_run`):
/// `None` is a square edge, `Some(Left)` runs +0.32, `Some(Right)` -0.32.
fn caret_run(tip: Option(Direction)) -> Float {
  case tip {
    None -> 0.0
    Some(Left) -> 0.32
    Some(Right) -> -0.32
  }
}

/// The edge shift for a tip (Hazel `ShardDec.shape_adjust`): same-side
/// tips shift by `convex_offset` (0.192), opposite-side tips by
/// `concave_offset` (0.256), signed by the side.
fn shape_adjust(side: Direction, tip: Option(Direction)) -> Float {
  case tip {
    None -> 0.0
    Some(direction) ->
      case side, direction {
        Left, Left -> -0.192
        Right, Right -> 0.192
        Left, Right -> 0.256
        Right, Left -> -0.256
      }
  }
}

/// A tile's shape information (Mold.t): output sort, child sorts, edge nibs.
/// Sorts are Hazel's editor-local guesses; grout carries them as plain
/// names so the mold row is data, not a second type checker.
pub type Mold {
  Mold(out: String, in_: List(String), nibs: #(Tip, Tip))
}

/// A syntactic form, reduced to its label (the delimiter tokens).
pub type Form {
  /// A compound form: its label is the delimiter sequence.
  Compound(label: List(String))
  /// A single free-text token.
  Tok(token: String)
}

/// The delimiter tokens of a form (Tile.label / Form.label_of).
pub fn label_of(form: Form) -> List(String) {
  case form {
    Compound(label) -> label
    Tok(token) -> [token]
  }
}

/// The number of delimiters a form has (Tile.arity).
pub fn arity(form: Form) -> Int {
  list.length(label_of(form))
}

/// A tile (Base.re `tile`): form, sort guess, which delimiters are present
/// (`shards` are indices into the label), and the segments between
/// consecutive shards. Invariants, checked by `valid_tile`:
/// `length(shards) <= arity`, shards sorted, and
/// `length(children) == length(shards) - 1`.
pub type Tile {
  Tile(
    id: Int,
    form: Form,
    sort: String,
    shards: List(Int),
    children: List(List(Piece)),
  )
}

/// A piece of a segment (Base.re `piece`): a tile, synthesized grout, or
/// secondary text. Projectors are out of scope for the spike.
pub type Piece {
  TilePiece(Tile)
  Grout(shape: Tip)
  Secondary(text: String)
}

/// A segment: a flat list of pieces (Base.re `segment`).
pub type Segment {
  Segment(pieces: List(Piece))
}

/// True when every Base.re invariant holds for the tile.
pub fn valid_tile(tile: Tile) -> Bool {
  let Tile(shards: shards, children: children, ..) = tile
  list.length(shards) <= arity(tile.form)
  && list.length(children) + 1 == list.length(shards)
  && is_sorted(shards)
  && list.all(shards, fn(i) { i >= 0 && i < arity(tile.form) })
}

fn is_sorted(xs: List(Int)) -> Bool {
  case xs {
    [] | [_] -> True
    [a, b, ..rest] -> a < b && is_sorted([b, ..rest])
  }
}

/// A tile is complete when every label index has a shard (Tile.is_complete).
pub fn is_complete(tile: Tile) -> Bool {
  list.length(tile.shards) == arity(tile.form)
}

// ---------------------------------------------------------------------------
// Rows: a shard span in grapheme row/column
// ---------------------------------------------------------------------------

/// One row of a highlight: the columns it spans on `row`, with the nib
/// tips at each edge (Highlight.re `row_data`). `None` tip = square edge.
pub type RowData {
  RowData(
    row: Int,
    left_col: Int,
    right_col: Int,
    left_tip: Option(Direction),
    right_tip: Option(Direction),
  )
}

/// The grapheme interval `[start, end)` of a shard in the whole text.
fn shard_grapheme_range(text: String, shard: Shard) -> #(Int, Int) {
  #(
    grapheme_count(string.slice(text, 0, shard.span.0)),
    grapheme_count(string.slice(text, 0, shard.span.1)),
  )
}

fn grapheme_count(text: String) -> Int {
  list.length(string.to_graphemes(text))
}

/// The `(row, col)` of grapheme index `index` in `graphemes`.
fn row_col_of(graphemes: List(String), index: Int) -> #(Int, Int) {
  row_col_go(graphemes, index, 0, 0)
}

fn row_col_go(
  graphemes: List(String),
  index: Int,
  row: Int,
  col: Int,
) -> #(Int, Int) {
  case graphemes, index {
    _, 0 -> #(row, col)
    [grapheme, ..rest], _ if index > 0 ->
      case grapheme {
        "\n" -> row_col_go(rest, index - 1, row + 1, 0)
        _ -> row_col_go(rest, index - 1, row, col + 1)
      }
    _, _ -> #(row, col)
  }
}

/// The row intervals of one shard, split at newlines: one `(row, left, right)`
/// per row the shard touches. A shard ending exactly at a newline belongs
/// to the row before it (its end column is that row's length).
fn shard_rows(text: String, shard: Shard) -> List(#(Int, Int, Int)) {
  let graphemes = string.to_graphemes(text)
  let #(start, end) = shard_grapheme_range(text, shard)
  let start_rc = row_col_of(graphemes, start)
  let end_rc = row_col_of(graphemes, end)
  case start_rc.0 == end_rc.0 {
    True -> [#(start_rc.0, start_rc.1, end_rc.1)]
    False -> {
      let first = #(start_rc.0, start_rc.1, row_length(graphemes, start_rc.0))
      let last = #(end_rc.0, 0, end_rc.1)
      let middle = middle_rows(graphemes, start_rc.0 + 1, end_rc.0 - 1)
      case end_rc.0 > start_rc.0 + 1 {
        True -> [first, ..list.append(middle, [last])]
        False -> [first, last]
      }
    }
  }
}

fn middle_rows(
  graphemes: List(String),
  first: Int,
  last: Int,
) -> List(#(Int, Int, Int)) {
  case first > last {
    True -> []
    False -> [
      #(first, 0, row_length(graphemes, first)),
      ..middle_rows(graphemes, first + 1, last)
    ]
  }
}

/// The column count of `row` (excluding the newline).
fn row_length(graphemes: List(String), row: Int) -> Int {
  row_length_go(graphemes, row, 0, 0)
}

fn row_length_go(
  graphemes: List(String),
  row: Int,
  current: Int,
  col: Int,
) -> Int {
  case graphemes {
    [] -> col
    ["\n", ..rest] ->
      case current == row {
        True -> col
        False -> row_length_go(rest, row, current + 1, 0)
      }
    [_, ..rest] -> row_length_go(rest, row, current, col + 1)
  }
}

/// Hazel's `rows_of_segment`, over shard spans: the rows of the shard range
/// `lo..hi` (inclusive), merging shards that share a row into one extent.
/// The first shard of a row carries its left tip, the last its right tip;
/// interior row edges are square (None). The shape is Convex for operand
/// (Leaf/Binder) shards and Concave with a role precedence for
/// delimiters, converted once per side by `direction_of`, as in
/// Hazel's `row_data_of`.
pub fn rows_of_range(
  text: String,
  shards: List(Shard),
  lo: Int,
  hi: Int,
) -> List(RowData) {
  let picked =
    list.index_map(shards, fn(shard, i) { #(i, shard) })
    |> list.filter(fn(pair) { pair.0 >= lo && pair.0 <= hi })
  picked
  |> list.flat_map(fn(pair) {
    let #(index, shard) = pair
    let shape = shape_of(shards, index)
    let tips = #(
      Some(direction_of(Left, shape)),
      Some(direction_of(Right, shape)),
    )
    list.map(shard_rows(text, shard), fn(triple) {
      RowData(
        row: triple.0,
        left_col: triple.1,
        right_col: triple.2,
        left_tip: tips.0,
        right_tip: tips.1,
      )
    })
  })
  |> merge_rows
}

/// Merge consecutive rows on the same row: keep the first left edge and
/// tip, take the last right edge and tip.
fn merge_rows(rows: List(RowData)) -> List(RowData) {
  case rows {
    [] -> []
    [first, ..rest] -> merge_go(first, rest, [])
  }
}

fn merge_go(
  current: RowData,
  rows: List(RowData),
  acc: List(RowData),
) -> List(RowData) {
  case rows {
    [] -> list.reverse([current, ..acc])
    [next, ..rest] ->
      case next.row == current.row {
        True ->
          merge_go(
            RowData(
              ..current,
              right_col: int.max(current.right_col, next.right_col),
              right_tip: next.right_tip,
            ),
            rest,
            acc,
          )
        False -> merge_go(next, rest, [current, ..acc])
      }
  }
}

/// The nib shape of the shard at `index`. Operands (`Leaf`, `Binder`)
/// are Convex; every other role is Concave with a precedence by role
/// (lowest first), surveyed over the corpus (56 role pairs, 2026-12-21):
/// no role is Convex in one context and Concave in another, so the
/// shape is decidable from the role alone. `prec` is not used by the
/// geometry (`shape_adjust`/`caret_run` depend only on Convex/Concave);
/// it is the hook for precedence-aware fitting, as in Hazel's
/// `Nib.Shape.t`.
pub fn shape_of(shards: List(Shard), index: Int) -> Tip {
  case shard_at(shards, index) {
    None -> Convex
    Some(shard) ->
      case shard.role {
        // Names and labels — variables, binders and `Key`s (record
        // field names, field accesses, case tags) — are operands:
        // Convex, like `Leaf`/`Binder`, so a single-name indication
        // bulges outward (`<age>`). Delimiters are Concave.
        Leaf | Binder(_) | Key(_) -> Convex
        Equals -> Concave(1)
        Arrow -> Concave(2)
        Bar -> Concave(3)
        Sep -> Concave(4)
        Colon -> Concave(5)
        Dot -> Concave(6)
        Bang -> Concave(7)
        KeywordLet | KeywordMatch | KeywordImport -> Concave(9)
        // Open, Close, Spread: delimiters of the highest
        // precedence in the surveyed corpus.
        _ -> Concave(8)
      }
  }
}

/// Two nibs fit when one is Convex and the other Concave (Hazel
/// `Nib.Shape.fits`). Grout enforces this by test, not structurally:
/// consecutive shards in a projection are often Concave-Concave
/// (e.g. `let` then `=`), so `fits` is about piece boundaries, not
/// adjacent shards.
pub fn fits(l: Tip, r: Tip) -> Bool {
  case l, r {
    Convex, Concave(_) -> True
    Concave(_), Convex -> True
    _, _ -> False
  }
}

// ---------------------------------------------------------------------------
// clip_char_selection — Hazel Highlight.clip_char_selection
// ---------------------------------------------------------------------------

/// Clip the first/last row at char-level boundaries. `left` and `right` are
/// absolute grapheme indices (the caret's unit); a boundary inside a row
/// moves that row's edge and clears its tip, and rows outside the
/// boundary rows are dropped. `None` = the boundary is at a shard edge.
pub fn clip_char_selection(
  text: String,
  rows: List(RowData),
  left: Option(Int),
  right: Option(Int),
) -> List(RowData) {
  let graphemes = string.to_graphemes(text)
  let left_rc = option_map(left, fn(i) { row_col_of(graphemes, i) })
  let right_rc = option_map(right, fn(i) { row_col_of(graphemes, i) })
  rows
  |> list.filter(fn(r) {
    let ok_left = case left_rc {
      None -> True
      Some(#(lr, _)) -> r.row >= lr
    }
    let ok_right = case right_rc {
      None -> True
      Some(#(rr, _)) -> r.row <= rr
    }
    ok_left && ok_right
  })
  |> list.map(fn(r) {
    let r = case left_rc {
      Some(#(lr, lc)) if r.row == lr ->
        RowData(..r, left_col: lc, left_tip: None)
      _ -> r
    }
    case right_rc {
      Some(#(rr, rc)) if r.row == rr ->
        RowData(..r, right_col: rc, right_tip: None)
      _ -> r
    }
  })
}

fn option_map(a: Option(b), f: fn(b) -> c) -> Option(c) {
  case a {
    Some(value) -> Some(f(value))
    None -> None
  }
}

// ---------------------------------------------------------------------------
// group_consecutive / outline_path / svg_of_group — Hazel Highlight
// ---------------------------------------------------------------------------

/// Group rows into connected components (consecutive row numbers).
pub fn group_consecutive(rows: List(RowData)) -> List(List(RowData)) {
  group_go([], [], rows)
}

fn group_go(
  acc_group: List(RowData),
  acc_groups: List(List(RowData)),
  rows: List(RowData),
) -> List(List(RowData)) {
  case rows {
    [] ->
      case acc_group {
        [] -> list.reverse(acc_groups)
        _ -> list.reverse([list.reverse(acc_group), ..acc_groups])
      }
    [row, ..rest] ->
      case acc_group {
        [] -> group_go([row], acc_groups, rest)
        [prev, ..] ->
          case row.row == prev.row + 1 {
            True -> group_go([row, ..acc_group], acc_groups, rest)
            False ->
              group_go([row], [list.reverse(acc_group), ..acc_groups], rest)
          }
      }
  }
}

/// One SVG path command. Coordinates are floats in column/row units,
/// relative to the group's origin (see `outline_path`).
pub type Cmd {
  Move(x: Float, y: Float)
  Line(x: Float, y: Float)
  H(x: Float)
  Close
}

/// The bounding box of a group: `(min_col, max_col, min_row, max_row)`,
/// edges shifted by `shape_adjust` and extended by `|caret_run|`
/// (Hazel `bbox_of`).
pub fn bbox(rows: List(RowData)) -> Option(#(Float, Float, Int, Int)) {
  case rows {
    [] -> None
    [first, ..rest] -> {
      let #(l0, r0) = row_bounds(first)
      Some(
        list.fold(rest, #(l0, r0, first.row, first.row), fn(acc, row) {
          let #(l, r) = row_bounds(row)
          #(
            float.min(acc.0, l),
            float.max(acc.1, r),
            int.min(acc.2, row.row),
            int.max(acc.3, row.row),
          )
        }),
      )
    }
  }
}

fn row_bounds(row: RowData) -> #(Float, Float) {
  let l_edge =
    float_sub(float_from_int(row.left_col), shape_adjust(Left, row.left_tip))
  let l =
    float.min(l_edge, float_sub(l_edge, abs_float(caret_run(row.left_tip))))
  let r_edge =
    float_sub(float_from_int(row.right_col), shape_adjust(Right, row.right_tip))
  let r =
    float.max(r_edge, float_add(r_edge, abs_float(caret_run(row.right_tip))))
  #(l, r)
}

fn abs_float(x: Float) -> Float {
  case x <. 0.0 {
    True -> 0.0 -. x
    False -> x
  }
}

/// One chevron on a row edge (Hazel `ShardDec.chevron`/`chevronf`):
/// step `caret_run` from `base_x` at `base_y + rise`, then return to
/// `base_x` one full row further in the drawing direction. A `None`
/// tip has run 0.0, so a square edge falls out of the same helper.
fn chevron(
  base_x: Float,
  base_y: Float,
  direction: Option(Direction),
  drawing_from: Direction,
) -> List(Cmd) {
  let run = caret_run(direction)
  let rise = case drawing_from {
    Left -> -0.5
    Right -> 0.5
  }
  [
    Line(float_sub(base_x, run), float_add(base_y, rise)),
    Line(base_x, float_add(base_y, float_add(rise, rise))),
  ]
}

/// Trace a single closed path around a connected group of rows:
/// top edge, right side down (chevrons + steps), bottom edge, left side
/// up. A tipped edge takes a half-column chevron notch at its midpoint.
pub fn outline_path(
  rows: List(RowData),
  origin_col: Float,
  origin_row: Int,
) -> List(Cmd) {
  case rows {
    [] -> []
    [first, ..] -> {
      let last = case list.reverse(rows) {
        [only, ..] -> only
        [] -> first
      }
      let lx = fn(row: RowData) {
        float_sub(float_from_int(row.left_col), origin_col)
      }
      let rx = fn(row: RowData) {
        float_sub(float_from_int(row.right_col), origin_col)
      }
      let ty = fn(row: RowData) { float_from_int(row.row - origin_row) }
      // Hazel's outline is a closed path: top edge first, then the
      // chevroned sides, bottom, and Close. The chevrons (apex at
      // mid-height, run 0.32) are what make it a brace, not a
      // rectangle — dropping the top edge made the fill alone read
      // as a plain box.
      let top = [Move(lx(first), ty(first)), H(rx(first))]
      let right_side =
        list.index_map(rows, fn(row, i) {
          // One chevron helper for every tip (Hazel `ShardDec.chevron`):
          // the run comes from `caret_run`, so with a 0.5 run the two
          // tips of a one-character Concave highlight (e.g. `=`) would
          // meet at the midpoint — the run is 0.32, and Convex tips
          // bulge outward while Concave tips notch inward.
          let chevron = chevron(rx(row), ty(row), row.right_tip, Right)
          case i < list.length(rows) - 1 {
            True -> {
              let next =
                list.drop(rows, i + 1) |> list.first |> option_from_result
              case next {
                Some(next_row) ->
                  case rx(next_row) == rx(row) {
                    True -> chevron
                    False -> list.append(chevron, [H(rx(next_row))])
                  }
                None -> chevron
              }
            }
            False -> chevron
          }
        })
        |> list.flatten
      let bottom = [H(lx(last))]
      let left_side =
        list.index_map(list.reverse(rows), fn(row, i) {
          // The left side starts one row below the row being traced
          // (the right side already descended to ty + 1), so chevrons
          // are relative to ty + 1, not ty.
          let base = float_add(ty(row), 1.0)
          let chevron = chevron(lx(row), base, row.left_tip, Left)
          case i < list.length(rows) - 1 {
            True -> {
              let next_up =
                list.drop(list.reverse(rows), i + 1)
                |> list.first
                |> option_from_result
              case next_up {
                Some(next_row) ->
                  case lx(next_row) == lx(row) {
                    True -> chevron
                    False -> list.append(chevron, [H(lx(next_row))])
                  }
                None -> chevron
              }
            }
            False -> chevron
          }
        })
        |> list.flatten
      list.flatten([top, right_side, bottom, left_side, [Close]])
    }
  }
}

fn option_from_result(result: Result(a, Nil)) -> Option(a) {
  case result {
    Ok(value) -> Some(value)
    Error(_) -> None
  }
}

/// A rendered group: its CSS classes and the SVG path data to draw it.
pub type SvgGroup {
  SvgGroup(
    classes: List(String),
    min_col: Float,
    max_col: Float,
    min_row: Int,
    max_row: Int,
    path: List(Cmd),
  )
}

/// Hazel's `svg_of_group`: one SVG per group of consecutive rows, or
/// `None` for an empty group. `classes` carries the highlight kind
/// (`"selected"`, `"indicated"`, `"var-highlight"`, ...).
pub fn svg_of_group(
  rows: List(RowData),
  classes: List(String),
) -> Option(SvgGroup) {
  case bbox(rows) {
    None -> None
    Some(#(min_col, max_col, min_row, max_row)) ->
      Some(SvgGroup(
        classes: classes,
        min_col: min_col,
        max_col: max_col,
        min_row: min_row,
        max_row: max_row,
        path: outline_path(rows, min_col, min_row),
      ))
  }
}

/// Every highlight group for a row set under `classes`.
pub fn highlights_of(
  rows: List(RowData),
  classes: List(String),
) -> List(SvgGroup) {
  group_consecutive(rows)
  |> list.filter_map(fn(group) {
    case svg_of_group(group, classes) {
      Some(g) -> Ok(g)
      None -> Error(Nil)
    }
  })
}

/// One highlight group per row, under `classes` — for row sets whose
/// rows are *independent occurrences*, not one connected span (the
/// `var_highlight`: every occurrence of a name). `group_consecutive`
/// would fuse occurrences on adjacent rows into a single outline
/// spanning the whole run; each occurrence must keep its own outline.
pub fn highlights_of_each(
  rows: List(RowData),
  classes: List(String),
) -> List(SvgGroup) {
  list.filter_map(rows, fn(row) {
    case svg_of_group([row], classes) {
      Some(g) -> Ok(g)
      None -> Error(Nil)
    }
  })
}

// ---------------------------------------------------------------------------
// The three highlights, over a Sel
// ---------------------------------------------------------------------------

/// The `selected` highlight: the selection's shard rows.
pub fn selected(text: String, shards: List(Shard), sel: Sel) -> List(RowData) {
  case bounds(shards, sel) {
    None -> []
    Some(#(lo, hi)) -> rows_of_range(text, shards, lo, hi)
  }
}

/// The char-clipped `selected` highlight: `left`/`right` are absolute
/// grapheme indices of the caret boundaries (anchor and focus ends).
pub fn selected_clipped(
  text: String,
  shards: List(Shard),
  sel: Sel,
  left: Option(Int),
  right: Option(Int),
) -> List(RowData) {
  clip_char_selection(text, selected(text, shards, sel), left, right)
}

/// All five highlight row sets for one render, as
/// `#(selected, indicated, var_highlight, expanded, let_underline)`. The selection
/// rows are built once and clipped once (Hazel's `selection` +
/// `indicated` split): when the selection is a single shard and the
/// display is not smart-rounded, the right boundary is the caret
/// grapheme inside the focus shard; otherwise the whole shard shows.
/// `caret` is in grapheme units, relative to the focus shard.
pub fn highlights_for(
  text: String,
  shards: List(Shard),
  sel: Sel,
  caret: Option(Int),
  smart_rounded: Bool,
) -> #(
  List(RowData),
  List(RowData),
  List(RowData),
  List(RowData),
  List(RowData),
) {
  let right = case smart_rounded, sel.anchor == sel.focus, caret {
    False, True, Some(caret) ->
      case bounds(shards, sel), shard_at(shards, sel.focus) {
        Some(#(_lo, hi)), Some(focus) if hi == sel.focus ->
          Some(grapheme_count(string.slice(text, 0, focus.span.0)) + caret)
        _, _ -> None
      }
    _, _, _ -> None
  }
  let underline = let_underline(text, shards, sel)
  let member = case underline {
    [] -> member_underline(text, shards, sel)
    _ -> []
  }
  case list.append(underline, member) {
    // A `let`/`=` or record-member selection has no border at
    // all: the solid underline under the whole level / member
    // pair is the only highlight, so the selected, indicated and
    // expanded outlines are suppressed.
    [] ->
      case is_pair_only_bracket(shards, sel) {
        True ->
          // A single `(`/`)`, `{`/`}` or `[`/`]`: the host's
          // paired wash (the matching delimiter at the same path)
          // is the only highlight — no selected, indicated or
          // expanded outline on top of the wash.
          #([], [], var_highlight(text, shards, sel), [], [])
        False ->
          case sel.anchor == sel.focus {
            True ->
              // A single-shard click: `selected` and `indicated`
              // cover the same shard, so drawing both was two
              // outlines on one token. The indicated outline
              // alone carries it (a `,` indicates itself this
              // way); the caret clip only ever applied to the
              // redundant `selected` copy. A binding name — a
              // `Leaf`/`Binder` or a destructuring pattern key —
              // gets no outline at all: the host washes just the
              // span (right-edge shadow + bottom border), not a
              // chevron box taller than the token.
              #(
                [],
                case is_name_focus(shards, sel) {
                  True -> []
                  False -> indicated(text, shards, sel)
                },
                var_highlight(text, shards, sel),
                expanded(text, shards, sel),
                [],
              )
            False -> #(
              clip_char_selection(
                text,
                selected(text, shards, sel),
                None,
                right,
              ),
              indicated(text, shards, sel),
              var_highlight(text, shards, sel),
              expanded(text, shards, sel),
              [],
            )
          }
      }
    rows -> #([], [], var_highlight(text, shards, sel), [], rows)
  }
}

/// The `selected-expanded` highlight: the rows of the enclosing node
/// of the selection (Hazel's selection_expanded context ring). Empty
/// when the selection already covers its node's whole span, so the
/// ring never duplicates the `selected` outline.
///
/// A `let` header shard (`let`, its binder, or `=`) gets no ring at
/// all: a delimiter's own path *is* the node, so `node_range` would
/// ring the entire nested binding (and for the root `let`, the whole
/// program). The level it belongs to is drawn instead as a solid
/// underline (`let_underline`) for the syntactic shards, and header
/// *names* (binders, destructuring pattern keys) indicate just
/// themselves, as in Hazel.
pub fn expanded(text: String, shards: List(Shard), sel: Sel) -> List(RowData) {
  case bounds(shards, sel) {
    None -> []
    Some(#(lo, hi)) ->
      case enclosing_range(shards, sel, lo, hi) {
        Some(#(nlo, nhi)) ->
          // A chain member's `,` is stamped at the *next* member's
          // marker path, so a member node's span starts at the comma
          // before it. Trim leading `Sep`s so the ring starts at the
          // member itself (`age: 30`, not `, age: 30`) — the same
          // Sep-stamp rule `move_up` climbs past.
          case trim_leading_seps(shards, nlo, nhi) {
            Some(#(tlo, thi)) if tlo < lo || thi > hi ->
              rows_of_range(text, shards, tlo, thi)
            _ -> []
          }
        None -> []
      }
  }
}

/// Advance past leading `Sep` shards in `first..last`. `None` when the
/// range is empty or all separators.
fn trim_leading_seps(
  shards: List(Shard),
  first: Int,
  last: Int,
) -> Option(#(Int, Int)) {
  case first > last {
    True -> None
    False ->
      case shard_at(shards, first) {
        Some(shard) if shard.role == Sep ->
          trim_leading_seps(shards, first + 1, last)
        _ -> Some(#(first, last))
      }
  }
}

fn enclosing_range(
  shards: List(Shard),
  sel: Sel,
  lo: Int,
  hi: Int,
) -> Option(#(Int, Int)) {
  case lo == hi && is_delimiter_shard(shards, hi) {
    True ->
      // A wrapper delimiter — `(`, `)`, `{`, `}`, `[`, `]` — or a
      // `,` separator rings nothing: the enclosing node *is* the
      // wrapper, so a ring would outline the whole call/record/list
      // instead of the delimiter. Wrappers are pair-only (the host
      // washes the matching delimiter at the same path), like
      // `let`/`=`; they are not `key: value` member pairs, which
      // have a hole and ring their pair. A `,` is a delimiter, not
      // a hole either: it indicates itself only, with no ring and
      // no underline.
      None
    False ->
      case lo == hi && is_plain_name_shard(shards, hi) {
        True ->
          // A plain name/value leaf (`name` in `!string_append(name, ...)`)
          // gets no context ring: the enclosing-node climb underlines a
          // partial subrange (`!string_append(name)`) instead of a whole
          // node. Hazel indicates just the token; the other occurrences
          // carry the var-highlight underline. Only wrapper/delimiter
          // shards and `Key` markers ring their enclosing structure.
          None
        False ->
          case lo == hi && is_let_definition_shard(shards, hi) {
            True ->
              // A compound shard in a `let` *definition* (under
              // `level ++ [0]`) is enclosed by the level — header +
              // definition, body excluded. The first strictly-containing
              // ancestor is the whole nested `Let` node, whose span runs
              // to the end of the program, so the ring would underline
              // everything after the header.
              case shard_at(shards, hi) {
                Some(shard) ->
                  case parent_path(shard.path) {
                    Some(level) -> level_range(shards, level)
                    None -> None
                  }
                None -> None
              }
            False ->
              case
                lo == hi
                && is_member_marker_shard(shards, hi)
                && !is_pattern_key(shards, hi)
              {
                True ->
                  // A `Key` (or its `Colon`) rings its member
                  // (`label: <value>`), not the enclosing chain: the climb
                  // from the marker path lands on the whole record for the
                  // first member, whose marker path is stamped one step
                  // shorter. The member is Key-index .. the value child's
                  // last shard.
                  case shard_at(shards, hi) {
                    Some(shard) -> {
                      // Start at the `Key` itself: when the focus is the
                      // `Colon`, `lo` is the colon, one shard past the key.
                      let start =
                        list.index_map(shards, fn(s, i) { #(i, s) })
                        |> list.find(fn(pair) {
                          let #(i, s) = pair
                          i != hi
                          && s.path == shard.path
                          && case s.role {
                            Key(_) -> True
                            _ -> False
                          }
                        })
                        |> result.map(fn(pair) { pair.0 })
                        |> result.unwrap(lo)
                      case member_pair_range(shards, start) {
                        Some(pair) -> Some(pair)
                        None ->
                          climb_enclosing(
                            shards,
                            parent_path(selection_node(shards, sel)),
                            lo,
                            hi,
                          )
                      }
                    }
                    None -> None
                  }
                False ->
                  case lo == hi && is_spread_shard(shards, hi) {
                    True ->
                      // A `..` rings the spread it introduces
                      // (`..person`, `..tail`), not the whole chain:
                      // the `..` is stamped at the tail node's path,
                      // whose span is exactly the spread expression.
                      // `expanded` trims the preceding `,` Sep.
                      case shard_at(shards, hi) {
                        Some(shard) -> node_range(shards, shard.path)
                        None -> None
                      }
                    False ->
                      case lo == hi && is_bang_shard(shards, hi) {
                        True ->
                          // A `!` rings just its builtin (`!string_append`),
                          // not the call: the `!` and the name share the
                          // builtin node's path, whose span is the token
                          // alone. The generic climb would land on the
                          // inner `Apply` — a partial subrange of the call.
                          case shard_at(shards, hi) {
                            Some(shard) -> node_range(shards, shard.path)
                            None -> None
                          }
                        False ->
                          case lo == hi && is_let_header_shard(shards, hi) {
                            True ->
                              // A let-header shard (`let`, its binder, or
                              // `=`) gets no context ring: the whole level
                              // is shown as a solid underline instead
                              // (`let_underline`), not a full border.
                              None
                            False ->
                              // The nearest strict ancestor whose span strictly contains the
                              // selection. `selection_node` itself is too narrow for chain
                              // members: a `Key` lives at its marker path, whose span is only
                              // `key:` — the enclosing member (the parent `Apply`) is the
                              // node whose span is the whole `key: value` pair. Climbing to
                              // the first strictly-containing ancestor gives the pair, not
                              // the key alone.
                              climb_enclosing(
                                shards,
                                parent_path(selection_node(shards, sel)),
                                lo,
                                hi,
                              )
                          }
                      }
                  }
              }
          }
      }
  }
}

/// The shard range of a record member `key: value` starting at its
/// `Key`: from the key to the last shard of the value child
/// (`member ++ [1]`, the member node's `Apply(marker, value)`).
/// `None` when the key has no parent member or its value has no
/// range. Shared by `expanded` (a member marker rings its pair)
/// and `var_highlight` (a field access underlines matching pairs).
fn member_pair_range(shards: List(Shard), index: Int) -> Option(#(Int, Int)) {
  case shard_at(shards, index) {
    Some(shard) ->
      case parent_path(shard.path) {
        Some(member) ->
          case node_range(shards, list.append(member, [1])) {
            Some(#(_vlo, vhi)) -> Some(#(index, vhi))
            None -> None
          }
        None -> None
      }
    None -> None
  }
}

/// Whether a `Key` sits in a destructuring pattern header (a
/// `KeywordLet` shares its path) — a binding name, not a member
/// marker, so it never rings.
fn is_pattern_key(shards: List(Shard), index: Int) -> Bool {
  case shard_at(shards, index) {
    Some(shard) ->
      case shard.role {
        Key(_) ->
          list.any(shards, fn(other) {
            other.path == shard.path && other.role == KeywordLet
          })
        _ -> False
      }
    None -> False
  }
}

/// Whether a single shard is a member marker: a `Key` (a record
/// member / field-access label) or its `Colon` — the two share a
/// marker path, so the `:` rings its `key: value` pair exactly as
/// the key does.
fn is_member_marker_shard(shards: List(Shard), index: Int) -> Bool {
  case shard_at(shards, index) {
    Some(shard) ->
      case shard.role {
        Key(_) | Colon -> True
        _ -> False
      }
    None -> False
  }
}

/// Whether a single shard is a `!` builtin marker — stamped at the
/// builtin node's path, shared with the name Leaf.
fn is_bang_shard(shards: List(Shard), index: Int) -> Bool {
  case shard_at(shards, index) {
    Some(shard) -> shard.role == Bang
    None -> False
  }
}

/// Whether a single shard is a `..` spread marker — of a record
/// overwrite (`{k: v, ..base}`) or a list (`[a, ..tail]`); both
/// stamp it at the tail node's path.
fn is_spread_shard(shards: List(Shard), index: Int) -> Bool {
  case shard_at(shards, index) {
    Some(shard) -> shard.role == Spread
    None -> False
  }
}

/// Whether the selection is a single bracket delimiter
/// (`Open`/`Close`): its highlight is the paired wash on the
/// matching delimiter alone, with no outlines at all.
fn is_pair_only_bracket(shards: List(Shard), sel: Sel) -> Bool {
  case bounds(shards, sel) {
    Some(#(lo, hi)) if lo == hi ->
      case shard_at(shards, hi) {
        Some(shard) ->
          case shard.role {
            shards.Open | shards.Close -> True
            _ -> False
          }
        None -> False
      }
    _ -> False
  }
}

/// Whether a single shard is a wrapper delimiter (`Open`/`Close`)
/// or a separator (`Sep`) — the tokens whose highlight is the
/// delimiter itself (and, for `Open`/`Close`, its matching pair),
/// never the enclosing node.
fn is_delimiter_shard(shards: List(Shard), index: Int) -> Bool {
  case shard_at(shards, index) {
    Some(shard) ->
      case shard.role {
        shards.Open | shards.Close | shards.Sep -> True
        _ -> False
      }
    None -> False
  }
}

/// Whether the single-shard focus is a binding name — a `Leaf` or
/// `Binder` (a variable use or binding), or a destructuring pattern
/// key. Binding names wash their own span in the host instead of
/// taking an `indicated` outline.
fn is_name_focus(shards: List(Shard), sel: Sel) -> Bool {
  case shard_at(shards, sel.focus) {
    Some(shard) ->
      case shard.role {
        Leaf | Binder(_) -> True
        Key(_) -> is_pattern_key(shards, sel.focus)
        _ -> False
      }
    None -> False
  }
}

/// Whether a single shard is a plain name/value leaf: a `Leaf`
/// (a variable use, a literal) or a `Binder` (a binding name).
/// These never ring their enclosing structure.
fn is_plain_name_shard(shards: List(Shard), index: Int) -> Bool {
  case shard_at(shards, index) {
    Some(shard) ->
      case shard.role {
        Leaf | Binder(_) -> True
        _ -> False
      }
    None -> False
  }
}

/// Whether a single shard sits in a `let` definition: its path is
/// strictly under `level ++ [0]` for a level that has a `KeywordLet`
/// shard at its path. Body shards (under `++ [1]`) are excluded, as
/// are definition-looking children of non-let nodes (an `Apply`
/// callee, a record member's value).
fn is_let_definition_shard(shards: List(Shard), index: Int) -> Bool {
  case shard_at(shards, index) {
    None -> False
    Some(shard) ->
      case parent_path(shard.path) {
        None -> False
        Some(level) ->
          list.take(shard.path, list.length(level) + 1)
          == list.append(level, [0])
          && list.any(shards, fn(other) {
            other.path == level && other.role == KeywordLet
          })
      }
  }
}

/// The parent path: the root has no parent. Paths are root-first
/// (the child index is the LAST step), so the parent drops the last
/// step — mirroring `cursor.parent_path`.
fn parent_path(path: List(Int)) -> Option(List(Int)) {
  case path {
    [] -> None
    [_only] -> Some([])
    [step, ..rest] ->
      case parent_path(rest) {
        Some(parent_rest) -> Some([step, ..parent_rest])
        None -> None
      }
  }
}

/// The first strict-ancestor span that strictly contains `lo..hi`.
fn climb_enclosing(
  shards: List(Shard),
  candidate: Option(List(Int)),
  lo: Int,
  hi: Int,
) -> Option(#(Int, Int)) {
  case candidate {
    None -> None
    Some(path) ->
      case node_range(shards, path) {
        Some(#(nlo, nhi)) if nlo < lo || nhi > hi -> Some(#(nlo, nhi))
        _ -> climb_enclosing(shards, parent_path(path), lo, hi)
      }
  }
}

/// The `indicated` highlight: the focus shard's rows alone. A
/// `let` header *syntactic* shard (`let`, `=`) indicates just
/// itself too — the whole level it belongs to is drawn separately
/// as a solid underline (`let_underline`), not as a border around
/// the header's syntactic shards.
pub fn indicated(text: String, shards: List(Shard), sel: Sel) -> List(RowData) {
  case bounds(shards, sel) {
    None -> []
    Some(#(_lo, hi)) -> rows_of_range(text, shards, hi, hi)
  }
}

/// The `let-underline`: for a single let-header *syntactic* shard
/// (`let` or `=`), the rows of the whole level — header plus
/// definition, body excluded (`level_range`) — drawn by the host as
/// one solid underline under the wrapper, in place of the indicated
/// and expanded borders. Empty for header names (binders and
/// pattern keys indicate just themselves) and non-header shards.
pub fn let_underline(
  text: String,
  shards: List(Shard),
  sel: Sel,
) -> List(RowData) {
  case bounds(shards, sel) {
    None -> []
    Some(#(lo, hi)) ->
      case
        lo == hi
        && is_let_header_shard(shards, hi)
        && !is_name_header_shard(shards, hi)
      {
        True ->
          case shard_path(shards, hi) {
            Some(path) ->
              case level_range(shards, path) {
                Some(#(nlo, nhi)) -> rows_of_range(text, shards, nlo, nhi)
                None -> []
              }
            None -> []
          }
        False -> []
      }
  }
}

/// The `member-underline`: for a single record-member marker
/// (`Key` or its `Colon`), the rows of the whole `key: value`
/// pair, drawn by the host as one solid underline under the
/// member, in place of the expanded ring. Only when a `Colon`
/// shares the marker path (a record member) — field accesses
/// and destructuring pattern keys keep their other highlights.
/// Empty for every other shard.
pub fn member_underline(
  text: String,
  shards: List(Shard),
  sel: Sel,
) -> List(RowData) {
  case bounds(shards, sel) {
    None -> []
    Some(#(lo, hi)) ->
      case
        lo == hi
        && is_member_marker_shard(shards, hi)
        && !is_pattern_key(shards, hi)
      {
        True ->
          case shard_at(shards, hi) {
            Some(shard) ->
              case has_role_at(shards, shard.path, Colon) {
                True -> {
                  // Start at the `Key` itself: when the focus is
                  // the `Colon`, `lo` is the colon, one shard
                  // past the key.
                  let start =
                    list.index_map(shards, fn(s, i) { #(i, s) })
                    |> list.find(fn(pair) {
                      let #(i, s) = pair
                      i != hi
                      && s.path == shard.path
                      && case s.role {
                        Key(_) -> True
                        _ -> False
                      }
                    })
                    |> result.map(fn(pair) { pair.0 })
                    |> result.unwrap(lo)
                  case member_pair_range(shards, start) {
                    Some(#(nlo, nhi)) -> rows_of_range(text, shards, nlo, nhi)
                    None -> []
                  }
                }
                False -> []
              }
            None -> []
          }
        False -> []
      }
  }
}

/// The `var-highlight`: every Leaf/Binder shard spelling the focus
/// shard's token, plus field keys in both directions — a field
/// access (`rebuilt.years`) underlines the record-member pairs that
/// define that field (`years: age`), as whole `key: value` pairs,
/// and a member definition (`years: age`) underlines its use-sites
/// (field accesses, destructuring pattern keys), as single tokens.
/// Empty when the focus is neither a name shard nor a field key.
pub fn var_highlight(
  text: String,
  shards: List(Shard),
  sel: Sel,
) -> List(RowData) {
  case bounds(shards, sel) {
    None -> []
    Some(#(_lo, hi)) ->
      case shard_at(shards, hi) {
        None -> []
        Some(focus) ->
          case is_name(focus.role) {
            True -> {
              let token =
                string.slice(text, focus.span.0, focus.span.1 - focus.span.0)
              let same_names =
                list.index_map(shards, fn(shard, i) { #(i, shard) })
                |> list.filter(fn(pair) {
                  let #(i, shard) = pair
                  i != hi
                  && is_name(shard.role)
                  && string.slice(
                    text,
                    shard.span.0,
                    shard.span.1 - shard.span.0,
                  )
                  == token
                })
                |> list.map(fn(pair) { pair.0 })
                |> list.map(fn(i) { rows_of_range(text, shards, i, i) })
                |> list.flatten
              // A use of a destructured field (`years: age`, bound
              // by `let {name, age} = updated`) is also a use of the
              // field: underline its binding pattern keys (single
              // tokens) and its record-member definitions (whole
              // `key: value` pairs), as a field access does. Without
              // a pattern key the spelling is a plain variable, and
              // a coincidentally named field is not a definition.
              list.append(
                same_names,
                field_definitions_for_name(text, shards, hi, token),
              )
            }
            False -> key_highlight(text, shards, hi, focus)
          }
      }
  }
}

/// The field-definition matches for a name use: when a
/// destructuring pattern key (`KeywordLet` at the key's path)
/// spells the token, the use is a use of that field — underline
/// every such pattern key as a single token, and every
/// record-member definition of the field as a whole pair.
fn field_definitions_for_name(
  text: String,
  shards: List(Shard),
  hi: Int,
  token: String,
) -> List(RowData) {
  let has_pattern =
    list.any(shards, fn(shard) {
      shard.role == shards.Key(token)
      && has_role_at(shards, shard.path, KeywordLet)
    })
  case has_pattern {
    False -> []
    True ->
      list.append(
        pattern_key_rows(text, shards, hi, token),
        definitions(text, shards, hi, token),
      )
  }
}

/// Every destructuring pattern key spelling `token`, as single
/// tokens (the binding sites of a destructured field).
fn pattern_key_rows(
  text: String,
  shards: List(Shard),
  hi: Int,
  token: String,
) -> List(RowData) {
  list.index_map(shards, fn(shard, i) { #(i, shard) })
  |> list.filter(fn(pair) {
    let #(i, shard) = pair
    i != hi
    && shard.role == shards.Key(token)
    && has_role_at(shards, shard.path, KeywordLet)
  })
  |> list.map(fn(pair) { pair.0 })
  |> list.map(fn(i) { rows_of_range(text, shards, i, i) })
  |> list.flatten
}

/// The dotted-underline matches for a field `Key`, in both
/// directions. A `Key` sharing a path with a `:` is a record-member
/// definition; one sharing a path with a `Dot` is a field access;
/// one sharing a path with a `KeywordLet` is a destructuring pattern
/// key. Definitions underline their use-sites (`use_sites`); accesses
/// and pattern keys underline their definitions (`definitions`). Case tags and other
/// `Key`s match neither marker and highlight nothing.
fn key_highlight(
  text: String,
  shards: List(Shard),
  hi: Int,
  focus: Shard,
) -> List(RowData) {
  case focus.role {
    shards.Key(label) ->
      case has_role_at(shards, focus.path, Colon) {
        True -> use_sites(text, shards, hi, label)
        False ->
          case has_role_at(shards, focus.path, Dot) {
            True ->
              // A field access underlines its definitions as
              // whole pairs.
              definitions(text, shards, hi, label)
            False ->
              case has_role_at(shards, focus.path, KeywordLet) {
                True ->
                  // A destructuring pattern key is the binding
                  // of the variable: underline the field's
                  // definitions as whole pairs, and the variable's
                  // uses as single tokens — the references on the
                  // next line (`name` in `!string_append(name, ...)`).
                  list.append(
                    definitions(text, shards, hi, label),
                    name_uses(text, shards, hi, label),
                  )
                False -> []
              }
          }
      }
    _ -> []
  }
}

/// Every variable use spelling `label` — `Leaf`/`Binder` shards
/// with that spelling, each as a single token. The uses of a
/// variable bound by a destructuring pattern key.
fn name_uses(
  text: String,
  shards: List(Shard),
  hi: Int,
  label: String,
) -> List(RowData) {
  list.index_map(shards, fn(shard, i) { #(i, shard) })
  |> list.filter(fn(pair) {
    let #(i, shard) = pair
    i != hi
    && is_name(shard.role)
    && string.slice(text, shard.span.0, shard.span.1 - shard.span.0) == label
  })
  |> list.map(fn(pair) { pair.0 })
  |> list.map(fn(i) { rows_of_range(text, shards, i, i) })
  |> list.flatten
}

/// Every use-site of a field defined by the focus: `Key`s with the
/// same label sharing a path with a `Dot` (a field access) or a
/// `KeywordLet` (a destructuring pattern key), each as a single
/// token. Other definitions with the same label are not use-sites.
fn use_sites(
  text: String,
  shards: List(Shard),
  hi: Int,
  label: String,
) -> List(RowData) {
  list.index_map(shards, fn(shard, i) { #(i, shard) })
  |> list.filter(fn(pair) {
    let #(i, shard) = pair
    i != hi
    && shard.role == shards.Key(label)
    && {
      has_role_at(shards, shard.path, Dot)
      || has_role_at(shards, shard.path, KeywordLet)
    }
  })
  |> list.map(fn(pair) { rows_of_range(text, shards, pair.0, pair.0) })
  |> list.flatten
}

/// Every record-member definition of the field a field access uses:
/// `Key`s with the same label sharing a path with a `:`, as whole
/// `key: value` pairs. Pairs containing the focus itself (e.g.
/// `{years: rebuilt.years}` when focusing its own access) are
/// excluded: they are the use, not a definition. Pattern keys (no
/// `:`) and case tags are not definitions.
fn definitions(
  text: String,
  shards: List(Shard),
  hi: Int,
  label: String,
) -> List(RowData) {
  list.index_map(shards, fn(shard, i) { #(i, shard) })
  |> list.filter(fn(pair) {
    let #(i, shard) = pair
    i != hi
    && shard.role == shards.Key(label)
    && has_role_at(shards, shard.path, Colon)
  })
  |> list.filter_map(fn(pair) {
    case member_pair_range(shards, pair.0) {
      Some(#(lo, hi_pair)) if hi < lo || hi > hi_pair -> Ok(pair.0)
      _ -> Error(Nil)
    }
  })
  |> list.flat_map(fn(i) {
    case member_pair_range(shards, i) {
      Some(#(lo, hi_pair)) -> rows_of_range(text, shards, lo, hi_pair)
      None -> []
    }
  })
}

fn has_role_at(shards: List(Shard), path: List(Int), role: Role) -> Bool {
  list.any(shards, fn(shard) { shard.path == path && shard.role == role })
}

/// A header shard that names a binding: a `Binder` (a plain let
/// binder) or a `Key` (a destructuring pattern key). Only meaningful
/// under the `is_let_header_shard` gate: a record `Key` elsewhere
/// is not a let-header name.
fn is_name_header_shard(shards: List(Shard), index: Int) -> Bool {
  case shard_at(shards, index) {
    Some(shard) ->
      case shard.role {
        Binder(_) | Key(_) -> True
        _ -> False
      }
    None -> False
  }
}

fn is_name(role: Role) -> Bool {
  case role {
    Leaf | Binder(_) -> True
    _ -> False
  }
}

fn shard_path(shards: List(Shard), index: Int) -> Option(List(Int)) {
  option_map(shard_at(shards, index), fn(shard) { shard.path })
}

fn shard_at(shards: List(Shard), index: Int) -> Option(Shard) {
  case index < 0 {
    True -> None
    False -> go_at(shards, index)
  }
}

fn go_at(shards: List(Shard), index: Int) -> Option(Shard) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case index == 0 {
        True -> Some(shard)
        False -> go_at(rest, index - 1)
      }
  }
}

// ---------------------------------------------------------------------------
// Float helpers (gleam stdlib keeps them in float/int modules)
// ---------------------------------------------------------------------------

fn float_from_int(n: Int) -> Float {
  int.to_float(n)
}

fn float_sub(a: Float, b: Float) -> Float {
  a -. b
}

fn float_add(a: Float, b: Float) -> Float {
  a +. b
}
