// LR6 evidence for the factored `eyg/ir/document` module (grout V0.0, expert
// review N1): the dag_json cycle `open(text) -> ir.Node` / `encode(node) ->
// text` is a toolchain property, so it is tested here at the toolchain level.
// The corpus-wide sweep (`open(encode(x)) == x` over all 32 programs) stays in
// lattice's `document_test.gleam`, where it now runs through the delegation -
// this file pins the module's own contract, standalone.

import eyg/ir/document
import eyg/ir/tree as ir

pub fn open_encode_round_trips_a_let_tree_test() {
  // The shape the corpus is full of: a binding whose body refers to it.
  let tree = ir.let_("x", ir.integer(5), ir.variable("x"))
  let assert Ok(decoded) = document.open(document.encode(tree))
  assert decoded == tree
}

pub fn open_encode_round_trips_a_hole_under_a_lambda_test() {
  // The shape grout starts from: an application whose callee is a lambda with
  // a Vacant body. The hole must survive the cycle - dag_json encodes it as
  // "z" and decodes it back, so a session's unfinished document stays
  // unfinished, not silently complete.
  let tree = ir.apply(ir.lambda("f", ir.vacant()), ir.string("x"))
  let assert Ok(decoded) = document.open(document.encode(tree))
  assert decoded == tree
}

pub fn new_is_the_vacant_seed_and_it_round_trips_test() {
  // LR3: the seed document is a single Vacant root. It is a document like any
  // other - it encodes and opens back - which is what lets a grout session
  // start from it and persist it through the same cycle.
  assert document.new() == #(ir.Vacant, Nil)
  let assert Ok(seed) = document.open(document.encode(document.new()))
  assert seed == document.new()
}

pub fn open_rejects_a_document_that_is_not_a_document_test() {
  // `Error(Nil)` is the module's answer for undecodable input - the same
  // reading as the original lattice `document.open`: a toolchain change to
  // investigate, not data to drop. Garbage is not quietly accepted as empty.
  assert document.open("") == Error(Nil)
  assert document.open("not a dag_json document") == Error(Nil)
}
