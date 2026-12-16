import eyg/ir/tree as ir
import gleam/int
import gleam/io
import gleam/option.{None, Some}
import gleam/string
import lattice/buffer
import lattice/cell
import lattice/commands
import lattice/corpus
import lattice/document
import lattice/layout
import lattice/model.{
  type EditTarget, type FillTarget, type Model, type Msg, CancelEdit, CancelFill,
  Check, CommitEdit, CommitFill, EditTarget, FillInt, FillShape, FillStr,
  FillTarget, FillVar, Model, MoveDown, MoveNext, MovePrevious, MoveUp,
  NewDocument, RedoEdit, SelectProgram, StartEdit, StartFill, SwitchView,
  UndoEdit, UpdateEditField, empty,
}
import lattice/navigate
import lattice/view
import lustre
import lustre/effect
import morph/projection.{type Projection}

/// The lattice workbench application (lattice.md L0.4, LR3/LR5/LR7). The IR is
/// the document and the state machine is the tested Buffer: a program's
/// `.eyg.json` decodes to an IR tree, `buffer.open` holds it with the undo/redo
/// stacks, the analysis rule and the screen-order position, and an edit patches
/// the tree through the `Edit` channel - one buffer edit, one undo entry. Mouse
/// (click a leaf, a hole, a label) and key (type, submit, navigate) both arrive
/// at the single `update` below (source principle 6). Pure core, browser shell:
/// the same `update` a TUI host would call.
pub fn main() {
  let app =
    lustre.application(init: fn(_) { init() }, update: update, view: view.page)

  case lustre.start(app, "#app", Nil) {
    Ok(_) -> Nil
    Error(_) -> io.println("lattice: not running in a browser")
  }
}

/// The corpus is embedded (no fetch), so init selects the first program
/// synchronously. Public so a headless test - or a TUI host - can start the
/// app without a browser.
pub fn init() -> #(Model, effect.Effect(Msg)) {
  case corpus.programs {
    [first, ..] -> select(empty(), first.id)
    [] -> #(empty(), effect.none())
  }
}

/// The ONE update function: every message - mouse and key alike - goes through
/// here (source principle 6).
pub fn update(model: Model, msg: Msg) -> #(Model, effect.Effect(Msg)) {
  case msg {
    SelectProgram(id) -> select(model, id)
    // The seed document (LR3): a root `Vacant`, not a corpus program. It
    // opens, renders as `?`, and its root is fillable - the LR3 gate.
    NewDocument -> #(
      Model(
        ..model,
        selected: None,
        buffer: Some(buffer.open(document.new())),
        failure: None,
        editing: None,
        filling: None,
      ),
      effect.none(),
    )
    StartEdit(path, kind, current) -> #(
      Model(..model, editing: Some(EditTarget(path:, kind:, current:))),
      effect.none(),
    )
    UpdateEditField(text) ->
      case model.editing, model.filling {
        Some(target), _ -> #(
          Model(..model, editing: Some(EditTarget(..target, current: text))),
          effect.none(),
        )
        None, Some(target) -> #(
          Model(..model, filling: Some(FillTarget(..target, current: text))),
          effect.none(),
        )
        None, None -> #(model, effect.none())
      }
    CommitEdit -> commit(model)
    CancelEdit -> #(Model(..model, editing: None), effect.none())
    UndoEdit -> undo(model)
    RedoEdit -> redo(model)
    // The analysis (the buffer's `check`): the result is the error_count the
    // side pane displays. LR5: navigation preserves it, edits invalidate it -
    // the rule lives in the buffer, the app only asks.
    Check ->
      case model.buffer {
        Some(buf) -> #(
          Model(..model, buffer: Some(buffer.check(buf))),
          effect.none(),
        )
        None -> #(model, effect.none())
      }
    // Navigation: the screen-order walk, through the buffer (LR5). The
    // analysis survives every move; the up/down boundaries are no-ops, not
    // errors (a position simply has no neighbour that way).
    MoveNext -> move_model(model, buffer.next)
    MovePrevious -> move_model(model, buffer.previous)
    MoveUp -> move_step(model, navigate.move_up)
    MoveDown -> move_step(model, navigate.move_down)
    StartFill(path) -> #(
      Model(
        ..model,
        filling: Some(FillTarget(path:, shape: FillVar, current: "")),
      ),
      effect.none(),
    )
    FillShape(shape) ->
      case model.filling {
        Some(target) -> #(
          Model(..model, filling: Some(FillTarget(..target, shape: shape))),
          effect.none(),
        )
        None -> #(model, effect.none())
      }
    CommitFill -> commit_fill(model)
    CancelFill -> #(Model(..model, filling: None), effect.none())
    // The notation switch: the document and the buffer are untouched -
    // a notation is a view of the document, not an edit of it. The choice
    // lives in the layout (the sidecar state); an unknown id falls back to
    // the text view at render time (the deterministic default, never a
    // crash).
    SwitchView(id) -> #(
      Model(..model, layout: layout.Layout(..model.layout, view: id)),
      effect.none(),
    )
  }
}

/// Select a program: decode its document into the IR and open it as the
/// buffer. The document is the whole state - nothing else is loaded.
fn select(model: Model, id: String) -> #(Model, effect.Effect(Msg)) {
  case corpus.find(id) {
    Error(Nil) -> #(
      Model(
        ..model,
        selected: Some(id),
        buffer: None,
        failure: Some("program not in corpus"),
        editing: None,
        filling: None,
      ),
      effect.none(),
    )
    Ok(program) ->
      // A freshly selected program opens with the DEFAULT layout: the
      // embedded corpus has no sidecar files, and a host that has them
      // loads them here (recorded: persistence is the host's job).
      case document.open(program.document) {
        Error(Nil) -> #(
          Model(
            selected: Some(id),
            buffer: None,
            failure: Some("document did not decode"),
            editing: None,
            filling: None,
            layout: layout.default(),
          ),
          effect.none(),
        )
        Ok(node) -> #(
          Model(
            selected: Some(id),
            buffer: Some(buffer.open(node)),
            failure: None,
            editing: None,
            filling: None,
            layout: layout.default(),
          ),
          effect.none(),
        )
      }
  }
}

/// Apply the edit the editor holds, through the one edit channel. The edit is
/// explicit (the user opened a leaf and typed), so it applies directly with one
/// undo entry - there is no inferred edit to preview (lever's pitfall 5 does not
/// arise here). A LABEL rename on a binder carries the LR7 dependency check:
/// renaming a binder with free occurrences REPORTS instead of breaking - the
/// candidate is refused with the count of uses that would dangle. A field or
/// tag rename is local and applies directly; a value edit parses as before.
fn commit(model: Model) -> #(Model, effect.Effect(Msg)) {
  case model.editing, model.buffer {
    Some(target), Some(buf) -> {
      let lens =
        cell.Lens(path: target.path, kind: target.kind, current: target.current)
      let edit = document.SetLeaf(lens: lens, new_text: target.current)
      case
        target.kind == cell.LabelKind
        && result_is_binder(document.at(buf.doc, target.path))
      {
        True -> rename_binder(model, buf, target, edit)
        False -> apply_leaf_edit(model, buf, edit)
      }
    }
    _, _ -> #(model, effect.none())
  }
}

/// Is the node at this path a binder (lambda parameter / let binding)? The
/// binder rename is the dependency edition; the field and tag renames are
/// local. `Error` from `at` is not a binder - the leaf edit refuses it.
fn result_is_binder(value: Result(ir.Node(Nil), document.EditError)) -> Bool {
  case value {
    Ok(#(ir.Lambda(_label, _body), _meta)) -> True
    Ok(#(ir.Let(_label, _definition, _body), _meta)) -> True
    _ -> False
  }
}

fn rename_binder(
  model: Model,
  buf: buffer.Buffer,
  target: EditTarget,
  edit: document.Edit,
) -> #(Model, effect.Effect(Msg)) {
  // The OLD name is the label the holder carries in the document; the NEW name
  // is what the user typed (`target.current`). The dangling check counts the
  // OLD name in the candidate: a binder renamed away from a name with free
  // occurrences would dangle every use (LR7). Counting the new name instead
  // would always find zero - the uses are of the old one.
  case binder_label(document.at(buf.doc, target.path)) {
    Error(Nil) -> #(model, effect.none())
    Ok(old_name) ->
      case document.apply_edit(buf.doc, edit) {
        Error(error) -> #(
          Model(..model, failure: Some(describe(error))),
          effect.none(),
        )
        Ok(candidate) -> {
          // The count is conservative (a shadowed occurrence also refuses).
          // A rename to the SAME name is a no-op: the uses still resolve, so
          // it is accepted even when the count is non-zero.
          let uses = commands.count_occurrences(candidate, old_name)
          case uses, old_name == target.current {
            0, _ -> accept(model, buf, candidate)
            _, True -> accept(model, buf, candidate)
            _, False -> #(
              Model(
                ..model,
                failure: Some(
                  "rename refused: "
                  <> int.to_string(uses)
                  <> use_word(uses)
                  <> " of "
                  <> old_name
                  <> " would dangle - rename the uses too, or pick another name",
                ),
              ),
              effect.none(),
            )
          }
        }
      }
  }
}

/// The label a binder holder carries - the old name a rename replaces.
/// `Error` for a node that is not a binder; `rename_binder` is only reached
/// for binders (commit's check), so this is a guard, not a path.
fn binder_label(
  value: Result(ir.Node(Nil), document.EditError),
) -> Result(String, Nil) {
  case value {
    Ok(#(ir.Lambda(label, _body), _meta)) -> Ok(label)
    Ok(#(ir.Let(label, _definition, _body), _meta)) -> Ok(label)
    _ -> Error(Nil)
  }
}

fn use_word(count: Int) -> String {
  case count {
    1 -> " use"
    _ -> " uses"
  }
}

/// The ordinary edit path: apply through the channel, one buffer entry.
fn apply_leaf_edit(
  model: Model,
  buf: buffer.Buffer,
  edit: document.Edit,
) -> #(Model, effect.Effect(Msg)) {
  case document.apply_edit(buf.doc, edit) {
    Ok(updated) -> accept(model, buf, updated)
    Error(error) -> #(
      Model(..model, failure: Some(describe(error))),
      effect.none(),
    )
  }
}

fn accept(
  model: Model,
  buf: buffer.Buffer,
  updated: ir.Node(Nil),
) -> #(Model, effect.Effect(Msg)) {
  #(
    Model(
      ..model,
      buffer: Some(buffer.edit(buf, updated)),
      editing: None,
      failure: None,
    ),
    effect.none(),
  )
}

/// The fill flow (LR3/LR4): the LR4 `fill` command at the hole's path, through
/// the one channel, one undo entry. The shape's text parses here; the command
/// refuses a non-hole or an empty name with weave's wording.
fn commit_fill(model: Model) -> #(Model, effect.Effect(Msg)) {
  case model.filling, model.buffer {
    Some(target), Some(buf) ->
      case fill_shape(target) {
        Error(reason) -> #(Model(..model, failure: Some(reason)), effect.none())
        Ok(shape) ->
          case commands.fill(buf.doc, target.path, shape) {
            Error(error) -> #(
              Model(..model, failure: Some(commands.reason(error))),
              effect.none(),
            )
            Ok(edit) ->
              case document.apply_edit(buf.doc, edit) {
                Error(error) -> #(
                  Model(..model, failure: Some(describe(error))),
                  effect.none(),
                )
                Ok(filled) -> #(
                  Model(
                    ..model,
                    buffer: Some(buffer.edit(buf, filled)),
                    filling: None,
                    failure: None,
                  ),
                  effect.none(),
                )
              }
          }
      }
    _, _ -> #(model, effect.none())
  }
}

/// The picked shape with its text: an integer must parse, a string and a name
/// are taken as written (the empty-name rule is the command's, in its own
/// wording).
fn fill_shape(target: FillTarget) -> Result(commands.Shape, String) {
  case target.shape {
    FillInt ->
      case int.parse(target.current) {
        Ok(value) -> Ok(commands.ShapeInteger(value))
        Error(Nil) ->
          Error(
            "fill refused: not an integer: " <> string.inspect(target.current),
          )
      }
    FillStr -> Ok(commands.ShapeString(target.current))
    FillVar -> Ok(commands.ShapeVariable(target.current))
  }
}

/// Undo: the buffer restores the previous document and invalidates the
/// analysis (the trunk buffer's rule: "restoring code invalidates its
/// analysis").
fn undo(model: Model) -> #(Model, effect.Effect(Msg)) {
  case model.buffer {
    Some(buf) ->
      case buffer.undo(buf) {
        Ok(restored) -> #(
          Model(..model, buffer: Some(restored), editing: None, failure: None),
          effect.none(),
        )
        Error(Nil) -> #(model, effect.none())
      }
    None -> #(model, effect.none())
  }
}

/// Redo: the mirror of undo, with the same invalidation.
fn redo(model: Model) -> #(Model, effect.Effect(Msg)) {
  case model.buffer {
    Some(buf) ->
      case buffer.redo(buf) {
        Ok(redone) -> #(
          Model(..model, buffer: Some(redone), editing: None, failure: None),
          effect.none(),
        )
        Error(Nil) -> #(model, effect.none())
      }
    None -> #(model, effect.none())
  }
}

/// Move the screen-order position through a total buffer command.
fn move_model(
  model: Model,
  move: fn(buffer.Buffer) -> buffer.Buffer,
) -> #(Model, effect.Effect(Msg)) {
  case model.buffer {
    Some(buf) -> #(Model(..model, buffer: Some(move(buf))), effect.none())
    None -> #(model, effect.none())
  }
}

/// Move the position through a command that is a boundary at the ends: the
/// boundary is a no-op, not an error (a position simply has no neighbour that
/// way).
fn move_step(
  model: Model,
  move: fn(Projection) -> Result(Projection, Nil),
) -> #(Model, effect.Effect(Msg)) {
  case model.buffer {
    Some(buf) ->
      case move(buf.position) {
        Ok(next) -> #(
          Model(..model, buffer: Some(buffer.move(buf, next))),
          effect.none(),
        )
        Error(Nil) -> #(model, effect.none())
      }
    None -> #(model, effect.none())
  }
}

fn describe(error: document.EditError) -> String {
  case error {
    document.InvalidValue(reason) -> "edit refused: " <> reason
    document.PathMismatch(what) -> "edit refused: " <> what
  }
}
