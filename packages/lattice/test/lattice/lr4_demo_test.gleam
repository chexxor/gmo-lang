import eyg/ir/tree as ir
import gleam/int
import gleam/io
import gleam/list
import gleam/string
import gleeunit/should
import lattice/cell
import lattice/commands
import lattice/corpus_ir_snapshot.{programs}
import lattice/document

// LR4 (docs/plan/structured-editors/lattice.md): the demo surface - one demo
// per command family, the W2.3 pattern: the real modules against the real
// corpus, exact expected text, and refusals reported rather than applied.
// The run's stdout is the recorded evidence; the property suite
// (commands_test.gleam) carries the counts, this file carries the shape of
// each command in front of a reader.

fn open(id: String) -> ir.Node(Nil) {
  let assert Ok(entry) =
    list.find(programs, fn(pair) {
      let #(pid, _text) = pair
      pid == id
    })
  let #(_, text) = entry
  let assert Ok(doc) = document.open(text)
  doc
}

fn path_str(path: List(Int)) -> String {
  case path {
    [] -> "(root)"
    _ -> list.map(path, int.to_string) |> string.join("/")
  }
}

fn render(doc: ir.Node(Nil)) -> String {
  cell.to_text(cell.editor(doc))
}

fn at(doc: ir.Node(Nil), path: List(Int)) -> ir.Node(Nil) {
  let assert Ok(found) = commands.node_at(doc, path)
  found
}

// ---------------------------------------------------------------------------
// fill - the hole and the shape
// ---------------------------------------------------------------------------

pub fn lr4_demo_fill_test() {
  // small/09_hole carries the corpus's first hole: the lambda body's `?`.
  let doc = open("small/09_hole")
  let assert Ok(hole_path) =
    list.find(all_paths(doc), fn(path) { at(doc, path) == #(ir.Vacant, Nil) })
  io.println("LR4 DEMO fill small/09_hole hole=" <> path_str(hole_path))
  io.println("  before: " <> render(doc))

  // Every shape fills; the hole-with-hole fill is the no-op.
  let shapes = [
    commands.ShapeInteger(42),
    commands.ShapeString("filled"),
    commands.ShapeVariable("named"),
    commands.ShapeVacant,
  ]
  list.each(shapes, fn(shape) {
    let assert Ok(edit) = commands.fill(doc, hole_path, shape)
    let assert Ok(filled) = document.apply_edit(doc, edit)
    case shape {
      commands.ShapeVacant -> should.equal(filled, doc)
      _ -> {
        should.be_true(filled != doc)
        io.println("  after (" <> shape_name(shape) <> "): " <> render(filled))
      }
    }
  })

  // The refusals, reported not applied.
  let assert Error(not_a_hole) =
    commands.fill(doc, [], commands.ShapeInteger(1))
  io.println("  refusal (root is not a hole): " <> commands.reason(not_a_hole))
  let assert Error(empty_name) =
    commands.fill(doc, hole_path, commands.ShapeVariable(""))
  io.println("  refusal (empty variable name): " <> commands.reason(empty_name))
  let assert Error(missing) = commands.fill(doc, [99], commands.ShapeInteger(1))
  io.println("  refusal (path does not resolve): " <> commands.reason(missing))
}

fn shape_name(shape: commands.Shape) -> String {
  case shape {
    commands.ShapeInteger(_) -> "integer"
    commands.ShapeString(_) -> "string"
    commands.ShapeVariable(_) -> "variable"
    commands.ShapeVacant -> "hole (the no-op)"
  }
}

// ---------------------------------------------------------------------------
// clear - the repair half of the monotonic surface
// ---------------------------------------------------------------------------

pub fn lr4_demo_clear_test() {
  // small/04_record's value is a record chain; clearing its root replaces
  // the whole record with a hole - clear never refuses for shape reasons.
  let doc = open("small/04_record")
  let assert Ok(chain) = first_chain_of_kind(doc, commands.ChainExtend)
  io.println("LR4 DEMO clear small/04_record record=" <> path_str(chain.root))
  io.println("  before: " <> render(doc))

  let assert Ok(cleared) = document.apply_edit(doc, commands.clear(chain.root))
  at(cleared, chain.root) |> should.equal(#(ir.Vacant, Nil))
  io.println("  after:  " <> render(cleared))

  // A leaf clears too - the record's first field value.
  let assert Ok(member) = list.first(chain.members)
  let assert Ok(cleared_leaf) = document.apply_edit(doc, commands.clear(member))
  at(cleared_leaf, member) |> should.equal(#(ir.Vacant, Nil))
  io.println(
    "  after (leaf " <> path_str(member) <> "): " <> render(cleared_leaf),
  )
}

// ---------------------------------------------------------------------------
// wrap - the seven-kind picker
// ---------------------------------------------------------------------------

pub fn lr4_demo_wrap_test() {
  let doc = open("small/01_arith")
  io.println("LR4 DEMO wrap small/01_arith node=(root)")
  io.println("  before: " <> render(doc))

  list.each(commands.all_wrap_kinds(), fn(kind) {
    // The two label-carrying kinds refuse the empty label, exactly; the
    // other five take it. The refusal is reported, not applied.
    let label = case kind {
      commands.WrapLambda | commands.WrapRecord -> "p"
      _ -> ""
    }
    case kind {
      commands.WrapLambda | commands.WrapRecord -> {
        let assert Error(missing) = commands.wrap(doc, [], kind, "")
        io.println(
          "  "
          <> commands.wrap_kind_name(kind)
          <> " without a label refuses: "
          <> commands.reason(missing),
        )
      }
      _ -> Nil
    }
    let assert Ok(edit) = commands.wrap(doc, [], kind, label)
    let assert Ok(wrapped) = document.apply_edit(doc, edit)
    should.be_true(wrapped != doc)
    io.println("  " <> commands.wrap_kind_name(kind) <> ": " <> render(wrapped))
  })
}

// ---------------------------------------------------------------------------
// insertMember - record chain, apply spine, empty match's first arm
// ---------------------------------------------------------------------------

pub fn lr4_demo_insert_member_test() {
  // The record chain: insert a field after the first member.
  let record_doc = open("small/04_record")
  let assert Ok(record_chain) =
    first_chain_of_kind(record_doc, commands.ChainExtend)
  let assert Ok(record_member) = list.first(record_chain.members)
  io.println(
    "LR4 DEMO insertMember small/04_record kind=extend member="
    <> path_str(record_member),
  )
  io.println("  before: " <> render(record_doc))
  let assert Ok(record_edit) =
    commands.insert_member(record_doc, record_member, "nickname")
  let assert Ok(record_after) = document.apply_edit(record_doc, record_edit)
  let assert Ok(record_grew) =
    commands.chain_at(record_after, record_chain.root)
  list.length(record_grew.members)
  |> should.equal(list.length(record_chain.members) + 1)
  io.println("  after:  " <> render(record_after))

  // The apply spine: small/11_infix carries subtract(10)(3) - insert after
  // its first argument, the one formula `Apply(partial_spine, hole)`.
  let spine_doc = open("small/11_infix")
  let assert Ok(spine_chain) =
    first_chain_of_kind(spine_doc, commands.ChainApply)
  let assert Ok(spine_member) = list.first(spine_chain.members)
  io.println(
    "LR4 DEMO insertMember small/11_infix kind=apply member="
    <> path_str(spine_member),
  )
  io.println("  before: " <> render(spine_doc))
  let assert Ok(spine_edit) =
    commands.insert_member(spine_doc, spine_member, "")
  let assert Ok(spine_after) = document.apply_edit(spine_doc, spine_edit)
  should.be_true(spine_after != spine_doc)
  io.println("  after:  " <> render(spine_after))

  // The empty match takes a first arm whatever the selection: wrap a match
  // over small/03_identity, then insert - the no_cases branch's only demo
  // (the corpus carries no empty match).
  let match_doc = open("small/03_identity")
  let assert Ok(wrap_edit) =
    commands.wrap(match_doc, [], commands.WrapMatch, "")
  let assert Ok(wrapped) = document.apply_edit(match_doc, wrap_edit)
  let assert Ok(no_cases_chain) = commands.chain_at(wrapped, [])
  no_cases_chain.kind |> should.equal(commands.ChainNoCases)
  io.println(
    "LR4 DEMO insertMember small/03_identity kind=no_cases (wrap-match composition)",
  )
  io.println("  before: " <> render(wrapped))
  let assert Ok(first_arm_edit) = commands.insert_member(wrapped, [], "First")
  let assert Ok(first_arm) = document.apply_edit(wrapped, first_arm_edit)
  at(first_arm, [0, 0, 0]) |> should.equal(#(ir.Case("First"), Nil))
  at(first_arm, [0, 0, 1]) |> should.equal(#(ir.Vacant, Nil))
  at(first_arm, [0, 1]) |> should.equal(#(ir.NoCases, Nil))
  io.println("  after:  " <> render(first_arm))

  // The refusals, reported not applied: NoChain above a bare lambda body,
  // NotAMember when the selection IS the chain root, MissingLabel without
  // the field name.
  let bare_doc = open("small/03_identity")
  let assert Error(no_chain) = commands.insert_member(bare_doc, [0, 0], "")
  io.println("  refusal (no chain): " <> commands.reason(no_chain))
  let assert Error(not_a_member) =
    commands.insert_member(record_doc, record_chain.root, "field")
  io.println(
    "  refusal (selection is the chain root): " <> commands.reason(not_a_member),
  )
  let assert Error(missing_label) =
    commands.insert_member(record_doc, record_member, "")
  io.println("  refusal (no field name): " <> commands.reason(missing_label))
}

// ---------------------------------------------------------------------------
// Shared walks
// ---------------------------------------------------------------------------

/// The first chain of `kind` in the tree, outermost position first - the
/// demo's way to point at a chain without hard-coding a corpus path.
fn first_chain_of_kind(
  doc: ir.Node(Nil),
  kind: commands.ChainKind,
) -> Result(commands.Chain, Nil) {
  case
    list.find(all_paths(doc), fn(path) {
      case commands.chain_ref_at(doc, path) {
        Ok(ref) -> ref.root == path && ref.kind == kind
        Error(_) -> False
      }
    })
  {
    Ok(path) ->
      case commands.chain_at(doc, path) {
        Ok(chain) -> Ok(chain)
        Error(_) -> Error(Nil)
      }
    Error(Nil) -> Error(Nil)
  }
}

/// Every path in the tree, pre-order - the same walk the property suite
/// uses, with the child index carried by the pair, not looked up by
/// equality (two identical children would collide).
fn all_paths(node: ir.Node(Nil)) -> List(List(Int)) {
  [
    [],
    ..list.flat_map(child_pairs(node), fn(pair) {
      let #(index, child) = pair
      list.map(all_paths(child), fn(path) { list.append([index], path) })
    })
  ]
}

/// The children with their child indices, in `ir.children` order.
fn child_pairs(node: ir.Node(Nil)) -> List(#(Int, ir.Node(Nil))) {
  let #(exp, _meta) = node
  case exp {
    ir.Lambda(_label, body) -> [#(0, body)]
    ir.Apply(func, argument) -> [#(0, func), #(1, argument)]
    ir.Let(_label, definition, body) -> [#(0, definition), #(1, body)]
    _ -> []
  }
}
