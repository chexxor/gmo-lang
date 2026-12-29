//// The backpack (grout.md §8 V3.5; tylr §3.2).
////
//// Upon making a selection, the user picks it up into the backpack and puts
//// it down elsewhere — a cut-and-paste whose contents are structure-aware.
//// The backpack is editor state, never document state (the V4 membrane
//// precedent, §7.3): the document stays a legal IR document at every state,
//// and the backpack holds the picked-up shard range plus its cut text.
////
//// - **pick_up** vacates the maximal IR nodes whose span lies entirely
////   inside the selected range (`repair.clear` — Vacant fits any slot, I1),
////   and holds the range's shards and text. Node-aligned and leaf-aligned
////   cuts (the term and balanced-but-not-term categories) are exact.
//// - **balance** classifies the held contents with the same vocabulary as
////   V1's selection classification: `Balanced` (no unmatched shards) or
////   `Open(n)` / `Stray(n)` (unmatched delimiters — the imbalanced state).
//// - **can_traverse** is the paper's guidance rule, literally: a balanced
////   backpack moves freely; an imbalanced one may only traverse past
////   balanced ranges. A refusal is recorded, never silent (the Fig 10 trap
////   made visible — design requirement (b)).
//// - **put_down** splices the held text at the cursor — replacing the shard
////   when the cursor sits on a `Vacant` (fill), inserting before the shard
////   otherwise — and gates the result on the partition property
////   (`tiles.check_partition`, the plan's signal: "unload always reassembles")
////   and on the re-parse that produces the new document.
////
//// The expressiveness boundary (design D3, recorded): a delimiter shard
//// owned by a chain cannot be vacated alone — the IR has no "chain minus its
//// bracket". An imbalanced cut vacates the covered leaves and holds the FULL
//// cut text; the document's projection keeps rendering the chain's own
//// delimiters. The category is expressible (pick up, guided motion, put
//// down, reassemble); the surgery layer is where tylr's tile-sequence
//// document and grout's IR document diverge.
////
//// Every operation is total over its inputs: an edit that cannot apply
//// returns a `create.Refusal` with its reason, and the state is untouched.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import grout/create.{type Refusal}
import grout/cursor.{
  type Classification, type Coverage, type Sel, Balanced, Open, Sel, Stray,
  bounds, classify, coverage, coverage_at, range,
}
import grout/projection
import grout/repair
import grout/shards.{type Shard, Shard, at}
import tiles/tile.{check_partition, scan}

/// The held selection: the picked-up shard range in document order, and its
/// cut text (spans address the projection the range was cut from — the
/// document moves on, the backpack does not).
pub type Backpack {
  Backpack(contents: List(Shard), text: String)
}

/// The empty backpack: nothing held.
pub fn empty() -> Option(Backpack) {
  None
}

/// True when the backpack holds nothing.
pub fn is_empty(backpack: Option(Backpack)) -> Bool {
  case backpack {
    None -> True
    Some(_) -> False
  }
}

// ---------------------------------------------------------------------------
// Pick-up
// ---------------------------------------------------------------------------

/// Pick the selection up into the backpack.
///
/// The surgery: the maximal IR nodes whose span lies entirely inside the
/// selected range are cleared to `Vacant` (always legal — I1); the range's
/// shards and cut text go into the backpack. The document stays a legal IR
/// document, and its projection stays valid (the vacated slots render `todo`).
///
/// Refusals: an empty selection (`Inherent`) — nothing to pick up.
pub fn pick_up(
  doc: ir.Node(Nil),
  shards: List(Shard),
  sel: Sel,
) -> Result(#(ir.Node(Nil), Backpack), Refusal) {
  case bounds(shards, sel) {
    None -> Error(create.Inherent(what: "empty selection"))
    Some(#(lo, hi)) -> {
      let held = range(shards, sel)
      case held {
        [] -> Error(create.Inherent(what: "empty selection"))
        _ ->
          case projection.project(doc) {
            Error(error) ->
              Error(create.Inherent(what: describe_projection(error)))
            Ok(projected) ->
              pick_up_range(doc, projected.text, coverage(shards), lo, hi, held)
          }
      }
    }
  }
}

/// Pick-up with the document's projection and the coverage index already in
/// hand. The expressibility sweep picks up thousands of selections over the
/// SAME document; recomputing the projection and the coverage index per
/// selection is `O(shards × depth)` wasted work per range — it timed the beam
/// cross-check out of the suite (2026-12-18). `projected` must be the
/// projection of `doc`, and `cov` the coverage of `projected.shards`.
pub fn pick_up_prepared(
  doc: ir.Node(Nil),
  projected: projection.Projected,
  cov: cursor.Coverage,
  sel: Sel,
) -> Result(#(ir.Node(Nil), Backpack), Refusal) {
  let shards = projected.shards
  case bounds(shards, sel) {
    None -> Error(create.Inherent(what: "empty selection"))
    Some(#(lo, hi)) -> {
      let held = range(shards, sel)
      case held {
        [] -> Error(create.Inherent(what: "empty selection"))
        _ -> pick_up_range(doc, projected.text, cov, lo, hi, held)
      }
    }
  }
}

/// The surgery itself: vacate the maximal covered nodes, hold the range's
/// shards and cut text. Shared by `pick_up` and `pick_up_prepared` so the two
/// can never diverge.
fn pick_up_range(
  doc: ir.Node(Nil),
  text: String,
  cov: cursor.Coverage,
  lo: Int,
  hi: Int,
  held: List(Shard),
) -> Result(#(ir.Node(Nil), Backpack), Refusal) {
  let maximal = maximal_covered(held, cov, lo, hi)
  case vacate_all(doc, maximal) {
    Error(refusal) -> Error(refusal)
    Ok(doc_after) ->
      Ok(#(doc_after, Backpack(contents: held, text: cut_text(text, held))))
  }
}

/// The maximal covered node paths: covered = the node's span (its first and
/// last shard index, per the coverage index) lies inside `[lo, hi]`. Covered
/// nodes are upward-closed (a covered node's span contains its descendants'),
/// so a covered node is maximal when its parent is not covered.
fn maximal_covered(
  held: List(Shard),
  cov: Coverage,
  lo: Int,
  hi: Int,
) -> List(List(Int)) {
  let candidates =
    held
    |> list.flat_map(fn(shard) {
      let Shard(path: path, owner: owner, ..) = shard
      prefixes(path) |> list.append(prefixes(owner))
    })
    |> dedup_paths()
  let covered =
    candidates
    |> list.filter(fn(path) {
      case coverage_at(cov, path) {
        None -> False
        Some(#(first, last)) -> first >= lo && last <= hi
      }
    })
  covered
  |> list.filter(fn(path) {
    case parent(path) {
      None -> True
      Some(grandparent) -> !member(covered, grandparent)
    }
  })
}

/// The path itself and every ancestor up to the root. Paths are root-first
/// (the child index is the LAST step — cursor.gleam's `parent_path` note):
/// dropping the first step yields a suffix, and the coverage filter then
/// admits the wrong nodes (the V1 suite finding, re-measured in V3.5).
fn prefixes(path: List(Int)) -> List(List(Int)) {
  go_prefixes(path, [path])
}

fn go_prefixes(path: List(Int), acc: List(List(Int))) -> List(List(Int)) {
  case path {
    [] -> acc
    _ -> {
      let ancestor = drop_last(path)
      go_prefixes(ancestor, [ancestor, ..acc])
    }
  }
}

/// The path without its LAST step — the parent (cursor.gleam's convention).
fn drop_last(path: List(Int)) -> List(Int) {
  case path {
    [] -> []
    [_only] -> []
    [step, ..rest] -> [step, ..drop_last(rest)]
  }
}

fn parent(path: List(Int)) -> Option(List(Int)) {
  case path {
    [] -> None
    _ -> Some(drop_last(path))
  }
}

fn member(paths: List(List(Int)), path: List(Int)) -> Bool {
  list.any(paths, fn(candidate) { candidate == path })
}

/// O(n) dedup, keyed on the path's string encoding. The membership check this
/// replaces compared deep lists pairwise: a 500-deep let chain (large/01_chain)
/// makes every single-shard selection's candidate set ~1000 deep-path entries,
/// and the pairwise check was quadratic per range — the expressibility sweep's
/// measured cost (2026-12-18).
fn dedup_paths(paths: List(List(Int))) -> List(List(Int)) {
  go_dedup(paths, dict.new(), [])
}

fn go_dedup(
  paths: List(List(Int)),
  seen: Dict(String, Nil),
  acc: List(List(Int)),
) -> List(List(Int)) {
  case paths {
    [] -> list.reverse(acc)
    [path, ..rest] -> {
      let key = path_key(path)
      case dict.has_key(seen, key) {
        True -> go_dedup(rest, seen, acc)
        False -> go_dedup(rest, dict.insert(seen, key, Nil), [path, ..acc])
      }
    }
  }
}

fn path_key(path: List(Int)) -> String {
  path |> list.map(int.to_string) |> string.join(",")
}

/// Clear each maximal covered node, in order. The paths name disjoint
/// subtrees (nested covered nodes are excluded by maximality), so no clear
/// moves another's path.
fn vacate_all(
  doc: ir.Node(Nil),
  paths: List(List(Int)),
) -> Result(ir.Node(Nil), Refusal) {
  case paths {
    [] -> Ok(doc)
    [path, ..rest] ->
      case repair.clear(doc, path) {
        Error(refusal) -> Error(refusal)
        Ok(doc_after) -> vacate_all(doc_after, rest)
      }
  }
}

/// The cut text: the bytes from the first held shard's start to the last
/// held shard's end. The held range is contiguous in document order, so the
/// substring is exactly the held shards' text (spans are byte offsets —
/// ADR-008).
fn cut_text(text: String, held: List(Shard)) -> String {
  case held {
    [] -> ""
    held_list -> {
      let first = list.first(held_list)
      let last = list.reverse(held_list) |> list.first
      case first, last {
        Ok(Shard(span: #(start, _), ..)), Ok(Shard(span: #(_, end), ..)) ->
          slice(text, start, end - start)
        _, _ -> ""
      }
    }
  }
}

fn slice(text: String, start: Int, length: Int) -> String {
  let bits = bit_array.from_string(text)
  case bit_array.slice(bits, start, length) {
    Ok(slice) -> {
      case bit_array.to_string(slice) {
        Ok(string) -> string
        Error(Nil) -> ""
      }
    }
    Error(Nil) -> ""
  }
}

// ---------------------------------------------------------------------------
// Balance — the backpack's classification
// ---------------------------------------------------------------------------

/// The held contents' classification, in V1's vocabulary: `Balanced` (only
/// complete tiles — no unmatched shards), `Open(n)` (n openers the scan never
/// closed) or `Stray(n)` (n closers with no opener). The Fig 6a/6b/10 pairs
/// classify as in the paper: over-selecting an opening paren flips a balanced
/// pickup to `Open(1)`.
pub fn balance(text: String) -> Classification {
  let doc = scan(text)
  case list.length(doc.openers) {
    0 ->
      case list.length(doc.mismatched) {
        0 -> Balanced
        stray -> Stray(stray)
      }
    open -> Open(open)
  }
}

// ---------------------------------------------------------------------------
// The guidance rule — tylr §3.2, literally
// ---------------------------------------------------------------------------

/// True when a motion from `from` to `to` is permitted while `backpack` is
/// held. A balanced backpack moves freely. An imbalanced one may only
/// traverse past balanced ranges: the inclusive shard span between the two
/// positions must itself classify `Balanced`, or the motion is refused (the
/// caller records the refusal — never silent).
pub fn can_traverse(
  text: String,
  shards: List(Shard),
  backpack: Backpack,
  from: Sel,
  to: Sel,
) -> Bool {
  case balance(backpack.text) {
    Balanced -> True
    Open(_) -> traverse_balanced(text, shards, from, to)
    Stray(_) -> traverse_balanced(text, shards, from, to)
  }
}

fn traverse_balanced(
  text: String,
  shards: List(Shard),
  from: Sel,
  to: Sel,
) -> Bool {
  let lo =
    int.min(int.min(from.anchor, from.focus), int.min(to.anchor, to.focus))
  let hi =
    int.max(int.max(from.anchor, from.focus), int.max(to.anchor, to.focus))
  case classify(text, shards, Sel(anchor: lo, focus: hi)) {
    Balanced -> True
    Open(_) -> False
    Stray(_) -> False
  }
}

// ---------------------------------------------------------------------------
// Put-down
// ---------------------------------------------------------------------------

/// Put the backpack down at the cursor.
///
/// The splice: when the cursor sits on a `Vacant` shard, the held text
/// REPLACES it (the fill landing); otherwise the held text is INSERTED before
/// the cursor's shard. The vacated slots stay vacated — cut semantics: the
/// content landed elsewhere.
///
/// The gates: the spliced text must partition cleanly (`check_partition` —
/// the paper's "reassembled into well-nested tiles"), and it must re-parse —
/// the parse produces the new document. A position that fails either gate is
/// a recorded refusal; the document is untouched.
pub fn put_down(
  doc: ir.Node(Nil),
  shards: List(Shard),
  backpack: Backpack,
  sel: Sel,
) -> Result(ir.Node(Nil), Refusal) {
  case projection.project(doc) {
    Error(error) -> Error(create.Inherent(what: describe_projection(error)))
    Ok(projected) ->
      case at_index(shards, sel.focus) {
        None -> Error(create.Inherent(what: "cursor addresses no shard"))
        Some(focus) -> {
          let new_text = splice(projected.text, doc, focus, backpack.text)
          case check_partition(scan(new_text)) {
            [] -> {
              case cst.parse(new_text) {
                Error(_) ->
                  Error(create.Inherent(what: "spliced text does not parse"))
                Ok(parsed) ->
                  case cst.to_ir(parsed) {
                    None ->
                      Error(create.Inherent(what: "spliced text has no IR"))
                    Some(node) -> Ok(ir.clear_annotation(node))
                  }
              }
            }
            problems ->
              Error(create.Inherent(
                what: "splice does not partition: "
                <> describe_problems(problems),
              ))
          }
        }
      }
  }
}

/// The splice: replace the focus shard's span when its node is `Vacant`
/// (the fill landing), insert before the focus shard's start otherwise.
fn splice(
  text: String,
  doc: ir.Node(Nil),
  focus: Shard,
  held: String,
) -> String {
  let Shard(path: path, span: #(start, end), ..) = focus
  case at(doc, path) {
    Ok(#(ir.Vacant, _)) ->
      slice(text, 0, start) <> held <> text_after(text, end)
    Ok(_) -> slice(text, 0, start) <> held <> text_after(text, start)
    Error(Nil) -> slice(text, 0, start) <> held <> text_after(text, start)
  }
}

fn text_after(text: String, from: Int) -> String {
  let length = bit_array.byte_size(bit_array.from_string(text))
  slice(text, from, int.max(length - from, 0))
}

fn at_index(shards: List(Shard), index: Int) -> Option(Shard) {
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

fn describe_projection(error: projection.ProjectionError) -> String {
  case error {
    projection.Unrepresentable(what: what, path: path) ->
      "unrepresentable " <> what <> " at " <> int.to_string(list.length(path))
  }
}

fn describe_problems(problems: List(String)) -> String {
  case problems {
    [] -> ""
    [first, ..rest] -> {
      case rest {
        [] -> first
        _ -> first <> " (+" <> int.to_string(list.length(problems) - 1) <> ")"
      }
    }
  }
}
