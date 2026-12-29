//// The result panel: running the document around its holes (grout.md §8 V5;
//// O-G3 ruled 2026-12-18 — option A, no language change).
////
//// The panel is DERIVED, never stored — the shard layout's posture carried
//// into evaluation: `run(doc)` evaluates the document through the
//// interpreter's own pure entry point (`eyg/interpreter/expression`, the
//// entry lever's M0 pipeline uses: text -> IR -> value) and renders every
//// outcome for a reader:
////
//// - a value becomes `Completed`;
//// - `break.Vacant` becomes `Stopped`: the stop location, the reason in the
////   interpreter's own vocabulary ("tried to run a todo", plus its hint),
////   the partial result (the bindings the run established before it stopped),
////   and the frame the break's stack names;
//// - any other break becomes `Failed`, named the same way — the LR-L2
////   posture: an output-directed editor's failure must teach, never read
////   "evaluation failed".
////
//// ## The stop location and the kill rule's datum
////
//// The interpreter's only source of `break.Vacant` is evaluating an
//// `ir.Vacant` node (`packages/gleam_interpreter/src/eyg/interpreter/
//// state.gleam`'s `eval`). The break carrier `state.Debug` tags the reason
//// with the meta of the node that broke, plus the env and the stack at the
//// break — but grout's document is `ir.Node(Nil)`, so the meta carries NO
//// position. That is the kill rule's datum (grout.md §8 V5): the break
//// carries no position that maps back to a hole, so the stop location is
//// attributed by the hole count instead:
////
//// - a document with exactly one hole stopped at that hole — sound, because
////   the break can only come from the one `Vacant` the document carries;
//// - a document with several holes reports the count and the frame context
////   ("a call", "the definition of x") rather than guess a path — the
////   recorded boundary. If a precise location is ever required for a
////   multi-hole document, the document must carry positions (a V6+ datum) or
////   O-G3 escalates to option B; the datum test in `result_test` pins
////   today's behaviour, so an interpreter that starts carrying a position
////   fails the test and the attribution upgrades with it.
////
//// The hole walk is the V4 expect map's shape: one table over constructor
//// slots (`ir.children` — Apply's func/argument, Let's definition/body,
//// Lambda's body; chain members ride Apply spines), no per-node code.
////
//// The pure slice (§10): no reference resolution, no effect handling. A
//// program that imports stops at `break.UndefinedReference` and a program
//// that performs stops at `break.UnhandledEffect` — both named as failures,
//// honestly, not hidden.

import eyg/interpreter/break
import eyg/interpreter/expression
import eyg/interpreter/simple_debug
import eyg/interpreter/state
import eyg/ir/tree as ir
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import grout/probe

/// What the result panel shows after a run of the document.
pub type Panel {
  /// The program ran to a value, rendered for a reader.
  Completed(value: String)
  /// The run stopped at a hole: where, why, and what it established first.
  Stopped(stop: Stop)
  /// The run stopped for a reason that is not a hole, named the way the
  /// interpreter's own reports name it.
  Failed(failure: Failure)
}

/// A stop at a hole: the kill rule's deliverable — the stop location plus the
/// partial result, in lever's pipeline posture.
pub type Stop {
  Stop(
    location: Location,
    reason: String,
    hint: String,
    /// The bindings the run established before it stopped, in source order:
    /// name -> rendered value. Empty when the run stopped before any binding.
    partial: List(#(String, String)),
    /// What the machine was doing at the break, when the break's stack names
    /// it ("the definition of x", "a call"); "" when it names nothing.
    context: String,
  )
}

/// Where the run stopped.
pub type Location {
  /// The document carries exactly one hole: the run stopped at it.
  TheHole(path: List(Int))
  /// The document carries several holes: the break carries no position that
  /// names which one (the kill rule's datum), so the panel reports the count
  /// and the frame context rather than guess a path.
  OneOfMany(holes: Int)
  /// The run stopped at a hole the walk cannot find. The interpreter's own
  /// source makes this unreachable (the only break.Vacant comes from a
  /// `Vacant` the document carries); rendered, never guessed, never crashed.
  Unattributed
}

/// One evaluation recorded by the traced run: the node's path (the
/// `probe.annotate` identity channel), its 0-based evaluation ordinal
/// and the rendered value it produced.
pub type TraceEntry {
  TraceEntry(path: List(Int), ordinal: Int, value: String)
}

/// A stepper over a materialized trace (round 4, Milestone 3; spike
/// decision in the plan's §3a): `execute_traced` is a batch entry, so
/// step/pause/resume is a cursor over the full trace, not machine
/// state inside the interpreter. `shown` counts how many entries the
/// reader has stepped through (0 = paused before the first step).
pub type Stepper {
  Stepper(entries: List(TraceEntry), shown: Int)
}

/// The stepper for a document: the traced run's entries, paused before
/// the first step. A broken run yields no trace (the `execute_traced`
/// contract), so the stepper is empty and the panel shows the ordinary
/// `run` failure instead — never a guessed partial trace.
pub fn stepper(doc: ir.Node(Nil)) -> Stepper {
  case probe.execute_traced_partial(probe.annotate(doc, []), []) {
    #(None, _, _) -> Stepper(entries: [], shown: 0)
    #(_, steps, _) ->
      Stepper(
        entries: list.map(steps, fn(step) {
          TraceEntry(
            path: step.meta,
            ordinal: step.ordinal,
            value: simple_debug.inspect(step.value),
          )
        }),
        shown: 0,
      )
  }
}

/// Advance one step (clamped at the last entry).
pub fn step_forward(stepper: Stepper) -> Stepper {
  Stepper(
    ..stepper,
    shown: int.min(stepper.shown + 1, list.length(stepper.entries)),
  )
}

/// Step back one entry (clamped at the start).
pub fn step_backward(stepper: Stepper) -> Stepper {
  Stepper(..stepper, shown: int.max(stepper.shown - 1, 0))
}

/// Back to the start (paused before the first step).
pub fn restart(stepper: Stepper) -> Stepper {
  Stepper(..stepper, shown: 0)
}

/// The entry under the cursor, or `None` when paused before the first
/// step or the trace is empty.
pub fn current(stepper: Stepper) -> Option(TraceEntry) {
  case stepper.shown {
    0 -> None
    _ ->
      case list.drop(stepper.entries, stepper.shown - 1) {
        [] -> None
        [entry, ..] -> Some(entry)
      }
  }
}

/// The entries stepped through so far, in evaluation order.
pub fn visible(stepper: Stepper) -> List(TraceEntry) {
  list.take(stepper.entries, stepper.shown)
}

/// Every evaluation of one node, in evaluation order (the filter: by
/// node path, the trace's meta — the probe shape).
pub fn steps_at(stepper: Stepper, path: List(Int)) -> List(TraceEntry) {
  list.filter(stepper.entries, fn(entry) { entry.path == path })
}

/// The stepper as a reader reads it: position, then the current entry.
pub fn render_stepper(stepper: Stepper) -> String {
  case stepper.entries {
    [] -> "stepper: no trace (the run broke — see the result panel)"
    _ ->
      "stepper: "
      <> int.to_string(stepper.shown)
      <> "/"
      <> int.to_string(list.length(stepper.entries))
      <> case current(stepper) {
        None -> "\n  (paused before the first step)"
        Some(entry) ->
          "\n  #"
          <> int.to_string(entry.ordinal)
          <> " at "
          <> path_text(entry.path)
          <> ": "
          <> entry.value
      }
  }
}

/// A stop that is not at a hole, in the interpreter's report vocabulary.
pub type Failure {
  Failure(reason: String, hint: String)
}

/// Run the document and build the panel. The pure slice: no references
/// resolved, no effects handled — a program that needs either stops with the
/// interpreter's own reason, named as a `Failed`.
pub fn run(doc: ir.Node(Nil)) -> Panel {
  case expression.execute(doc, []) {
    Ok(value) -> Completed(value: simple_debug.inspect(value))
    Error(#(reason, _meta, env, stack)) ->
      case reason {
        break.Vacant -> Stopped(stop: stop_report(doc, env, stack))
        _ ->
          Failed(failure: Failure(
            reason: simple_debug.describe(reason),
            hint: simple_debug.hint(reason),
          ))
      }
  }
}

/// The stop at a hole: the location attributed by the hole count, the reason
/// and hint in the interpreter's vocabulary, the partial result from the env
/// at the break, and the frame from the stack at the break.
fn stop_report(
  doc: ir.Node(Nil),
  env: state.Env(Nil),
  stack: state.Stack(Nil),
) -> Stop {
  Stop(
    location: hole_location(doc),
    reason: simple_debug.describe(break.Vacant),
    hint: simple_debug.hint(break.Vacant),
    partial: partial_result(env),
    context: frame_context(stack),
  )
}

/// The stop location: attributed by the hole count (the kill rule's datum —
/// the break's meta is Nil in grout's document, so it carries no position).
fn hole_location(doc: ir.Node(Nil)) -> Location {
  let holes = go_holes(doc, [], [])
  case holes {
    [] -> Unattributed
    [only] -> TheHole(path: only)
    _ -> OneOfMany(holes: list.length(holes))
  }
}

/// Every hole's path in the document, in document order: the V4 expect map's
/// walk over `ir.children` slots, minus the checker (the walk needs no types —
/// only the constructor shapes).
fn go_holes(
  node: ir.Node(Nil),
  path: List(Int),
  acc: List(List(Int)),
) -> List(List(Int)) {
  let #(exp, _) = node
  case exp {
    ir.Vacant -> [path, ..acc]
    _ -> go_children(ir.children(node), path, 0, acc)
  }
}

fn go_children(
  children: List(ir.Node(Nil)),
  path: List(Int),
  index: Int,
  acc: List(List(Int)),
) -> List(List(Int)) {
  case children {
    [] -> acc
    [child, ..rest] ->
      go_holes(
        child,
        list.append(path, [index]),
        go_children(rest, path, index + 1, acc),
      )
  }
}

/// The partial result: the bindings the run established before it stopped,
/// in source order (the scope prepends, so its head is the newest binding).
/// Every binding the scope carries is rendered — a shadowed name appears
/// twice, once per binding, the way the machine holds them.
fn partial_result(env: state.Env(Nil)) -> List(#(String, String)) {
  env.scope
  |> list.reverse
  |> list.map(fn(binding) {
    let #(name, value) = binding
    #(name, simple_debug.inspect(value))
  })
}

/// What the machine was doing at the break, when the break's stack names it.
/// The six continuation frames, each named the way a reader reads it; `Empty`
/// names nothing (the root hole).
fn frame_context(stack: state.Stack(Nil)) -> String {
  case stack {
    state.Stack(state.Assign(var, _, _), _, _) -> "the definition of " <> var
    state.Stack(state.Arg(_, _), _, _) -> "a call argument"
    state.Stack(state.Apply(_, _), _, _) -> "a call"
    state.Stack(state.CallWith(_, _), _, _) -> "a call"
    state.Stack(state.Delimit(_, _, _, _), _, _) -> "an effect handler"
    state.Stack(state.Trace(_, _), _, _) -> "a call"
    state.Empty -> ""
  }
}

/// The panel as a reader reads it: the value, or the stop with its location,
/// reason, fix, frame and partial result. The headless surface's text — the
/// E2E harness and the V7 scripts read this, and the tests assert on it.
pub fn render(panel: Panel) -> String {
  case panel {
    Completed(value) -> "result: " <> value
    Stopped(stop) -> render_stop(stop)
    Failed(failure) ->
      "stopped: " <> failure.reason <> "\nhint: " <> failure.hint
  }
}

fn render_stop(stop: Stop) -> String {
  let location = case stop.location {
    TheHole(path) -> "the hole at " <> path_text(path)
    OneOfMany(holes) ->
      "a hole (" <> int.to_string(holes) <> " holes in the document)"
    Unattributed -> "a hole"
  }
  let partial = case stop.partial {
    [] -> "(none yet — the run stopped before any binding)"
    bindings ->
      bindings
      |> list.map(fn(binding) {
        let #(name, value) = binding
        name <> " = " <> value
      })
      |> string.join("\n    ")
  }
  let context = case stop.context {
    "" -> ""
    ctx -> "\nwhile: " <> ctx
  }
  location
  <> "\nreason: "
  <> stop.reason
  <> "\nhint: "
  <> stop.hint
  <> context
  <> "\npartial result: "
  <> partial
}

/// A path as a reader reads it: `$` for the root, `0.1` for a child chain
/// (the commands surface's spelling).
fn path_text(path: List(Int)) -> String {
  case path {
    [] -> "$"
    _ ->
      path
      |> list.map(fn(step) { int.to_string(step) })
      |> string.join(".")
  }
}
