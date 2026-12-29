//// The result panel's evidence (grout.md §8 V5; the O-G3 ruling's option A).
////
//// The signal: `let x = todo -> !int_add(x, 1)` (the corpus spelling:
//// `let x = todo\n!int_add(x, 1)`) shows a meaningful stop reason — not a
//// raw error — with the stop location and the partial result; a filled
//// program evaluates unchanged.
////
//// The kill rule's datum, pinned: the break from a hole carries the meta of
//// the node that broke — `Nil` in grout's document, so no position — which
//// is why the stop location is attributed by the hole count. If the
//// interpreter ever gives the break a position, `break_carries_no_position_
//// datum_test` fails and the attribution upgrades with it.

import eyg/interpreter/break
import eyg/interpreter/expression
import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import grout/corpus_snapshot
import grout/create
import grout/result.{
  Completed, Failed, OneOfMany, Stopped, TheHole, Unattributed,
}
import holes/document

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

// ---------------------------------------------------------------------------
// The signal: a meaningful stop, not a raw error
// ---------------------------------------------------------------------------

pub fn signal_stop_test() {
  // The plan's own signal example (grout.md §8 V5): the run stops at the
  // hole with the interpreter's vocabulary, at the hole's path, naming the
  // frame the break's stack holds — and the partial result is honest: the
  // run stopped before any binding.
  let doc = corpus_ir("let x = todo\n!int_add(x, 1)")
  let assert Stopped(stop) = result.run(doc)
  should.equal(stop.reason, "tried to run a todo")
  should.equal(
    stop.hint,
    "replace the todo with an expression before running the program",
  )
  should.equal(stop.location, TheHole([0]))
  should.equal(stop.context, "the definition of x")
  should.equal(stop.partial, [])
}

pub fn partial_result_test() {
  // The binding the run established before the stop IS the partial result:
  // `x = 1` was bound when the hole in the body broke the run.
  let doc = corpus_ir("let x = 1\n!int_add(x, todo)")
  let assert Stopped(stop) = result.run(doc)
  should.equal(stop.partial, [#("x", "1")])
  should.equal(stop.location, TheHole([1, 1]))
  should.equal(stop.context, "a call")
}

pub fn many_holes_test() {
  // Several holes: the break carries no position that names which (the kill
  // rule's datum), so the panel reports the count and the frame rather than
  // guess a path — the recorded boundary.
  let doc = corpus_ir("!int_add(todo, todo)")
  let assert Stopped(stop) = result.run(doc)
  should.equal(stop.location, OneOfMany(2))
  should.equal(stop.context, "a call")
}

pub fn root_hole_test() {
  // The empty document: one root hole, the whole program owed. The run stops
  // there — the panel names the stop, it is not "no value".
  let panel = result.run(create.seed())
  let assert Stopped(stop) = panel
  should.equal(stop.location, TheHole([]))
  should.equal(stop.context, "")
  should.equal(stop.partial, [])
}

pub fn filled_evaluates_unchanged_test() {
  // The signal program, filled: the same pipeline entry, the value the
  // program computes. Evaluation is unchanged by V5 — the interpreter was
  // not touched (option A's no-language-change clause).
  let doc = corpus_ir("let x = 1\n!int_add(x, 1)")
  let assert Completed(value) = result.run(doc)
  should.equal(value, "2")
}

pub fn fill_then_run_test() {
  // The V4+V5 round: the signal document's hole filled with the term the
  // position requires — the run completes with the value. Fill-and-resume is
  // out of scope (the ruling); fill-then-run is what the editor offers.
  let doc = corpus_ir("let x = todo\n!int_add(x, 1)")
  let assert Ok(filled) = document.fill(doc, [0], #(ir.Integer(41), Nil))
  let assert Completed(value) = result.run(filled)
  should.equal(value, "42")
}

// ---------------------------------------------------------------------------
// The other stops, named the same way
// ---------------------------------------------------------------------------

pub fn other_break_named_test() {
  // A stop that is not a hole, named the way the interpreter's reports name
  // it — the LR-L2 posture: never a raw error.
  let doc = corpus_ir("!int_add(x, 1)")
  let assert Failed(failure) = result.run(doc)
  should.equal(failure.reason, "variable undefined: x")
  should.equal(
    failure.hint,
    "check the variable name or add a `let` binding before it is used",
  )
}

pub fn render_test() {
  // The rendered text is the headless surface's output: the stop location,
  // the reason and the frame all read off it.
  let doc = corpus_ir("let x = todo\n!int_add(x, 1)")
  let text = result.render(result.run(doc))
  should.be_true(string.contains(text, "tried to run a todo"))
  should.be_true(string.contains(text, "the hole at 0"))
  should.be_true(string.contains(text, "the definition of x"))
  should.be_true(string.contains(text, "(none yet"))
}

// ---------------------------------------------------------------------------
// The kill rule's datum, pinned
// ---------------------------------------------------------------------------

pub fn break_carries_no_position_datum_test() {
  // The datum the kill rule (grout.md §8 V5) was written against: the break
  // from a hole carries the node's meta — Nil in grout's document — so it
  // carries no position that maps back to a hole. Pinned: an interpreter
  // that starts carrying a position fails here, and the stop-location
  // attribution upgrades with it.
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Error(#(break.Vacant, meta, _env, _stack)) =
    expression.execute(doc, [])
  should.equal(meta, Nil)
}

// ---------------------------------------------------------------------------
// The corpus sweep: every program's panel is well-formed
// ---------------------------------------------------------------------------

pub fn corpus_sweep_test() {
  // Every corpus program runs through the panel. The structural assertion:
  // every panel is well-formed — a value, or a stop/failure with a non-empty
  // reason and hint, never an unattributed stop. The counts are evidence for
  // the Review entry (printed, like V4's sweep — a measured claim the team
  // can re-run, not a memory).
  //
  // Parse failures are violations, not crashes: the corpus is known to parse
  // (V4's sweep: 0 parse failures), and a corpus change that breaks parsing
  // must read as a count that does not match.
  let docs =
    list.filter_map(corpus_snapshot.programs, fn(entry) {
      let #(name, text) = entry
      case cst.parse(text) {
        Ok(parsed) ->
          case cst.to_ir(parsed) {
            Some(node) -> Ok(#(name, ir.clear_annotation(node)))
            None -> Error(Nil)
          }
        Error(_) -> Error(Nil)
      }
    })
  should.equal(list.length(docs), list.length(corpus_snapshot.programs))

  let panels =
    list.map(docs, fn(entry) {
      let #(name, doc) = entry
      #(name, result.run(doc))
    })

  // The violations: an empty rendering, an empty reason or hint, a stop the
  // walk cannot attribute. Empty list = every panel well-formed.
  let violations =
    list.fold(panels, [], fn(acc, entry) {
      let #(name, panel) = entry
      case panel {
        Completed(value) ->
          case string.length(value) > 0 {
            True -> acc
            False -> [name <> ": a completed panel rendered empty", ..acc]
          }
        Stopped(stop) ->
          case stop.location {
            Unattributed -> [
              name <> ": a stop could not attribute its hole",
              ..acc
            ]
            TheHole(_) | OneOfMany(_) ->
              case
                string.length(stop.reason) > 0,
                string.length(stop.hint) > 0
              {
                True, True -> acc
                False, _ -> [name <> ": a stop carried no reason", ..acc]
                _, False -> [name <> ": a stop carried no hint", ..acc]
              }
          }
        Failed(failure) ->
          case
            string.length(failure.reason) > 0 && string.length(failure.hint) > 0
          {
            True -> acc
            False -> [name <> ": a failure carried no reason or hint", ..acc]
          }
      }
    })
  should.equal(violations, [])

  let #(completed, stopped, failed) =
    list.fold(panels, #(0, 0, 0), fn(acc, entry) {
      let #(c, s, f) = acc
      case entry.1 {
        Completed(_) -> #(c + 1, s, f)
        Stopped(_) -> #(c, s + 1, f)
        Failed(_) -> #(c, s, f + 1)
      }
    })
  io.println("V5 result panel over the corpus")
  io.println("  completed: " <> int.to_string(completed))
  io.println("  stopped:   " <> int.to_string(stopped))
  io.println("  failed:    " <> int.to_string(failed))

  // The corpus's runnable programs run, and its holey program (small/09_hole)
  // stops at its hole: the panel is exercised on both sides of the break.
  list.any(panels, fn(entry) {
    case entry.1 {
      Completed(_) -> True
      Stopped(_) | Failed(_) -> False
    }
  })
  |> should.be_true()
  list.any(panels, fn(entry) {
    case entry.1 {
      Stopped(_) -> True
      Completed(_) | Failed(_) -> False
    }
  })
  |> should.be_true()
}

// ---------------------------------------------------------------------------
// Round 4, Milestone 3 — the stepper over the materialized trace (plan §3a):
// step/pause/resume is a cursor; the filter is by node path; a broken run
// has no trace.
// ---------------------------------------------------------------------------

pub fn stepper_steps_through_trace_test() {
  let doc = corpus_ir("let x = 1\nx")
  let start = result.stepper(doc)
  should.be_true(start.entries != [])
  start.shown |> should.equal(0)
  result.current(start) |> should.equal(None)
  let stepped = result.step_forward(start)
  stepped.shown |> should.equal(1)
  result.current(stepped)
  |> should.equal(Some(list.first(start.entries) |> should_be_some))
  let back = result.step_backward(stepped)
  back |> should.equal(start)
  let restarted = result.restart(stepped)
  restarted |> should.equal(start)
}

fn should_be_some(result: Result(a, b)) -> a {
  let assert Ok(value) = result
  value
}

pub fn stepper_steps_at_filters_by_path_test() {
  let doc = corpus_ir("let x = 1\nx")
  let at_definition = result.steps_at(result.stepper(doc), [0])
  should.be_true(at_definition != [])
  list.all(at_definition, fn(entry) { entry.path == [0] })
  |> should.equal(True)
  list.any(at_definition, fn(entry) { entry.value == "1" })
  |> should.equal(True)
}

pub fn stepper_broken_run_has_no_trace_test() {
  let doc = corpus_ir("todo")
  let start = result.stepper(doc)
  start.entries |> should.equal([])
  render_stepper_text(start)
  |> should.equal("stepper: no trace (the run broke — see the result panel)")
  result.step_forward(start) |> should.equal(start)
}

fn render_stepper_text(stepper: result.Stepper) -> String {
  result.render_stepper(stepper)
}
