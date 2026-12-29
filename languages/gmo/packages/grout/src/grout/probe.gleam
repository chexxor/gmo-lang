//// Scoped probes (plan §4, T4B): the value(s) a node produced,
//// read off the opt-in traced entry.
////
//// Identity is the node's path (T4A's mapping): the document is
//// annotated with paths first, `expression.execute_traced` records
//// every produced value keyed by that meta, and `probe` filters the
//// trace to one path. A node evaluated more than once (a closure
//// body) yields one entry per evaluation, in evaluation order.
////
//// A run that breaks (a hole, an unbound name) keeps the steps it
//// recorded before the break — `probe` shows the values a binding
//// already produced in an incomplete program, and reports the
//// final result only when the run completes. The ordinary
//// `result.run` path is untouched: probes are opt-in and never run
//// on the render loop.

import eyg/interpreter/builtin
import eyg/interpreter/simple_debug
import eyg/interpreter/state
import eyg/ir/tree as ir
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// Annotate every node with its path (child indices from the root,
/// in `ir.children` order) — the identity channel for the trace.
pub fn annotate(node: ir.Node(Nil), path: List(Int)) -> ir.Node(List(Int)) {
  let #(exp, _) = node
  case exp {
    ir.Apply(f, arg) -> #(
      ir.Apply(
        annotate(f, list.append(path, [0])),
        annotate(arg, list.append(path, [1])),
      ),
      path,
    )
    ir.Let(label, definition, body) -> #(
      ir.Let(
        label,
        annotate(definition, list.append(path, [0])),
        annotate(body, list.append(path, [1])),
      ),
      path,
    )
    ir.Lambda(label, body) -> #(
      ir.Lambda(label, annotate(body, list.append(path, [0]))),
      path,
    )
    ir.Integer(value) -> #(ir.Integer(value), path)
    ir.String(value) -> #(ir.String(value), path)
    ir.Binary(value) -> #(ir.Binary(value), path)
    ir.Variable(name) -> #(ir.Variable(name), path)
    ir.Builtin(name) -> #(ir.Builtin(name), path)
    ir.Cons -> #(ir.Cons, path)
    ir.Vacant -> #(ir.Vacant, path)
    ir.Tail -> #(ir.Tail, path)
    ir.Empty -> #(ir.Empty, path)
    ir.Extend(label) -> #(ir.Extend(label), path)
    ir.Select(label) -> #(ir.Select(label), path)
    ir.Tag(label) -> #(ir.Tag(label), path)
    ir.Overwrite(label) -> #(ir.Overwrite(label), path)
    ir.Case(label) -> #(ir.Case(label), path)
    ir.NoCases -> #(ir.NoCases, path)
    ir.Handle(label) -> #(ir.Handle(label), path)
    ir.Perform(label) -> #(ir.Perform(label), path)
    ir.Reference(reference) -> #(ir.Reference(reference), path)
  }
}

/// How many samples a probe shows: every evaluation (ShowAll, the
/// default when a probe is attached) or only the first (ShowOne).
pub type ProbeMode {
  ShowAll
  ShowOne
}

/// A probe attached to a node, keyed by its path — editor state, not
/// document state (the membrane precedent): the document never carries
/// probes, and undo restores them with the state snapshot.
pub type Probe {
  Probe(path: List(Int), mode: ProbeMode)
}

/// The probe map: node path -> probe. Mirrors `Membranes`.
pub type Probes =
  Dict(List(Int), Probe)

/// The empty probe map — the state every edit starts from.
pub fn empty() -> Probes {
  dict.new()
}

/// The probe at a path, if any.
pub fn get(probes: Probes, path: List(Int)) -> Option(Probe) {
  case dict.get(probes, path) {
    Ok(found) -> Some(found)
    Error(Nil) -> None
  }
}

/// Attach (or replace) the probe at a path.
pub fn attach(probes: Probes, path: List(Int), probe: Probe) -> Probes {
  dict.insert(probes, path, probe)
}

/// Detach the probe at a path.
pub fn detach(probes: Probes, path: List(Int)) -> Probes {
  dict.delete(probes, path)
}

/// Toggle the probe at a path: none -> ShowAll, ShowAll -> ShowOne,
/// ShowOne -> detached. The cycle `Ctrl+Alt+p` drives.
pub fn toggle(probes: Probes, path: List(Int)) -> Probes {
  case get(probes, path) {
    None -> attach(probes, path, Probe(path: path, mode: ShowAll))
    Some(Probe(_, ShowAll)) ->
      attach(probes, path, Probe(path: path, mode: ShowOne))
    Some(Probe(_, ShowOne)) -> detach(probes, path)
  }
}

/// One evaluation sample at a path: its ordinal (0-based, in
/// evaluation order) and the rendered value.
pub type ProbeSample {
  ProbeSample(path: List(Int), ordinal: Int, value: String)
}

/// Every sample produced at `path` during a traced run of `doc`,
/// one per evaluation in evaluation order. Empty when the node is
/// never evaluated before any break — never a guessed value.
pub fn probe_values(doc: ir.Node(Nil), path: List(Int)) -> List(ProbeSample) {
  probe(doc, path)
  |> list.index_map(fn(value, ordinal) {
    ProbeSample(path: path, ordinal: ordinal, value: value)
  })
}

/// The rendered values produced at `path` during a traced run of
/// `doc`, in evaluation order. Empty when the node is never
/// evaluated before any break — never a guessed value. The trace
/// records values for leaves and call sites, never a step for a
/// `let` head, so a probe at a `let` reports what its definition
/// produced (the value bound by the head); the root, when no
/// `let` fallback applies, reports the program's final result.
/// Pattern fields (`let {name, age} = …`) are resolved by the
/// caller to their field-extraction binding — see `ToggleProbe`
/// in commands.gleam — so a pattern key probes the field, not
/// the destructuring head.
/// One partial traced run: the final value when the run completes
/// (`None` when it breaks) and every step recorded, including the
/// steps before a break — a trailing hole must not hide the values
/// the bindings above it already produced.
/// One trace step: the value a node produced, keyed by the node's
/// meta (the path `annotate` stamped on it), in evaluation order.
pub type TraceStep(m) {
  TraceStep(ordinal: Int, meta: m, value: state.Value(m))
}

/// The traced entry, adapted from the branch's
/// `execute_traced_partial` (the branch interpreter's T4A traced
/// entry): same CEK loop as `expression.execute`, recording every
/// value the loop produces. A break keeps the steps recorded
/// before it, so an incomplete program still shows the values its
/// bindings already produced. The shared interpreter carries no
/// trace API on this branch, so the loop lives here, contained
/// to grout; `expression.execute` is untouched.
pub fn execute_traced_partial(
  exp: ir.Node(t),
  scope: state.Scope(t),
) -> #(Option(state.Value(t)), List(TraceStep(t)), Option(state.Debug(t))) {
  traced_loop_partial(
    state.step(state.E(exp), builtin.default(scope), state.Empty),
    [],
    None,
    state.Empty,
  )
}

/// Record the step `c` produces against `acc`, if any: a leaf
/// evaluation against the `E` node just evaluated, or a value
/// produced by `apply` against the top stack frame's meta.
fn record_step(
  acc: List(TraceStep(t)),
  c: state.Control(t),
  prev: Option(state.Control(t)),
  prev_k: state.Stack(t),
) -> List(TraceStep(t)) {
  case c {
    state.V(value) ->
      case prev {
        Some(state.E(exp)) ->
          list.append(acc, [
            TraceStep(ordinal: list.length(acc), meta: exp.1, value: value),
          ])
        Some(state.V(_)) ->
          case prev_k {
            state.Stack(_, meta, _) ->
              list.append(acc, [
                TraceStep(ordinal: list.length(acc), meta: meta, value: value),
              ])
            state.Empty -> acc
          }
        None -> acc
      }
    state.E(_) -> acc
  }
}

fn traced_loop_partial(
  next: state.Next(t),
  acc: List(TraceStep(t)),
  prev: Option(state.Control(t)),
  prev_k: state.Stack(t),
) -> #(Option(state.Value(t)), List(TraceStep(t)), Option(state.Debug(t))) {
  case next {
    state.Loop(c, e, k) ->
      traced_loop_partial(
        state.step(c, e, k),
        record_step(acc, c, prev, prev_k),
        Some(c),
        k,
      )
    state.Break(result) ->
      case result {
        Ok(value) -> #(Some(value), acc, None)
        Error(debug) -> #(None, acc, Some(debug))
      }
  }
}

fn traced(
  doc: ir.Node(Nil),
) -> #(Option(state.Value(List(Int))), List(TraceStep(List(Int)))) {
  let #(final, steps, _debug) = execute_traced_partial(annotate(doc, []), [])
  #(final, steps)
}

fn values_at(
  steps: List(TraceStep(List(Int))),
  path: List(Int),
) -> List(String) {
  list.filter_map(steps, fn(step) {
    case step.meta == path {
      True -> Ok(simple_debug.inspect(step.value))
      False -> Error(Nil)
    }
  })
}

/// The node at `path`, or `None` when the path names no node.
fn node_at(doc: ir.Node(Nil), path: List(Int)) -> Option(ir.Node(Nil)) {
  case path {
    [] -> Some(doc)
    [step, ..rest] ->
      case ir.children(doc) {
        [child, ..] if step == 0 -> node_at(child, rest)
        [_, ..tail] -> node_at_from(tail, step - 1, rest)
        [] -> None
      }
  }
}

fn node_at_from(
  children: List(ir.Node(Nil)),
  step: Int,
  rest: List(Int),
) -> Option(ir.Node(Nil)) {
  case children, step {
    [child, ..], 0 -> node_at(child, rest)
    [_, ..tail], step if step > 0 -> node_at_from(tail, step - 1, rest)
    _, _ -> None
  }
}

pub fn probe(doc: ir.Node(Nil), path: List(Int)) -> List(String) {
  let #(final, steps) = traced(doc)
  case values_at(steps, path) {
    [] ->
      case node_at(doc, path) {
        Some(#(ir.Let(_, _, _), _)) -> probe(doc, list.append(path, [0]))
        Some(_) ->
          case path, final {
            [], Some(value) -> [simple_debug.inspect(value)]
            _, _ -> []
          }
        None -> []
      }
    values -> values
  }
}

/// Every node's produced values in one traced run, grouped by path
/// in first-evaluation order — including the values produced before
/// a break, so an incomplete program still shows its bindings. The
/// root's final result is included only when the run completes.
/// A path as a Dict key: child indices joined by ",".
fn path_key(path: List(Int)) -> String {
  string.join(list.map(path, int.to_string), ",")
}

pub fn probe_all(doc: ir.Node(Nil)) -> List(#(List(Int), List(String))) {
  let #(final, steps) = traced(doc)
  // Group steps by path in first-evaluation order. A Dict keyed by
  // the stringified path: the old list.key_find + list.map per step
  // was O(steps^2) and hung on large documents (5000 shards).
  // Note: caching `inspect` results by structural equality was
  // tried (1- and 8-entry caches) and measured slower — equality
  // on a wide record costs as much as glam layout. `inspect` per
  // step is the remaining grouping tail on wide records.
  let #(by_key, order) =
    list.fold(steps, #(dict.new(), []), fn(acc, step) {
      let #(by_key, order) = acc
      let key = path_key(step.meta)
      case dict.get(by_key, key) {
        Ok(#(path, values)) -> #(
          dict.insert(by_key, key, #(
            path,
            list.append(values, [simple_debug.inspect(step.value)]),
          )),
          order,
        )
        Error(Nil) -> #(
          dict.insert(
            by_key,
            key,
            #(step.meta, [simple_debug.inspect(step.value)]),
          ),
          [key, ..order],
        )
      }
    })
  let grouped =
    list.map(list.reverse(order), fn(key) {
      let assert Ok(entry) = dict.get(by_key, key)
      entry
    })
  // `let` heads have no trace step: give each one its
  // definition's values (deepest first, so a nested `let`
  // definition is synthesized before the head that uses it).
  // Then the root, when still absent, gets the final result.
  // `present` mirrors `acc` by key so membership and child lookups
  // are O(1) instead of list.any / list.key_find per path.
  let present =
    list.fold(grouped, dict.new(), fn(acc, entry) {
      dict.insert(acc, path_key(entry.0), entry)
    })
  // `let_paths` walks the tree once collecting only `Let` paths
  // (preorder, reversed here so nested definitions are synthesized
  // before the head that uses them). The old `all_paths` + `node_at`
  // re-walked the tree per node: O(nodes x depth).
  let with_lets =
    list.fold(
      list.reverse(let_paths(doc, [])),
      #(grouped, present),
      fn(acc, path) {
        let #(entries, present) = acc
        let key = path_key(path)
        case dict.has_key(present, key) {
          False ->
            case dict.get(present, path_key(list.append(path, [0]))) {
              Ok(#(_, values)) -> #(
                list.append(entries, [#(path, values)]),
                dict.insert(present, key, #(path, values)),
              )
              Error(Nil) -> acc
            }
          True -> acc
        }
      },
    ).0
  case list.any(with_lets, fn(entry) { entry.0 == [] }), final {
    True, _ -> with_lets
    False, Some(value) -> [#([], [simple_debug.inspect(value)]), ..with_lets]
    False, None -> with_lets
  }
}

/// Every `Let` path in `doc`, preorder. Paths are accumulated
/// reversed (cons per child) and reversed once per `Let` node.
fn let_paths(doc: ir.Node(Nil), rev_path: List(Int)) -> List(List(Int)) {
  let #(exp, _) = doc
  let here = case exp {
    ir.Let(_, _, _) -> [list.reverse(rev_path)]
    _ -> []
  }
  list.flatten([
    here,
    ..list.index_map(ir.children(doc), fn(child, i) {
      let_paths(child, [i, ..rev_path])
    })
  ])
}

/// Render a probe for a reader: one value per line under the path.
pub fn render(path: List(Int), values: List(String)) -> String {
  case values {
    [] ->
      "probe ["
      <> string_of_path(path)
      <> "]: no value (run broke or node not evaluated)"
    _ -> "probe " <> string_of_path(path) <> ":\n" <> string_join(values)
  }
}

fn string_of_path(path: List(Int)) -> String {
  "[" <> int_list(path) <> "]"
}

fn int_list(path: List(Int)) -> String {
  case path {
    [] -> ""
    [head, ..rest] ->
      case rest {
        [] -> int.to_string(head)
        _ -> int.to_string(head) <> ", " <> int_list(rest)
      }
  }
}

fn string_join(values: List(String)) -> String {
  case values {
    [] -> ""
    [first, ..rest] ->
      case rest {
        [] -> "  " <> first
        _ -> "  " <> first <> "\n" <> string_join(rest)
      }
  }
}
