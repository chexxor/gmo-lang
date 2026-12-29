//// V6 persistence — the save/load cycle. The document IS the IR (ADR-001),
//// and the storage cycle is the toolchain's, not the app's: `eyg/ir/document`
////'s `encode`/`open` pair (LR6, factored out of lattice per grout V0.0).
//// grout adds the editor's own layer on top of it:
////
////   - `save` / `load` — the IR text cycle, the `.eyg.json` shape;
////   - `load_state` — the state a loaded document opens in.
////
//// The ephemeral state is NOT persisted (review B2 consequence 1: save
//// writes IR only) — the token, the backpack, the membranes and the history
//// are the session's, not the document's; a loaded document opens at
//// `initial()`'s posture (the cursor on the first shard, every ephemeral
//// field empty). A loaded document is a document, not a session: undo does
//// not reach back before the load.
////
//// The refusals are the toolchain's own, never a silent fallback:
//// `NotADocument` is `document.open`'s `Error(Nil)` (a toolchain change to
//// investigate — the same reading as lattice's `coverage.decode`), and
//// `Unprojectable` is the projection's refusal (the document loads, but the
//// surface cannot see it — the same reading `apply` gives at every command).

import eyg/ir/document
import eyg/ir/tree as ir
import gleam/dict
import gleam/option.{None, Some}
import grout/commands.{type State, State, initial}
import grout/cursor.{Sel}
import grout/projection.{project}

pub type StorageError {
  /// The saved text does not decode — not a dag_json document (or not one
  /// this toolchain reads). A toolchain change to investigate, not data to
  /// drop.
  NotADocument
  /// The document decodes but does not project — a node the surface cannot
  /// render (the projection's own refusal, `Unrepresentable`'s text).
  Unprojectable(what: String)
}

/// Save: the document as the text a `.eyg.json` carries. `encode` is total
/// over the IR — every constructor has a tag — so saving never refuses; the
/// read side is where the honesty lives (`load`).
pub fn save(doc: ir.Node(Nil)) -> String {
  document.encode(doc)
}

/// Load: the IR the saved text carries — the LR6 round trip
/// `open(encode(x)) == x` is the property the corpus test pins.
pub fn load(text: String) -> Result(ir.Node(Nil), StorageError) {
  case document.open(text) {
    Ok(doc) -> Ok(doc)
    Error(Nil) -> Error(NotADocument)
  }
}

/// The state a loaded document opens in: the document, `initial()`'s posture
/// (the cursor on the first shard — the surface sees the document from its
/// top-left), every ephemeral field empty. A document that decodes but does
/// not project refuses here rather than opening a state the surface cannot
/// drive (the next `apply` would refuse anyway — refusing at load is the
/// same honesty, earlier).
pub fn load_state(text: String) -> Result(State, StorageError) {
  case load(text) {
    Error(error) -> Error(error)
    Ok(doc) ->
      case project(doc) {
        Ok(projected) ->
          Ok(State(
            doc: doc,
            sel: Sel(anchor: 0, focus: 0),
            token: "",
            backpack: None,
            membranes: dict.new(),
            history: initial().history,
            probes: dict.new(),
            caret: 0,
            edit: None,
            target_col: 0,
            layout: Some(projected),
          ))
        Error(projection.Unrepresentable(what, _)) -> Error(Unprojectable(what))
      }
  }
}
