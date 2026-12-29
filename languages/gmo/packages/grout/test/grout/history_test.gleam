//// V6 history — P7 at full depth: undo restores (document, selection,
//// membrane state) exactly, and the backpack with them (whole-state
//// snapshots, history.gleam's module doc). The contract's clauses, one
//// test each:
////
////   - document + selection + membrane state restored (the P7 trio);
////   - G3 delete-then-undo (term + selection);
////   - redo;
////   - empty-stack refusal (the surface refuses, never guesses);
////   - motions and token rules do not record; CommitToken does;
////   - PickUp undo restores the backpack;
////   - a new edit abandons the undone future;
////   - a refused command records nothing;
////   - the snapshot's own history is always empty (the strip invariant);
////   - keystroke scripts express undo/redo (the keys are Commands).
////
//// Document equality is `document.encode` string equality — the universal
//// comparison (the storage cycle's own property, LR6). Membrane state is
//// read through `membrane.get` — never dict equality.

import eyg/ir/document
import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import grout/commands.{
  type State, Backspace, CommitToken, Delete, Expand, FillWith, InsertInteger,
  KeyInteger, KeyRedo, KeyUndo, PickUp, Redo, Shrink, State, TypeChar, Undo,
  apply, initial, interpret, run_script,
}
import grout/create.{type Refusal, Inherent, MissingAction}
import grout/cursor.{Sel}
import grout/history.{History}
import grout/membrane
import grout/projection.{project}
import grout/shards.{type Shard}
import holes/document as holes

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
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

/// The state with the cursor on the shard at `path` — the posture a
/// keystroke-driven cursor reaches by walking there.
fn state_at(doc: ir.Node(Nil), path: List(Int)) -> Result(State, Refusal) {
  let assert Ok(projected) = project(doc)
  case index_of_path(projected.shards, path) {
    Some(index) ->
      Ok(State(
        doc: doc,
        sel: Sel(anchor: index, focus: index),
        token: "",
        backpack: None,
        membranes: dict.new(),
        history: History(undo: [], redo: []),
        probes: dict.new(),
        caret: 0,
        edit: None,
        target_col: 0,
        layout: None,
      ))
    None -> Error(Inherent(what: "no shard at the path"))
  }
}

fn should_be_some(maybe: Option(membrane.Membrane)) {
  case maybe {
    Some(_) -> should.be_true(True)
    None -> should.equal(1, 0)
  }
}

fn should_be_none(maybe: Option(membrane.Membrane)) {
  case maybe {
    None -> should.be_true(True)
    Some(_) -> should.equal(1, 0)
  }
}

fn history_length(state: State) -> Int {
  let History(undo: undo_stack, redo: redo_stack) = state.history
  list.length(undo_stack) + list.length(redo_stack)
}

fn assert_refusal(refusal: Refusal, fragment: String) {
  let what = case refusal {
    Inherent(what) -> what
    MissingAction(what) -> what
  }
  case string.contains(what, fragment) {
    True -> should.be_true(True)
    False -> should.equal(what, fragment <> " (missing)")
  }
}

// ---------------------------------------------------------------------------
// The P7 trio: document, selection, membrane state
// ---------------------------------------------------------------------------

pub fn undo_restores_document_and_selection_exactly_test() {
  // One edit from the seed: the integer replaces the root hole.
  let seed = initial()
  let assert Ok(edited) = apply(seed, InsertInteger(42))
  holes.count_holes(edited.doc) |> should.equal(0)

  // Undo: the document is the seed's again — encode equality, the storage
  // cycle's own comparison — and the selection is the pre-edit selection.
  let assert Ok(restored) = apply(edited, Undo)
  document.encode(restored.doc) |> should.equal(document.encode(seed.doc))
  restored.sel |> should.equal(seed.sel)
}

pub fn undo_restores_membrane_state_test() {
  // The membrane clause of P7: a wrong-typed fill attaches a record at the
  // hole; the undo takes it back out — the membrane map is exactly what it
  // was, the document and selection ride with it.
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(before) = state_at(doc, [0, 1])
  membrane.get(before.membranes, [0, 1]) |> should_be_none

  let assert Ok(filled) = apply(before, FillWith(corpus_ir("\"hello\"")))
  membrane.get(filled.membranes, [0, 1]) |> should_be_some

  let assert Ok(restored) = apply(filled, Undo)
  membrane.get(restored.membranes, [0, 1]) |> should_be_none
  document.encode(restored.doc) |> should.equal(document.encode(doc))
  restored.sel |> should.equal(before.sel)
}

pub fn delete_then_undo_restores_term_and_selection_test() {
  // G3's clause: delete a term, undo — the term AND the selection are back.
  let doc = corpus_ir("add(3, 4)")
  let assert Ok(before) = state_at(doc, [0, 1])
  let assert Ok(deleted) = apply(before, Delete)
  // The term is vacated — the document moved (one hole now).
  holes.count_holes(deleted.doc) |> should.equal(1)

  let assert Ok(restored) = apply(deleted, Undo)
  document.encode(restored.doc) |> should.equal(document.encode(doc))
  restored.sel |> should.equal(before.sel)
}

pub fn redo_restores_the_edited_state_test() {
  let seed = initial()
  let assert Ok(edited) = apply(seed, InsertInteger(42))
  let assert Ok(back) = apply(edited, Undo)
  document.encode(back.doc) |> should.equal(document.encode(seed.doc))

  // Redo: the edited state is back, exactly — and the redo stack is empty
  // again (a second redo refuses).
  let assert Ok(redone) = apply(back, Redo)
  document.encode(redone.doc) |> should.equal(document.encode(edited.doc))
  redone.sel |> should.equal(edited.sel)
  let assert Error(refusal) = apply(redone, Redo)
  assert_refusal(refusal, "nothing to redo")
}

// ---------------------------------------------------------------------------
// The refusals: empty stacks, and a refusal that records nothing
// ---------------------------------------------------------------------------

pub fn undo_on_empty_history_refuses_test() {
  let seed = initial()
  let assert Error(refusal) = apply(seed, Undo)
  assert_refusal(refusal, "nothing to undo")
  let assert Error(redo_refusal) = apply(seed, Redo)
  assert_refusal(redo_refusal, "nothing to redo")

  // The stack empties again after the one undo — a second undo refuses.
  let assert Ok(edited) = apply(seed, InsertInteger(42))
  let assert Ok(back) = apply(edited, Undo)
  let assert Error(second) = apply(back, Undo)
  assert_refusal(second, "nothing to undo")
}

pub fn refusal_records_nothing_test() {
  // A refused command leaves the state untouched — and so the history: the
  // record happens on Ok only (apply's contract).
  let seed = initial()
  let assert Ok(edited) = apply(seed, InsertInteger(42))
  // Fill at a non-hole refuses (the fill lands at a hole).
  let assert Error(refusal) = apply(edited, FillWith(corpus_ir("42")))
  assert_refusal(refusal, "fill lands at a hole")

  // The history is still the one entry the insert recorded.
  history_length(edited) |> should.equal(1)
  let assert Ok(restored) = apply(edited, Undo)
  document.encode(restored.doc) |> should.equal(document.encode(seed.doc))
}

// ---------------------------------------------------------------------------
// The buffer rule: one edit = one entry; navigation is not an edit
// ---------------------------------------------------------------------------

pub fn motions_do_not_record_test() {
  let seed = initial()
  let assert Ok(edited) = apply(seed, InsertInteger(42))
  history_length(edited) |> should.equal(1)

  // Motions: the selection moves, the document does not, the history does
  // not grow.
  let assert Ok(moved) = apply(edited, Expand)
  let assert Ok(moved) = apply(moved, Shrink)
  history_length(moved) |> should.equal(1)

  // And the one entry undoes the edit — the motions ride along in the
  // snapshot (the selection is whole-state, P7).
  let assert Ok(restored) = apply(moved, Undo)
  document.encode(restored.doc) |> should.equal(document.encode(seed.doc))
}

pub fn typechar_does_not_record_committoken_does_test() {
  // The token rules: typing opens a token (not an edit); committing lands
  // the leaf (an edit).
  let seed = initial()
  let assert Ok(typing) = apply(seed, TypeChar("4"))
  typing.token |> should.equal("4")
  history_length(typing) |> should.equal(0)

  let assert Ok(committed) = apply(typing, CommitToken)
  history_length(committed) |> should.equal(1)
  holes.count_holes(committed.doc) |> should.equal(0)

  // The committed token undoes back to the seed.
  let assert Ok(restored) = apply(committed, Undo)
  document.encode(restored.doc) |> should.equal(document.encode(seed.doc))
}

pub fn pickup_undo_restores_backpack_test() {
  // Fig 6a's posture: the balanced argument selection of `add(3, 4)`.
  let doc = corpus_ir("add(3, 4)")
  let assert Ok(projected) = project(doc)
  let assert Some(lo) = index_of_path(projected.shards, [0, 1])
  let assert Some(hi) = index_of_path(projected.shards, [1])
  let before =
    State(
      doc: doc,
      sel: Sel(anchor: lo, focus: hi),
      token: "",
      backpack: None,
      membranes: dict.new(),
      history: History(undo: [], redo: []),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  let assert Ok(picked) = apply(before, PickUp)
  let assert Some(held) = picked.backpack
  held.text |> should.equal("3, 4")

  // Undo: the backpack empties, the document reassembles, the selection is
  // the pre-pick selection — the whole state, not half (the V4 lesson).
  let assert Ok(restored) = apply(picked, Undo)
  restored.backpack |> should.equal(None)
  document.encode(restored.doc) |> should.equal(document.encode(doc))
  restored.sel |> should.equal(before.sel)
}

pub fn new_edit_abandons_the_undone_future_test() {
  // The buffer's rule (lattice L0.4): a new edit abandons the undone future.
  let seed = initial()
  let assert Ok(first) = apply(seed, InsertInteger(42))
  // The second edit is a delete (the insert family needs a hole — after the
  // insert the cursor sits on the leaf, and `not a hole` is the language's
  // own refusal).
  let assert Ok(second) = apply(first, Delete)
  let assert Ok(back) = apply(second, Undo)
  document.encode(back.doc) |> should.equal(document.encode(first.doc))

  // A new edit from the undone state: the redo stack clears.
  let assert Ok(third) = apply(back, Delete)
  let assert Error(redo_refusal) = apply(third, Redo)
  assert_refusal(redo_refusal, "nothing to redo")

  // The undo stack still walks back: third -> first's state -> seed.
  let assert Ok(again) = apply(third, Undo)
  document.encode(again.doc) |> should.equal(document.encode(first.doc))
  let assert Ok(home) = apply(again, Undo)
  document.encode(home.doc) |> should.equal(document.encode(seed.doc))
}

pub fn snapshot_history_is_always_empty_test() {
  // The strip invariant (history.gleam's module doc): every snapshot on the
  // stack carries an EMPTY history — the stacks never nest.
  let seed = initial()
  let assert Ok(edited) = apply(seed, InsertInteger(42))
  let assert Ok(more) = apply(edited, Delete)
  let History(undo: undo_stack, redo: redo_stack) = more.history
  list.length(undo_stack) |> should.equal(2)
  list.length(redo_stack) |> should.equal(0)
  case undo_stack {
    [first, second] -> {
      let assert History(undo: [], redo: []) = first.history
      let assert History(undo: [], redo: []) = second.history
      should.be_true(True)
    }
    _ -> should.equal(1, 0)
  }
}

// ---------------------------------------------------------------------------
// The keys: undo/redo are Commands, so keystroke scripts express them
// ---------------------------------------------------------------------------

pub fn keystroke_script_expresses_undo_redo_test() {
  // The script a user types: insert, undo, redo. All land — the final state
  // is the edited one, with the stacks where the buffer rule puts them.
  let assert Ok(final) = run_script([KeyInteger(42), KeyUndo, KeyRedo])
  document.encode(final.doc) |> should.equal(document.encode(corpus_ir("42")))
  let History(undo: undo_stack, redo: redo_stack) = final.history
  list.length(undo_stack) |> should.equal(1)
  list.length(redo_stack) |> should.equal(0)

  // The binding table carries them too (the keys are Commands): an undo with
  // nothing to undo refuses — the script stops at the first refusal (a
  // script must all land).
  let assert Error(refusal) = run_script([KeyUndo])
  assert_refusal(refusal, "nothing to undo")
  interpret(KeyUndo) |> should.equal(Undo)
  interpret(KeyRedo) |> should.equal(Redo)

  // And a fill-then-undo over the membrane posture: the key-free command
  // surface and the keys move the same state.
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(start) = state_at(doc, [0, 1])
  let assert Ok(filled) = apply(start, FillWith(corpus_ir("\"hello\"")))
  membrane.get(filled.membranes, [0, 1]) |> should_be_some
  let assert Ok(undone) = apply(filled, Undo)
  membrane.get(undone.membranes, [0, 1]) |> should_be_none
}

// ---------------------------------------------------------------------------
// Undo mid-token: typing does not record history, so Ctrl+Z before Enter
// steps the token back instead of popping an unrelated snapshot.
// ---------------------------------------------------------------------------

pub fn undo_mid_rename_steps_token_back_test() {
  // Cursor on the variable `updated`; typing opens a rename whose token
  // starts as the full name. Each undo removes one grapheme before the
  // caret; at caret 0 the rename is abandoned, and only then does undo
  // reach the (empty) history.
  let doc = corpus_ir("updated")
  let assert Ok(start) = state_at(doc, [])
  let assert Ok(typing) = apply(start, TypeChar("x"))
  typing.token |> should.equal("xupdated")
  let assert Ok(undone) = apply(typing, Undo)
  undone.token |> should.equal("updated")
  undone.edit |> should.equal(Some([]))
  let assert Ok(abandoned) = apply(undone, Undo)
  abandoned.token |> should.equal("")
  abandoned.edit |> should.equal(None)
  let assert Error(refusal) = apply(abandoned, Undo)
  assert_refusal(refusal, "nothing to undo")
  // The document was never touched by the typing or the undos.
  document.encode(abandoned.doc) |> should.equal(document.encode(doc))
}

pub fn undo_mid_hole_token_steps_token_back_test() {
  let seed = initial()
  let assert Ok(typing) = apply(seed, TypeChar("4"))
  let assert Ok(typing) = apply(typing, TypeChar("2"))
  typing.token |> should.equal("42")
  let assert Ok(undone) = apply(typing, Undo)
  undone.token |> should.equal("4")
  let assert Ok(empty) = apply(undone, Undo)
  empty.token |> should.equal("")
  let assert Error(refusal) = apply(empty, Undo)
  assert_refusal(refusal, "nothing to undo")
}

pub fn quote_wraps_whole_selected_word_test() {
  // Hazel's `wrap_quote` (Insert.re): shift+right across a word
  // (caret to the shard end) then `"` wraps the word in quotes,
  // instead of inserting a quote into the name edit. The wrap is a
  // document edit, so undo restores the bare word.
  let doc = corpus_ir("Hazel")
  let assert Ok(start) = state_at(doc, [])
  let assert Ok(wrapped) = apply(State(..start, caret: 5), TypeChar("\""))
  document.encode(wrapped.doc)
  |> should.equal(document.encode(corpus_ir("\"Hazel\"")))
  let assert Ok(undone) = apply(wrapped, Undo)
  document.encode(undone.doc) |> should.equal(document.encode(doc))

  // A partial caret selection falls through to the name edit: a leaf
  // cannot split into a string plus a remainder.
  let var_doc = corpus_ir("hazel")
  let assert Ok(var_start) = state_at(var_doc, [])
  let assert Ok(partial) = apply(State(..var_start, caret: 2), TypeChar("\""))
  partial.token |> should.equal("ha\"zel")
  partial.edit |> should.equal(Some([]))
  document.encode(partial.doc) |> should.equal(document.encode(var_doc))
}

pub fn delete_at_string_quote_unwraps_to_variable_test() {
  // Hazel's unwrap_quote: deleting a quote of "Hazel" removes both
  // quotes and keeps the contents as a variable — it does not clear
  // the whole string to a hole.
  let doc = corpus_ir("\"Hazel\"")
  let assert Ok(start) = state_at(doc, [])
  let assert Ok(unwrapped) = apply(start, Delete)
  document.encode(unwrapped.doc)
  |> should.equal(document.encode(corpus_ir("Hazel")))

  let assert Ok(at_end) = apply(State(..start, caret: 7), Backspace)
  document.encode(at_end.doc)
  |> should.equal(document.encode(corpus_ir("Hazel")))
}
