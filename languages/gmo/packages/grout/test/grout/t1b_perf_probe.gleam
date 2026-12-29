//// T1B perf gate (plan §1): is the second, all-node type map affordable?
////
//// Measures, per corpus program, the slowest-of-10 wall time of
//// `expect.expect_all` (holes only) against `expect.expect_all_with_types`
//// (holes + every node, ONE infer.check run each) — the v6_perf_probe
//// protocol (warm pass discarded, slowest-of-10, printed, not asserted: a
//// ceiling assertion under host load would fail the gate on the load, not
//// on the ceiling). The reading is recorded in the T1B Review entry; if
//// the combined walk crosses the V6 kill line (32 ms medium worst), T1B
//// stops and T1A-only stands.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{Some}
import gleam/string
import gleeunit/should
import grout/corpus_snapshot.{programs}
import grout/expect

@external(erlang, "grout_v4_timer_ffi", "now_ms")
@external(javascript, "./v4_timer.mjs", "now_ms")
fn now_ms() -> Float

const measured_passes = 10

pub fn t1b_perf_probe_test() {
  let results =
    list.map(programs, fn(entry) {
      let #(name, source) = entry
      let assert Ok(parsed) = cst.parse(source)
      let assert Some(node) = cst.to_ir(parsed)
      let doc = ir.clear_annotation(node)
      // Warm: one discarded pass (JIT); also the structural claim. The
      // realistic/ tier hits the import Lookup boundary (pure context) —
      // skip timing (zero sentinel), exactly as v6_perf_probe does.
      case expect.expect_all(doc) {
        Error(_) -> #(name, 0.0, 0.0)
        Ok(_) -> {
          let assert Ok(#(holes, types)) = expect.expect_all_with_types(doc)
          should.be_true(types != [])
          // The combined walk must classify every hole exactly as expect_all.
          let assert Ok(holes_only) = expect.expect_all(doc)
          should.equal(list.length(holes), list.length(holes_only))
          let worst_holes =
            slowest(measured_passes, fn() {
              let _ = expect.expect_all(doc)
              Nil
            })
          let worst_combined =
            slowest(measured_passes, fn() {
              let _ = expect.expect_all_with_types(doc)
              Nil
            })
          io.println(
            "T1B-PERF "
            <> name
            <> " holes="
            <> float.to_string(worst_holes)
            <> " combined="
            <> float.to_string(worst_combined)
            <> " ms (slowest of "
            <> int.to_string(measured_passes)
            <> ", nodes="
            <> int.to_string(list.length(types))
            <> ")",
          )
          #(name, worst_holes, worst_combined)
        }
      }
    })
  let medium_worst =
    list.fold(results, 0.0, fn(acc, result) {
      let #(name, _, combined) = result
      case string.starts_with(name, "medium/") {
        True -> float.max(acc, combined)
        False -> acc
      }
    })
  io.println(
    "T1B-PERF KILL DATUM: medium combined worst = "
    <> float.to_string(medium_worst)
    <> " ms — V6 kill line 32 ms",
  )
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
