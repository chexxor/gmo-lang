//// Weave W3.8: the two effect diagnostics the compiler won't give you
//// (docs/plan/structured-editors/weave.md).
////
//// The checker already says `unhandled effect 'Log'` - but it blames the
//// perform, and the two failures it cannot localise are the ones this
//// module adds:
////
//// - **D1, top-level perform**: a `perform` at the module's top level is a
////   bug - modules are pure, no handler can be installed there, and the
////   effect surfaces as unhandled wherever the module is imported. The
////   checker's runtime hint ("run the program in a runtime that supports
////   it") sends the reader the wrong way; this diagnostic says the module-
////   purity sentence, at the perform.
//// - **D2, uncovered perform**: a function installs a handler for `Log`,
////   yet a perform of `Log` sits in the same function outside the handled
////   span. The type error for that perform lands far from the edit; this
////   diagnostic names the handler that does not cover it.
////
//// Both are SYNTACTIC: they walk the parsed IR, never the checker. That is
//// deliberate - they fire even where the pure checker stops at `Lookup`
//// (an import the context cannot resolve), which is exactly where an editor
//// reader needs them. The recorded boundary: D2 is per function scope - a
//// perform whose nearest enclosing function carries no handler of the label
//// stays silent here (the checker's MissingEffect is that case's report),
//// and a perform inside a nested lambda is attributed to the nested scope,
//// because whether an outer handler covers it depends on where the nested
//// function is called - a question this pass cannot answer.

import eyg/ir/tree as ir
import eyg/parser/location
import gleam/list
import gleam/option.{type Option, None, Some}
import touch_grass/source

pub type Kind {
  /// A perform at the module's top level, where no handler can be installed.
  TopLevelPerform
  /// A perform the enclosing function's handler does not cover.
  UncoveredPerform
}

pub type EffectDiagnostic {
  EffectDiagnostic(kind: Kind, span: location.Span, message: String)
}

/// Both diagnostics over one parsed document, D1 first. A document whose
/// meta is `Json` (an IR JSON envelope) carries no spans; the walk skips it
/// the way every other spanless node is skipped.
pub fn diagnostics(parsed: ir.Node(source.Location)) -> List(EffectDiagnostic) {
  list.append(top_level_performs(parsed), uncovered_performs(parsed))
}

// --- D1: the perform at the module's top level -----------------------------

fn top_level_performs(
  parsed: ir.Node(source.Location),
) -> List(EffectDiagnostic) {
  walk_top_level(parsed, False, [])
}

fn walk_top_level(
  node: ir.Node(source.Location),
  under_lambda: Bool,
  found: List(EffectDiagnostic),
) -> List(EffectDiagnostic) {
  let #(exp, meta) = node
  case exp {
    ir.Perform(label) ->
      case under_lambda {
        True -> found
        False -> [top_level_diagnostic(label, meta), ..found]
      }
    ir.Lambda(_parameter, body) -> walk_top_level(body, True, found)
    ir.Let(_label, definition, body) ->
      walk_top_level(
        body,
        under_lambda,
        walk_top_level(definition, under_lambda, found),
      )
    ir.Apply(func, argument) ->
      walk_top_level(
        argument,
        under_lambda,
        walk_top_level(func, under_lambda, found),
      )
    _ -> found
  }
}

fn top_level_diagnostic(
  label: String,
  meta: source.Location,
) -> EffectDiagnostic {
  EffectDiagnostic(
    kind: TopLevelPerform,
    span: span_of(meta),
    message: "perform '"
      <> label
      <> "' sits at the module's top level. Modules are pure, so no handler "
      <> "can be installed here: move the perform into a function and install "
      <> "a handler there, or the effect surfaces as unhandled wherever this "
      <> "module is imported",
  )
}

// --- D2: the handler that does not cover ------------------------------------

fn uncovered_performs(
  parsed: ir.Node(source.Location),
) -> List(EffectDiagnostic) {
  let scopes = lambda_bodies(parsed, [])
  list.flatten(list.map(scopes, scope_diagnoses))
}

/// Every lambda body in the tree, in visit order: each is one D2 scope. The
/// outer scope's walk stops at a nested lambda, and the nested body gets its
/// own scope here - a perform is attributed to exactly one scope.
fn lambda_bodies(
  node: ir.Node(source.Location),
  found: List(ir.Node(source.Location)),
) -> List(ir.Node(source.Location)) {
  let #(exp, _meta) = node
  case exp {
    ir.Lambda(_parameter, body) -> lambda_bodies(body, [body, ..found])
    ir.Let(_label, definition, body) ->
      lambda_bodies(body, lambda_bodies(definition, found))
    ir.Apply(func, argument) ->
      lambda_bodies(argument, lambda_bodies(func, found))
    _ -> found
  }
}

/// One scope's diagnoses: the performed labels a handler of the scope does
/// not cover. A scope with no handler is silent - that is the checker's
/// MissingEffect case, not D2's.
fn scope_diagnoses(body: ir.Node(source.Location)) -> List(EffectDiagnostic) {
  let collected = collect_scope(body, [], [], [])
  let #(handled, covered, performed) = collected
  case handled {
    [] -> []
    _ ->
      list.filter_map(performed, fn(entry) {
        let #(label, meta) = entry
        case
          list.contains(handled, label)
          && !list.any(covered, fn(pair) {
            let #(covered_label, span) = pair
            covered_label == label && contains_span(span, span_of(meta))
          })
        {
          True ->
            Ok(EffectDiagnostic(
              kind: UncoveredPerform,
              span: span_of(meta),
              message: "the handler for '"
                <> label
                <> "' does not cover this perform: it sits outside the "
                <> "handled span. Move the perform inside the handler's "
                <> "continuation, or install a second handler for it",
            ))
          False -> Error(Nil)
        }
      })
  }
}

/// The scope walk. Stops at a nested lambda (that body is its own scope).
/// Accumulates: the handled labels, the covered spans (one per handle
/// continuation, with the label it handles), and the performed labels.
fn collect_scope(
  node: ir.Node(source.Location),
  handled: List(String),
  covered: List(#(String, location.Span)),
  performed: List(#(String, source.Location)),
) -> #(
  List(String),
  List(#(String, location.Span)),
  List(#(String, source.Location)),
) {
  let #(exp, meta) = node
  case exp {
    ir.Lambda(_parameter, _body) -> #(handled, covered, performed)
    ir.Handle(label) -> #([label, ..handled], covered, performed)
    ir.Perform(label) -> #(handled, covered, [#(label, meta), ..performed])
    ir.Apply(func, argument) -> {
      // The handle's continuation, when this node is its apply spine: the
      // covered span of the label. The curried form `handle L(h, k)(lift)`
      // carries the continuation the same way - the spine's second argument.
      let covered = case handle_continuation(func, argument) {
        Some(#(label, continuation)) -> [
          #(label, span_of(continuation.1)),
          ..covered
        ]
        None -> covered
      }
      let #(handled, covered, performed) =
        collect_scope(func, handled, covered, performed)
      collect_scope(argument, handled, covered, performed)
    }
    ir.Let(_label, definition, body) -> {
      let #(handled, covered, performed) =
        collect_scope(definition, handled, covered, performed)
      collect_scope(body, handled, covered, performed)
    }
    _ -> #(handled, covered, performed)
  }
}

/// The continuation of a handle spine: when `argument` extends an apply
/// spine whose root is `Handle(label)`, the spine's second argument is the
/// continuation - the text the handler covers. `None` for a partial
/// application (no continuation yet) and for every other spine.
fn handle_continuation(
  func: ir.Node(source.Location),
  argument: ir.Node(source.Location),
) -> Option(#(String, ir.Node(source.Location))) {
  case spine_parts(func) {
    Some(#(ir.Handle(label), args)) ->
      case list.append(args, [argument]) {
        [_handler_node, continuation, ..] -> Some(#(label, continuation))
        _ -> None
      }
    _ -> None
  }
}

/// Decompose an apply spine into its root and its arguments, innermost
/// first. Every expression is its own spine with no arguments.
fn spine_parts(
  node: ir.Node(source.Location),
) -> Option(#(ir.Expression(source.Location), List(ir.Node(source.Location)))) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(func, argument) ->
      case spine_parts(func) {
        Some(#(root, args)) -> Some(#(root, list.append(args, [argument])))
        None -> None
      }
    _ -> Some(#(exp, []))
  }
}

fn contains_span(outer: location.Span, inner: location.Span) -> Bool {
  inner.0 >= outer.0 && inner.1 <= outer.1
}

fn span_of(meta: source.Location) -> location.Span {
  case meta {
    source.Location(origin: _, source: source.Text(code: _, span: span)) -> span
    source.Location(origin: _, source: source.Json) -> #(0, 0)
  }
}
