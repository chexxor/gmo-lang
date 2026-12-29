//// The V4 reanalysis ceiling (grout.md §8 V4 accept — "reanalysis runs at
//// edit-end, debounced, and the ceiling is ≤16 ms on the medium tier"). The
//// reanalysis unit is the full edit-end pass: source text -> IR -> expect map
//// (the ONE checker, once). Protocol per editors/perf: warm (one discarded
//// pass), then N measured passes, slowest-of-N, wall time.
////
//// The numbers this prints are the V4 Review entry's perf evidence, and the
//// probe STAYS in the suite so the claim stays re-runnable (governance note
//// 1: a measured claim the team cannot re-run is a memory, not evidence).
//// It asserts no timing — a ceiling assertion under an arbitrary host load
//// would fail the gate on the load, not on the ceiling; the structural claim
//// (every medium program reanalyses: parses and checks) is asserted, the
//// wall numbers are read from the printed slowest-of-N.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import grout/corpus_snapshot.{programs}
import grout/expect

@external(erlang, "grout_v4_timer_ffi", "now_ms")
@external(javascript, "./v4_timer.mjs", "now_ms")
fn now_ms() -> Float

const measured_passes = 20

pub fn reanalysis_probe_test() {
  let mediums =
    list.filter(programs, fn(entry) {
      let #(name, _) = entry
      string.starts_with(name, "medium/")
    })
  io.println(
    "V4 reanalysis — medium tier, slowest of "
    <> int.to_string(measured_passes)
    <> " measured passes, wall ms",
  )
  list.each(mediums, fn(entry) {
    let #(name, source) = entry
    // Warm: one discarded pass (the JIT compiles parse/check during it). Its
    // verdict is the structural claim: every medium program reanalyseds —
    // parses, projects to IR, and checks. The TIMING claim is read from the
    // printed slowest-of-N: a ceiling assertion under an arbitrary host load
    // would fail the gate on the load, not on the ceiling.
    let verdict = reanalyze(source)
    should.be_true(verdict >= 0)
    let slowest = go_worst(source, 0, measured_passes, 0.0)
    io.println(
      "REANALYSIS " <> name <> " slowest=" <> float_to_string(slowest) <> " ms",
    )
  })
}

/// The reanalysis unit: text -> IR -> expect map. The verdict count rides out
/// so the work cannot be optimised away.
fn reanalyze(source: String) -> Int {
  case cst.parse(source) {
    Error(_) -> -1
    Ok(parsed) ->
      case cst.to_ir(parsed) {
        None -> -1
        Some(node) ->
          case expect.expect_all(ir.clear_annotation(node)) {
            Ok(expectations) -> list.length(expectations)
            Error(_) -> -2
          }
      }
  }
}

fn go_worst(source: String, i: Int, n: Int, worst: Float) -> Float {
  case i >= n {
    True -> worst
    False -> {
      let t0 = now_ms()
      let _ = reanalyze(source)
      let elapsed = now_ms() -. t0
      go_worst(source, i + 1, n, float.max(worst, elapsed))
    }
  }
}

fn float_to_string(x: Float) -> String {
  float.to_string(x)
}
