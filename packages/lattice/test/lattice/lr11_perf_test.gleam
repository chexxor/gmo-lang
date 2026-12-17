import gleam/dict
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import lattice/app
import lattice/buffer
import lattice/cell
import lattice/corpus_ir_snapshot.{programs}
import lattice/document
import lattice/layout
import lattice/model.{
  type Model, Check, CommitEdit, Model, MoveDown, MoveNext, MovePrevious, MoveUp,
  StartEdit, error_count, is_checked,
}
import lattice/notation
import lattice/notations
import lattice/perf_clock
import lattice/view
import morph/projection

// lattice LR11 (docs/plan/structured-editors/lattice.md): the measurement
// harness - the half of P2.13 that is not user studies. Three executed parts:
//
//  1. per-program timings over the whole 32-program benchmark corpus: render
//     (`view.page` - the full cell tree + side panes, the work the 16 ms
//     feedback budget is about), edit (the LR1 SetLeaf channel: parse + walk +
//     patch + one buffer entry, the first lens of the M0 projection), and the
//     notation switch (the registry render under each of the three notations,
//     the slowest of the three being the cost of switching to it). Warm,
//     slowest of 10 - the W1.3 protocol (`edit_perf_test.gleam` in gleam_parser).
//  2. the render budget, asserted the way weave's W1.3 asserts its budget
//     (LR11's gate names W1.3 as the model): a regression ceiling on every
//     program - about double the measured worst case, so a render regression
//     is a test failure - and the 16 ms budget itself asserted on the
//     interactive tiers. The measurement says where each stands: small,
//     medium and realistic render in well under a millisecond (40x headroom);
//     the large stress tier renders in 23-92 ms, OVER the budget - a recorded
//     finding, not a test failure: the 16 ms figure governs interactive
//     feedback (SOURCE.md §1, drag), the large tier is the stress tier
//     (programs >= 4000 bytes, weave W1.3's own words), and closing the gap
//     needs the cached value graph / incremental evaluation lever's M0
//     already recorded as the way to sub-16 ms feedback (lever.md).
//  3. navigation-never-clears-analysis as an executed property over all 32
//     programs, driven through the ONE `app.update` (the LR5 rule: every move
//     preserves the analysis; an edit invalidates it).
//
// The ten-task user benchmark stays out of scope (PLAN.md §6.1) until the
// operator rules. Numbers are wall time in microseconds; the rows print with
// the run, so a quote of a cost is a quote of this suite's own output.

// The render budget (SOURCE.md: "16 ms render"). 16 ms = 16_000 microseconds.
const render_budget_us = 16_000

// Regression ceiling for `view.page`, microseconds: about double the measured
// worst case (91.7 ms, large/03_tower, 2026-12-17, this host), the W1.3 rule.
// Tighten only with a fresh measurement, never by guessing.
const render_ceiling_us = 200_000

// Iterations per stage: warm up 2, keep the slowest of these (W1.3 protocol).
const iterations = 10

// The screen-order walk budget, mirroring navigation_test's (the walk closes
// on its own on every corpus program - that closure is pinned there, not here).
const walk_budget = 5000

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

// --- the stages --------------------------------------------------------------

/// Open a corpus program's document into a Model, the way `app.update(
/// SelectProgram(id))` would for the embedded subset - built directly here so
/// the harness covers all 32 programs, not the curated four.
fn model_of(id: String, text: String) -> Model {
  let assert Ok(doc) = document.open(text)
  Model(
    selected: Some(id),
    buffer: Some(buffer.open(doc)),
    failure: None,
    editing: None,
    filling: None,
    layout: layout.default(),
  )
}

/// Render: the whole page - cell tree, editor panels, the side pane. The
/// work the 16 ms feedback budget is about.
fn render_stage(m: Model) {
  view.page(m)
}

/// Edit: the LR1 channel's real work at the first lens of the M0 projection -
/// parse the literal, walk to the path, patch, one buffer entry. The same
/// text is a no-op edit (the L0.3 identity): the measurement is the channel's
/// work, not a rendering change.
fn edit_stage(m: Model) {
  let assert Some(buf) = m.buffer
  case cell.lenses(cell.editor(buf.doc)) {
    [first, ..] -> {
      let edit = document.SetLeaf(lens: first, new_text: first.current)
      let assert Ok(updated) = document.apply_edit(buf.doc, edit)
      let _ = buffer.edit(buf, updated)
      Nil
    }
    [] -> Nil
  }
}

// Notation switch: the registry render under one notation, plus the text
// rendering - the cost of moving the document to that view. Gleam has no
// recursive local closures, so the three notations are three named stages.

fn text_stage(m: Model) -> String {
  let assert Some(buf) = m.buffer
  cell.to_text(notation.render(notations.text_view(), [], buf.doc))
}

fn table_stage(m: Model) -> String {
  let assert Some(buf) = m.buffer
  cell.to_text(notation.render(notations.table_view(), [], buf.doc))
}

fn diagram_stage(m: Model) -> String {
  let assert Some(buf) = m.buffer
  cell.to_text(notation.render(notations.diagram_view(), [], buf.doc))
}

// --- the measurement ---------------------------------------------------------

fn row(entry: #(String, String)) -> #(String, Int, Int, Int, Int, Int) {
  let #(id, text) = entry
  let m = model_of(id, text)
  #(
    id,
    time_stage(render_stage, m),
    time_stage(edit_stage, m),
    time_stage(text_stage, m),
    time_stage(table_stage, m),
    time_stage(diagram_stage, m),
  )
}

pub fn lr11_per_program_timings_test() {
  // Correctness side: every program decodes and every program's first lens
  // edits through the channel, so the measured work is the real work.
  list.each(programs, fn(entry) {
    let #(id, text) = entry
    let m = model_of(id, text)
    let assert Some(buf) = m.buffer
    edit_stage(m)
    view.page(m)
    cell.to_text(notation.render(notations.table_view(), [], buf.doc))
  })

  let rows = list.map(programs, row)
  io.println("lattice LR11 per-program timings, slowest of 10, warm (us):")
  io.println("id | render | edit | text | table | diagram")
  list.each(rows, fn(row) {
    let #(id, render_us, edit_us, text_us, table_us, diagram_us) = row
    io.println(
      id
      <> " | "
      <> int.to_string(render_us)
      <> " | "
      <> int.to_string(edit_us)
      <> " | "
      <> int.to_string(text_us)
      <> " | "
      <> int.to_string(table_us)
      <> " | "
      <> int.to_string(diagram_us),
    )
  })

  // The regression ceiling: no program's slowest warm render may regress
  // past it (the W1.3 shape: the budget is the requirement, the ceiling is
  // what keeps a build from drifting toward it silently).
  list.each(rows, fn(row) {
    let #(_, render_us, _, _, _, _) = row
    should.be_true(render_us <= render_ceiling_us)
  })
}

pub fn lr11_render_budget_16ms_test() {
  // The 16 ms budget, asserted on the interactive tiers (small, medium,
  // realistic - every program renders in well under a millisecond, so the
  // assertion has 28x headroom and is not flaky on a loaded host). The large
  // stress tier is printed with its measured numbers and asserted against
  // the regression ceiling only: it is over the interactive budget by a wide
  // margin, and that is the finding this harness exists to produce (see the
  // header).
  list.each(programs, fn(entry) {
    let #(id, text) = entry
    let m = model_of(id, text)
    let render_us = time_stage(render_stage, m)
    case string.starts_with(id, "large/") {
      True -> {
        io.println(
          "budget: "
          <> id
          <> " "
          <> int.to_string(render_us)
          <> " us - OVER the 16 ms interactive budget, recorded finding",
        )
        should.be_true(render_us <= render_ceiling_us)
      }
      False -> should.be_true(render_us <= render_budget_us)
    }
  })
}

// --- navigation never clears analysis (LR5, executed over the corpus) -------

fn path_key(proj: projection.Projection) -> String {
  projection.path(proj)
  |> list.map(int.to_string)
  |> string.join("/")
}

fn walk_next(
  m: Model,
  errors0: Int,
  visited: dict.Dict(String, Nil),
  budget: Int,
) -> Nil {
  case budget {
    0 -> Nil
    _ -> {
      let #(m, _) = app.update(m, MoveNext)
      // The rule: the analysis survives the move, and the count with it.
      should.be_true(is_checked(m))
      error_count(m) |> should.equal(errors0)
      let assert Some(buf) = m.buffer
      let key = path_key(buf.position)
      case dict.has_key(visited, key) {
        True -> Nil
        False ->
          walk_next(m, errors0, dict.insert(visited, key, Nil), budget - 1)
      }
    }
  }
}

pub fn navigation_never_clears_analysis_test() {
  list.each(programs, fn(entry) {
    let #(id, text) = entry
    let m = model_of(id, text)
    let assert Some(buf) = m.buffer

    // Check once: the analysis exists, and its count is what navigation must
    // not touch.
    let #(m, _) = app.update(m, Check)
    should.be_true(is_checked(m))
    let errors0 = error_count(m)

    // Every screen-order position through the ONE update: forward until the
    // walk closes (the closure itself is pinned by navigation_test), with the
    // analysis preserved at EVERY step.
    walk_next(
      m,
      errors0,
      dict.insert(dict.new(), path_key(buf.position), Nil),
      walk_budget,
    )

    // The two other move families preserve it too (a boundary is a no-op,
    // not an invalidation).
    let #(m, _) = app.update(m, MovePrevious)
    should.be_true(is_checked(m))
    let #(m, _) = app.update(m, MoveUp)
    should.be_true(is_checked(m))
    let #(m, _) = app.update(m, MoveDown)
    should.be_true(is_checked(m))
    error_count(m) |> should.equal(errors0)

    // The edit side of the rule, through the same one update: an edit
    // invalidates the analysis (the buffer's rule, source principle 4).
    case cell.lenses(cell.editor(buf.doc)) {
      [first, ..] -> {
        let #(m, _) =
          app.update(m, StartEdit(first.path, first.kind, first.current))
        let #(m, _) = app.update(m, CommitEdit)
        should.be_false(is_checked(m))
      }
      [] -> should.equal(id <> " has a lens to edit", "yes")
    }
  })
}
