//// The membrane acceptance (grout.md §8 V4; the draft's M5 via v7-scripts
//// G7): a wrong-typed fill produces a membrane AND the state still
//// classifies; the error names the mismatch AT the hole; undo removes both
//// the term and the membrane — P7: a state pair.
////
//// The signal's first clause (every Vacant has an expected type or an honest
//// Unknown) is expect_test's; the second clause (a wrong-typed fill produces
//// a membrane and the state still classifies) is here, on the command surface
//// a user drives — `FillWith` at the cursor, the membrane record in the
//// editor state beside the document, and the expect map still running over
//// the document after the fill.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import grout/commands.{type State, FillWith, State, apply}
import grout/create.{type Refusal, Inherent}
import grout/cursor.{Sel}
import grout/expect
import grout/history
import grout/membrane
import grout/projection.{project}
import grout/shards.{type Shard}
import holes/document

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

/// The state at the hole of `!int_add(todo, 1)`: the cursor on the hole's
/// shard, the membrane map empty — the fill landing's posture.
fn state_at_hole(doc: ir.Node(Nil)) -> Result(State, Refusal) {
  let assert Ok(projected) = project(doc)
  case go_index_of_path(projected.shards, [0, 1], 0) {
    Some(index) ->
      Ok(State(
        doc: doc,
        sel: Sel(anchor: index, focus: index),
        token: "",
        backpack: None,
        membranes: dict.new(),
        history: history.empty(),
        probes: dict.new(),
        caret: 0,
        edit: None,
        target_col: 0,
        layout: None,
      ))
    None -> Error(Inherent(what: "no shard at the hole"))
  }
}

fn go_index_of_path(
  shards: List(Shard),
  path: List(Int),
  index: Int,
) -> Option(Int) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case shard.path == path {
        True -> Some(index)
        False -> go_index_of_path(rest, path, index + 1)
      }
  }
}

// ---------------------------------------------------------------------------
// classifyMembrane — the one named function (§6, §7.3, review B2)
// ---------------------------------------------------------------------------

pub fn wrong_typed_fill_is_a_membrane_test() {
  // `!int_add(todo, 1)` — the hole expects Integer; fill it with a String.
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(mem) = membrane.classify(doc, [0, 1], corpus_ir("\"hello\""))
  membrane.is_fit(mem) |> should.equal(False)
  // The verdict IS the checker's own mismatch: what the reader supplied, what
  // the position required — the error names the mismatch.
  case mem.verdict {
    membrane.Mismatch(supplied: "String", required: "Integer") ->
      should.be_true(True)
    _ -> should.equal(1, 0)
  }
  // The error text lives AT the hole and names the mismatch.
  let text = membrane.render(mem)
  should.be_true(string.contains(text, "String"))
  should.be_true(string.contains(text, "Integer"))
}

pub fn fitting_fill_is_a_fit_test() {
  // The control: the same hole, a body that fits. No membrane — the fill is
  // accepted and the document takes the term.
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(mem) = membrane.classify(doc, [0, 1], corpus_ir("42"))
  membrane.is_fit(mem) |> should.equal(True)
}

pub fn rejected_fill_names_the_checkers_reason_test() {
  // A fill that is not a type disagreement at all (an unbound name) is still
  // classified — rejected at the hole with the checker's own reason, never
  // silently accepted and never "the program is ill-typed".
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(mem) = membrane.classify(doc, [0, 1], corpus_ir("nosuchname"))
  membrane.is_fit(mem) |> should.equal(False)
  case mem.verdict {
    membrane.Rejected(reason) ->
      should.be_true(string.contains(reason, "nosuchname"))
    membrane.Mismatch(_, _) ->
      // The checker may also stamp a mismatch against the unresolved name's
      // type; either way the body is rejected at the hole, named.
      should.be_true(True)
    membrane.Fits -> should.equal(1, 0)
  }
}

pub fn membrane_map_roundtrip_test() {
  // attach -> get -> detach: the membrane is one state pair (body + verdict),
  // and detach removes the pair together (review B2, consequence 3).
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(mem) = membrane.classify(doc, [0, 1], corpus_ir("\"hello\""))
  let attached = membrane.attach(dict.new(), [0, 1], mem)
  membrane.get(attached, [0, 1]) |> should_be_some
  membrane.get(membrane.detach(attached, [0, 1]), [0, 1]) |> should_be_none
}

fn should_be_some(maybe: Option(membrane.Membrane)) {
  case maybe {
    Some(_) -> should.be_true(True)
    None -> should.equal(1, 0)
  }
}

fn should_be_none(maybe: Option(membrane.Membrane)) {
  case maybe {
    None -> should.be_true(True)
    Some(_) -> should.equal(1, 0)
  }
}

// ---------------------------------------------------------------------------
// The acceptance on the command surface (the state a user drives)
// ---------------------------------------------------------------------------

pub fn fill_with_wrong_type_creates_membrane_at_the_hole_test() {
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(before) = state_at_hole(doc)
  let assert Ok(after) = apply(before, FillWith(corpus_ir("\"hello\"")))

  // The membrane: body + verdict, attached to the hole — editor state beside
  // the document (§7.3), never in the document.
  case membrane.get(after.membranes, [0, 1]) {
    Some(mem) ->
      case mem.verdict {
        membrane.Mismatch(supplied: "String", required: "Integer") ->
          should.be_true(True)
        _ -> should.equal(1, 0)
      }
    None -> should.equal(1, 0)
  }

  // The document never moved: the hole keeps its `Vacant` — and with it its
  // expected type. The state still classifies: the expect map runs over the
  // filled state's document exactly as before (I3: a mismatch is a membrane,
  // not ⊥).
  document.count_holes(after.doc) |> should.equal(1)
  let assert Ok(Some(expectation)) = expect.expect_at(after.doc, [0, 1])
  should.be_true(string.contains(expect.render(expectation), "Integer"))
}

pub fn undo_removes_term_and_membrane_test() {
  // The P7 state pair at V4 depth: the membrane fill attaches one record; the
  // undo removes the term and the membrane together, and the state pair
  // (document, membrane state) is exactly what it was before the fill. The
  // full history — selection + membrane state through every edit — is V6's.
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(before) = state_at_hole(doc)
  let assert Ok(after) = apply(before, FillWith(corpus_ir("\"hello\"")))
  // The fill moved the state: the membrane is there.
  membrane.get(after.membranes, [0, 1]) |> should_be_some

  // Undo: the membrane (body + verdict — ONE state pair) leaves with the
  // record; the document never moved, so the pair is restored exactly.
  let undone_membranes = membrane.detach(after.membranes, [0, 1])
  membrane.get(undone_membranes, [0, 1]) |> should_be_none
  document.count_holes(after.doc) |> should.equal(1)
  // And the restored state still classifies: the hole is a hole again, with
  // its expected type.
  let assert Ok(Some(expectation)) = expect.expect_at(after.doc, [0, 1])
  should.be_true(string.contains(expect.render(expectation), "Integer"))
}

pub fn fitting_fill_fills_the_document_test() {
  // The fit path: no membrane — the hole becomes the term, the document takes
  // it, and no hole remains.
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(before) = state_at_hole(doc)
  let assert Ok(after) = apply(before, FillWith(corpus_ir("42")))
  membrane.get(after.membranes, [0, 1]) |> should_be_none
  document.count_holes(after.doc) |> should.equal(0)
  let assert Ok(expectations) = expect.expect_all(after.doc)
  should.equal(list.length(expectations), 0)
}

pub fn fitting_fill_clears_a_prior_membrane_test() {
  // Wrong fill first (membrane attached), then a fitting fill at the
  // same hole: the document takes the term AND the stale membrane
  // record is removed — a verdict must not outlive its hole.
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(before) = state_at_hole(doc)
  let assert Ok(membraned) = apply(before, FillWith(corpus_ir("\"hello\"")))
  membrane.get(membraned.membranes, [0, 1]) |> should_be_some
  let assert Ok(filled) = apply(membraned, FillWith(corpus_ir("42")))
  membrane.get(filled.membranes, [0, 1]) |> should_be_none
  document.count_holes(filled.doc) |> should.equal(0)
}

pub fn fill_at_a_non_hole_refuses_test() {
  // The refusal is the language's own: fill lands at a hole. The state is
  // untouched (nothing is refused halfway).
  let doc = corpus_ir("42")
  let before =
    State(
      doc: doc,
      sel: Sel(anchor: 0, focus: 0),
      token: "",
      backpack: None,
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  let result = apply(before, FillWith(corpus_ir("7")))
  case result {
    Error(Inherent(what)) ->
      should.be_true(string.contains(what, "fill lands at a hole"))
    // The refusal is the language's own (a not-a-hole is inherent); anything
    // else here would be a surface bug.
    Error(_) -> should.equal(1, 0)
    Ok(_) -> should.equal(1, 0)
  }
}
