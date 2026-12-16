import eyg/ir/tree as ir
import gleam/option.{type Option, None, Some}
import lattice/buffer
import lattice/cell.{type Kind}
import lattice/layout

/// The workbench app state (lattice.md L0.4, LR5). The document is the IR and
/// the state machine is the tested `Buffer`: undo/redo, the analysis rule and
/// the screen-order position come from `lattice/buffer` (and `navigate`
/// under it) instead of an app-local undo list - the LR5 change: the module
/// the property suite covers IS the app's state, so the suite describes the
/// product. `cell.editor` projects the buffer's document; every edit patches
/// it through the `Edit` channel and lands as one buffer edit. Shared by
/// `app` (init, update) and `view` so the two do not import each other.
pub type Model {
  Model(
    /// The id of the selected program, once one is. `None` for the seed
    /// document (LR3), which is not a corpus program.
    selected: Option(String),
    /// The workbench buffer (LR5): the IR document, the undo/redo stacks, the
    /// analysis (and the rule that navigation preserves it while edits
    /// invalidate it), and the screen-order position. `None` before a document
    /// is opened.
    buffer: Option(buffer.Buffer),
    /// Why the current document could not be loaded or edited, if it could
    /// not - a command refusal (LR4/LR7), a refused edit, or a load failure.
    failure: Option(String),
    /// The leaf being edited, if the user opened one.
    editing: Option(EditTarget),
    /// The hole being filled, if the user opened one (LR3/LR4).
    filling: Option(FillTarget),
    /// The layout sidecar state (L2.3): the notation choice (and the collapse
    /// state, carried but not consumed at M2 depth). A freshly selected
    /// program opens with the DEFAULT layout - the embedded corpus has no
    /// sidecar files; a host that has them loads them at selection (recorded:
    /// persistence is the host's job, the app holds the choice in memory).
    layout: layout.Layout,
  )
}

/// The leaf being edited: where in the IR the patch lands, the literal kind so
/// the replacement parses the same shape, and the current text for the editor.
pub type EditTarget {
  EditTarget(path: List(Int), kind: Kind, current: String)
}

/// The hole being filled: the path the LR4 `fill` replaces, the shape the user
/// picked, and the text the shape takes (a number, a string, a name).
pub type FillTarget {
  FillTarget(path: List(Int), shape: FillShape, current: String)
}

/// The fill shape picker (LR4's `Shape` minus the hole itself - filling a
/// hole with a hole is the no-op, which the channel's identity property pins).
pub type FillShape {
  FillInt
  FillStr
  FillVar
}

/// Every user action. Mouse (click) and key (input, submit) both arrive here -
/// one `update` handles them all (source principle 6).
pub type Msg {
  /// The user picked a program by id.
  SelectProgram(String)
  /// The user opened the seed document (LR3): a root `Vacant`, the document
  /// that did not come from the corpus.
  NewDocument
  /// The user clicked an editable leaf: open the editor for it.
  StartEdit(List(Int), Kind, String)
  /// The user typed in the editor: keep the pending text.
  UpdateEditField(String)
  /// The user submitted the editor: apply the edit through the one update
  /// channel, one undo entry.
  CommitEdit
  /// The user cancelled the editor.
  CancelEdit
  /// The user asked for the last edit to be undone.
  UndoEdit
  /// The user asked for the last undone edit to be redone.
  RedoEdit
  /// The user asked for the analysis to run (the buffer's `check`): the
  /// result is the `error_count` the side pane displays.
  Check
  /// The user moved the screen-order position forward (the buffer's `next`).
  MoveNext
  /// The user moved the screen-order position back (the buffer's
  /// `previous`). Navigation PRESERVES the analysis (source principle 4).
  MovePrevious
  /// The user moved up in the tree (the boundary is a no-op, not an error).
  MoveUp
  /// The user moved down in the tree (the boundary is a no-op, not an error).
  MoveDown
  /// The user clicked a hole: open the fill panel for it (LR3/LR4).
  StartFill(List(Int))
  /// The user picked a fill shape.
  FillShape(FillShape)
  /// The user submitted the fill: the LR4 `fill` command, one undo entry.
  CommitFill
  /// The user cancelled the fill.
  CancelFill
  /// The user switched the document's notation (view): "text", "table",
  /// "diagram". The switch is explicit and reversible; it never touches the
  /// document or the undo history (the sidecar records the choice). Mouse
  /// (the view buttons) and key (a host binding of the same message) both
  /// arrive here - one `update` (source principle 6).
  SwitchView(String)
}

pub fn empty() -> Model {
  Model(
    selected: None,
    buffer: None,
    failure: None,
    editing: None,
    filling: None,
    layout: layout.default(),
  )
}

// ---------------------------------------------------------------------------
// Accessors - the view and the tests read the buffer through these.
// ---------------------------------------------------------------------------

/// The document, when one is open.
pub fn doc(model: Model) -> Option(ir.Node(Nil)) {
  case model.buffer {
    Some(buf) -> Some(buf.doc)
    None -> None
  }
}

/// Has the open document been checked since the last edit?
pub fn is_checked(model: Model) -> Bool {
  case model.buffer {
    Some(buf) -> buffer.is_checked(buf)
    None -> False
  }
}

/// How many analysis errors the checked document has (0 when unchecked - an
/// unchecked buffer has no diagnostics, the trunk buffer's rule).
pub fn error_count(model: Model) -> Int {
  case model.buffer {
    Some(buf) -> buffer.error_count(buf)
    None -> 0
  }
}

/// Can the last edit be undone?
pub fn can_undo(model: Model) -> Bool {
  case model.buffer {
    Some(buf) ->
      case buf.undo {
        [] -> False
        _ -> True
      }
    None -> False
  }
}

/// Can an undone edit be redone?
pub fn can_redo(model: Model) -> Bool {
  case model.buffer {
    Some(buf) ->
      case buf.redo {
        [] -> False
        _ -> True
      }
    None -> False
  }
}
