//// What a package's blocks require of a host is derived by one walk
//// (research response 10, Change 1): no field is added to the IR, the walk
//// reads the blocks, and a block that is not an IR module is a gap - named
//// by the report, never guessed at.

import eyg/cli/internal/requirements
import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/bit_array
import gleeunit/should
import multiformats/cid/v1
import multiformats/hashes

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn block(n: Int, node: ir.Node(Nil)) -> #(v1.Cid, BitArray) {
  #(cid(n), dag_json.to_block(node))
}

pub fn a_builtin_and_an_effect_are_derived_test() {
  // `let x = !equal; perform ReadFile` - a builtin and an effect in one
  // module, the two halves of the report's split.
  let node = ir.let_("x", ir.builtin("equal"), ir.perform("ReadFile"))
  let #(reqs, gaps) = requirements.of_blocks([block(1, node)])
  should.equal(reqs.builtins, ["equal"])
  should.equal(reqs.effects, ["ReadFile"])
  should.equal(gaps, [])
}

pub fn a_handle_label_counts_in_the_row_test() {
  // The effect row carries the labels the module performs AND the ones it
  // handles: both are part of what the module needs around it.
  let node = ir.handle("Log")
  let #(reqs, _) = requirements.of_blocks([block(1, node)])
  should.equal(reqs.effects, ["Log"])
}

pub fn names_are_deduplicated_and_sorted_test() {
  // Two modules over one shared builtin, and one module twice: the report
  // states each name once, in a stable order.
  let equal = block(1, ir.builtin("equal"))
  let int_add = block(2, ir.builtin("int_add"))
  let #(reqs, _) = requirements.of_blocks([equal, int_add, equal])
  should.equal(reqs.builtins, ["equal", "int_add"])
}

pub fn a_block_that_is_not_ir_is_a_gap_test() {
  // The walk reads what it can and names what it cannot: the bytes are not
  // an IR module, so their CID comes back with the requirements.
  let #(reqs, gaps) =
    requirements.of_blocks([
      #(cid(9), bit_array.from_string("not an IR module")),
    ])
  should.equal(reqs.builtins, [])
  should.equal(reqs.effects, [])
  should.equal(gaps, [cid(9)])
}

pub fn a_module_that_needs_nothing_test() {
  // A bare string: no builtins, no effects. The report will say "none" -
  // an empty requirement is an answer, not a missing one.
  let #(reqs, gaps) = requirements.of_blocks([block(1, ir.string("hi"))])
  should.equal(reqs.builtins, [])
  should.equal(reqs.effects, [])
  should.equal(gaps, [])
}
