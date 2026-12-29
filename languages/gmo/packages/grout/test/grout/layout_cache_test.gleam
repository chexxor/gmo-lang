//// The layout-cache invariant (commands.gleam, State.layout): after
//// every successful `apply`, `state.layout` must be exactly
//// `Some(projection.project(state.doc))` for the state's CURRENT
//// document. Motions reuse the cache; doc-changing returns must refresh
//// it. A stale cache would serve shards for a document that no longer
//// exists, so this test runs command sequences through every family
//// of return and re-derives the projection independently at each step.
//// `initial()` is the one allowed `None` (no command has run yet).

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/option.{type Option, None, Some}
import gleeunit/should
import grout/commands.{
  type Command, type State, CaretForward, CommitToken, Delete, FillWith,
  InsertInteger, MoveNext, MovePrevious, MoveVisualDown, MoveVisualUp, PickUp,
  PutDown, Redo, SelectTo, SetCaret, State, TypeChar, Undo, apply, initial,
}
import grout/cursor.{Sel}
import grout/history
import grout/membrane
import grout/probe
import grout/projection
import grout/shards
import grout/storage

fn assert_layout(state: State) -> Nil {
  let assert Ok(fresh) = projection.project(state.doc)
  state.layout |> should.equal(Some(fresh))
}

fn run(state: State, cmds: List(Command)) -> State {
  list_fold(state, cmds)
}

fn list_fold(state: State, cmds: List(Command)) -> State {
  case cmds {
    [] -> state
    [cmd, ..rest] -> {
      let next = case apply(state, cmd) {
        Ok(fresh) -> {
          assert_layout(fresh)
          fresh
        }
        Error(_) -> state
      }
      list_fold(next, rest)
    }
  }
}

fn loaded(source: String) -> State {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  let assert Ok(state) =
    storage.load_state(storage.save(ir.clear_annotation(node)))
  state
}

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn state_at(doc: ir.Node(Nil), path: List(Int)) -> State {
  let assert Ok(projected) = projection.project(doc)
  let assert Some(index) = find_index(projected.shards, path, 0)
  State(
    doc: doc,
    sel: Sel(anchor: index, focus: index),
    token: "",
    backpack: None,
    membranes: membrane.empty(),
    history: history.empty(),
    probes: probe.empty(),
    caret: 0,
    edit: None,
    target_col: 0,
    layout: None,
  )
}

fn find_index(
  shards: List(shards.Shard),
  path: List(Int),
  index: Int,
) -> Option(Int) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case shard.path == path {
        True -> Some(index)
        False -> find_index(rest, path, index + 1)
      }
  }
}

pub fn motions_preserve_the_layout_cache_test() {
  let start = loaded("let abc = 1\nabc")
  assert_layout(start)
  run(start, [
    MoveNext,
    MoveNext,
    MovePrevious,
    CaretForward,
    CaretForward,
    MoveVisualDown,
    MoveVisualUp,
    SelectTo(2),
    SetCaret(1),
    MoveNext,
  ])
}

pub fn edits_refresh_the_layout_cache_test() {
  // From the empty root hole: insert, then type-and-commit a token.
  let start = initial()
  // initial() has not run a command: None is the allowed state.
  start.layout |> should.equal(None)
  let built =
    run(start, [
      InsertInteger(42),
      MoveNext,
      TypeChar("7"),
      CommitToken,
    ])
  assert_layout(built)
}

pub fn pickup_and_putdown_refresh_the_layout_cache_test() {
  // Fig 6a shape: pick up the arguments of add(3, 4), move, put down.
  let doc = corpus_ir("add(3, 4)")
  let start = state_at(doc, [0, 1])
  run(start, [PickUp, MoveNext, MovePrevious, PutDown, MoveNext])
}

pub fn fillwith_refreshes_the_layout_cache_test() {
  // Fill the hole of !int_add(todo, 1) with a string (membrane), then
  // with an integer (fits) — both doc-changing returns.
  let doc = corpus_ir("!int_add(todo, 1)")
  let start = state_at(doc, [0, 1])
  run(start, [
    FillWith(corpus_ir("\"hello\"")),
    FillWith(corpus_ir("42")),
    MoveNext,
  ])
}

pub fn delete_and_undo_restore_the_layout_cache_test() {
  let start = loaded("let abc = 1\nabc")
  let deleted = run(start, [MoveNext, Delete])
  assert_layout(deleted)
  // Undo restores the pre-delete snapshot (its layout was the layout
  // of the document it came from); redo re-applies the delete.
  let undone = run(deleted, [Undo])
  assert_layout(undone)
  let redone = run(undone, [Redo])
  assert_layout(redone)
}

pub fn storage_load_state_stores_its_projection_test() {
  let doc = corpus_ir("let x = 1\nx")
  let assert Ok(state) = storage.load_state(storage.save(doc))
  assert_layout(state)
}
