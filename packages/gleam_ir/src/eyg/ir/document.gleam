//// IR document encode/decode — the LR6 pair, factored out of lattice's
//// `document.gleam` per grout V0.0 (expert review N1): the document IS the
//// IR, and the dag_json cycle `open(text) -> ir.Node` / `encode(node) ->
//// text` is a toolchain-level property, not an app-level one. lattice keeps
//// thin calls into this module (no behaviour change); grout depends on it
//// directly (O-G4-A / O-G5-A), so P1/P8's "inherited" claims point here.
////
//// The path convention belongs to the consumers (lattice's `cell.gleam`
//// builds child-index paths; `replace_at` walks them back down) — only the
//// storage cycle lives here, because only the storage cycle is shared.

import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/json
import gleam/result

/// Decode a dag_json document (the `eyg parse` output) into the IR that is
/// the whole document. `Error(Nil)` when the document does not decode — a
/// toolchain change to investigate, not data to drop (the same reading as
/// lattice's `coverage.decode` and the original `document.open`).
pub fn open(document: String) -> Result(ir.Node(Nil), Nil) {
  json.parse(document, dag_json.decoder(Nil))
  |> result.map_error(fn(_) { Nil })
}

/// Encode the tree back into the dag_json document `open` reads (LR6). One
/// function mirroring `open`, so the round trip `open(encode(x)) == x` is a
/// property over the corpus and a `.eyg.json` written from any session is a
/// document the rest of the toolchain reads.
pub fn encode(node: ir.Node(Nil)) -> String {
  dag_json.to_string(node)
}

/// The seed document (LR3): a single `Vacant` root — the document that did
/// not come from the corpus. It opens, renders as `?`, and its root is
/// fillable; the L0.3 storage rule: IR-only, no text round trip is introduced
/// here (that is LR6/LR10).
pub fn new() -> ir.Node(Nil) {
  #(ir.Vacant, Nil)
}
