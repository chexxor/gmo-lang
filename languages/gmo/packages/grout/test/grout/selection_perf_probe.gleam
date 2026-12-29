//// Selection perf probe (2026-12-25): the cost of *selecting a new node*
//// — one MoveNext — decomposed, slowest-of-10, wall ms, printed not
//// asserted (the V6 protocol: a ceiling under host load fails the gate
//// on the load, not on the ceiling).
////
//// Phases per program:
////   project  — projection.project(doc): the full IR→text rebuild that
////              `commands.apply` runs on EVERY command, motions included;
////   cursor   — cursor.next over already-projected shards (the pure step);
////   caretcol — cursor.caret_column over the whole projected text
////              (guided() calls it on every motion);
////   motion   — apply(state, MoveNext) end to end: project + next +
////              guided + caret_column.
////
//// If motion ≈ project + caretcol, the step itself is free and the
//// selection cost is the rebuild the motion pays for a document that
//// did not change — the Hazel shape (select over a cached layout).

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleeunit/should
import grout/backpack
import grout/commands.{MoveNext, State, apply}
import grout/corpus_snapshot.{programs}
import grout/cursor.{Sel, caret_column, next}
import grout/history
import grout/membrane
import grout/probe
import grout/projection.{project}

@external(erlang, "grout_v4_timer_ffi", "now_ms")
@external(javascript, "./v4_timer.mjs", "now_ms")
fn now_ms() -> Float

const measured_passes = 10

pub fn selection_perf_probe_test() {
  list.map(programs, fn(entry) {
    let #(name, source) = entry
    let assert Ok(parsed) = cst.parse(source)
    let assert Some(node) = cst.to_ir(parsed)
    let doc = ir.clear_annotation(node)
    let assert Ok(projected) = project(doc)
    let shards = projected.shards
    let text = projected.text
    let state =
      State(
        doc: doc,
        sel: Sel(anchor: 0, focus: 0),
        token: "",
        backpack: backpack.empty(),
        membranes: membrane.empty(),
        history: history.empty(),
        probes: probe.empty(),
        caret: 0,
        edit: None,
        target_col: 0,
        layout: None,
      )
    // Warm: one discarded pass over every phase (JIT); structural claims.
    // The motion phase times apply from the WARMED state — the state a
    // real session holds after its first command, whose layout cache is
    // populated. Timing from the fresh state would re-measure the first
    // projection, which is not what a selection pays.
    let _ = project(doc)
    should.be_true(shards != [])
    let assert Ok(warmed) = apply(state, MoveNext)
    let worst_p =
      slowest(measured_passes, fn() {
        let _ = project(doc)
        Nil
      })
    let worst_c =
      slowest(measured_passes, fn() {
        let _ = next(shards, Sel(anchor: 0, focus: 0))
        Nil
      })
    let worst_k =
      slowest(measured_passes, fn() {
        let _ = caret_column(text, shards, Sel(anchor: 0, focus: 0), 0)
        Nil
      })
    let worst_m =
      slowest(measured_passes, fn() {
        let _ = apply(warmed, MoveNext)
        Nil
      })
    io.println(
      "SEL-PERF "
      <> name
      <> " project="
      <> float.to_string(worst_p)
      <> " cursor="
      <> float.to_string(worst_c)
      <> " caretcol="
      <> float.to_string(worst_k)
      <> " motion="
      <> float.to_string(worst_m)
      <> " ms (slowest of "
      <> int.to_string(measured_passes)
      <> ", shards="
      <> int.to_string(list.length(shards))
      <> ")",
    )
  })
}

fn slowest(passes: Int, run: fn() -> Nil) -> Float {
  go_slowest(passes, run, 0.0)
}

fn go_slowest(passes: Int, run: fn() -> Nil, worst: Float) -> Float {
  case passes <= 0 {
    True -> worst
    False -> {
      let t0 = now_ms()
      let _ = run()
      go_slowest(passes - 1, run, float.max(worst, now_ms() -. t0))
    }
  }
}
