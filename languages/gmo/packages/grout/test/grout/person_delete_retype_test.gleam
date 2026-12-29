//// Regression: click the second `person` use (the RHS of a
//// destructuring let), delete it to a hole, type `person` and commit
//// with Enter — the node must come back. The click is emulated the
//// way the host does it: MoveNext steps from sel 0-0, then
//// SetCaret, then Delete / TypeChar / Enter through `apply`.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/list
import gleam/option.{Some}
import gleam/string
import gleeunit/should
import grout/commands.{
  type State, Delete, KeyChar, KeyEnter, MoveNext, SetCaret, apply, interpret,
}
import grout/create
import grout/projection
import grout/storage

fn loaded(source: String) -> State {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  let assert Ok(state) =
    storage.load_state(storage.save(ir.clear_annotation(node)))
  state
}

fn walk_next(state: State, target: Int) -> Result(State, create.Refusal) {
  case state.sel.focus < target {
    True ->
      case apply(state, MoveNext) {
        Ok(next) -> walk_next(next, target)
        Error(e) -> Error(e)
      }
    False -> Ok(state)
  }
}

fn projected_text(state: State) -> String {
  let assert Ok(projected) = projection.project(state.doc)
  projected.text
}

pub fn delete_second_person_then_retype_commits_a_variable_test() {
  let start =
    loaded(
      "let person = {name: \"Bob\", age: 25, admin: True({})}\nlet {name, age} = person\n{name: name}",
    )
  // The second `person` shard (index 27: the definition of the
  // destructuring let; index 1 is the binder).
  let assert Ok(clicked) = walk_next(start, 27)
  let assert Ok(clicked) = apply(clicked, SetCaret(6))
  clicked.sel.focus |> should.equal(27)
  // Delete clears the use to a hole; the selection stays on it.
  let assert Ok(deleted) = apply(clicked, Delete)
  deleted.sel.focus |> should.equal(27)
  should.be_true(string.contains(projected_text(deleted), "= todo"))
  // Typing accumulates a token on the hole; nothing has committed yet.
  let typed =
    list.fold(["p", "e", "r", "s", "o", "n"], Ok(deleted), fn(acc, ch) {
      case acc {
        Ok(s) -> apply(s, interpret(KeyChar(ch)))
        Error(e) -> Error(e)
      }
    })
  let assert Ok(typed) = typed
  typed.token |> should.equal("person")
  should.be_true(string.contains(projected_text(typed), "= todo"))
  // Enter commits the token as a Variable node.
  let assert Ok(committed) = apply(typed, interpret(KeyEnter))
  projected_text(committed) |> should.equal(projected_text(start))
  committed.token |> should.equal("")
}
