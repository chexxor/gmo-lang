//// Undo/redo stacks — lattice's buffer state machine, reused BY PATTERN, not
//// as a dependency (O-G5-A: lattice is an app, not a library). Generic over
//// the snapshot type, so this module carries no dependency on the command
//// surface; `commands` instantiates it with whole editor states.
////
//// The buffer rule (lattice's `buffer.gleam`, L0.4): one edit = one entry; a
//// new edit abandons the undone future; navigation is not an edit. Grout's
//// snapshots are WHOLE editor states — P7: "undo restores (document,
//// selection, membrane state) exactly" — and the whole-state snapshot is the
//// honest unit, because `PickUp` moves content into the backpack while
//// vacating nodes: an undo that restored document and selection but dropped
//// the backpack would lose the cut's contents (V4's tried-and-rejected: "a
//// half undo is worse than none"). The selection's shard indices stay valid
//// across an undo because the snapshot's document IS the document the
//// indices were made over.
////
//// The snapshot's own history is always EMPTY: `commands.record` strips it
//// before pushing, and undo/redo build the fresh history around the restored
//// snapshot. That invariant is what keeps the stacks from nesting.
////
//// The analysis rule lattice's buffer carries ("navigation preserves
//// analysis; only edits invalidate it") has no object in grout: the state
//// caches no analysis — the expect map is computed fresh at every query
//// (V4) — so there is nothing to invalidate. The rule's grout consequence is
//// recorded in the V6 Review entry, not reimplemented here.

pub type History(a) {
  History(undo: List(a), redo: List(a))
}

/// No history: the posture of a freshly opened document.
pub fn empty() -> History(a) {
  History(undo: [], redo: [])
}

/// Record an edit: the snapshot goes on the undo stack, the redo stack
/// clears (a new edit abandons the undone future — the buffer's rule).
pub fn push(history: History(a), snapshot: a) -> History(a) {
  History(undo: [snapshot, ..history.undo], redo: [])
}

/// Undo: pop the most recent snapshot; `current` goes on the redo stack.
/// `Error(Nil)` on an empty undo stack — the surface refuses, never guesses.
pub fn undo(history: History(a), current: a) -> Result(#(a, History(a)), Nil) {
  case history.undo {
    [] -> Error(Nil)
    [first, ..rest] ->
      Ok(#(first, History(undo: rest, redo: [current, ..history.redo])))
  }
}

/// Redo: pop the most recently undone snapshot; `current` goes back on the
/// undo stack. `Error(Nil)` on an empty redo stack.
pub fn redo(history: History(a), current: a) -> Result(#(a, History(a)), Nil) {
  case history.redo {
    [] -> Error(Nil)
    [first, ..rest] ->
      Ok(#(first, History(undo: [current, ..history.undo], redo: rest)))
  }
}
