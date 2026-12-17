import eyg/ir/tree as ir
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import gleeunit/should
import lattice/cell
import lattice/corpus_ir_snapshot.{programs}
import lattice/document
import lattice/sugar
import morph/editable as e

// L1.1 (docs/plan/structured-editors/lattice.md): the sugar editors render
// the gathered forms the IR does not - a curried apply as `f(a, b)`, a let
// chain as a flat block, a record as rows - over the SAME Cell/Lens
// vocabulary as cell.gleam. Two properties bind the layer:
//
//  - every Property lens carries a correct child-index path into the IR:
//    re-applying a lens as a no-op edit leaves the document unchanged
//    (corpus_sugar_lenses_are_noops_test, all 32 programs);
//  - an edit commits through the ONE update channel (document.update) and
//    through ONE surgery primitive (document.replace_at) - the view and the
//    message surface do not fork.
//
// The recorded boundaries are pinned by tests, not just prose: the F1
// destructuring-base rename (commit_destructuring_renames_base_test) and
// LR10's round-trip boundary - a NAMED destructuring base renders as the
// separate lets it is (destructure_block_cell_test), because the fused
// pattern form parses back to a `$` base binder.

// ---------------------------------------------------------------------------
// Hand-built IR: one test per sugared Editable variant.
// ---------------------------------------------------------------------------

pub fn record_cell_test() {
  // {x: 3, y: 4}
  let node =
    ir.apply(
      ir.apply(ir.extend("x"), ir.integer(3)),
      ir.apply(ir.apply(ir.extend("y"), ir.integer(4)), ir.empty()),
    )
  let tree = sugar.editor(node, [])
  should.equal(cell.to_text(tree), "{x: 3, y: 4}")
  let ls = cell.lenses(tree)
  // Each field contributes two lenses (LR7): the field label (a LabelKind
  // lens the rename rebuilds) then the field value.
  should.equal(list.length(ls), 4)
  should.equal(list.map(ls, fn(lens) { lens.path }), [
    [0, 0],
    [0, 1],
    [1, 0, 0],
    [1, 0, 1],
  ])
  should.equal(list.map(ls, fn(lens) { lens.kind }), [
    cell.LabelKind,
    cell.IntKind,
    cell.LabelKind,
    cell.IntKind,
  ])
  should.equal(list.map(ls, fn(lens) { lens.current }), ["x", "3", "y", "4"])
}

pub fn list_cell_test() {
  // [1, 2]
  let node =
    ir.apply(
      ir.apply(ir.cons(), ir.integer(1)),
      ir.apply(ir.apply(ir.cons(), ir.integer(2)), ir.tail()),
    )
  let tree = sugar.editor(node, [])
  should.equal(cell.to_text(tree), "[1, 2]")
  let ls = cell.lenses(tree)
  should.equal(list.map(ls, fn(lens) { lens.path }), [[0, 1], [1, 0, 1]])
}

pub fn call_cell_test() {
  // f(a, b) - the curried apply chain gathered.
  let node =
    ir.apply(ir.apply(ir.variable("f"), ir.variable("a")), ir.variable("b"))
  let tree = sugar.editor(node, [])
  should.equal(cell.to_text(tree), "f(a, b)")
  let ls = cell.lenses(tree)
  // func, then the arguments in source order.
  should.equal(list.map(ls, fn(lens) { lens.path }), [[0, 0], [0, 1], [1]])
  should.equal(list.map(ls, fn(lens) { lens.current }), ["f", "a", "b"])
}

pub fn block_cell_test() {
  // let x = 1; let y = 2; z
  let node =
    ir.let_("x", ir.integer(1), ir.let_("y", ir.integer(2), ir.variable("z")))
  let tree = sugar.editor(node, [])
  should.equal(cell.to_text(tree), "let x = 1\nlet y = 2\nz")
  let ls = cell.lenses(tree)
  // Each let binder is a LabelKind lens at the let node's own path (LR7),
  // then the definition, then the next binder; the block tail is last.
  should.equal(list.map(ls, fn(lens) { lens.path }), [
    [],
    [0],
    [1],
    [1, 0],
    [1, 1],
  ])
}

pub fn function_cell_test() {
  // (x, y) -> { z } - the curried lambda chain gathered, in the language's
  // own lambda syntax (LR10: the parser requires `{` after `->`).
  let node = ir.lambda("x", ir.lambda("y", ir.variable("z")))
  let tree = sugar.editor(node, [])
  should.equal(cell.to_text(tree), "(x, y) -> { z }")
  let ls = cell.lenses(tree)
  // Each parameter is a LabelKind lens at the lambda node carrying it (LR7);
  // the body is the remaining editable leaf.
  should.equal(list.map(ls, fn(lens) { lens.path }), [[], [0], [0, 0]])
}

pub fn case_cell_test() {
  // match top {
  //   True -> a
  //   False -> b
  // }
  // - newline-separated arms (LR10: the parser refuses `;`-separated arms).
  // The branches are non-lambda hand-built values, so each arm keeps the
  // `Tag -> value` form; a lambda branch renders `Tag(binder) -> { body }`.
  let chain =
    ir.apply(
      ir.apply(ir.case_("True"), ir.variable("a")),
      ir.apply(ir.apply(ir.case_("False"), ir.variable("b")), ir.nocases()),
    )
  let node = ir.apply(chain, ir.variable("top"))
  let tree = sugar.editor(node, [])
  should.equal(cell.to_text(tree), "match top {\nTrue -> a\nFalse -> b\n}")
  let ls = cell.lenses(tree)
  // Scrutinee first, then each branch in source order as a tag LabelKind lens
  // (LR7) followed by the branch value.
  should.equal(list.map(ls, fn(lens) { lens.path }), [
    [1],
    [0, 0, 0],
    [0, 0, 1],
    [0, 1, 0, 0],
    [0, 1, 0, 1],
  ])
}

pub fn destructure_block_cell_test() {
  // The shape morph derives from `let person = {..}; let name =
  // person.name`: one Destructure assignment consuming two IR lets. The base
  // binder is NOT `$`, so the chain renders UNFUSED (LR10): `let {name} =
  // ...` parses back to a `$` base binder and would not round-trip. Each let
  // is an ordinary let row with a label lens; the field value renders
  // through the method editor (`person.name`).
  let record =
    ir.apply(ir.apply(ir.extend("name"), ir.string("Alice")), ir.empty())
  let field_let =
    ir.let_(
      "name",
      ir.apply(ir.select("name"), ir.variable("person")),
      ir.variable("name"),
    )
  let node = ir.let_("person", record, field_let)
  let tree = sugar.editor(node, [])
  // The field value renders quoted (LR2 injectivity); the lens still prefills
  // the raw value (pinned below).
  should.equal(
    cell.to_text(tree),
    "let person = {name: \"Alice\"}\nlet name = person.name\nname",
  )
  let ls = cell.lenses(tree)
  // The base binder (LR7 label lens), the record's field label (LR7) and
  // field value, the field binder, the receiver of `person.name`, then the
  // tail.
  // The base binder's lens is the ROOT let (path []); the field binder is
  // the next IR let ([1]).
  should.equal(list.map(ls, fn(lens) { lens.path }), [
    [],
    [0, 0, 0],
    [0, 0, 1],
    [1],
    [1, 0, 1],
    [1, 1],
  ])
  should.equal(list.map(ls, fn(lens) { lens.kind }), [
    cell.LabelKind,
    cell.LabelKind,
    cell.StrKind,
    cell.LabelKind,
    cell.VarKind,
    cell.VarKind,
  ])
}

pub fn destructure_dollar_base_fuses_test() {
  // `let {name} = person` desugars to a `$` base binder: the fused pattern
  // form is faithful there (parsing `let {name} = value` produces the same
  // `$` base), so the chain renders fused and the binder is pattern text.
  let record =
    ir.apply(ir.apply(ir.extend("name"), ir.string("Alice")), ir.empty())
  let field_let =
    ir.let_(
      "name",
      ir.apply(ir.select("name"), ir.variable("$")),
      ir.variable("name"),
    )
  let node = ir.let_("$", record, field_let)
  let tree = sugar.editor(node, [])
  should.equal(cell.to_text(tree), "let {name} = {name: \"Alice\"}\nname")
  let ls = cell.lenses(tree)
  // The record's field label (LR7) and field value, then the tail. The
  // destructuring binder itself renders as pattern text (a Constant), so it
  // carries no lens.
  should.equal(list.map(ls, fn(lens) { lens.path }), [
    [0, 0, 0],
    [0, 0, 1],
    [1, 1],
  ])
  should.equal(list.map(ls, fn(lens) { lens.kind }), [
    cell.LabelKind,
    cell.StrKind,
    cell.VarKind,
  ])
}

pub fn select_node_renders_method_test() {
  // LR10: a field access is the language's `receiver.field` - the method
  // editor renders it (the M0 `.field(recv)` form is text the parser
  // refuses, so it cannot survive a round trip).
  let node = ir.apply(ir.select("head"), ir.variable("result"))
  let tree = sugar.editor(node, [])
  should.equal(cell.to_text(tree), "result.head")
}

// ---------------------------------------------------------------------------
// Edit cycles on the corpus.
// ---------------------------------------------------------------------------

fn program(id: String) -> String {
  let assert Ok(#(_, text)) =
    list.find(programs, fn(entry) {
      let #(entry_id, _) = entry
      entry_id == id
    })
  text
}

pub fn record_edit_cycle_test() {
  // small/14_numeric_record: edit the record field through a sugar lens,
  // through the ONE update channel; the binder name is a Constant and stays.
  let assert Ok(doc) = document.open(program("small/14_numeric_record"))
  let tree = sugar.editor(doc, [])
  should.equal(cell.to_text(tree), "let point = {x: 3, y: 4}\npoint")
  let x_lens = lens_at(tree, [0, 0, 1])
  let assert Ok(updated) = document.update(doc, x_lens, "9")
  let tree2 = sugar.editor(updated, [])
  should.equal(cell.to_text(tree2), "let point = {x: 9, y: 4}\npoint")
}

pub fn destructured_leaf_edit_keeps_binder_test() {
  // small/04_record: the derived destructuring (F1/F5 area). A leaf edit
  // touches ONE IR leaf, so the base binder survives - unlike a construct-
  // level commit (pinned below).
  let assert Ok(doc) = document.open(program("small/04_record"))
  let tree = sugar.editor(doc, [])
  should.equal(
    cell.to_text(tree),
    "let person = {name: \"Alice\", age: 30}\nlet name = person.name\n"
      <> "{name: name}",
  )
  let name_lens = lens_at(tree, [0, 0, 1])
  should.equal(name_lens.current, "Alice")
  let assert Ok(updated) = document.update(doc, name_lens, "Bob")
  // The IR shape is preserved: the base let is still `person`.
  let #(exp, _meta) = updated
  case exp {
    ir.Let("person", _, _) -> should.be_true(True)
    other -> should.equal(string.inspect(other), "Let(person, ...) preserved")
  }
  let tree2 = sugar.editor(updated, [])
  should.equal(
    cell.to_text(tree2),
    "let person = {name: \"Bob\", age: 30}\nlet name = person.name\n"
      <> "{name: name}",
  )
}

// ---------------------------------------------------------------------------
// The corpus property: every sugar lens is a correct IR path.
// ---------------------------------------------------------------------------

pub fn corpus_sugar_lenses_are_noops_test() {
  // Re-applying every sugar lens of every corpus program as a no-op edit
  // (the current text, parsed as the lens's kind, at the lens's path)
  // leaves the document unchanged. A wrong path or a wrong leaf shows up as
  // a tree inequality.
  let total =
    list.fold(programs, 0, fn(acc, entry) {
      let #(_, text) = entry
      let assert Ok(doc) = document.open(text)
      let tree = sugar.editor(doc, [])
      let ls = cell.lenses(tree)
      list.each(ls, fn(lens) {
        let replacement = case lens.kind {
          cell.IntKind -> {
            let assert Ok(value) = int.parse(lens.current)
            ir.integer(value)
          }
          cell.StrKind -> ir.string(lens.current)
          cell.VarKind -> ir.variable(lens.current)
          // A label lens is a no-op when it re-applies the holder node with
          // the label the holder already carries (LR7): the lens path names
          // the holder, so a wrong path or a wrong label fails the equality.
          cell.LabelKind -> {
            let assert Ok(#(exp, meta)) = document.at(doc, lens.path)
            case exp {
              ir.Lambda(_label, body) -> #(ir.Lambda(lens.current, body), meta)
              ir.Let(_label, definition, body) -> #(
                ir.Let(lens.current, definition, body),
                meta,
              )
              ir.Extend(_) -> #(ir.Extend(lens.current), meta)
              ir.Case(_) -> #(ir.Case(lens.current), meta)
              other -> #(other, meta)
            }
          }
        }
        let assert Ok(reapplied) =
          document.replace_at(doc, lens.path, replacement)
        case reapplied == doc {
          True -> Nil
          False -> should.equal(doc, reapplied)
        }
      })
      acc + list.length(ls)
    })
  // Vacuity guard: the property is not true because nothing was checked.
  should.be_true(total > 0)
}

// ---------------------------------------------------------------------------
// The construct-level commit channel, and the F1 boundary it carries.
// ---------------------------------------------------------------------------

pub fn commit_replaces_construct_test() {
  let record =
    ir.apply(
      ir.apply(ir.extend("x"), ir.integer(3)),
      ir.apply(ir.apply(ir.extend("y"), ir.integer(4)), ir.empty()),
    )
  let doc = ir.let_("point", record, ir.variable("point"))
  let edited = e.Record([#("x", e.Integer(9)), #("y", e.Integer(4))], None)
  let assert Ok(updated) = sugar.commit(doc, [0], edited)
  let expected =
    ir.apply(
      ir.apply(ir.extend("x"), ir.integer(9)),
      ir.apply(ir.apply(ir.extend("y"), ir.integer(4)), ir.empty()),
    )
  should.equal(updated, ir.let_("point", expected, ir.variable("point")))
}

pub fn commit_destructuring_renames_base_test() {
  // The recorded F1 boundary, pinned: committing a destructuring construct
  // back through to_annotated renames the base binder to `$`. This is why
  // leaf edits (the channel above) are the default and commit must not be
  // used on destructuring constructs at M1 depth. If morph is fixed, this
  // test fails and the carve-out it documents can be revisited.
  let assert Ok(doc) = document.open(program("small/04_record"))
  let editable = e.from_annotated(doc)
  let assert Ok(updated) = sugar.commit(doc, [], editable)
  let #(exp, _meta) = updated
  case exp {
    ir.Let("$", _, _) -> should.be_true(True)
    other -> should.equal(string.inspect(other), "Let($, ...) expected (F1)")
  }
}

// ---------------------------------------------------------------------------
// Helpers.
// ---------------------------------------------------------------------------

fn lens_at(tree: cell.Cell, path: List(Int)) -> cell.Lens {
  let assert Ok(found) =
    list.find(cell.lenses(tree), fn(lens) { lens.path == path })
  found
}
