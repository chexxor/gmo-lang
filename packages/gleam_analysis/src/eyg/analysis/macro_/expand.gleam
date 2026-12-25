//// Hygienic macro expansion over parsed IR — the single
//// expansion phase pinned in
//// `notes/implicits-phase1-plan.md` (Resolutions #9) and
//// `notes/macros-flag-design.md`.
////
//// Pipeline: parse → expand → class-dictionary pass →
//// `infer.check`. Expansion is pure: no IO, no effects,
//// no new IR node. A macro invocation is an ordinary
//// application-shaped form, so parsing never needs the
//// expander.
////
//// Hygiene here is name-level and scope-set backed:
//// walking the tree carries a stack of binders, each
//// tagged with an internal scope token. A macro name
//// (`merge`, `True`, `False`) that a user binder in
//// scope shadows is left alone — the user's binding
//// wins, exactly as a reference with a scope set that
//// does not include the macro scope would resolve.
//// Introduced nodes keep the invocation's meta (span
//// and origin), so a diagnostic blames the source the
//// user wrote. Scope tokens live only in the internal
//// binder stack: they never appear in the returned tree,
//// so expansion is deterministic and canonical — the
//// same source expands to the same tree regardless of
//// how many binders were seen on the way.
////
//// Fuel bounds macro rewrites (32). Exhaustion is a
//// distinct failure from any type error, naming the
//// bound and the macro being expanded.
////

import eyg/ir/tree as ir
import gleam/int

/// The expansion fuel bound: macro rewrites per program.
pub const fuel: Int = 32

pub type Failure(m) {
  Failure(at: m, reason: String)
}

type State {
  State(fuel: Int, next_scope: Int, binders: List(#(String, Int)))
}

/// Expand `tree` when `enabled`; when disabled the tree is
/// returned untouched — the flag-off contract.
pub fn expand(
  tree: ir.Node(m),
  enabled: Bool,
) -> Result(ir.Node(m), List(Failure(m))) {
  case enabled {
    False -> Ok(tree)
    True ->
      expand_node(tree, State(fuel: fuel, next_scope: 0, binders: []))
      |> result_map_first
      |> result_to_list
  }
}

fn result_map_first(
  result: Result(#(ir.Node(m), State), Failure(m)),
) -> Result(ir.Node(m), Failure(m)) {
  case result {
    Ok(#(tree, _)) -> Ok(tree)
    Error(failure) -> Error(failure)
  }
}

fn result_to_list(
  result: Result(ir.Node(m), Failure(m)),
) -> Result(ir.Node(m), List(Failure(m))) {
  case result {
    Ok(tree) -> Ok(tree)
    Error(failure) -> Error([failure])
  }
}

fn expand_node(
  node: ir.Node(m),
  state: State,
) -> Result(#(ir.Node(m), State), Failure(m)) {
  case node {
    #(ir.Lambda(label, body), meta) -> {
      let state = State(..state, next_scope: state.next_scope + 1)
      let state =
        State(..state, binders: [
          #(label, state.next_scope - 1),
          ..state.binders
        ])
      use #(body, state) <- result_then(expand_node(body, state))
      Ok(#(#(ir.Lambda(label, body), meta), state))
    }
    #(ir.Let(label, definition, body), meta) -> {
      use #(definition, state) <- result_then(expand_node(definition, state))
      let state = State(..state, next_scope: state.next_scope + 1)
      let state =
        State(..state, binders: [
          #(label, state.next_scope - 1),
          ..state.binders
        ])
      use #(body, state) <- result_then(expand_node(body, state))
      Ok(#(#(ir.Let(label, definition, body), meta), state))
    }
    #(ir.Apply(func, argument), meta) ->
      expand_apply(func, argument, meta, state)
    #(ir.Variable(name), meta) -> {
      case bound(state, name) {
        True -> Ok(#(node, state))
        False ->
          case name {
            "True" -> rewrite(state, #(ir.Variable("true"), meta), "True")
            "False" -> rewrite(state, #(ir.Variable("false"), meta), "False")
            _ -> Ok(#(node, state))
          }
      }
    }
    _ -> Ok(#(node, state))
  }
}

fn expand_apply(
  func: ir.Node(m),
  argument: ir.Node(m),
  meta: m,
  state: State,
) -> Result(#(ir.Node(m), State), Failure(m)) {
  // A two-argument `merge(a, b)` whose head is not a user
  // binding becomes `merge_records(a, b)`; a two-argument
  // `add(x, y)` whose head is not a user binding is
  // dictionary-inserted when both arguments are literals
  // of the same kind. Anything else is left for
  // inference to report, after expanding the parts.
  case func {
    #(ir.Apply(head, first), _) ->
      case head {
        #(ir.Variable("merge"), head_meta) ->
          case bound(state, "merge") {
            False ->
              expand_merge(first, argument, func_meta(func), head_meta, state)
            True -> expand_children(func, argument, meta, state)
          }
        #(ir.Variable("add"), head_meta) ->
          // Unlike `merge`, a user binding named `add` does not
          // shadow insertion: insertion is for the user's own
          // dictionary-first `add`, and the literal-keyed
          // rewrite is what makes `add(1, 2)` usable. A user
          // who wants a plain two-argument `add` runs without
          // the flag (or names the function something else).
          expand_add(first, argument, func_meta(func), head_meta, meta, state)
        _ -> expand_children(func, argument, meta, state)
      }
    _ -> expand_children(func, argument, meta, state)
  }
}

/// Dictionary insertion, keyed on literal types only:
/// `add(1, 2)` becomes `add(add_int, 1, 2)` and
/// `add("a", "b")` becomes `add(add_string, "a", "b")`.
/// The instance names are the prelude convention; the
/// program must bind them. Anything not syntactically
/// determinable — a variable argument, mixed literal
/// kinds — is an explicit error naming the shape that
/// was expected, never a guess and never a search.
fn expand_add(
  first: ir.Node(m),
  second: ir.Node(m),
  func_meta: m,
  head_meta: m,
  meta: m,
  state: State,
) -> Result(#(ir.Node(m), State), Failure(m)) {
  use #(first, state) <- result_then(expand_node(first, state))
  use #(second, state) <- result_then(expand_node(second, state))
  case literal_kind(first), literal_kind(second) {
    Ok(kind), Ok(same) if kind == same -> {
      use #(dictionary, state) <- result_then(rewrite(
        state,
        #(ir.Variable(instance_for(kind)), head_meta),
        "add",
      ))
      Ok(#(
        #(
          ir.Apply(
            #(
              ir.Apply(
                #(
                  ir.Apply(#(ir.Variable("add"), head_meta), dictionary),
                  func_meta,
                ),
                first,
              ),
              func_meta,
            ),
            second,
          ),
          meta,
        ),
        state,
      ))
    }
    _, _ ->
      Error(Failure(
        at: meta,
        reason: "add(x, y) is only rewritten when both arguments are literals of the same kind (Integer or String); write add(add_int, x, y) or add(add_string, x, y) explicitly",
      ))
  }
}

fn literal_kind(node: ir.Node(m)) -> Result(String, Nil) {
  case node {
    #(ir.Integer(_), _) -> Ok("Integer")
    #(ir.String(_), _) -> Ok("String")
    _ -> Error(Nil)
  }
}

fn instance_for(kind: String) -> String {
  case kind {
    "Integer" -> "add_int"
    _ -> "add_string"
  }
}

fn expand_children(
  func: ir.Node(m),
  argument: ir.Node(m),
  meta: m,
  state: State,
) -> Result(#(ir.Node(m), State), Failure(m)) {
  use #(func, state) <- result_then(expand_node(func, state))
  use #(argument, state) <- result_then(expand_node(argument, state))
  Ok(#(#(ir.Apply(func, argument), meta), state))
}

fn expand_merge(
  first: ir.Node(m),
  second: ir.Node(m),
  func_meta: m,
  head_meta: m,
  state: State,
) -> Result(#(ir.Node(m), State), Failure(m)) {
  use #(rewritten, state) <- result_then(rewrite(
    state,
    #(ir.Variable("merge_records"), head_meta),
    "merge",
  ))
  use #(first, state) <- result_then(expand_node(first, state))
  use #(second, state) <- result_then(expand_node(second, state))
  Ok(#(
    #(ir.Apply(#(ir.Apply(rewritten, first), func_meta), second), func_meta),
    state,
  ))
}

/// Spend one unit of fuel to install a rewritten node.
/// The rewritten node carries the invocation's meta, so
/// its span and origin are the source the user wrote.
fn rewrite(
  state: State,
  node: ir.Node(m),
  name: String,
) -> Result(#(ir.Node(m), State), Failure(m)) {
  case state.fuel > 0 {
    False ->
      Error(Failure(
        at: node.1,
        reason: "macro expansion fuel exhausted ("
          <> int.to_string(fuel)
          <> "): macro "
          <> name
          <> " exceeded the expansion bound",
      ))
    True -> Ok(#(node, State(..state, fuel: state.fuel - 1)))
  }
}

/// Is `name` bound by a user binder in scope? A user
/// binding shadows the macro of the same name.
fn bound(state: State, name: String) -> Bool {
  case state.binders {
    [] -> False
    [#(binder, _), ..rest] ->
      binder == name || bound(State(..state, binders: rest), name)
  }
}

fn func_meta(node: ir.Node(m)) -> m {
  node.1
}

fn result_then(
  result: Result(#(ir.Node(m), State), Failure(m)),
  f: fn(#(ir.Node(m), State)) -> Result(#(ir.Node(m), State), Failure(m)),
) -> Result(#(ir.Node(m), State), Failure(m)) {
  case result {
    Ok(pair) -> f(pair)
    Error(failure) -> Error(failure)
  }
}
