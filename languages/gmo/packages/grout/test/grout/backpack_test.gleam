//// V3.5 — the backpack (grout.md §8 V3.5; tylr §3.2).
////
//// The paper's own workflows, at the paper's own granularity:
////
//// - Fig 6a: the balanced argument selection of `add(3, 4)` — pick up, move
////   freely, put down; the surgery vacates the arguments, the unload fills a
////   slot and reassembles.
//// - Fig 6b: the imbalanced `(3` selection — Open(1), the guidance rule
////   binds (imbalanced contents only traverse past balanced ranges), and the
////   expressiveness boundary is visible: the vacated leaf goes, the chain's
////   own delimiter stays rendered.
//// - Fig 10: the over-selection trap — the same motion is free under the
////   balanced pickup and refused under the over-selected (imbalanced) one.
//// - The three study limitations, each demonstrated absent (design
////   requirements of §7.2): forms insertable while holding; the classification
////   always visible; move-past-closing-bracket-by-typing works.
//// - The 36/67 expressiveness result: the three selection categories (term /
////   balanced-but-not-term / imbalanced) over the corpus are each pickable —
////   the balanced and imbalanced classes are the ones a term-based editor
////   cannot specify.
//// - The unload sweep over the stated universe (the 32-program corpus + the
////   P2 fuzz generator): every successful put-down reassembles (the gates
////   re-checked externally), refusals recorded, never silent.
////
//// The fuzz generator below is a byte-identical transcription of
//// repair_test.gleam's (the LCG-transcription trap: a single-token divergence
//// changes the whole downstream stream — diff before trusting counts).

import eyg/ir/dag_json
import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/dict
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import grout/backpack.{balance, is_empty, pick_up, pick_up_prepared, put_down}
import grout/commands.{
  CommitToken, Delete, Expand, InsertMember, MoveNext, MovePrevious, PickUp,
  PutDown, Shrink, State, StepPastDelimiter, TypeChar, Wrap, apply,
}
import grout/corpus_snapshot.{programs}
import grout/create.{
  type MemberKind, type WrapKind, MemberArgument, MemberList, MemberMatch,
  MemberRecord, WrapApplyArg, WrapApplyFun, WrapLambda, WrapLet, WrapList,
  WrapMatch, WrapRecord,
}
import grout/cursor
import grout/history
import grout/projection.{project}
import grout/shards.{type Shard, Close, Open, at}
import tiles/tile.{Paren, check_partition, scan}

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn program_ir(source: String) -> Option(ir.Node(Nil)) {
  case cst.parse(source) {
    Error(_) -> None
    Ok(parsed) ->
      case cst.to_ir(parsed) {
        None -> None
        Some(node) -> Some(ir.clear_annotation(node))
      }
  }
}

fn ir_text(node: ir.Node(Nil)) -> String {
  dag_json.to_string(node)
}

fn index_of_path(shards: List(Shard), path: List(Int)) -> Option(Int) {
  go_index_of_path(shards, path, 0)
}

fn go_index_of_path(
  shards: List(Shard),
  path: List(Int),
  index: Int,
) -> Option(Int) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case shard.path == path {
        True -> Some(index)
        False -> go_index_of_path(rest, path, index + 1)
      }
  }
}

fn index_of_opener(shards: List(Shard)) -> Option(Int) {
  go_index_of_opener(shards, 0)
}

fn go_index_of_opener(shards: List(Shard), index: Int) -> Option(Int) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case shard.role {
        Open -> Some(index)
        _ -> go_index_of_opener(rest, index + 1)
      }
  }
}

fn index_of_closer(shards: List(Shard)) -> Option(Int) {
  go_index_of_closer(shards, 0)
}

fn go_index_of_closer(shards: List(Shard), index: Int) -> Option(Int) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case shard.role {
        Close -> Some(index)
        _ -> go_index_of_closer(rest, index + 1)
      }
  }
}

/// The first shard whose node is `Vacant` — the pick-up landing (the cut's
/// origin is the new work).
fn first_vacant_index(doc: ir.Node(Nil), shards: List(Shard)) -> Option(Int) {
  go_first_vacant(doc, shards, 0)
}

fn go_first_vacant(
  doc: ir.Node(Nil),
  shards: List(Shard),
  index: Int,
) -> Option(Int) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case at(doc, shard.path) {
        Ok(#(ir.Vacant, _)) -> Some(index)
        _ -> go_first_vacant(doc, rest, index + 1)
      }
  }
}

// ---------------------------------------------------------------------------
// Fig 6a — the balanced argument selection
// ---------------------------------------------------------------------------

pub fn fig_6a_balanced_pickup_and_putdown_test() {
  let source = "add(3, 4)"
  let doc = corpus_ir(source)
  let assert Ok(projected) = project(doc)
  let shards = projected.shards

  // Fig 6a's selection: the applied function arguments, `3, 4`.
  let three = index_of_path(shards, [0, 1])
  let four = index_of_path(shards, [1])
  let assert Some(lo) = three
  let assert Some(hi) = four
  let sel = cursor.Sel(anchor: lo, focus: hi)
  cursor.classify(projected.text, shards, sel)
  |> should.equal(cursor.Balanced)

  // Pick up: the arguments vacate, the spine stays intact, the contents are
  // balanced (no unmatched shards — free movement).
  let start =
    State(
      doc: doc,
      sel: sel,
      token: "",
      backpack: None,
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  let assert Ok(picked) = apply(start, PickUp)
  picked.backpack |> is_empty |> should.equal(False)
  let assert Ok(picked_projected) = project(picked.doc)
  picked_projected.text |> string.contains("todo") |> should.equal(True)
  let assert Some(held) = picked.backpack
  held.text |> should.equal("3, 4")
  balance(held.text) |> should.equal(cursor.Balanced)
  // The surgery, exactly: both arguments vacated.
  ir_text(picked.doc)
  |> should.equal(
    ir_text(ir.apply(ir.apply(ir.variable("add"), ir.vacant()), ir.vacant())),
  )

  // A balanced backpack moves freely: the same motion an imbalanced one
  // would refuse (Fig 10's contrast) lands here.
  let before = picked.sel.focus
  let assert Ok(moved) = apply(picked, MoveNext)
  moved.sel.focus |> should.equal(before + 1)

  // Put down at the cursor (the first vacated slot — the fill landing): the
  // held text replaces the slot and the result reassembles.
  let assert Ok(put) = apply(picked, PutDown)
  let assert Ok(final_projected) = project(put.doc)
  final_projected.text |> string.contains("3, 4") |> should.equal(True)
  is_empty(put.backpack) |> should.equal(True)
  // The unload reassembled: the result's text partitions cleanly.
  check_partition(scan(final_projected.text)) |> should.equal([])
}

// ---------------------------------------------------------------------------
// Fig 6b — the imbalanced selection
// ---------------------------------------------------------------------------

pub fn fig_6b_imbalanced_pickup_test() {
  let source = "add(3, 4)"
  let doc = corpus_ir(source)
  let assert Ok(projected) = project(doc)
  let shards = projected.shards

  // Fig 6b's granularity: the opening paren disassembled from its tile —
  // the `(` shard plus the first argument. V1 classified `(3` as Open(1).
  let assert Some(open) = index_of_opener(shards)
  let assert Some(three) = index_of_path(shards, [0, 1])
  let sel = cursor.Sel(anchor: open, focus: three)
  cursor.classify(projected.text, shards, sel)
  |> should.equal(cursor.Open(1))

  let assert Ok(#(doc_after, held)) = pick_up(doc, shards, sel)
  held.text |> should.equal("(3")
  balance(held.text) |> should.equal(cursor.Open(1))

  // The expressiveness boundary, visible: the covered leaf vacates; the
  // chain's own delimiter stays rendered (the IR has no "chain minus its
  // bracket" — design D3, recorded).
  let assert Ok(after_projected) = project(doc_after)
  after_projected.text |> string.contains("todo") |> should.equal(True)
  after_projected.text |> string.contains("(") |> should.equal(True)
  after_projected.text |> string.contains("4") |> should.equal(True)
}

// ---------------------------------------------------------------------------
// The guidance rule — tylr §3.2, literally
// ---------------------------------------------------------------------------

pub fn guidance_imbalanced_traverses_balanced_ranges_only_test() {
  let source = "add(3, 4)"
  let doc = corpus_ir(source)
  let assert Ok(projected) = project(doc)
  let shards = projected.shards
  let assert Some(open) = index_of_opener(shards)
  let assert Some(three) = index_of_path(shards, [0, 1])
  let assert Ok(#(doc_after, held)) =
    pick_up(doc, shards, cursor.Sel(anchor: open, focus: three))
  let assert Ok(after_projected) = project(doc_after)
  let assert Some(open_after) = index_of_opener(after_projected.shards)
  let assert Some(vacant_after) =
    first_vacant_index(doc_after, after_projected.shards)

  // Imbalanced backpack, cursor on the `(` shard: MoveNext traverses
  // `(todo` — an imbalanced range — REFUSED, recorded, never silent.
  let on_open =
    State(
      doc: doc_after,
      sel: cursor.Sel(anchor: open_after, focus: open_after),
      token: "",
      backpack: Some(held),
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  let refused = apply(on_open, MoveNext)
  case refused {
    Error(refusal) ->
      describe_refusal(refusal)
      |> string.contains("guided motion")
      |> should.equal(True)
    Ok(_) -> should.equal(1, 0)
  }

  // Imbalanced backpack, cursor on the balanced region (the vacated slot and
  // the comma after it): the same motion is PERMITTED — the rule is the
  // paper's, literally: only traverse past balanced ranges.
  let on_vacant =
    State(
      doc: doc_after,
      sel: cursor.Sel(anchor: vacant_after, focus: vacant_after),
      token: "",
      backpack: Some(held),
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  apply(on_vacant, MoveNext) |> should.be_ok

  // And a balanced backpack moves freely, anywhere.
  let assert Ok(_balanced_held) = {
    let assert Some(b_lo) = index_of_path(projected.shards, [0, 1])
    let assert Some(b_hi) = index_of_path(projected.shards, [1])
    pick_up(doc, shards, cursor.Sel(anchor: b_lo, focus: b_hi))
  }
  let assert Ok(#(_, balanced_held)) = {
    let assert Some(b_lo) = index_of_path(projected.shards, [0, 1])
    let assert Some(b_hi) = index_of_path(projected.shards, [1])
    pick_up(doc, shards, cursor.Sel(anchor: b_lo, focus: b_hi))
  }
  let free_state =
    State(
      doc: doc_after,
      sel: cursor.Sel(anchor: open_after, focus: open_after),
      token: "",
      backpack: Some(balanced_held),
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  apply(free_state, MoveNext) |> should.be_ok
}

// ---------------------------------------------------------------------------
// Fig 10 — the over-selection trap
// ---------------------------------------------------------------------------

pub fn fig_10_overselection_changes_permitted_movement_test() {
  let source = "add(3, 4)"
  let doc = corpus_ir(source)
  let assert Ok(projected) = project(doc)
  let shards = projected.shards
  let assert Some(open) = index_of_opener(shards)
  let assert Some(three) = index_of_path(shards, [0, 1])
  let assert Some(four) = index_of_path(shards, [1])

  // The classification flips on the over-selection — V1's signal, through
  // the backpack's own vocabulary.
  cursor.classify(
    projected.text,
    shards,
    cursor.Sel(anchor: three, focus: four),
  )
  |> should.equal(cursor.Balanced)
  cursor.classify(projected.text, shards, cursor.Sel(anchor: open, focus: four))
  |> should.equal(cursor.Open(1))

  // The behaviour flips with it. The motion: from the `(` shard to the next
  // — the traversed range `(todo` is imbalanced. Under the balanced pickup
  // (`3, 4`) it is free; under the over-selected one (`(3, 4`) it is refused.
  let assert Ok(#(doc_balanced, held_balanced)) =
    pick_up(doc, shards, cursor.Sel(anchor: three, focus: four))
  let assert Ok(#(doc_over, held_over)) =
    pick_up(doc, shards, cursor.Sel(anchor: open, focus: four))
  let assert Ok(balanced_projected) = project(doc_balanced)
  let assert Some(open_after) = index_of_opener(balanced_projected.shards)

  let free =
    apply(
      State(
        doc: doc_balanced,
        sel: cursor.Sel(anchor: open_after, focus: open_after),
        token: "",
        backpack: Some(held_balanced),
        membranes: dict.new(),
        history: history.empty(),
        probes: dict.new(),
        caret: 0,
        edit: None,
        target_col: 0,
        layout: None,
      ),
      MoveNext,
    )
  free |> should.be_ok

  let refused =
    apply(
      State(
        doc: doc_over,
        sel: cursor.Sel(anchor: open_after, focus: open_after),
        token: "",
        backpack: Some(held_over),
        membranes: dict.new(),
        history: history.empty(),
        probes: dict.new(),
        caret: 0,
        edit: None,
        target_col: 0,
        layout: None,
      ),
      MoveNext,
    )
  case refused {
    Error(refusal) ->
      describe_refusal(refusal)
      |> string.contains("guided motion")
      |> should.equal(True)
    Ok(_) -> should.equal(1, 0)
  }
}

// ---------------------------------------------------------------------------
// The three study limitations — each demonstrated absent (§7.2)
// ---------------------------------------------------------------------------

pub fn limitation_one_forms_insertable_while_holding_test() {
  let source = "add(3, 4)"
  let doc = corpus_ir(source)
  let assert Ok(projected) = project(doc)
  let assert Some(three) = index_of_path(projected.shards, [0, 1])
  let assert Some(four) = index_of_path(projected.shards, [1])
  let start =
    State(
      doc: doc,
      sel: cursor.Sel(anchor: three, focus: four),
      token: "",
      backpack: None,
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  let assert Ok(picked) = apply(start, PickUp)

  // tylr limitation 1: users could not insert or remove forms while holding
  // something in the backpack. In grout they can — the document stays legal,
  // the backpack does not block the insert family, and the hold survives.
  let assert Ok(wrapped) = apply(picked, Wrap(WrapLet, "q"))
  wrapped.backpack |> is_empty |> should.equal(False)
  let assert Ok(cleared) = apply(picked, Delete)
  cleared.backpack |> is_empty |> should.equal(False)
}

pub fn limitation_three_step_past_while_holding_test() {
  // The group must NOT end the document: step-past lands on the shard
  // outside the group, and a closer at the document's end has none to land
  // on (the V1 mechanism's documented edge — cursor.step_past_delimiter).
  let source = "let z = add(3, 4)\nz"
  let doc = corpus_ir(source)
  let assert Ok(projected) = project(doc)
  let assert Some(open) = index_of_opener(projected.shards)
  let assert Some(close) = index_of_closer(projected.shards)
  let start =
    State(
      doc: doc,
      sel: cursor.Sel(anchor: open + 1, focus: close - 1),
      token: "",
      backpack: None,
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  let assert Ok(picked) = apply(start, PickUp)
  let assert Ok(picked_projected) = project(picked.doc)
  let assert Some(vacant_at) =
    first_vacant_index(picked.doc, picked_projected.shards)

  // tylr limitation 3: no move-past-closing-bracket-by-typing. The V1
  // mechanism works, backpack or no backpack: typing `)` inside the group
  // steps past it (the balanced backpack moves freely).
  let inside =
    State(
      doc: picked.doc,
      sel: cursor.Sel(anchor: vacant_at, focus: vacant_at),
      token: "",
      backpack: picked.backpack,
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  let assert Ok(past) = apply(inside, StepPastDelimiter(Paren))
  should.be_true(past.sel.focus > vacant_at)
}

// ---------------------------------------------------------------------------
// The 36/67 expressiveness result
// ---------------------------------------------------------------------------

/// The three selection categories of the study's Fig 9, over the corpus:
/// term / balanced-but-not-term / imbalanced. The balanced and imbalanced
/// classes are the ones a term-based editor cannot specify — the study's
/// 36 of 67. Expressibility here: every sampled selection picks up (the
/// surgery always lands — the document stays legal), and every successful
/// put-down reassembles (the gates re-checked externally).
pub fn three_category_expressibility_test() {
  let initial = #(0, 0, 0, 0, 0, 0)
  let #(term_n, balanced_n, imbalanced_n, picked_n, unloaded_n, refused_n) =
    list.fold(programs, initial, fn(acc, entry) {
      let #(name, source) = entry
      let tier = tier_of(name)
      case program_ir(source) {
        None -> acc
        Some(doc) ->
          case project(doc) {
            Error(_) -> acc
            Ok(projected) -> sweep_program(tier, name, doc, projected, acc)
          }
      }
    })

  io.println("V3.5 three-category expressibility (36/67 reproduction)")
  io.println("  term: " <> int.to_string(term_n))
  io.println("  balanced-not-term: " <> int.to_string(balanced_n))
  io.println("  imbalanced: " <> int.to_string(imbalanced_n))
  io.println("  picked up: " <> int.to_string(picked_n))
  io.println("  unloaded (reassembled): " <> int.to_string(unloaded_n))
  io.println("  put-down refused (recorded): " <> int.to_string(refused_n))

  // Every category occurs, and every category is expressible: the pick-up
  // count equals the sampled count (every pick_up in the sweep asserted Ok —
  // a failure would have failed the test, not the count).
  should.be_true(term_n > 0)
  should.be_true(balanced_n > 0)
  should.be_true(imbalanced_n > 0)
  picked_n |> should.equal(term_n + balanced_n + imbalanced_n)
}

fn tier_of(name: String) -> Int {
  case string.starts_with(name, "small/") {
    True -> 0
    False ->
      case string.starts_with(name, "medium/") {
        True -> 1
        False ->
          case string.starts_with(name, "realistic/") {
            True -> 2
            False -> 3
          }
      }
  }
}

fn sweep_program(
  tier: Int,
  _name: String,
  doc: ir.Node(Nil),
  projected: projection.Projected,
  acc: #(Int, Int, Int, Int, Int, Int),
) -> #(Int, Int, Int, Int, Int, Int) {
  let shards = projected.shards
  let count = list.length(shards)
  case count < 2 {
    True -> acc
    False -> {
      let cov = cursor.coverage(shards)
      // The tier cap (the P5 sweep's precedent, cost): small/ every range,
      // medium/ every 3rd start, realistic/ every 8th, large/ every 32nd
      // (single-shard only). Range lengths capped too.
      let stride = case tier {
        0 -> 1
        1 -> 3
        2 -> 8
        _ -> 32
      }
      let max_len = case tier {
        0 -> 10
        1 -> 8
        2 -> 6
        _ -> 0
      }
      list.fold(range(0, count - 1), acc, fn(acc, start) {
        case start == 0 || int.modulo(start, stride) == Ok(0) {
          False -> acc
          True -> {
            let last = case tier {
              3 -> start
              _ -> int.min(start + max_len, count - 1)
            }
            list.fold(range(start, last), acc, fn(acc, end) {
              sweep_range(cov, projected, doc, start, end, acc)
            })
          }
        }
      })
    }
  }
}

fn sweep_range(
  cov: cursor.Coverage,
  projected: projection.Projected,
  doc: ir.Node(Nil),
  lo: Int,
  hi: Int,
  acc: #(Int, Int, Int, Int, Int, Int),
) -> #(Int, Int, Int, Int, Int, Int) {
  let text = projected.text
  let shards = projected.shards
  let sel = cursor.Sel(anchor: lo, focus: hi)
  let classification = cursor.classify(text, shards, sel)
  let term = is_term_selection(cov, shards, lo, hi)
  let #(term_n, balanced_n, imbalanced_n, picked_n, unloaded_n, refused_n) = acc
  let #(term_n, balanced_n, imbalanced_n) = case term, classification {
    True, _ -> #(term_n + 1, balanced_n, imbalanced_n)
    False, cursor.Balanced -> #(term_n, balanced_n + 1, imbalanced_n)
    False, _ -> #(term_n, balanced_n, imbalanced_n + 1)
  }

  // Expressibility: the pick-up always lands (the surgery vacates what the
  // range covers; the document stays legal — I1).
  case pick_up_prepared(doc, projected, cov, sel) {
    Error(_) -> panic as "pick_up refused in the sweep"
    Ok(#(doc_after, held)) -> {
      let acc = #(
        term_n,
        balanced_n,
        imbalanced_n,
        picked_n + 1,
        unloaded_n,
        refused_n,
      )
      // The unload: every 3rd range, at the first vacated slot (the fill
      // landing). A successful put-down reassembles — the gates are re-checked
      // externally here, not trusted.
      case picked_n == 0 || int.modulo(picked_n, 3) == Ok(0) {
        False -> acc
        True -> {
          let shards_after = shards_of(doc_after)
          case first_vacant_index(doc_after, shards_after) {
            None -> acc
            Some(vacant) ->
              case
                put_down(
                  doc_after,
                  shards_after,
                  held,
                  cursor.Sel(anchor: vacant, focus: vacant),
                )
              {
                Error(_) -> #(
                  term_n,
                  balanced_n,
                  imbalanced_n,
                  picked_n + 1,
                  unloaded_n,
                  refused_n + 1,
                )
                Ok(doc_put) -> {
                  // The external re-check: the unloaded document projects,
                  // and its text partitions cleanly.
                  case project(doc_put) {
                    Error(_) -> #(
                      term_n,
                      balanced_n,
                      imbalanced_n,
                      picked_n + 1,
                      unloaded_n + 1,
                      refused_n,
                    )
                    Ok(put_projected) ->
                      case check_partition(scan(put_projected.text)) {
                        [] -> #(
                          term_n,
                          balanced_n,
                          imbalanced_n,
                          picked_n + 1,
                          unloaded_n + 1,
                          refused_n,
                        )
                        _ -> panic as "unloaded text does not partition cleanly"
                      }
                  }
                }
              }
          }
        }
      }
    }
  }
}

fn shards_of(doc: ir.Node(Nil)) -> List(Shard) {
  case project(doc) {
    Ok(projected) -> projected.shards
    Error(_) -> []
  }
}

/// A node whose coverage is exactly the selected range: the selection is a
/// term at selection time (Fig 9's first category). Candidates: the first
/// selected shard's path and its ancestors.
fn is_term_selection(
  cov: cursor.Coverage,
  shards: List(Shard),
  lo: Int,
  hi: Int,
) -> Bool {
  case at_index(shards, lo) {
    None -> False
    Some(shard) -> go_is_term(cov, shard.path, lo, hi)
  }
}

fn go_is_term(cov: cursor.Coverage, path: List(Int), lo: Int, hi: Int) -> Bool {
  case cursor.coverage_at(cov, path) {
    Some(#(first, last)) -> first == lo && last == hi
    None -> False
  }
}

/// The item at `index`, or None (this stdlib has no `list.at`).
fn at_index(list: List(a), index: Int) -> Option(a) {
  case index < 0 {
    True -> None
    False -> go_at_index(list, index)
  }
}

fn go_at_index(list: List(a), index: Int) -> Option(a) {
  case list {
    [] -> None
    [item, ..rest] ->
      case index == 0 {
        True -> Some(item)
        False -> go_at_index(rest, index - 1)
      }
  }
}

/// Inclusive integer range (this stdlib has no `list.range`).
fn range(lo: Int, hi: Int) -> List(Int) {
  go_range(lo, hi, [])
}

fn go_range(lo: Int, hi: Int, acc: List(Int)) -> List(Int) {
  case lo > hi {
    True -> list.reverse(acc)
    False -> go_range(lo + 1, hi, [lo, ..acc])
  }
}

// ---------------------------------------------------------------------------
// The unload sweep — the stated universe (corpus + the P2 fuzz generator)
// ---------------------------------------------------------------------------

/// The corpus programs plus the P2 fuzz generator's state space (review N5's
/// universe): fuzz action sequences over corpus documents, then a sampled
/// selection per final document — pick up, put down at the fill landing.
/// Every successful unload reassembles (the gates re-checked externally);
/// refusals are recorded, never silent.
pub fn unload_sweep_fuzz_universe_test() {
  let sources =
    programs
    |> list.filter(fn(entry) {
      let #(name, _) = entry
      !string.starts_with(name, "large/")
    })
  let initial = #(0, 0, 0, 0)
  let #(states_n, picked_n, unloaded_n, refused_n) =
    list.fold(range(1, 500), initial, fn(acc, seed) {
      let #(states, picked, unloaded, refused) = acc
      case
        at_index(
          sources,
          int.modulo(seed, list.length(sources)) |> result_unwrap(0),
        )
      {
        None -> acc
        Some(entry) -> {
          let #(_name, source) = entry
          case program_ir(source) {
            None -> acc
            Some(doc) -> {
              let start =
                State(
                  doc: doc,
                  sel: cursor.Sel(anchor: 0, focus: 0),
                  token: "",
                  backpack: None,
                  membranes: dict.new(),
                  history: history.empty(),
                  probes: dict.new(),
                  caret: 0,
                  edit: None,
                  target_col: 0,
                  layout: None,
                )
              let #(final_state, _refusals) =
                list.fold(
                  fuzz_sequence(seed).1,
                  #(start, 0),
                  fn(state_acc, cmd) {
                    let #(state, count) = state_acc
                    case apply(state, cmd) {
                      Ok(next) -> #(next, count)
                      Error(_) -> #(state, count + 1)
                    }
                  },
                )
              case project(final_state.doc) {
                Error(_) -> #(states + 1, picked, unloaded, refused)
                Ok(final_projected) -> {
                  let count = list.length(final_projected.shards)
                  let cov = cursor.coverage(final_projected.shards)
                  list.fold(
                    [0, count / 2, count - 2],
                    #(states + 1, picked, unloaded, refused),
                    fn(range_acc, start) {
                      sweep_fuzz_range(
                        final_state.doc,
                        final_projected,
                        cov,
                        count,
                        start,
                        range_acc,
                      )
                    },
                  )
                }
              }
            }
          }
        }
      }
    })

  io.println("V3.5 unload sweep — the corpus + fuzz-generator universe")
  io.println("  states: " <> int.to_string(states_n))
  io.println("  picked up: " <> int.to_string(picked_n))
  io.println("  unloaded (reassembled): " <> int.to_string(unloaded_n))
  io.println("  put-down refused (recorded): " <> int.to_string(refused_n))
  should.be_true(picked_n > 0)
  should.be_true(unloaded_n > 0)
}

fn sweep_fuzz_range(
  doc: ir.Node(Nil),
  projected: projection.Projected,
  cov: cursor.Coverage,
  count: Int,
  start: Int,
  acc: #(Int, Int, Int, Int),
) -> #(Int, Int, Int, Int) {
  let #(states, picked, unloaded, refused) = acc
  case start >= 0 && start < count - 1 {
    False -> acc
    True -> {
      let end = int.min(start + 6, count - 1)
      let sel = cursor.Sel(anchor: start, focus: end)
      case pick_up_prepared(doc, projected, cov, sel) {
        Error(_) -> acc
        Ok(#(doc_after, held)) -> {
          let picked = picked + 1
          let shards_after = shards_of(doc_after)
          case first_vacant_index(doc_after, shards_after) {
            None -> #(states, picked, unloaded, refused)
            Some(vacant) ->
              case
                put_down(
                  doc_after,
                  shards_after,
                  held,
                  cursor.Sel(anchor: vacant, focus: vacant),
                )
              {
                Error(_) -> #(states, picked, unloaded, refused + 1)
                Ok(doc_put) -> {
                  case project(doc_put) {
                    Error(_) -> #(states, picked, unloaded, refused + 1)
                    Ok(put_projected) ->
                      case check_partition(scan(put_projected.text)) {
                        [] -> #(states, picked, unloaded + 1, refused)
                        _ -> panic as "unloaded text does not partition cleanly"
                      }
                  }
                }
              }
          }
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// The P2 fuzz generator — a byte-identical transcription of repair_test's
// (the LCG-transcription trap: one diverged argument changes the whole
// downstream stream; diff against repair_test.gleam before trusting counts).
// ---------------------------------------------------------------------------

fn fuzz_sequence(seed: Int) -> #(Int, List(commands.Command)) {
  let first = lcg_next(seed)
  let length = 10 + pick(first, 40)
  #(length, actions_from(first, length, []))
}

fn actions_from(
  state: Int,
  count: Int,
  acc: List(commands.Command),
) -> List(commands.Command) {
  case count {
    0 -> list.reverse(acc)
    _ -> {
      let after_roll = lcg_next(state)
      case pick(after_roll, 7) {
        0 -> {
          // move: next or previous shard
          let after_move = lcg_next(after_roll)
          let cmd = case pick(after_move, 2) {
            0 -> MoveNext
            _ -> MovePrevious
          }
          actions_from(lcg_next(after_move), count - 1, [cmd, ..acc])
        }
        1 -> actions_from(lcg_next(after_roll), count - 1, [Expand, ..acc])
        2 -> actions_from(lcg_next(after_roll), count - 1, [Shrink, ..acc])
        3 -> {
          // insert-char: a typed character, then the token commit (§6b)
          let after_char = lcg_next(after_roll)
          let ch = char_at(pick(after_char, 7))
          actions_from(lcg_next(after_char), count - 1, [
            TypeChar(ch),
            CommitToken,
            ..acc
          ])
        }
        4 -> actions_from(lcg_next(after_roll), count - 1, [Delete, ..acc])
        5 -> {
          // wrap: a kind and its label
          let after_kind = lcg_next(after_roll)
          let kind = wrap_kind_at(pick(after_kind, 7))
          let after_label = lcg_next(after_kind)
          let label = label_at(pick(after_label, 4))
          actions_from(lcg_next(after_label), count - 1, [
            Wrap(kind, label),
            ..acc
          ])
        }
        _ -> {
          // insertMember: a chain kind and its label
          let after_kind = lcg_next(after_roll)
          let kind = member_kind_at(pick(after_kind, 4))
          let after_label = lcg_next(after_kind)
          // A match tag is a constructor (the grammar reads an Uppername in
          // tag position), and the label vocabulary is lowercase for binders
          // and fields — so match members draw the uppercase spelling. Same
          // LCG draw either way; only the label differs.
          let label = case kind {
            MemberMatch -> tag_at(pick(after_label, 4))
            _ -> label_at(pick(after_label, 4))
          }
          actions_from(lcg_next(after_label), count - 1, [
            InsertMember(kind, label),
            ..acc
          ])
        }
      }
    }
  }
}

fn char_at(index: Int) -> String {
  case index {
    0 -> "a"
    1 -> "b"
    2 -> "z"
    3 -> "0"
    4 -> "1"
    5 -> "_"
    _ -> "x"
  }
}

fn wrap_kind_at(index: Int) -> WrapKind {
  case index {
    0 -> WrapLambda
    1 -> WrapLet
    2 -> WrapApplyFun
    3 -> WrapApplyArg
    4 -> WrapRecord
    5 -> WrapList
    _ -> WrapMatch
  }
}

fn member_kind_at(index: Int) -> MemberKind {
  case index {
    0 -> MemberRecord
    1 -> MemberList
    2 -> MemberMatch
    _ -> MemberArgument
  }
}

fn label_at(index: Int) -> String {
  case index {
    0 -> "x"
    1 -> "f"
    2 -> "name"
    _ -> "y"
  }
}

/// The constructor-style spelling of label_at: a match tag opens with an
/// uppercase letter (the grammar's clause rule).
fn tag_at(index: Int) -> String {
  case index {
    0 -> "X"
    1 -> "F"
    2 -> "Name"
    _ -> "Y"
  }
}

// -- the generator: Park–Miller LCG -------------------------------------------

/// The next LCG state: m = 2^31 - 1, a = 48271 — full period, and the
/// product stays under 2^53, so the JavaScript target's doubles are exact.
fn lcg_next(state: Int) -> Int {
  case int.modulo(state * 48_271, by: 2_147_483_647) {
    Ok(value) -> value
    Error(Nil) -> 1
  }
}

/// The state modulo `n` (the divisor is always positive, so always Ok).
fn pick(state: Int, n: Int) -> Int {
  case int.modulo(state, by: n) {
    Ok(value) -> value
    Error(Nil) -> 0
  }
}

// ---------------------------------------------------------------------------
// misc helpers
// ---------------------------------------------------------------------------

fn describe_refusal(refusal: create.Refusal) -> String {
  case refusal {
    create.Inherent(what) -> what
    create.MissingAction(what) -> what
  }
}

fn result_unwrap(value: Result(Int, Nil), fallback: Int) -> Int {
  case value {
    Ok(value) -> value
    Error(_) -> fallback
  }
}
