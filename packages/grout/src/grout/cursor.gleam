//// The V1 cursor: ONE selection (`Sel`) over the document-ordered shard list,
//// with every tree motion derived from it (grout.md §6a, review B3).
////
//// A `Sel` holds two indices into the document-ordered shard list — the
//// anchor and the focus. The selected range is the inclusive span between
//// them, so either order is valid and a one-shard selection is `Sel(i, i)`.
//// Nothing else moves: §6a's rule that a second, app-local cursor beside a
//// tested one is exactly the failure mode of the last build.
////
//// The derived motions (§6a) and their recorded readings:
////
//// - `next` / `previous` — point walk, one shard at a time, FIXED POINT at
////   either end (§6a's own words). They collapse the selection to a single
////   shard at the new position: walking is what a cursor does, and a range
////   that grows on every keystroke is a different animal.
//// - `next_vacant` / `prev_vacant` — the next/previous shard whose path
////   resolves to a `Vacant` node, WRAPPING at the ends (§6's action map:
////   "loops at the top"; Tab / Shift-Tab of §6b). B1's Role vocabulary has no
////   `Hole`: a hole is a `Leaf` shard whose path addresses `ir.Vacant` (found
////   through `shards.at`). No vacancy in the document: fixed point.
//// - `move_up` — the enclosing node's first shard: the nearest strict ancestor
////   of the selection with a non-empty span, its first shard in document
////   order. At the root: fixed point.
//// - `expand` / `shrink` — over shard spans (§6a): expand selects the nearest
////   strict ancestor's whole span; shrink descends one level to the whole span
////   of the child containing the focus shard. Root / focus-at-node: fixed
////   point. (§6b's Escape — "shrink to a single shard" — is the host composing
////   `Sel(focus, focus)`; no new motion for it.)
//// - `step_past_delimiter` — §6b's typing rule (tylr limitation 3, task C-t):
////   typing a closing delimiter while the cursor is inside that group steps the
////   cursor past the delimiter. A layout motion over the tile partition, never
////   text surgery. `None` when the focus is not inside a group of the typed
////   kind, or the group's closer is the document's last token.
////
//// `selection_node` is the longest common path-prefix of the selected shards'
//// paths — their common ancestor. It is what makes P4 well-posed: the record
//// at `[0]` has shard paths `0,0,0 / 0,0,1 / 0,1,0,0 / 0,1,0,1` whose LCP is
//// `[0]`; the field access at `[1,0]` has `1,0,1 / 1,0 / 1,0` whose LCP is
//// `[1,0]`; the root's LCP is `[]`.
////
//// The over-selection signal (grout.md §8 V1): `classify` scans the selected
//// text through the tiles layer — `Balanced` when every opener closed and no
//// stray closer, `Open(n)` / `Stray(n)` when the scan finds unclosed openers
//// or stray closers. Fig 10's over-selection (adding the opening paren to a
//// balanced argument range) flips `Balanced` to `Open(1)` — a VISIBLE change of
//// classification. V1's motions are deliberately classification-blind: the
//// balance guidance that consumes the classification is V3.5's backpack
//// (tylr §3.2), not silent motion rules.
////
//// The key map is FIXED at V1 and frozen until V7 (§6b). Recorded here and in
//// the V1 Review entry; V2's keystroke script is the regression net:
////
//// | key | action | derivation |
//// |---|---|---|
//// | Tab / Shift-Tab | next / previous hole | `next_vacant` / `prev_vacant` |
//// | Enter | commit the in-progress token | host: the token commits at the hole's shard |
//// | Escape | abandon the token, then shrink to one shard | host: `Sel(focus, focus)` |
//// | ctrl+alt+s / ctrl+alt+up / ctrl+alt+down | expand / shrink | weave's keys, reused |
//// | arrows / up | move by shard / move up | `next` / `previous` / `move_up` |
//// | typing a character | token edit at the cursor's shard | §6b: no text mode |
//// | typing `)` / `}` / `]` inside the group | step past the delimiter | `step_past_delimiter` |
////
//// There is NO text mode (§6b): the projection renders the document but never
//// captures keys; a keystroke is interpreted against the layout at the cursor.

import eyg/ir/tree as ir
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import grout/shards.{type Shard, Shard, at, covers}
import tiles/tile.{type Kind, type Tile, Brace, Paren, Square, flatten, scan}

/// The one cursor (§6a): a shard range over the document-ordered shard list.
/// `anchor` and `focus` are indices into that list; the selection is the
/// inclusive span between them, so either order is valid and a one-shard
/// selection is `Sel(i, i)`.
pub type Sel {
  Sel(anchor: Int, focus: Int)
}

/// The tile classification of a selection (grout.md §8 V1's signal): what the
/// tiles scan of the selected text says about it. `Open`/`Stray` are the
/// over-selected states — Fig 10's trap made visible instead of silent.
pub type Classification {
  /// Every opener closed, no stray closer: the selected text is balanced.
  Balanced
  /// `n` opener groups the scan never closed — the selection over-selected
  /// past their openers (Fig 10).
  Open(n: Int)
  /// `n` closers the scan saw with no matching opener.
  Stray(n: Int)
}

// ---------------------------------------------------------------------------
// The range
// ---------------------------------------------------------------------------

/// The selected shards, in document order. An out-of-range selection (empty
/// list, or an index outside it) selects nothing — every motion is total and
/// such a selection is a fixed point, never a crash.
pub fn range(shards: List(Shard), sel: Sel) -> List(Shard) {
  case bounds(shards, sel) {
    None -> []
    Some(#(lo, hi)) -> slice(shards, lo, hi, 0, [])
  }
}

/// The inclusive index range of a selection, or None when it addresses no
/// shard. Public for the backpack (V3.5): pick-up surgery needs the range's
/// index bounds, not just its shards.
pub fn bounds(shards: List(Shard), sel: Sel) -> Option(#(Int, Int)) {
  let count = list.length(shards)
  case count == 0 {
    True -> None
    False -> {
      let lo = int.min(sel.anchor, sel.focus)
      let hi = int.max(sel.anchor, sel.focus)
      case lo < 0 || hi >= count {
        True -> None
        False -> Some(#(lo, hi))
      }
    }
  }
}

fn slice(
  shards: List(Shard),
  lo: Int,
  hi: Int,
  index: Int,
  acc: List(Shard),
) -> List(Shard) {
  case shards {
    [] -> list.reverse(acc)
    [shard, ..rest] ->
      case index >= lo && index <= hi {
        True -> slice(rest, lo, hi, index + 1, [shard, ..acc])
        False -> slice(rest, lo, hi, index + 1, acc)
      }
  }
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
// selection_node: the common ancestor of the selected shards' paths
// ---------------------------------------------------------------------------

/// The longest common path-prefix of the selected shards' paths — their
/// common ancestor (the definition §8 V0 calls "the only definition that makes
/// P4 well-posed"). The LCP of an empty selection is the root `[]`.
pub fn selection_node(shards: List(Shard), sel: Sel) -> List(Int) {
  case range(shards, sel) {
    [] -> []
    [shard, ..rest] ->
      list.fold(rest, shard.path, fn(path, other) { lcp(path, other.path) })
  }
}

fn lcp(a: List(Int), b: List(Int)) -> List(Int) {
  case a, b {
    [step_a, ..rest_a], [step_b, ..rest_b] if step_a == step_b -> [
      step_a,
      ..lcp(rest_a, rest_b)
    ]
    _, _ -> []
  }
}

/// The first and last document-order indices of the node's shard span — the
/// contiguous selection that covers it. None when the node covers no shard
/// (then P4 is vacuous for it, and the corpus suite counts it).
pub fn node_range(
  shards: List(Shard),
  node_path: List(Int),
) -> Option(#(Int, Int)) {
  let #(first, last) = go_range(shards, 0, node_path, -1, -1)
  case first == -1 {
    True -> None
    False -> Some(#(first, last))
  }
}

fn go_range(
  shards: List(Shard),
  index: Int,
  node_path: List(Int),
  first: Int,
  last: Int,
) -> #(Int, Int) {
  case shards {
    [] -> #(first, last)
    [shard, ..rest] ->
      case covers(node_path, shard) {
        True -> {
          let first = case first == -1 {
            True -> index
            False -> first
          }
          go_range(rest, index + 1, node_path, first, index)
        }
        False -> go_range(rest, index + 1, node_path, first, last)
      }
  }
}

// ---------------------------------------------------------------------------
// The coverage map: one pass for every node's hull
// ---------------------------------------------------------------------------

/// A single-pass index of the shard layout: every node path with a non-empty
/// span, mapped to its hull's first and last document-order indices — the
/// same answer `node_range` gives, built once for the whole document instead
/// of per query. The corpus sweeps ask every node's range, and the naive
/// per-query scan is O(nodes × shards × depth) — minutes on the large
/// programs.
///
/// The index is a trie keyed by path steps, not a dict keyed by paths: a
/// `Dict(List(Int), ..)` hashes the whole key per operation, so attributing
/// one shard to its depth-many prefixes costs O(depth²) — measured 100 s for
/// large/01_chain alone (@measured 2026-12-18, bun on this host). With Int
/// keys each attribution step is O(1) and the whole pass is
/// O(shards × depth) operations.
///
/// A shard is attributed to the root, to every ancestor prefix of its path
/// (its `covers` ancestors), and to its owner's path — the `covers`
/// definition, as a map. Owner and path are equal today (the V0 fact); the
/// owner attribution is kept explicit so a projection that ever separates
/// them attributes correctly.
pub type Coverage {
  Coverage(root: CovNode)
}

/// One trie node: the hull accumulated at this path (`None` when no shard was
/// attributed here), and the children keyed by the next path step. Shards
/// arrive in document order, so `first` is the index of the first shard
/// attributed to the node and `last` the most recent.
pub type CovNode {
  CovNode(here: Option(#(Int, Int)), children: Dict(Int, CovNode))
}

pub fn coverage(shards: List(Shard)) -> Coverage {
  Coverage(go_coverage(shards, 0, CovNode(here: None, children: dict.new())))
}

fn go_coverage(shards: List(Shard), index: Int, root: CovNode) -> CovNode {
  case shards {
    [] -> root
    [shard, ..rest] -> {
      let Shard(path: path, owner: owner, ..) = shard
      let root = mark_prefixes(root, path, index)
      let root = mark_at(root, owner, index)
      go_coverage(rest, index + 1, root)
    }
  }
}

/// The hull at `node` itself and at every node along `path` — the root plus
/// all of the path's prefixes (the shard's `covers` ancestors, owner
/// included).
fn mark_prefixes(node: CovNode, path: List(Int), index: Int) -> CovNode {
  let node =
    CovNode(here: merge_here(node.here, index), children: node.children)
  case path {
    [] -> node
    [step, ..rest] -> {
      let child = child_of(node, step)
      CovNode(
        here: node.here,
        children: dict.insert(
          node.children,
          step,
          mark_prefixes(child, rest, index),
        ),
      )
    }
  }
}

/// The hull at the one node the full `path` addresses (the owner
/// attribution).
fn mark_at(node: CovNode, path: List(Int), index: Int) -> CovNode {
  case path {
    [] -> CovNode(here: merge_here(node.here, index), children: node.children)
    [step, ..rest] -> {
      let child = child_of(node, step)
      CovNode(
        here: node.here,
        children: dict.insert(node.children, step, mark_at(child, rest, index)),
      )
    }
  }
}

fn child_of(node: CovNode, step: Int) -> CovNode {
  case dict.get(node.children, step) {
    Ok(child) -> child
    Error(Nil) -> CovNode(here: None, children: dict.new())
  }
}

fn merge_here(here: Option(#(Int, Int)), index: Int) -> Option(#(Int, Int)) {
  case here {
    None -> Some(#(index, index))
    Some(#(first, _last)) -> Some(#(first, index))
  }
}

/// The hull of a node's span: its first and last document-order indices, or
/// None when the node covers no shard.
pub fn coverage_at(cov: Coverage, node_path: List(Int)) -> Option(#(Int, Int)) {
  let Coverage(root) = cov
  go_cov_at(root, node_path)
}

fn go_cov_at(node: CovNode, path: List(Int)) -> Option(#(Int, Int)) {
  case path {
    [] -> node.here
    [step, ..rest] ->
      case dict.get(node.children, step) {
        Ok(child) -> go_cov_at(child, rest)
        Error(Nil) -> None
      }
  }
}

// ---------------------------------------------------------------------------
// Point motions: next / previous (§6a — fixed point at the ends)
// ---------------------------------------------------------------------------

/// Step the cursor one shard forward; collapse to the single shard landed on.
/// Fixed point at the last shard.
pub fn next(shards: List(Shard), sel: Sel) -> Sel {
  case bounds(shards, sel) {
    None -> sel
    Some(#(_lo, hi)) -> {
      let last = list.length(shards) - 1
      let focus = int.min(hi + 1, last)
      Sel(anchor: focus, focus: focus)
    }
  }
}

/// Step the cursor one shard back; collapse to the single shard landed on.
/// Fixed point at the first shard.
pub fn previous(shards: List(Shard), sel: Sel) -> Sel {
  case bounds(shards, sel) {
    None -> sel
    Some(#(lo, _hi)) -> {
      let focus = int.max(lo - 1, 0)
      Sel(anchor: focus, focus: focus)
    }
  }
}

// ---------------------------------------------------------------------------
// Vacancy motions: Tab / Shift-Tab (§6b — the next/previous hole, looping)
// ---------------------------------------------------------------------------

/// The next shard whose path addresses a `Vacant` node, wrapping at the end of
/// the document (§6's action map: "loops at the top"). Fixed point when the
/// document has no vacancy, or when the current selection is the only one.
pub fn next_vacant(root: ir.Node(Nil), shards: List(Shard), sel: Sel) -> Sel {
  vacant_step(root, shards, sel, True)
}

/// The previous vacancy, wrapping at the start (Shift-Tab of §6b). Fixed point
/// under the same conditions.
pub fn prev_vacant(root: ir.Node(Nil), shards: List(Shard), sel: Sel) -> Sel {
  vacant_step(root, shards, sel, False)
}

fn vacant_step(
  root: ir.Node(Nil),
  shards: List(Shard),
  sel: Sel,
  forwards: Bool,
) -> Sel {
  let vacancies = vacant_indices(root, shards)
  case vacancies {
    [] -> sel
    _ -> {
      let #(lo, hi) = case bounds(shards, sel) {
        None -> #(0, list.length(shards) - 1)
        Some(pair) -> pair
      }
      let from = case forwards {
        True -> hi + 1
        False -> lo - 1
      }
      case forwards {
        True -> {
          case next_vacancy(vacancies, from) {
            -1 -> {
              let assert Ok(first_vacancy) = list.first(vacancies)
              Sel(anchor: first_vacancy, focus: first_vacancy)
            }
            vacancy -> Sel(anchor: vacancy, focus: vacancy)
          }
        }
        False -> {
          case prev_vacancy(vacancies, from) {
            -1 -> {
              let assert Ok(last_vacancy) = list.first(list.reverse(vacancies))
              Sel(anchor: last_vacancy, focus: last_vacancy)
            }
            vacancy -> Sel(anchor: vacancy, focus: vacancy)
          }
        }
      }
    }
  }
}

/// The smallest vacancy >= `from`, or -1 when there is none.
fn next_vacancy(vacancies: List(Int), from: Int) -> Int {
  case vacancies {
    [] -> -1
    [vacancy, ..rest] ->
      case vacancy >= from {
        True -> vacancy
        False -> next_vacancy(rest, from)
      }
  }
}

/// The largest vacancy <= `from`, or -1 when there is none (the list is in
/// ascending order, so the walk stops at the first one past `from`).
fn prev_vacancy(vacancies: List(Int), from: Int) -> Int {
  go_prev_vacancy(vacancies, from, -1)
}

fn go_prev_vacancy(vacancies: List(Int), from: Int, best: Int) -> Int {
  case vacancies {
    [] -> best
    [vacancy, ..rest] ->
      case vacancy <= from {
        True -> go_prev_vacancy(rest, from, vacancy)
        False -> best
      }
  }
}

/// Every shard index whose path addresses a `Vacant` node — B1's vocabulary has
/// no `Hole` role: a hole is a `Leaf` shard over `ir.Vacant`, found through
/// `shards.at` (the reading grout.md §6's "reuse navigation.next_vacant" maps
/// onto the shard layer). Public for the holes panel of §7.4 and the V1 suite.
pub fn vacant_indices(root: ir.Node(Nil), shards: List(Shard)) -> List(Int) {
  go_vacant(shards, 0, root, [])
}

fn go_vacant(
  shards: List(Shard),
  index: Int,
  root: ir.Node(Nil),
  acc: List(Int),
) -> List(Int) {
  case shards {
    [] -> list.reverse(acc)
    [shard, ..rest] -> {
      let acc = case at(root, shard.path) {
        Ok(#(ir.Vacant, _)) -> [index, ..acc]
        _ -> acc
      }
      go_vacant(rest, index + 1, root, acc)
    }
  }
}

// ---------------------------------------------------------------------------
// Tree motions: move_up / expand / shrink (§6a — derived, never stored)
// ---------------------------------------------------------------------------

/// Select the enclosing node's first shard: the nearest strict ancestor of the
/// selection with a non-empty span. Fixed point at the root.
pub fn move_up(shards: List(Shard), sel: Sel) -> Sel {
  case enclosing_span(shards, selection_node(shards, sel)) {
    None -> sel
    Some(#(lo, _hi)) -> Sel(anchor: lo, focus: lo)
  }
}

/// Grow the selection to the nearest strict ancestor's whole shard span.
/// Fixed point at the root.
pub fn expand(shards: List(Shard), sel: Sel) -> Sel {
  case enclosing_span(shards, selection_node(shards, sel)) {
    None -> sel
    Some(#(lo, hi)) -> Sel(anchor: lo, focus: hi)
  }
}

/// Shrink the selection one level: the whole span of the child of the
/// selection's node that contains the focus shard. Fixed point when the focus
/// sits at the selection's node itself (there is no child to descend into).
pub fn shrink(shards: List(Shard), sel: Sel) -> Sel {
  case bounds(shards, sel) {
    None -> sel
    Some(#(_lo, hi)) -> {
      let node = selection_node(shards, sel)
      let focus_path = case shard_at(shards, hi) {
        None -> node
        Some(shard) -> shard.path
      }
      case child_step(node, focus_path) {
        None -> sel
        Some(step) -> {
          let child = list.append(node, [step])
          case node_range(shards, child) {
            None -> sel
            Some(#(lo, hi_child)) -> Sel(anchor: lo, focus: hi_child)
          }
        }
      }
    }
  }
}

/// The step one level below `node` on the way down to `descendant`: None when
/// `descendant` does not strictly descend from `node` (it IS the node, or it
/// diverges before it — the latter cannot happen for a selected shard, whose
/// path descends from the selection's LCP).
fn child_step(node: List(Int), descendant: List(Int)) -> Option(Int) {
  case node, descendant {
    [], [] -> None
    [], [step, ..] -> Some(step)
    [step_node, ..rest_node], [step_desc, ..rest_desc]
      if step_node == step_desc
    -> child_step(rest_node, rest_desc)
    _, _ -> None
  }
}

/// The nearest strict ancestor of `from_path` with a non-empty shard span:
/// parent, grandparent, ... up to the root. None when none has shards.
fn enclosing_span(
  shards: List(Shard),
  from_path: List(Int),
) -> Option(#(Int, Int)) {
  go_enclosing(shards, parent_path(from_path))
}

fn go_enclosing(
  shards: List(Shard),
  candidate: Option(List(Int)),
) -> Option(#(Int, Int)) {
  case candidate {
    None -> None
    Some(path) ->
      case node_range(shards, path) {
        Some(found) -> Some(found)
        None -> go_enclosing(shards, parent_path(path))
      }
  }
}

/// The parent path: the root has no parent. Paths are root-first (the child
/// index is the LAST step), so the parent drops the last step — not the
/// first: dropping the first yields a suffix, and the enclosing walk then
/// climbs the suffix tree instead of the ancestors (a V1 suite finding).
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

// ---------------------------------------------------------------------------
// Move-past-delimiter-by-typing (§6b, tylr limitation 3 / task C-t)
// ---------------------------------------------------------------------------

/// Typing the closing delimiter of the innermost group whose CONTENT contains
/// the focus shard steps the cursor past that group's closer — a layout motion
/// over the tile partition, never text surgery. `None` when the focus is not
/// inside a group of `kind`, or when the group's closer is the document's last
/// token (there is no shard to land on outside it).
pub fn step_past_delimiter(
  text: String,
  shards: List(Shard),
  sel: Sel,
  kind: Kind,
) -> Option(Sel) {
  case bounds(shards, sel) {
    None -> None
    Some(#(_lo, hi)) ->
      case shard_at(shards, hi) {
        None -> None
        Some(focus) ->
          case innermost_group(flatten(scan(text)), focus.span, kind) {
            None -> None
            Some(group) -> after_span(shards, group.span.1)
          }
      }
  }
}

/// The deepest tile of `kind` whose content contains `focus_span` (the scan's
/// flatten is pre-order, so the last match is the innermost: content spans of
/// same-kind tiles are disjoint, no two siblings can both contain the focus).
fn innermost_group(
  flat: List(Tile),
  focus_span: #(Int, Int),
  kind: Kind,
) -> Option(Tile) {
  go_inner(flat, focus_span, kind, None)
}

fn go_inner(
  flat: List(Tile),
  focus_span: #(Int, Int),
  kind: Kind,
  best: Option(Tile),
) -> Option(Tile) {
  case flat {
    [] -> best
    [tile, ..rest] ->
      case same_kind(tile.kind, kind) && inside(tile.content, focus_span) {
        True -> go_inner(rest, focus_span, kind, Some(tile))
        False -> go_inner(rest, focus_span, kind, best)
      }
  }
}

fn inside(outer: #(Int, Int), inner: #(Int, Int)) -> Bool {
  inner.0 >= outer.0 && inner.1 <= outer.1
}

fn same_kind(a: Kind, b: Kind) -> Bool {
  case a, b {
    Paren, Paren -> True
    Brace, Brace -> True
    Square, Square -> True
    _, _ -> False
  }
}

/// The single shard landing just past byte offset `from`, or None when no
/// shard starts at or after it.
fn after_span(shards: List(Shard), from: Int) -> Option(Sel) {
  case go_after(shards, 0, from) {
    None -> None
    Some(index) -> Some(Sel(anchor: index, focus: index))
  }
}

fn go_after(shards: List(Shard), index: Int, from: Int) -> Option(Int) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case shard.span.0 >= from {
        True -> Some(index)
        False -> go_after(rest, index + 1, from)
      }
  }
}

// ---------------------------------------------------------------------------
// The over-selection signal (§8 V1): the selection's tile classification
// ---------------------------------------------------------------------------

/// The tile classification of the selected text: scan the bytes between the
/// first and last selected shard spans. Fig 10's over-selection — adding an
/// opening paren to a balanced argument range — flips `Balanced` to `Open(1)`:
/// the classification changes visibly, and (per the signal) the motions stay
/// classification-blind until V3.5's backpack consumes it.
pub fn classify(text: String, shards: List(Shard), sel: Sel) -> Classification {
  case bounds(shards, sel) {
    None -> Balanced
    Some(#(lo, hi)) ->
      case shard_at(shards, lo) {
        None -> Balanced
        Some(first_shard) ->
          case shard_at(shards, hi) {
            None -> Balanced
            Some(last_shard) -> {
              let selected =
                selected_text(text, first_shard.span.0, last_shard.span.1)
              let doc = scan(selected)
              case list.length(doc.openers) {
                0 ->
                  case list.length(doc.mismatched) {
                    0 -> Balanced
                    stray -> Stray(stray)
                  }
                open -> Open(open)
              }
            }
          }
      }
  }
}

/// The selected bytes: from the first selected shard's start to the last
/// selected shard's end (spans are byte offsets — ADR-008).
fn selected_text(text: String, start: Int, end: Int) -> String {
  let bits = bit_array.from_string(text)
  case bit_array.slice(bits, start, end - start) {
    Ok(slice) -> {
      case bit_array.to_string(slice) {
        Ok(string) -> string
        Error(Nil) -> ""
      }
    }
    Error(Nil) -> ""
  }
}
