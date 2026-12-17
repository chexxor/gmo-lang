import gleam/io
import gleam/list
import lattice/cell
import lattice/corpus_ir_snapshot.{programs}
import lattice/document
import lattice/notation
import lattice/notations

// LR10, the dump half: `parse(to_text(program)) == program` needs an EYG
// parser, and lattice has none - adding `eyg_parser` to its gleam.toml is a
// new dependency, and the goal's hard constraint forbids new gleam.toml
// dependencies (the LR4 Review recorded the same boundary for the reserved
// word list). So the property runs as the external differential check the
// corpus snapshot itself is an instance of: `generate/lr10_roundtrip.sh`
// takes this dump, feeds every rendering to the CLI's `eyg parse` - the same
// tool that generated `corpus_ir_snapshot.gleam`, verified byte-in-sync with
// it on 2026-12-16 - and compares the dag_json against the snapshot's
// canonical document.
//
// The markers must not occur in a rendering: `to_text` emits EYG-ish text,
// never `@@`. The leading newline is load-bearing: the suite's progress dot
// is written without one, and the first marker landed on the same line as
// it (`.` + `@@LR10 small/01_arith`), which the comparison script's anchored
// regex cannot see. The blank line it leaves between blocks is ignored.

pub fn lr10_dump_the_text_notation_test() {
  list.each(programs, fn(entry) {
    let #(id, json_text) = entry
    let assert Ok(node) = document.open(json_text)
    io.println("\n@@LR10 " <> id)
    io.println(cell.to_text(notation.render(notations.text_view(), [], node)))
    io.println("@@END-LR10")
  })
}
