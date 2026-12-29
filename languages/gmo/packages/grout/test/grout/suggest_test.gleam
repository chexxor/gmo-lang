//// T3B: suggestions proved by the one checker (plan §3).
////
//// Every kept candidate must classify `Fits` under `membrane.classify`
//// by construction — `suggest` filters on exactly that — and the
//// fixtures pin the shape table: an integer hole (the wrong-string
//// membrane's counterpart), a list hole, a function hole, a string
//// hole, and the honest-Unknown hole that yields no suggestions.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/order.{Gt}
import gleam/string
import gleeunit/should
import grout/membrane
import grout/suggest

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn names(suggestions: List(suggest.Suggestion)) -> List(String) {
  list.map(suggestions, fn(s) { s.name })
}

/// Every suggestion `suggest` returned must be `Fits` when re-classified
/// independently — the proof, not the filter's say-so.
fn assert_all_fit(doc: ir.Node(Nil), hole: List(Int)) {
  let suggestions = suggest.suggest(doc, hole)
  should.be_true(suggestions != [])
  list.each(suggestions, fn(s) {
    let assert Ok(mem) = membrane.classify(doc, hole, s.body)
    membrane.is_fit(mem) |> should.equal(True)
  })
}

pub fn integer_hole_suggests_zero_test() {
  let doc = corpus_ir("!int_add(todo, 1)")
  let suggestions = suggest.suggest(doc, [0, 1])
  should.equal(names(suggestions), ["0"])
  assert_all_fit(doc, [0, 1])
}

pub fn string_hole_suggests_empty_string_test() {
  // Single-argument builtin: Apply(func, arg), so the hole is at [1].
  let doc = corpus_ir("!string_length(todo)")
  let suggestions = suggest.suggest(doc, [1])
  should.equal(names(suggestions), ["\"\""])
  assert_all_fit(doc, [1])
}

pub fn list_hole_suggests_empty_and_singleton_test() {
  // `[[1], todo]` — the hole is an outer-list element beside `[1]`,
  // so it expects List(Integer): `[]` first, then a singleton.
  let doc = corpus_ir("[[1], todo]")
  // Cons chains build from the first item into the rest: the hole
  // sits in the rest subtree at [1, 0, 1].
  let suggestions = suggest.suggest(doc, [1, 0, 1])
  should.equal(names(suggestions), ["[]", "[…]"])
  assert_all_fit(doc, [1, 0, 1])
}

pub fn function_hole_suggests_lambda_test() {
  // `todo(1)` — the callee hole requires a function of Integer; the
  // candidate is a lambda whose body is a hole.
  let doc = corpus_ir("todo(1)")
  let suggestions = suggest.suggest(doc, [0])
  should.be_true(list.length(suggestions) == 1)
  case list.first(suggestions) {
    Ok(s) -> should.be_true(string.contains(s.name, "(x)"))
    Error(_) -> should.equal(1, 0)
  }
  assert_all_fit(doc, [0])
}

pub fn unknown_hole_suggests_nothing_test() {
  // The bare root hole: nothing constrains it, so no guessed filling.
  let doc = corpus_ir("todo")
  should.equal(suggest.suggest(doc, []), [])
}

pub fn non_hole_path_suggests_nothing_test() {
  let doc = corpus_ir("42")
  should.equal(suggest.suggest(doc, [0]), [])
}

pub fn suggestion_count_stays_within_the_documented_cap_test() {
  // The cap (6, documented in `suggest.gleam`) bounds every result;
  // pin the bound on the widest fixture available (the list hole).
  let doc = corpus_ir("[[1], todo]")
  should.be_true(
    int.compare(list.length(suggest.suggest(doc, [1, 0, 1])), 6) != Gt,
  )
}
