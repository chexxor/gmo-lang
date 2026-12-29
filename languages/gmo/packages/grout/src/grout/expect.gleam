//// The expect map: what type every hole expects (grout.md §8 V4; I3).
////
//// Every `Vacant` in a document has an EXPECTED type — what its position
//// requires before the value is supplied — or an honest Unknown. This module
//// computes that per hole by reusing the ONE checker the language already has
//// (`eyg_analysis`'s levels-J inference, the same module `eyg check` and the
//// LSP drive): ONE run per document, no new pass, no second checker (the
//// holes precedent, C2).
////
//// The mechanism is uniform, not per-node. Inference is unification-based, so
//// a position's requirement is already propagated to the hole: when a hole
//// sits where a type is known (the argument of `!int_add`, a list element
//// beside integers, a let-bound name used as an integer), the hole's fresh
//// type variable is unified with that type; `binding.resolve` follows it. A
//// hole whose position constrains nothing stays an unbound variable — the
//// honest Unknown, never a fabricated type.
////
//// The walk below is ONE TABLE OVER CONSTRUCTOR SHAPES (the kill-rule bet,
//// lattice M0's datum): it dispatches on the parent constructor and the child
//// slot — Apply's func/argument, Let's definition/body, Lambda's body (the
//// three constructors `ir.children` gives sub-expression slots to; chain
//// members ride Apply spines) — and no node carries hand-written per-node
//// code. The expected type in every case is read from the checker's own
//// output (the resolved inferred type), so the table is the shape and the
//// checker is the data. If a case ever needed special-casing a specific node,
//// the kill rule would fire and the typed-hole surface would descope to
//// inference-only; it does not (see the V4 Review entry).
////
//// Every function is total: a document the pure context cannot resolve (an
//// import) stops at the `Lookup` and the caller decides — the same boundary
//// `eyg check` and the LSP carry.

import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/type_/binding
import eyg/analysis/type_/binding/debug
import eyg/analysis/type_/binding/error
import eyg/analysis/type_/isomorphic as t
import eyg/ir/tree as ir
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}

/// The inferred tree's node annotation: `#(Result, Mono, Mono, env)` — the
/// verdict, the type inference gave this node, its effect, and the scope.
type InfAnn =
  #(
    Result(Nil, error.Reason),
    binding.Mono,
    binding.Mono,
    List(#(String, binding.Poly)),
  )

/// What a hole's position requires: a concrete expected type, or the honest
/// Unknown (the position constrains nothing — the hole's type stays a free
/// variable).
pub type Expectation {
  Expected(typ: binding.Mono)
  Unknown
}

/// The expected type rendered for a reader — the `T` of the `? : T` decoration
/// — or `"Unknown"` when the position constrains nothing.
pub fn render(expectation: Expectation) -> String {
  case expectation {
    Expected(typ) -> debug.render_type(typ)
    Unknown -> "Unknown"
  }
}

/// True when the position carries no expectation (the honest Unknown).
pub fn is_unknown(expectation: Expectation) -> Bool {
  case expectation {
    Expected(_) -> False
    Unknown -> True
  }
}

/// Run the one checker over `doc` and return the expectation for EVERY hole,
/// keyed by its path (child indices from the root, document order). `Error`
/// carries the reference a `Lookup` stopped on (an import the pure context
/// cannot resolve).
pub fn expect_all(
  doc: ir.Node(Nil),
) -> Result(List(#(List(Int), Expectation)), ir.Reference) {
  case infer.check(infer.pure(), doc) {
    infer.Done(analysis) ->
      Ok(go_collect(analysis.tree, analysis.bindings, [], []))
    infer.Lookup(reference: reference, resume: _) -> Error(reference)
  }
}

/// The resolved type of an arbitrary node, or `Unbound` when the checker
/// left its type a free variable (the honest unknown — never fabricated).
pub type NodeType {
  Typed(typ: binding.Mono)
  Unbound
}

/// Render a node type for a reader, or `"Unknown"` when unbound.
pub fn render_node_type(node_type: NodeType) -> String {
  case node_type {
    Typed(typ) -> debug.render_type(typ)
    Unbound -> "Unknown"
  }
}

/// Run the ONE checker once and return both maps: every hole's expectation
/// (as `expect_all`) and every node's resolved type, keyed by path. The
/// walk is the same slot table as `go_collect` over the same inferred
/// tree — one inference run, two views of it, never a second checker.
pub fn expect_all_with_types(
  doc: ir.Node(Nil),
) -> Result(
  #(List(#(List(Int), Expectation)), List(#(List(Int), NodeType))),
  ir.Reference,
) {
  case infer.check(infer.pure(), doc) {
    infer.Done(analysis) ->
      Ok(go_collect_all(analysis.tree, analysis.bindings, [], [], []))
    infer.Lookup(reference: reference, resume: _) -> Error(reference)
  }
}

/// The type at a single path, or `None` when the path names no node.
/// Reuses `expect_all_with_types` — one checker run per call, as with
/// `expect_at`.
pub fn type_at(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(Option(NodeType), ir.Reference) {
  case expect_all_with_types(doc) {
    Error(reference) -> Error(reference)
    Ok(#(_, types)) ->
      case
        list.find(types, fn(entry) {
          let #(node, _) = entry
          node == path
        })
      {
        Ok(#(_, node_type)) -> Ok(Some(node_type))
        Error(Nil) -> Ok(None)
      }
  }
}

/// The expectation at a single path, or `None` when the path names no hole.
pub fn expect_at(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(Option(Expectation), ir.Reference) {
  case expect_all(doc) {
    Error(reference) -> Error(reference)
    Ok(expectations) ->
      case
        list.find(expectations, fn(entry) {
          let #(hole, _) = entry
          hole == path
        })
      {
        Ok(#(_, expectation)) -> Ok(Some(expectation))
        Error(Nil) -> Ok(None)
      }
  }
}

// ---------------------------------------------------------------------------
// The walk — one table over constructor shapes
// ---------------------------------------------------------------------------

/// The child slots, in `ir.children` order: Apply (func, argument), Let
/// (definition, body), Lambda (body). Every other constructor has none — chain
/// members ride Apply spines, so the Apply slot recursion reaches them.
fn child_slots(node: ir.Node(InfAnn)) -> List(ir.Node(InfAnn)) {
  let #(exp, _) = node
  case exp {
    ir.Apply(func, argument) -> [func, argument]
    ir.Let(_, definition, body) -> [definition, body]
    ir.Lambda(_, body) -> [body]
    _ -> []
  }
}

// Paths are accumulated REVERSED ([index, ..parent]) and reversed once
// when a hole is recorded: `list.append` per child is O(depth), so the
// old walk was quadratic on deep documents (chains, big lists).
fn go_collect(
  node: ir.Node(InfAnn),
  bindings: Dict(Int, binding.Binding),
  rev_path: List(Int),
  acc: List(#(List(Int), Expectation)),
) -> List(#(List(Int), Expectation)) {
  let #(exp, annot) = node
  case exp {
    ir.Vacant -> {
      // The hole's expectation: the Mono the inference stamped (the fresh
      // variable the position's requirement is unified into), resolved against
      // the final bindings. A bound variable follows to the type the position
      // required; an unbound one is the honest Unknown.
      let #(_, typ, _, _) = annot
      let resolved = binding.resolve(typ, bindings)
      let expectation = case resolved {
        t.Var(_) -> Unknown
        _ -> Expected(resolved)
      }
      [#(list.reverse(rev_path), expectation), ..acc]
    }
    _ -> go_children(child_slots(node), bindings, rev_path, 0, acc)
  }
}

fn node_type_of(
  annot: InfAnn,
  bindings: Dict(Int, binding.Binding),
) -> NodeType {
  let #(_, typ, _, _) = annot
  case binding.resolve(typ, bindings) {
    t.Var(_) -> Unbound
    resolved -> Typed(resolved)
  }
}

fn go_collect_all(
  node: ir.Node(InfAnn),
  bindings: Dict(Int, binding.Binding),
  rev_path: List(Int),
  holes: List(#(List(Int), Expectation)),
  types: List(#(List(Int), NodeType)),
) -> #(List(#(List(Int), Expectation)), List(#(List(Int), NodeType))) {
  let #(exp, annot) = node
  let node_type = node_type_of(annot, bindings)
  let types = [#(list.reverse(rev_path), node_type), ..types]
  case exp {
    ir.Vacant -> {
      let expectation = case node_type {
        Typed(typ) -> Expected(typ)
        Unbound -> Unknown
      }
      go_children_all(
        child_slots(node),
        bindings,
        rev_path,
        0,
        [#(list.reverse(rev_path), expectation), ..holes],
        types,
      )
    }
    _ -> go_children_all(child_slots(node), bindings, rev_path, 0, holes, types)
  }
}

fn go_children_all(
  children: List(ir.Node(InfAnn)),
  bindings: Dict(Int, binding.Binding),
  rev_path: List(Int),
  index: Int,
  holes: List(#(List(Int), Expectation)),
  types: List(#(List(Int), NodeType)),
) -> #(List(#(List(Int), Expectation)), List(#(List(Int), NodeType))) {
  case children {
    [] -> #(holes, types)
    [child, ..rest] -> {
      let #(holes, types) =
        go_collect_all(child, bindings, [index, ..rev_path], holes, types)
      go_children_all(rest, bindings, rev_path, index + 1, holes, types)
    }
  }
}

fn go_children(
  children: List(ir.Node(InfAnn)),
  bindings: Dict(Int, binding.Binding),
  rev_path: List(Int),
  index: Int,
  acc: List(#(List(Int), Expectation)),
) -> List(#(List(Int), Expectation)) {
  case children {
    [] -> acc
    [child, ..rest] ->
      go_collect(
        child,
        bindings,
        [index, ..rev_path],
        go_children(rest, bindings, rev_path, index + 1, acc),
      )
  }
}
