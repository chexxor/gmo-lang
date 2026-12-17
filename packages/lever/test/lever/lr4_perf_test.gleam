import gleam/int
import gleam/io
import gleam/list
import gleeunit/should
import lever/handle
import lever/lr4_perf_corpus.{type Entry, programs}
import lever/perf_clock
import lever/provenance
import lever/run
import lever/value

// lever LR-L4 (docs/plan/structured-editors/lever.md): the measurement
// harness - the lever half of P2.13. `sweep.cjs` prints id/status/widget/
// result - a demonstration, not an experiment. This is the experiment:
//
//  1. per-program timings over the large tier - the stress tier, the one M0's
//     click-to-result latency was measured on (112-151 ms at ~2400-3200
//     objects, @measured 2026-12-15, loaded host) - of the app's OWN load
//     path (app.gleam): parse (`source_to_node`), the retrace
//     (`trace_program` + `from_traced`, which the freshness gate allows to
//     refuse - the tracer rejects builtins, so most of the tier is read-only
//     on the canvas), the widget (`evaluate_node` + `from_value`, the real
//     interpreter - every program evaluates), the text rendering
//     (`value.to_text`, the headless evidence rendering), and the whole
//     pipeline. Warm, slowest of 5 - the W1.3 protocol (`edit_perf_test.gleam`
//     in gleam_parser).
//  2. the standing regression ceiling: M0's numbers were a one-time record;
//     the ceiling makes a render-latency regression a test failure instead.
//     Set from the measured worst case with ~2x margin - tighten only with a
//     fresh measurement, never by guessing (the W1.3 rule). The 16 ms budget
//     is NOT asserted here: M0 recorded that the value pipeline is dominated
//     by interpreter evaluation plus fetch plus DOM patching, and sub-16 ms
//     drag feedback needs the cached value graph the source doc describes
//     (lever.md, "Large-program latency"); the ceiling guards the shipped
//     pipeline, the budget is the design's future work.
//  3. the R2/R3 ambiguity probes stay as they are (ambiguity_test.gleam +
//     the L2.3 measured finding); the harness does not re-run them.
//
// Numbers are wall time in microseconds; the rows print with the run, so a
// quote of a cost is a quote of this suite's own output ("measure before you
// quote a cost", AGENTS.md).

// Regression ceiling for the load pipeline (parse + retrace + widget + text),
// microseconds. Set from the first measured headless worst case - 52.5 ms,
// large/04_big_list, 2026-12-17, this host, slowest of 5 warm - with ~2x
// margin (the W1.3 rule); tighten only with a fresh measurement, never by
// guessing. M0's recorded worst case in the browser - fetch + eval + widgets
// + DOM patching - was 151 ms; the headless pipeline is a subset of that
// chain, and 52.5 ms against it is consistent. The Review entry quotes the
// measurement that set the ceiling.
const pipeline_ceiling_us = 120_000

// Iterations per stage: warm up 2, keep the slowest of these (W1.3 protocol).
const iterations = 5

// --- timing protocol (W1.3, verbatim pattern) -------------------------------

fn warmup(stage: fn(a) -> b, input: a, n: Int) -> Nil {
  case n {
    0 -> Nil
    _ -> {
      let _ = stage(input)
      warmup(stage, input, n - 1)
    }
  }
}

fn slowest_of(stage: fn(a) -> b, input: a, n: Int, slowest: Int) -> Int {
  case n {
    0 -> slowest
    _ -> {
      let started = perf_clock.now_micros()
      let _ = stage(input)
      let elapsed = perf_clock.now_micros() - started
      slowest_of(stage, input, n - 1, int.max(elapsed, slowest))
    }
  }
}

fn time_stage(stage: fn(a) -> b, input: a) -> Int {
  warmup(stage, input, 2)
  slowest_of(stage, input, iterations, 0)
}

// --- the stages ---------------------------------------------------------------
//
// Each stage re-runs the chain up to it, so every row is the real work of
// that stage plus its predecessors - the same shape the app's ONE load path
// runs (app.gleam: source_to_node -> retrace -> evaluate_widget).

fn parse_stage(text: String) {
  let assert Ok(node) = run.source_to_node(text)
  node
}

fn widget_stage(text: String) {
  let assert Ok(node) = run.source_to_node(text)
  let assert Ok(result) = run.evaluate_node(node)
  value.from_value(result)
}

fn text_stage(text: String) -> String {
  value.to_text(widget_stage(text))
}

fn pipeline_stage(text: String) -> String {
  // The app's load path end to end: parse, the retrace (the app's `retrace`:
  // both None when the tracer refused the program - the freshness gate), the
  // widget, the text rendering.
  let assert Ok(node) = run.source_to_node(text)
  case provenance.trace_program(node) {
    Ok(traced) -> {
      let _editable = handle.from_traced(traced)
      Nil
    }
    Error(_) -> Nil
  }
  let assert Ok(result) = run.evaluate_node(node)
  value.to_text(value.from_value(result))
}

// --- the measurement ---------------------------------------------------------

fn traceable(text: String) -> Bool {
  case run.source_to_node(text) {
    Ok(node) ->
      case provenance.trace_program(node) {
        Ok(_) -> True
        Error(_) -> False
      }
    Error(_) -> False
  }
}

fn row(entry: Entry) -> #(String, Int, Int, Int, Int, Bool) {
  let text = entry.text
  #(
    entry.id,
    time_stage(parse_stage, text),
    time_stage(widget_stage, text),
    time_stage(text_stage, text),
    time_stage(pipeline_stage, text),
    traceable(text),
  )
}

pub fn lr4_per_program_timings_test() {
  // Correctness side: every large-tier program parses and evaluates (M0
  // rendered real values for this tier), so the measured work is the real
  // work. The trace column records which programs the tracer accepts - the
  // rest are read-only on the canvas by the freshness gate's design (the
  // tracer refuses builtins; the L2.3 measurement recorded the same split).
  list.each(programs, fn(entry) {
    let assert Ok(node) = run.source_to_node(entry.text)
    run.evaluate_node(node) |> should.be_ok()
  })

  let rows = list.map(programs, row)
  io.println("lever LR-L4 per-program timings, slowest of 5, warm (us):")
  io.println("id | parse | widget | text | pipeline | traceable")
  list.each(rows, fn(row) {
    let #(id, parse_us, widget_us, text_us, pipeline_us, traceable) = row
    io.println(
      id
      <> " | "
      <> int.to_string(parse_us)
      <> " | "
      <> int.to_string(widget_us)
      <> " | "
      <> int.to_string(text_us)
      <> " | "
      <> int.to_string(pipeline_us)
      <> " | "
      <> case traceable {
        True -> "yes"
        False -> "no (tracer refuses builtins)"
      },
    )
  })

  // The standing regression ceiling: no program's slowest warm load pipeline
  // may exceed it.
  list.each(rows, fn(row) {
    let #(_, _, _, _, pipeline_us, _) = row
    should.be_true(pipeline_us <= pipeline_ceiling_us)
  })
}
