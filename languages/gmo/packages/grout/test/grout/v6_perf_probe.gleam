//// The V6 measurement pass (grout.md §8 V6 — "perf per editors/perf + the
//// LR11 W1.3 protocol: warm, slowest-of-10, wall"; the D6 quality bar is the
//// one-page finding the numbers feed). The interaction unit is what one
//// keystroke costs the visual surface — the three passes every edit pays:
////
////   P_project — the shard layout rebuild (projection.project);
////   P_expect  — the analysis every query recomputes (expect.expect_all —
////               V4: the state caches no analysis);
////   P_apply   — the command pass (apply, which re-projects in and out; the
////               Delete at the cursor is the always-legal edit, and the
////               last shard's leaf is the surgery's heaviest honest case).
////
//// One pass runs all three; the per-pass sum IS the interaction latency,
//// slowest-of-10 (the per-phase slowests ride out beside it for the finding).
//// Protocol per editors/perf: one discarded warm pass (the JIT compiles
//// during it), then the measured passes, wall time.
////
//// It asserts NO timing — V4's governance: a ceiling assertion under an
//// arbitrary host load would fail the gate on the load, not on the ceiling.
//// The structural claims are asserted (every program projects; every
//// pure-context program analyses — the realistic tier's import boundary is
//// pinned at -2, recorded not hidden; the Delete always lands); the walls
//// are printed and read.
////
//// The kill datum is derived from the medium tier's printed worst and stated
//// on the last line: against the 32 ms line (2× the V4 ceiling of 16 ms).
//// If it crosses, the milestone stops and the operator is asked (grout.md
//// §8 V6 kill — the delegate does not re-scope unilaterally). Like the V4
//// probe, this one STAYS in the suite so the claim stays re-runnable
//// (governance note 1: a measured claim the team cannot re-run is a memory,
//// not evidence).

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/dict
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import grout/commands.{type State, Delete, State, apply}
import grout/corpus_snapshot.{programs}
import grout/cursor.{Sel}
import grout/expect
import grout/history
import grout/projection.{project}

@external(erlang, "grout_v4_timer_ffi", "now_ms")
@external(javascript, "./v4_timer.mjs", "now_ms")
fn now_ms() -> Float

const measured_passes = 10

pub fn v6_perf_probe_test() {
  io.println(
    "V6 perf — warm (1 discarded) + slowest of "
    <> int.to_string(measured_passes)
    <> " measured passes, wall ms. Phases: project / expect / apply; "
    <> "interaction = the per-pass sum.",
  )
  let results =
    list.map(programs, fn(entry) {
      let #(name, source) = entry
      probe_program(name, source)
    })

  // The kill datum (grout.md §8 V6): the medium tier's worst interaction
  // against the line — the V4 ceiling (16 ms) doubled. Printed, not asserted:
  // the reading happens in the Review entry (a host load must not fail the
  // gate on the load); if it crosses the line, the milestone stops and the
  // operator is asked.
  let medium_worst =
    list.fold(results, 0.0, fn(acc, result) {
      let #(name, worst_i) = result
      case string.starts_with(name, "medium/") {
        True -> float.max(acc, worst_i)
        False -> acc
      }
    })
  io.println(
    "V6-PERF KILL DATUM: medium interaction worst = "
    <> float.to_string(medium_worst)
    <> " ms — V4 ceiling 16 ms, kill line 32 ms (2×)",
  )
}

/// One program's measurement pass. Prints the per-phase slowests and the
/// interaction slowest; asserts the structural claims; returns
/// #(name, interaction slowest) for the kill datum.
fn probe_program(name: String, source: String) -> #(String, Float) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  let doc = ir.clear_annotation(node)

  // The state the apply phase drives: the cursor on the LAST shard (the
  // surgery's heaviest honest case — the document is still large after the
  // Delete, so the rebuild re-projects real work).
  let assert Ok(projected) = project(doc)
  let last = list.length(projected.shards) - 1
  let state =
    State(
      doc: doc,
      sel: Sel(anchor: last, focus: last),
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
  // Warm: one discarded pass — the JIT compiles the phases during it. Its
  // verdicts are the structural claims.
  let #(warm_p, warm_e, warm_a) = warm_verdicts(doc, state)
  should.be_true(warm_p >= 0)
  case string.starts_with(name, "realistic/") {
    True -> should.equal(warm_e, -2)
    False -> should.be_true(warm_e >= 0)
  }
  should.equal(warm_a, 1)

  // The measured passes: the interaction sum slowest-of-N, and the per-phase
  // slowests beside it.
  let #(worst_i, worst_p, worst_e, worst_a) =
    go_worst(doc, state, 0, measured_passes, 0.0, 0.0, 0.0, 0.0)

  io.println(
    "V6-PERF "
    <> name
    <> " project="
    <> float.to_string(worst_p)
    <> " expect="
    <> float.to_string(worst_e)
    <> " apply="
    <> float.to_string(worst_a)
    <> " interaction="
    <> float.to_string(worst_i)
    <> " ms (slowest of "
    <> int.to_string(measured_passes)
    <> ")",
  )
  #(name, worst_i)
}

/// The warm pass's verdicts (the structural claims; the timing is discarded).
fn warm_verdicts(doc: ir.Node(Nil), state: State) -> #(Int, Int, Int) {
  let p_verdict = case project(doc) {
    Ok(p) -> list.length(p.shards)
    Error(_) -> -1
  }
  let e_verdict = case expect.expect_all(doc) {
    Ok(expectations) -> list.length(expectations)
    Error(_) -> -2
  }
  let a_verdict = case apply(state, Delete) {
    Ok(_) -> 1
    Error(_) -> -3
  }
  #(p_verdict, e_verdict, a_verdict)
}

fn go_worst(
  doc: ir.Node(Nil),
  state: State,
  i: Int,
  n: Int,
  worst_i: Float,
  worst_p: Float,
  worst_e: Float,
  worst_a: Float,
) -> #(Float, Float, Float, Float) {
  case i >= n {
    True -> #(worst_i, worst_p, worst_e, worst_a)
    False -> {
      let t0 = now_ms()
      let _ = project(doc)
      let t1 = now_ms()
      let _ = expect.expect_all(doc)
      let t2 = now_ms()
      let _ = apply(state, Delete)
      let t3 = now_ms()
      let p_ms = t1 -. t0
      let e_ms = t2 -. t1
      let a_ms = t3 -. t2
      go_worst(
        doc,
        state,
        i + 1,
        n,
        float.max(worst_i, p_ms +. e_ms +. a_ms),
        float.max(worst_p, p_ms),
        float.max(worst_e, e_ms),
        float.max(worst_a, a_ms),
      )
    }
  }
}
