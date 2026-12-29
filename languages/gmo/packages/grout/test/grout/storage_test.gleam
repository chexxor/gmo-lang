//// V6 storage — the save/load cycle's evidence. The property under test is
//// LR6, `open(encode(x)) == x`, over every shape the editor can hold:
////
////   - the 32 corpus programs (the plan's clause: "V6 reuses encode/open;
////     it does not build them" — the reuse is only as good as the cycle);
////   - the signal document (V5's `let x = todo` + application — a holey
////     program the editor builds toward);
////   - the root hole (the seed every build starts from);
////   - holey shapes in every slot (root, argument, definition, lambda body,
////     record member, list element);
////   - the load posture (`load_state`: initial()'s posture, ephemeral fields
////     empty — review B2 consequence 1: save writes IR only);
////   - the refusals (a text that is not a document; a document that does not
////     project — a Binary root, the projection's own boundary).
////
//// Document equality is `document.encode` string equality — the storage
//// cycle's own comparison — with the structural `==` beside it where the
//// shapes are simple (the IR tree carries no dicts; both runtimes compare
//// structurally).

import eyg/ir/document
import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/bit_array
import gleam/dict
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import grout/commands.{MoveNext, apply, initial}
import grout/corpus_snapshot.{programs}
import grout/cursor.{Sel}
import grout/history.{History}
import grout/storage.{NotADocument, Unprojectable}

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn round_trips(name: String, doc: ir.Node(Nil)) {
  // The cycle: save -> load -> the same document, by the cycle's own
  // comparison and by structural equality. (`panic as` takes a literal —
  // the name goes to the log beside it.)
  let saved = storage.save(doc)
  case storage.load(saved) {
    Ok(reloaded) ->
      case storage.save(reloaded) == saved {
        True ->
          case reloaded == doc {
            True -> should.be_true(True)
            False -> {
              io.println("storage: structural round trip failed: " <> name)
              panic as "structural round trip"
            }
          }
        False -> {
          io.println("storage: encode round trip failed: " <> name)
          panic as "encode round trip"
        }
      }
    Error(_) -> {
      io.println("storage: load failed: " <> name)
      panic as "load"
    }
  }
}

pub fn corpus_round_trip_test() {
  // All 32 corpus programs — the benchmark corpus the whole plan is measured
  // against. The cycle is total over them: every program saves, loads and
  // comes back the same.
  list.each(programs, fn(entry) {
    let #(name, text) = entry
    let doc = corpus_ir(text)
    round_trips(name, doc)
  })
}

pub fn signal_document_round_trips_test() {
  // V5's signal document: the holey program the editor's evaluation panel
  // stops at. It is a document like any other — the hole rides in the IR.
  round_trips("signal", corpus_ir("let x = todo\n!int_add(x, 1)"))
}

pub fn root_hole_round_trips_test() {
  // The seed every build starts from (LR3): the single Vacant root.
  let seed = initial().doc
  round_trips("root hole", seed)
  // And the toolchain's own seed agrees.
  document.new() |> should.equal(seed)
}

pub fn holey_shapes_round_trip_test() {
  // A hole in every slot the editor fills: root, argument, definition,
  // lambda body, record member, list element.
  round_trips("root hole alone", corpus_ir("todo"))
  round_trips("argument hole", corpus_ir("!int_add(todo, 1)"))
  round_trips("definition hole", corpus_ir("let x = todo\nx"))
  round_trips("lambda body hole", corpus_ir("(x) -> { todo }"))
  round_trips("record member hole", corpus_ir("{name: todo}"))
  round_trips("list element hole", corpus_ir("[1, todo]"))
}

pub fn load_state_posture_test() {
  // A loaded document opens at initial()'s posture: the cursor on the first
  // shard, every ephemeral field empty (review B2 consequence 1 — save
  // writes IR only; the session is not the document).
  let doc = corpus_ir("let x = !int_add(1, 2)\nx")
  let saved = storage.save(doc)
  let assert Ok(state) = storage.load_state(saved)
  storage.save(state.doc) |> should.equal(saved)
  state.sel |> should.equal(Sel(anchor: 0, focus: 0))
  state.token |> should.equal("")
  state.backpack |> should.equal(None)
  dict.is_empty(state.membranes) |> should.equal(True)
  // The history is empty: a load is not an edit, and undo does not reach
  // back before the load.
  let assert History(undo: [], redo: []) = state.history
  should.be_true(True)
}

pub fn load_state_is_drivable_test() {
  // The loaded state is a state the surface drives: the next command lands.
  let doc = corpus_ir("let x = 1\nx")
  let assert Ok(state) = storage.load_state(storage.save(doc))
  let assert Ok(moved) = apply(state, MoveNext)
  moved.sel.focus |> should.equal(state.sel.focus + 1)
}

pub fn garbage_text_refuses_test() {
  // A text that is not a document refuses — honestly, never a silent
  // fallback (document.open's own reading: a toolchain change to investigate).
  let assert Error(NotADocument) = storage.load("this is not a document")
  let assert Error(NotADocument) = storage.load("")
  let assert Error(NotADocument) = storage.load_state("neither is this")
}

pub fn unprojectable_document_refuses_test() {
  // A document that decodes but does not project refuses at load: a Binary
  // root is the projection's own boundary (`Unrepresentable`), and a state
  // the surface cannot see is not a state to open.
  let binary_root = ir.binary(bit_array.from_string("raw"))
  let saved = storage.save(binary_root)
  // The cycle carries it (encode is total — every constructor has a tag)...
  let assert Ok(reloaded) = storage.load(saved)
  reloaded |> should.equal(binary_root)
  // ...but the editor refuses to open it.
  case storage.load_state(saved) {
    Error(Unprojectable(what)) -> should.be_true(string.length(what) > 0)
    _ -> panic as "expected an Unprojectable refusal"
  }
}

pub fn save_of_every_corpus_program_is_loadable_test() {
  // The save side is total: every corpus program saves to text that loads
  // back — the `.eyg.json` shape a session writes is the shape the toolchain
  // reads (the cycle's one direction, over the whole corpus).
  list.each(programs, fn(entry) {
    let #(name, text) = entry
    let saved = storage.save(corpus_ir(text))
    case storage.load(saved) {
      Ok(_) -> should.be_true(True)
      Error(_) -> {
        io.println("storage: save not loadable: " <> name)
        panic as "save not loadable"
      }
    }
  })
}
