import eyg/ir/tree as ir
import gleam/dict
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import lattice/cell
import lattice/corpus_ir_snapshot.{programs}
import lattice/coverage

// L0.2 (docs/plan/structured-editors/lattice.md): the cell model and the three
// core editors. Every test here is pure - no effects, no interpreter, no text
// parsing. The editors are functions from an IR node to a cell tree, and these
// tests pin that projection for lambda, apply and let, the shared grammar-cell
// editor for the leaves, and the path threading the update layer will use.

// --- the three core editors -------------------------------------------------

pub fn lambda_editor_projects_parameter_and_body_test() {
  // (x) -> x
  let node = ir.lambda("x", ir.variable("x"))
  cell.to_text(cell.editor(node)) |> should.equal("(x) -> x")
}

pub fn lambda_body_is_a_child_test() {
  // The body is a nested cell; a lambda around an application shows the body
  // projected as its own subtree.
  let node = ir.lambda("x", ir.apply(ir.variable("f"), ir.variable("x")))
  cell.to_text(cell.editor(node)) |> should.equal("(x) -> f(x)")
}

pub fn apply_editor_projects_func_and_argument_test() {
  // f(1)
  let node = ir.apply(ir.variable("f"), ir.integer(1))
  cell.to_text(cell.editor(node)) |> should.equal("f(1)")
}

pub fn apply_is_curried_in_the_ir_test() {
  // The IR applies one argument at a time: add(3, 4) is Apply(Apply(add,3),4).
  // The M0 structural editor does NOT gather the chain - it renders each Apply
  // as func(argument), so the curried shape shows as nested calls. Gathering is
  // an M2 notation decision (recorded in cell.gleam's module comment).
  let add = ir.variable("add")
  let node = ir.apply(ir.apply(add, ir.integer(3)), ir.integer(4))
  cell.to_text(cell.editor(node)) |> should.equal("add(3)(4)")
}

pub fn let_editor_projects_definition_then_body_test() {
  // let x = 5
  // x
  let node = ir.let_("x", ir.integer(5), ir.variable("x"))
  cell.to_text(cell.editor(node)) |> should.equal("let x = 5\nx")
}

pub fn let_chain_renders_as_a_flat_block_test() {
  // A right-nested let chain needs no gathering logic: each Let contributes
  // one `let label = definition` line, so the block falls out structurally.
  let node =
    ir.let_(
      "x",
      ir.integer(5),
      ir.let_(
        "y",
        ir.apply(ir.builtin("int_add"), ir.variable("x")),
        ir.variable("y"),
      ),
    )
  cell.to_text(cell.editor(node))
  |> should.equal("let x = 5\nlet y = !int_add(x)\ny")
}

// --- the shared grammar-cell editor -----------------------------------------

pub fn grammar_cell_makes_editable_leaves_test() {
  // Variable, Integer and String are the M0 editable leaves: each becomes a
  // Property carrying its literal kind and current text.
  case cell.editor(ir.variable("n")) {
    cell.Property(lens) -> {
      lens.kind |> should.equal(cell.VarKind)
      lens.current |> should.equal("n")
      Nil
    }
    _ -> should.equal("Property", "expected a Property for a variable")
  }

  case cell.editor(ir.integer(42)) {
    cell.Property(lens) -> {
      lens.kind |> should.equal(cell.IntKind)
      lens.current |> should.equal("42")
      Nil
    }
    _ -> should.equal("Property", "expected a Property for an integer")
  }

  case cell.editor(ir.string("hi")) {
    cell.Property(lens) -> {
      lens.kind |> should.equal(cell.StrKind)
      lens.current |> should.equal("hi")
      Nil
    }
    _ -> should.equal("Property", "expected a Property for a string")
  }
}

pub fn grammar_cell_renders_other_leaves_as_constants_test() {
  // Builtins and the remaining leaves are Constants (no lens): the grammar
  // editor is one function, and only the three literal kinds are editable.
  cell.to_text(cell.editor(ir.builtin("int_add"))) |> should.equal("!int_add")
  cell.to_text(cell.editor(ir.empty())) |> should.equal("{}")
}

pub fn vacant_cell_is_its_own_role_test() {
  // LR2: the hole is a role, not a Constant wearing the name "vacant" - the
  // text a Variable could also wear, which is the injectivity break the
  // critic verified. It renders `?` and carries the path a fill replaces.
  case cell.editor(ir.vacant()) {
    cell.Vacant([]) -> Nil
    _ -> should.equal("Vacant", "expected the Vacant role at the empty path")
  }
  cell.to_text(cell.editor(ir.vacant())) |> should.equal("todo")
  // A hole is not an editable leaf: filling it is LR4's Edit.Replace, not a
  // lens parse, so it contributes no lens.
  cell.lenses(cell.editor(ir.vacant())) |> should.equal([])
}

// --- path threading ----------------------------------------------------------

pub fn property_lenses_carry_child_index_paths_test() {
  // Path convention: child indices from the root, ir.children order.
  //   Let("x", Lambda("y", Apply(Variable("y"), Integer(7))), Variable("x"))
  // The definition is child 0, the body is child 1. Inside the lambda, the
  // body is child 0; inside the apply, func is child 0 and argument is child 1.
  // So the two editable leaves are Variable("y") at [0, 0, 0] and Integer(7)
  // at [0, 0, 1]; the trailing Variable("x") is at [1].
  let node =
    ir.let_(
      "x",
      ir.lambda("y", ir.apply(ir.variable("y"), ir.integer(7))),
      ir.variable("x"),
    )
  let paths =
    cell.lenses(cell.editor(node))
    |> list.map(fn(lens) { lens.path })
  paths
  |> should.equal([[0, 0, 0], [0, 0, 1], [1]])
}

// --- the M0 signal: totality over the whole corpus --------------------------

pub fn editor_is_total_over_the_corpus_test() {
  // The kill-gate datum, as a test: `editor` is a pure, total function over
  // every representable corpus IR. If any node needed hand-written per-node
  // code (or if the dispatch missed a constructor), this would crash or render
  // an empty projection. It does neither: every representable program projects
  // to a non-empty cell tree.
  let representable =
    list.filter(programs, fn(entry) {
      let #(_, document) = entry
      case coverage.classify(document) {
        Ok(coverage.Representable) -> True
        _ -> False
      }
    })
  // Collect the programs whose projection came out empty; there must be none.
  // (No `not` prefix operator: `gleam format` splits it onto its own line and
  // the parser then reads it as an unknown variable - a format trap.)
  let empty_projections =
    list.filter(representable, fn(entry) {
      let #(_, document) = entry
      let assert Ok(tree) = coverage.decode(document)
      string.is_empty(cell.to_text(cell.editor(tree)))
    })
  empty_projections |> should.equal([])
  // 32 programs as of 2026-12-15, all representable (L0.1). A corpus change
  // regenerates the snapshot and moves this count with it.
  list.length(representable) |> should.equal(32)
}

pub fn corpus_projection_evidence_test() {
  // Print the projection of the core-node programs so the shape is captured as
  // evidence: a let chain (01_arith), a lambda + apply (03_identity) and a
  // let inside a lambda (06_let_block).
  list.each(programs, fn(entry) {
    let #(id, document) = entry
    case id {
      "small/01_arith" | "small/03_identity" | "small/06_let_block" -> {
        let assert Ok(tree) = coverage.decode(document)
        io.println("--- " <> id <> " ---")
        io.println(cell.to_text(cell.editor(tree)))
        Nil
      }
      _ -> Nil
    }
  })
  should.be_true(True)
}

pub fn every_corpus_leaf_path_resolves_test() {
  // A lens is only useful if its path points back at the IR. This is the L0.2
  // half of that check (the update function that walks the path is L0.3): for
  // every Property in every representable program, the path must resolve to a
  // node - it must never run off the tree.
  let runs_off =
    list.flat_map(programs, fn(entry) {
      let #(_, document) = entry
      case coverage.classify(document) {
        Ok(coverage.Representable) -> {
          let assert Ok(tree) = coverage.decode(document)
          let lens_paths =
            cell.lenses(cell.editor(tree))
            |> list.map(fn(lens) { lens.path })
          list.filter(lens_paths, fn(path) { fails(tree, path) })
        }
        _ -> []
      }
    })
  runs_off |> should.equal([])
}

// True when the path does NOT resolve - the negation is spelled with a case
// because `gleam format` splits a leading `not` onto its own line.
fn fails(node: ir.Node(Nil), path: List(Int)) -> Bool {
  case resolves(node, path) {
    True -> False
    False -> True
  }
}

// Walk a child-index path; True when every step lands on a node that has the
// child the path asks for. This mirrors the descent L0.3's update will use.
fn resolves(node: ir.Node(Nil), path: List(Int)) -> Bool {
  case path {
    [] -> True
    [step, ..rest] ->
      case child_at(ir.children(node), step) {
        Some(child) -> resolves(child, rest)
        None -> False
      }
  }
}

// The child at `index`, or None - the same walk weave's selection.gleam uses.
fn child_at(children: List(ir.Node(Nil)), index: Int) -> Option(ir.Node(Nil)) {
  case children {
    [] -> None
    [child, ..rest] ->
      case index {
        0 -> Some(child)
        _ -> child_at(rest, index - 1)
      }
  }
}

// --- LR2: to_text injectivity --------------------------------------------------

pub fn to_text_is_injective_over_the_corpus_test() {
  // No two structurally distinct IR nodes of the corpus render alike (LR2).
  // The break the critic verified: ir.Vacant rendered the text "vacant",
  // which ir.Variable("vacant") also rendered - a hole and a name were the
  // same characters. The Vacant role renders "todo" (reserved, so no name
  // can wear it); this property is the gate
  // that says no other pair hides in the corpus.
  let collisions =
    list.flat_map(programs, fn(entry) {
      let #(id, document) = entry
      case coverage.classify(document) {
        Ok(coverage.Representable) -> {
          let assert Ok(tree) = coverage.decode(document)
          collisions_for(id, tree)
        }
        _ -> []
      }
    })
  collisions |> should.equal([])
}

// The collisions inside one program: every rendered text must be held by at
// most one distinct node. The same node appearing twice in one program is
// not a collision - it is one node rendered once per occurrence.
fn collisions_for(id: String, tree: ir.Node(Nil)) -> List(String) {
  let #(_, collisions) =
    list.fold(all_nodes(tree), #(dict.new(), []), fn(acc, node) {
      let #(seen, found) = acc
      let rendered = cell.to_text(cell.editor(node))
      case dict.get(seen, rendered) {
        Error(Nil) -> #(dict.insert(seen, rendered, node), found)
        Ok(previous) if previous == node -> #(seen, found)
        Ok(previous) -> #(seen, [
          describe(previous)
            <> " and "
            <> describe(node)
            <> " render alike: "
            <> string.inspect(rendered),
          ..found
        ])
      }
    })
  list.map(collisions, fn(collision) { id <> ": " <> collision })
}

// The node and every descendant, pre-order.
fn all_nodes(node: ir.Node(Nil)) -> List(ir.Node(Nil)) {
  [node, ..list.flat_map(ir.children(node), all_nodes)]
}

// Name a node's constructor for the collision report. Total over the
// grammar: a collision must say what collided.
fn describe(node: ir.Node(Nil)) -> String {
  case node {
    #(ir.Variable(label), _) -> "Variable(" <> label <> ")"
    #(ir.Lambda(label, _), _) -> "Lambda(" <> label <> ")"
    #(ir.Apply(_, _), _) -> "Apply"
    #(ir.Let(label, _, _), _) -> "Let(" <> label <> ")"
    #(ir.Binary(_), _) -> "Binary"
    #(ir.Integer(value), _) -> "Integer(" <> int.to_string(value) <> ")"
    #(ir.String(value), _) -> "String(" <> string.inspect(value) <> ")"
    #(ir.Tail, _) -> "Tail"
    #(ir.Cons, _) -> "Cons"
    #(ir.Vacant, _) -> "Vacant"
    #(ir.Empty, _) -> "Empty"
    #(ir.Extend(label), _) -> "Extend(" <> label <> ")"
    #(ir.Select(label), _) -> "Select(" <> label <> ")"
    #(ir.Overwrite(label), _) -> "Overwrite(" <> label <> ")"
    #(ir.Tag(label), _) -> "Tag(" <> label <> ")"
    #(ir.Case(label), _) -> "Case(" <> label <> ")"
    #(ir.NoCases, _) -> "NoCases"
    #(ir.Perform(label), _) -> "Perform(" <> label <> ")"
    #(ir.Handle(label), _) -> "Handle(" <> label <> ")"
    #(ir.Builtin(identifier), _) -> "Builtin(" <> identifier <> ")"
    #(ir.Reference(_), _) -> "Reference"
  }
}
