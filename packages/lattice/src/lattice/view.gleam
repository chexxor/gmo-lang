import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import lattice/cell
import lattice/corpus
import lattice/layout
import lattice/model.{
  type FillShape, type Model, type Msg, CancelEdit, CancelFill, Check,
  CommitEdit, CommitFill, FillInt, FillShape, FillStr, FillVar, MoveDown,
  MoveNext, MovePrevious, MoveUp, NewDocument, RedoEdit, SelectProgram,
  StartEdit, StartFill, SwitchView, UndoEdit, UpdateEditField,
}
import lattice/notation
import lustre/attribute as a
import lustre/element.{type Element, text}
import lustre/element/html as h
import lustre/event

/// Turn the model into the page: the program list, the projected cell tree,
/// the editor for the leaf the user opened (or the fill panel for the hole),
/// and the side pane with the buffer's state - analysis count, history, the
/// screen-order walk. The cell tree is `cell.editor`'s projection of the IR -
/// the same pure core a TUI host would render. Every control (a program
/// button, a leaf button, a hole button, the editor's input) dispatches a
/// message to the one `update` (source principle 6: nothing is mouse-only or
/// key-only; both paths go through one update).
pub fn page(model: Model) -> Element(Msg) {
  h.div([a.class("lattice")], [
    header(model),
    h.div([a.class("panes")], [
      h.section([a.class("tree")], [tree_pane(model)]),
      h.section([a.class("side")], [
        analysis_panel(model),
        nav_panel(),
        edit_panel(model),
        fill_panel(model),
        history_panel(model),
      ]),
    ]),
  ])
}

fn header(model: Model) -> Element(Msg) {
  h.header([], [
    h.h1([], [text("lattice")]),
    program_list(corpus.programs, model.selected),
    // The seed document (LR3): the document that did not come from the
    // corpus - a root hole, fillable through the LR4 command.
    h.button(
      [
        event.on_click(NewDocument),
        a.class("new-document"),
        a.title("open a new document: one hole, fill it to write a program"),
      ],
      [text("new")],
    ),
  ])
}

fn program_list(
  programs: List(corpus.Program),
  selected: Option(String),
) -> Element(Msg) {
  h.ul(
    [a.class("programs")],
    list.map(programs, fn(program) {
      let current = case selected {
        Some(id) if id == program.id -> " current"
        _ -> ""
      }
      h.li([], [
        h.button(
          [
            event.on_click(SelectProgram(program.id)),
            a.class(current),
            a.title(program.id),
          ],
          [text(program.id)],
        ),
      ])
    }),
  )
}

fn tree_pane(model: Model) -> Element(Msg) {
  case model.doc(model) {
    Some(node) ->
      h.div([], [
        view_switcher(model.layout.view),
        // The projection of the selected notation (L2.2/L2.3): the registry
        // resolves the notation per node, so a record nested in a let block
        // still meets the table notation. The document is the IR - the
        // notation is a view of it, never a second copy.
        render_cell(notation.render(layout.registry(model.layout), [], node)),
      ])
    None ->
      h.p([], [
        text(case model.failure {
          Some(failure) -> failure
          None -> "no program selected"
        }),
      ])
  }
}

/// The notation switcher: one button per view (mouse path; a host key binding
/// dispatches the same `SwitchView` message - one `update`, principle 6).
/// The switch is explicit and reversible; it never touches the document.
fn view_switcher(current: String) -> Element(Msg) {
  let views = ["text", "table", "diagram"]
  h.div(
    [a.class("view-switcher")],
    list.map(views, fn(view) {
      let class = case view == current {
        True -> " view current"
        False -> " view"
      }
      h.button(
        [
          event.on_click(SwitchView(view)),
          a.class(class),
          a.title("show this document in the " <> view <> " notation"),
        ],
        [text(view)],
      )
    }),
  )
}

/// Render one cell. A Constant is text; a Property is a button that opens the
/// editor for it; a Collection and a Child recurse. A hole is a button that
/// opens the fill panel (LR3/LR4). This is the whole view of the projection -
/// one function, no per-node code (the M0 signal, in the view too).
fn render_cell(cell: cell.Cell) -> Element(Msg) {
  case cell {
    cell.Constant(content) -> h.span([a.class("constant")], [text(content)])
    cell.Property(lens) ->
      h.button(
        [
          event.on_click(StartEdit(lens.path, lens.kind, lens.current)),
          a.class("property"),
          a.title(case lens.kind {
            cell.LabelKind -> "rename this label"
            _ -> "edit this value"
          }),
        ],
        [text(lens.current)],
      )
    // The hole renders as `?` and is a button: clicking it opens the fill
    // panel (LR2 made the hole a role, LR4 the command, LR3 the entry).
    cell.Vacant(path) ->
      h.button(
        [
          event.on_click(StartFill(path)),
          a.class("vacant"),
          a.title("a hole - fill it to complete the program"),
        ],
        [text("?")],
      )
    cell.Collection(children) ->
      h.span([a.class("collection")], list.map(children, render_cell))
    cell.Child(child) -> render_cell(child)
  }
}

/// The analysis panel (LR5): the buffer's check result - the error_count the
/// contract asks the app to display - and the Check button that runs it. An
/// unchecked buffer has no diagnostics, the trunk buffer's rule.
fn analysis_panel(model: Model) -> Element(Msg) {
  case model.buffer {
    Some(_) ->
      h.div([a.class("analysis")], [
        h.button(
          [
            event.on_click(Check),
            a.class("check"),
            a.title("run the analysis over this document"),
          ],
          [text("check")],
        ),
        case model.is_checked(model) {
          True ->
            h.span([a.class("error-count")], [
              text("errors: " <> int.to_string(model.error_count(model))),
            ])
          False -> h.span([a.class("error-count")], [text("unchecked")])
        },
        failure_line(model),
      ])
    None -> h.div([], [])
  }
}

fn failure_line(model: Model) -> Element(Msg) {
  case model.failure {
    Some(failure) -> h.p([a.class("failure")], [text(failure)])
    None -> h.span([], [])
  }
}

/// The screen-order walk (LR5): the buffer's navigation commands. The
/// analysis survives every move - the rule lives in the buffer; the app only
/// asks. The up/down boundaries are no-ops, not errors.
fn nav_panel() -> Element(Msg) {
  h.div([a.class("nav")], [
    h.button([event.on_click(MoveUp), a.class("nav-up")], [text("up")]),
    h.button([event.on_click(MoveDown), a.class("nav-down")], [text("down")]),
    h.button([event.on_click(MovePrevious), a.class("nav-prev")], [text("prev")]),
    h.button([event.on_click(MoveNext), a.class("nav-next")], [text("next")]),
  ])
}

/// The editor for the leaf the user clicked: a controlled input prefilled with
/// the current literal. Submitting applies the edit through the one update
/// channel. A label lens (LR7) renames; the binder check reports instead of
/// breaking when the rename would dangle a use.
fn edit_panel(model: Model) -> Element(Msg) {
  case model.editing {
    Some(target) ->
      h.form([event.on_submit(fn(_) { CommitEdit }), a.class("edit-panel")], [
        h.label([], [
          text(case target.kind {
            cell.LabelKind -> "rename label: "
            _ -> "edit value: "
          }),
        ]),
        h.input([
          a.value(target.current),
          event.on_input(UpdateEditField),
          a.attribute("autofocus", "true"),
        ]),
        h.button([a.type_("submit")], [text("apply")]),
        h.button([a.type_("button"), event.on_click(CancelEdit)], [
          text("cancel"),
        ]),
      ])
    None -> h.div([], [])
  }
}

/// The fill panel (LR3/LR4): the shape picker and the text the shape takes.
/// Submitting runs the LR4 `fill` command through the one channel, one undo
/// entry; the command's refusals (a non-hole, an empty name) report in the
/// analysis panel's failure line.
fn fill_panel(model: Model) -> Element(Msg) {
  case model.filling {
    Some(target) ->
      h.form([event.on_submit(fn(_) { CommitFill }), a.class("fill-panel")], [
        h.label([], [text("fill the hole with: ")]),
        shape_button(target.shape, FillInt, "integer"),
        shape_button(target.shape, FillStr, "string"),
        shape_button(target.shape, FillVar, "variable"),
        h.input([
          a.value(target.current),
          event.on_input(UpdateEditField),
          a.attribute("autofocus", "true"),
        ]),
        h.button([a.type_("submit")], [text("fill")]),
        h.button([a.type_("button"), event.on_click(CancelFill)], [
          text("cancel"),
        ]),
      ])
    None -> h.div([], [])
  }
}

fn shape_button(
  current: FillShape,
  shape: FillShape,
  label: String,
) -> Element(Msg) {
  let class = case shape == current {
    True -> " shape current"
    False -> " shape"
  }
  // type=button is load-bearing: the shape buttons live inside the fill form,
  // and a button without an explicit type defaults to submit - clicking a
  // shape would fire CommitFill with the input's current text (found
  // 2026-12-17: clicking `string` on an empty input filled the hole with the
  // empty string and closed the panel). The fill/cancel buttons follow the
  // same rule.
  h.button(
    [a.type_("button"), event.on_click(FillShape(shape)), a.class(class)],
    [text(label)],
  )
}

/// The history panel (LR5): undo/redo through the buffer, shown when there is
/// something to undo or redo. One edit is one entry; undo and redo both
/// invalidate the analysis (the trunk buffer's rule).
fn history_panel(model: Model) -> Element(Msg) {
  let undo_button =
    h.button(
      [
        event.on_click(UndoEdit),
        a.class("undo"),
        a.title("undo the last edit"),
      ],
      [text("undo")],
    )
  let redo_button =
    h.button(
      [
        event.on_click(RedoEdit),
        a.class("redo"),
        a.title("redo the last undone edit"),
      ],
      [text("redo")],
    )
  case model.can_undo(model), model.can_redo(model) {
    True, True -> h.div([a.class("history")], [undo_button, redo_button])
    True, False -> h.div([a.class("history")], [undo_button])
    False, True -> h.div([a.class("history")], [redo_button])
    False, False -> h.div([], [])
  }
}
