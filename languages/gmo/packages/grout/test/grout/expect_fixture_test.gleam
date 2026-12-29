//// The 12-program golden fixture (grout.md §8 V4 accept: "a 12-program
//// fixture with a hand-written expected-type golden table; the expect map
//// matches it exactly").
////
//// The table is HAND-WRITTEN from the language's semantics — what each hole's
//// position requires before the value is supplied — not read from the expect
//// map; the map matching it exactly is the evidence. The programs are holey
//// variants over the corpus's shapes (arith, strings, lists, records, lets,
//// lambdas): the corpus's own programs are complete, and the three holes they
//// carry are unconstrained (all Unknown — expect_test's corpus sweep), so the
//// Expected side of the signal is the fixture's job.
////
//// Two semantics the fixture pins, both properties of the ONE checker
//// (levels-J), not of the expect map:
////
//// - A `let`-bound definition hole is the honest Unknown even when the body
////   uses the name as an integer: the checker's let rule GENERALIZES the
////   definition (`binding.gen(close(...))`), so the hole's own variable is
////   closed at the let and every use instantiates a fresh copy — the
////   constraint never flows back into the hole's annotation (entries 09-11).
//// - A hole in the CALLEE position expects a partially constrained function:
////   `todo(1)` requires `(Integer) -> ?` — the position demands a function
////   taking Integer, the result stays free (entry 07).
////
//// Rendered types are the `? : T` decoration's vocabulary — the same
//// `debug.render_type` the CLI shows.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{Some}
import gleam/string
import gleeunit/should
import grout/expect

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

/// #(name, source, golden table): every hole of the program, in document
/// order, with the expected type its position requires (or "Unknown").
const fixture: List(#(String, String, List(#(List(Int), String)))) = [
  #("builtin first argument", "!int_add(todo, 1)", [#([0, 1], "Integer")]),
  #("builtin single argument", "!string_uppercase(todo)", [#([1], "String")]),
  #("nested builtin argument", "!int_add(!int_add(todo, 1), 2)", [
    #([0, 1, 0, 1], "Integer"),
  ]),
  #("builtin second argument", "!string_append(\"a\", todo)", [#([1], "String")]),
  #("list element beside integers", "[todo, 1, 2]", [#([0, 1], "Integer")]),
  #("list element beside strings", "[\"a\", todo]", [#([1, 0, 1], "String")]),
  #("callee position", "todo(1)", [#([0], "(Integer) -> ?")]),
  #("builtin argument, second shape", "!int_multiply(todo, 2)", [
    #([0, 1], "Integer"),
  ]),
  #("let-bound definition, used as an integer", "let x = todo\n!int_add(x, 1)", [
    #([0], "Unknown"),
  ]),
  #("record field", "{name: todo}", [#([0, 1], "Unknown")]),
  #("let-bound definition, unconstrained", "let x = todo\nx", [
    #([0], "Unknown"),
  ]),
  #("root hole", "todo", [#([], "Unknown")]),
]

pub fn golden_fixture_test() {
  list.each(fixture, fn(entry) {
    let #(name, source, golden) = entry
    let doc = corpus_ir(source)
    let assert Ok(expectations) = expect.expect_all(doc)
    // Exactly the golden holes — no more, no fewer — paired in document
    // order: same path, same rendered expected type.
    should.equal(list.length(expectations), list.length(golden))
    list.each(list.zip(expectations, golden), fn(pair) {
      let #(#(path, expectation), #(golden_path, golden_text)) = pair
      should.equal(path_text(path), path_text(golden_path))
      should.equal(expect.render(expectation), golden_text)
    })
    io.println(
      "fixture "
      <> name
      <> ": "
      <> int.to_string(list.length(golden))
      <> " hole(s) match",
    )
  })
}

fn path_text(path: List(Int)) -> String {
  case path {
    [] -> "$"
    _ ->
      path
      |> list.map(fn(step) { int.to_string(step) })
      |> string.join(".")
  }
}
