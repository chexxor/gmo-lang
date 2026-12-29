//// Round 4, Milestone 1 — in-place variable-name editing (intra-shard
//// caret). The Hazel-observed behaviour: move the cursor into the middle
//// of a variable name and type; the character lands there, the name edits
//// live, Enter commits, Escape abandons. The contract's clauses, one test
//// each:
////
////   - rename at the end (caret at the shard end);
////   - rename in the middle via `SetCaret(2)` (count -> coxunt);
////   - `Backspace` removes the grapheme before the caret;
////   - an invalid name (`9count`) is refused with the state unchanged;
////   - typing on an integer leaf seeds an edit from its surface text;
////   - `EditNode` seeds a leaf edit and Enter lands it;
////   - `AbandonToken` leaves the leaf untouched;
////   - arrow keys while editing move the caret, not the shard;
////   - `Backspace` with no token in progress behaves as `Delete`.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/dict

import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import grout/commands.{
  type State, AbandonToken, Backspace, CommitToken, EditNode, MoveNext,
  MovePrevious, SetCaret, State, TypeChar, apply,
}
import grout/create.{type Refusal, Inherent}
import grout/cursor.{Sel}
import grout/history.{History}
import grout/projection.{project}
import grout/shards.{type Shard}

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

/// The state with the cursor on the shard at `path`, caret at the end of
/// the shard's text (the shard-motion landing).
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

fn projected_text(state: State) -> String {
  let assert Ok(projected) = project(state.doc)
  projected.text
}

fn assert_refusal(result: Result(State, Refusal), fragment: String) {
  case result {
    Error(Inherent(what)) -> should.be_true(string.contains(what, fragment))
    _ -> should.equal(1, 0)
  }
}

pub fn rename_at_end_test() {
  let assert Ok(state) = state_at(corpus_ir("count"), [])
  let assert Ok(state) = apply(state, SetCaret(5))
  let assert Ok(state) = apply(state, TypeChar("x"))
  state.token |> should.equal("countx")
  state.caret |> should.equal(6)
  state.edit |> should.equal(Some([]))
  let assert Ok(committed) = apply(state, CommitToken)
  projected_text(committed) |> should.equal("countx")
  committed.token |> should.equal("")
  committed.edit |> should.equal(None)
}

pub fn rename_in_the_middle_test() {
  let assert Ok(state) = state_at(corpus_ir("count"), [])
  let assert Ok(state) = apply(state, SetCaret(2))
  let assert Ok(state) = apply(state, TypeChar("x"))
  state.token |> should.equal("coxunt")
  state.caret |> should.equal(3)
  let assert Ok(committed) = apply(state, CommitToken)
  projected_text(committed) |> should.equal("coxunt")
}

pub fn backspace_removes_grapheme_before_caret_test() {
  let assert Ok(state) = state_at(corpus_ir("count"), [])
  let assert Ok(state) = apply(state, SetCaret(2))
  let assert Ok(state) = apply(state, TypeChar("x"))
  let assert Ok(state) = apply(state, Backspace)
  state.token |> should.equal("count")
  state.caret |> should.equal(2)
  state.edit |> should.equal(Some([]))
}

pub fn invalid_name_refused_with_state_unchanged_test() {
  let assert Ok(state) = state_at(corpus_ir("count"), [])
  let assert Ok(state) = apply(state, SetCaret(0))
  let assert Ok(state) = apply(state, TypeChar("9"))
  state.token |> should.equal("9count")
  assert_refusal(apply(state, CommitToken), "token shape")
  // The refused commit leaves the state untouched (the apply contract).
  projected_text(state) |> should.equal("count")
  state.token |> should.equal("9count")
}

pub fn typing_on_integer_seeds_an_edit_test() {
  // Any leaf seeds an in-place edit from its surface text; the
  // commit lexes the edited token ("42x" has no shape, so Enter
  // refuses and the leaf stays `42`).
  let assert Ok(state) = state_at(corpus_ir("42"), [])
  let assert Ok(state) = apply(state, SetCaret(2))
  let assert Ok(state) = apply(state, TypeChar("x"))
  state.token |> should.equal("42x")
  state.edit |> should.equal(Some([]))
  assert_refusal(apply(state, CommitToken), "token shape")
  projected_text(state) |> should.equal("42")
}

pub fn edit_node_seeds_and_commits_test() {
  // EditNode seeds the token from the leaf's surface text; Enter
  // lands it through token_replace, which may change the kind.
  let assert Ok(state) = state_at(corpus_ir("42"), [])
  let assert Ok(state) = apply(state, EditNode)
  state.token |> should.equal("42")
  state.caret |> should.equal(2)
  state.edit |> should.equal(Some([]))
  let assert Ok(state) = apply(state, TypeChar("3"))
  let assert Ok(state) = apply(state, CommitToken)
  projected_text(state) |> should.equal("423")
  state.edit |> should.equal(None)
  // Refused on a hole: there is no leaf to edit.
  let assert Ok(hole) = state_at(corpus_ir("todo"), [])
  assert_refusal(apply(hole, EditNode), "no leaf")
}

pub fn abandon_leaves_leaf_untouched_test() {
  let assert Ok(state) = state_at(corpus_ir("count"), [])
  let assert Ok(state) = apply(state, SetCaret(2))
  let assert Ok(state) = apply(state, TypeChar("x"))
  let assert Ok(state) = apply(state, AbandonToken)
  projected_text(state) |> should.equal("count")
  state.token |> should.equal("")
  state.edit |> should.equal(None)
}

pub fn arrow_keys_while_editing_move_caret_not_shard_test() {
  let assert Ok(state) = state_at(corpus_ir("count"), [])
  let assert Ok(state) = apply(state, SetCaret(2))
  let assert Ok(state) = apply(state, TypeChar("x"))
  let focus_before = state.sel.focus
  let assert Ok(state) = apply(state, MoveNext)
  state.sel.focus |> should.equal(focus_before)
  state.caret |> should.equal(4)
  state.token |> should.equal("coxunt")
  let assert Ok(state) = apply(state, MovePrevious)
  state.sel.focus |> should.equal(focus_before)
  state.caret |> should.equal(3)
}

pub fn backspace_without_token_behaves_as_delete_test() {
  let assert Ok(state) = state_at(corpus_ir("count"), [])
  let assert Ok(state) = apply(state, Backspace)
  projected_text(state) |> should.equal("todo")
}
