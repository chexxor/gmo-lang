import eyg/ir/tree as ir
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import lattice/app
import lattice/cell
import lattice/commands
import lattice/document
import lattice/model.{
  type Model, Check, CommitEdit, CommitFill, FillInt, FillShape, MoveNext,
  MovePrevious, NewDocument, SelectProgram, StartEdit, StartFill,
  UpdateEditField, can_undo, error_count, is_checked,
}
import lattice/notation
import lattice/notations
import lattice/sugar

// The lattice-app contract (docs/plan/structured-editors/lattice.md, LR3/LR5/
// LR7), driven through the ONE `app.update` - the same surface a browser or a
// TUI host drives. The buffer (LR5) is the state under test: navigation runs
// through it, the analysis rule lives in it, and the accessors below read it
// the way the view does.
//
// The contract items, one test each:
//  - navigate property suite re-runs against app-driven state;
//  - analysis preserved across navigation, cleared by edits;
//  - error_count displayed (the accessor the side pane reads);
//  - a new root-Vacant document opens, renders, fills, re-renders (LR3);
//  - record-field rename updates tree + table row (LR7);
//  - binder rename with free occurrences reports instead of breaking (LR7).

// --- helpers -----------------------------------------------------------------

fn document_of(m: Model) {
  case m.buffer {
    Some(buf) -> Some(buf.doc)
    None -> None
  }
}

fn position_of(m: Model) {
  case m.buffer {
    Some(buf) -> Some(buf.position)
    None -> None
  }
}

// --- navigate + analysis (LR5, source principle 4) --------------------------

pub fn app_navigation_preserves_analysis_and_edits_clear_it_test() {
  // The navigate suite's rule, re-run against app-driven state: the screen-
  // order position moves through the buffer, the analysis SURVIVES every move,
  // and only an edit invalidates it.
  let #(model, _) = app.update(model.empty(), SelectProgram("small/01_arith"))
  let #(model, _) = app.update(model, Check)
  should.be_true(is_checked(model))
  let assert Some(pos0) = position_of(model)

  // Move forward and back: the position changes, the analysis is preserved,
  // and previous undoes next (I1) at the app level.
  let #(model, _) = app.update(model, MoveNext)
  should.be_true(is_checked(model))
  let assert Some(pos1) = position_of(model)
  should.be_true(pos1 != pos0)
  let #(model, _) = app.update(model, MovePrevious)
  should.be_true(is_checked(model))
  position_of(model) |> should.equal(Some(pos0))

  // An edit invalidates the analysis and drops the count to zero.
  let assert Some(current) = document_of(model)
  let assert Ok(lens) = list.first(cell.lenses(cell.editor(current)))
  let #(model, _) =
    app.update(model, StartEdit(lens.path, lens.kind, lens.current))
  let #(model, _) = app.update(model, UpdateEditField("9"))
  let #(model, _) = app.update(model, CommitEdit)
  should.be_false(is_checked(model))
  error_count(model) |> should.equal(0)
}

pub fn error_count_is_the_checked_analysis_and_zero_unchecked_test() {
  // The side pane displays `error_count`. Unchecked there are no diagnostics
  // (the trunk buffer's rule); after `Check` the count is the real analysis -
  // zero for a clean program (01_arith, pinned by buffer_test too).
  let #(model, _) = app.update(model.empty(), SelectProgram("small/01_arith"))
  should.be_false(is_checked(model))
  error_count(model) |> should.equal(0)
  let #(model, _) = app.update(model, Check)
  should.be_true(is_checked(model))
  error_count(model) |> should.equal(0)
}

// --- the seed document (LR3) ------------------------------------------------

pub fn seed_document_opens_renders_fills_and_rerenders_test() {
  // The LR3 gate: a new document is a root `Vacant` (not a corpus program),
  // it opens and renders as a hole, its root fills through the LR4 `fill`
  // command, and the result re-renders from IR.
  let #(model, _) = app.update(model.empty(), NewDocument)
  model.selected |> should.equal(None)
  let assert Some(seed) = document_of(model)
  let #(seed_exp, _meta) = seed
  case seed_exp {
    ir.Vacant -> should.be_true(True)
    other -> should.equal(string.inspect(other), "Vacant root expected")
  }
  should.be_true(string.contains(cell.to_text(cell.editor(seed)), "todo"))

  // Fill the root hole with an integer, through the fill panel's messages.
  let #(model, _) = app.update(model, StartFill([]))
  let #(model, _) = app.update(model, FillShape(FillInt))
  let #(model, _) = app.update(model, UpdateEditField("42"))
  let #(model, _) = app.update(model, CommitFill)
  let assert Some(filled) = document_of(model)
  let #(filled_exp, _meta) = filled
  case filled_exp {
    ir.Integer(42) -> should.be_true(True)
    other -> should.equal(string.inspect(other), "Integer(42) expected")
  }
  should.be_true(string.contains(cell.to_text(cell.editor(filled)), "42"))
  // The fill is one undo entry, like any other edit.
  should.be_true(can_undo(model))
}

// --- renames (LR7) ----------------------------------------------------------

pub fn record_field_rename_updates_tree_and_table_test() {
  // The app's demo corpus (lattice/corpus) is a curated four-program subset
  // with no record program, so the field rename is pinned here at the channel
  // and rendering level: `let point = {x: 3, y: 4}; point` hand-built, the
  // field `x` renamed through the SAME LabelKind path the app's commit uses
  // for a local (non-binder) rename - `document.update` -> `rename_label`.
  // A field rename is local, so it applies directly; the sugared tree AND the
  // table row show the new name.
  let record =
    ir.apply(
      ir.apply(ir.extend("x"), ir.integer(3)),
      ir.apply(ir.apply(ir.extend("y"), ir.integer(4)), ir.empty()),
    )
  let doc = ir.let_("point", record, ir.variable("point"))
  let assert Ok(field) =
    list.find(cell.lenses(sugar.editor(doc, [])), fn(lens) {
      lens.kind == cell.LabelKind && lens.current == "x"
    })
  // Vacuity: the original tree does not already carry the new name.
  should.be_false(string.contains(cell.to_text(sugar.editor(doc, [])), "xx"))

  let assert Ok(updated) = document.update(doc, field, "xx")

  // The tree (sugared text) shows the new field name...
  should.be_true(string.contains(cell.to_text(sugar.editor(updated, [])), "xx"))
  // ...and so does the table row (the row's label is the same lens).
  let table = cell.to_text(notation.render(notations.table_view(), [], updated))
  should.be_true(string.contains(table, "xx"))
}

pub fn binder_rename_with_free_occurrences_reports_test() {
  // 06_let_block: `let f = ...; f(4)`. The binder `f` is used in the tail, so
  // renaming it would dangle the use. The app REPORTS the count instead of
  // breaking the program, and the document is untouched.
  let #(model, _) =
    app.update(model.empty(), SelectProgram("small/06_let_block"))
  let assert Some(original) = document_of(model)
  let assert Ok(binder) =
    list.find(cell.lenses(sugar.editor(original, [])), fn(lens) {
      lens.kind == cell.LabelKind && lens.path == []
    })
  let old_name = binder.current

  let #(model, _) =
    app.update(model, StartEdit(binder.path, binder.kind, binder.current))
  let #(model, _) = app.update(model, UpdateEditField("zzz_unused"))
  let #(model, _) = app.update(model, CommitEdit)

  case model.failure {
    Some(failure) -> {
      should.be_true(string.contains(failure, "rename refused"))
      should.be_true(string.contains(failure, old_name))
    }
    None -> should.equal("Some", "expected the refusal to be reported")
  }
  // The document is unchanged: the binder still carries the old name.
  document_of(model) |> should.equal(Some(original))
}

pub fn binder_rename_with_no_free_occurrences_is_accepted_test() {
  // The accept branch's precondition: `let x = 5; 7` - the binder `x` has no
  // free occurrence, so renaming it leaves nothing dangling and the count the
  // app checks is 0 (the app then applies it; the refusal path is the test
  // above). This pins the count itself.
  let hand_built = ir.let_("x", ir.integer(5), ir.integer(7))
  let lens = cell.Lens(path: [], kind: cell.LabelKind, current: "x")
  let assert Ok(candidate) = document.update(hand_built, lens, "g")
  commands.count_occurrences(candidate, "x") |> should.equal(0)
  let #(exp, _meta) = candidate
  case exp {
    ir.Let("g", _, _) -> should.be_true(True)
    other -> should.equal(string.inspect(other), "Let(g, ...) expected")
  }
}
