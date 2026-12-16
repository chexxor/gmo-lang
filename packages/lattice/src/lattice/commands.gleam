//// LR4 (docs/plan/structured-editors/lattice.md): the four commands over the
//// ONE structural channel.
////
//// Every command is an `Edit.Replace` value (LR8: `Replace` is the only
//// authoring channel for structural edits) - the commands compute the
//// replacement node and the path, `document.apply_edit` does the surgery.
//// Refusals are command-level and say exactly why (principle 5); a path
//// that does not resolve is refused here with weave's own wording, and
//// `apply_edit`'s `PathMismatch` stays the backstop for a stale path.
////
//// The vocabulary is the shared one (commands.md): `clear` replaces a node
//// with `Vacant` - always legal, the repair half of the monotonic surface;
//// `wrap` is the kind picker (the seven kinds the shipped weave M3 surface
//// carries); `insertMember` dispatches on the innermost chain kind around
//// the selection (cons/extend/case/apply spine) and inserts a hole member
//// after it; `fill` is lattice's name for what weave gets from the type
//// shadow's prefill - lattice has no type shadow, so the shape is an
//// argument (recorded design decision: when analysis arrives, the app can
//// default shapes from the checker; the command stays type-free).
////
//// Chain dispatch matches the RAW IR shapes (no `from_annotated`, so no F1
//// round-trip risk and no panic surface), verified against corpus dumps
//// 2026-12-16 (probe run, recorded in the Review entry):
//// - record layer   = `Apply(Apply(Extend(l), v), rest)`, terminal EMPTY;
//// - list layer     = `Apply(Apply(Cons, item), rest)`, terminal Tail;
//// - case arm layer = `Apply(Apply(Case(l), body), rest)`, terminal NoCases
////   or the otherwise node; a match node M = `Apply(arm_chain, top)`;
//// - apply spine    = `Apply(.., arg)` with the func side nested.
//// Member value paths are `layer + [0, 1]`; a chain descends via `[1]`.

import eyg/ir/tree as ir
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import lattice/document

/// Why a command could not be built. Each variant carries what the refusal
/// message needs; `reason` turns it into the exact sentence the UI shows.
pub type CommandError {
  /// The path does not name a node - weave's wording.
  PathNotFound
  /// `fill`: the position is not a hole. `what` names the node found there.
  NotAVacant(what: String)
  /// `fill` with a variable shape: the name is empty (the rule
  /// `document.parse_leaf` applies to variable leaves, mirrored).
  EmptyName
  /// A label was needed and none was given: `command` is `wrap` or
  /// `insertMember`, `slot` the name of the slot (weave's wording).
  MissingLabel(command: String, slot: String)
  /// `insertMember`: no chain encloses the selection.
  NoChain
  /// `insertMember`: the selection is not inside a chain member.
  NotAMember
}

/// The exact refusal sentence - principle 5: refusals say exactly why.
pub fn reason(error: CommandError) -> String {
  case error {
    PathNotFound -> "the path does not name a node in the document"
    NotAVacant(what) ->
      "this position is not a hole - fill replaces a `?` cell; the node here is "
      <> what
    EmptyName -> "a variable name may not be empty"
    MissingLabel(command, slot) ->
      command <> " needs a label (the " <> slot <> ")"
    NoChain -> "no chain around the selection"
    NotAMember ->
      "the selection is not inside a chain member - select a member to insert after"
  }
}

/// A constructed shape for `fill`. The floor set mirrors the cell kinds plus
/// the hole itself: filling a hole with a hole is the no-op, which keeps the
/// no-op-edit identity meaningful on this channel.
pub type Shape {
  ShapeInteger(value: Int)
  ShapeString(value: String)
  ShapeVariable(name: String)
  ShapeVacant
}

fn shape_node(shape: Shape) -> Result(ir.Node(Nil), CommandError) {
  case shape {
    ShapeInteger(value) -> Ok(n(ir.Integer(value)))
    ShapeString(value) -> Ok(n(ir.String(value)))
    ShapeVariable("") -> Error(EmptyName)
    ShapeVariable(name) -> Ok(n(ir.Variable(name)))
    ShapeVacant -> Ok(n(ir.Vacant))
  }
}

/// `fill` (LR4): replace the hole at `path` with `shape`. The only command
/// with a target precondition - it fills `?` cells and nothing else.
pub fn fill(
  node: ir.Node(Nil),
  path: List(Int),
  shape: Shape,
) -> Result(document.Edit, CommandError) {
  case shape_node(shape) {
    Error(error) -> Error(error)
    Ok(replacement) ->
      case node_at(node, path) {
        Error(_) -> Error(PathNotFound)
        Ok(#(ir.Vacant, _)) -> Ok(document.Replace(path, replacement))
        Ok(#(other, _)) -> Error(NotAVacant(describe(other)))
      }
  }
}

/// `clear` (W3.2 semantics, IR-native): replace the node at `path` with
/// `Vacant`. Always legal - a hole fits any slot - so this never refuses for
/// shape reasons; a path that does not resolve is `apply_edit`'s
/// `PathMismatch` (this command needs no document to build the edit).
pub fn clear(path: List(Int)) -> document.Edit {
  document.Replace(path, n(ir.Vacant))
}

/// The wrap kinds - the seven the shipped weave M3 surface carries (weave's
/// `WrapKind`), which subsume the four-kind digest (lambda/let/apply/match:
/// apply is `apply_fun`/`apply_arg` here). IR-native shapes, verified against
/// the corpus chain dumps.
pub type WrapKind {
  /// `(label) -> node`
  WrapLambda
  /// `[node]` - a one-item Cons chain
  WrapList
  /// `{label: node}` - a one-field Extend chain
  WrapRecord
  /// `let _ = <hole>` above the node - the node stays the body
  WrapLet
  /// `node(<hole>)` - the node becomes the function
  WrapApplyFun
  /// `<hole>(node)` - the node becomes the argument
  WrapApplyArg
  /// `match node { }` - the node is the scrutinee, no arms
  WrapMatch
}

/// Every kind, in picker order - weave's `all_wrap_kinds`.
pub fn all_wrap_kinds() -> List(WrapKind) {
  [
    WrapLambda,
    WrapList,
    WrapRecord,
    WrapLet,
    WrapApplyFun,
    WrapApplyArg,
    WrapMatch,
  ]
}

/// The wire name of a kind - weave's `wrap_kind_name`, in step with the LSP
/// side (gleam_cli decodes the same names).
pub fn wrap_kind_name(kind: WrapKind) -> String {
  case kind {
    WrapLambda -> "lambda"
    WrapList -> "list"
    WrapRecord -> "record"
    WrapLet -> "let"
    WrapApplyFun -> "apply_fun"
    WrapApplyArg -> "apply_arg"
    WrapMatch -> "match"
  }
}

/// `wrap` (W3.3 semantics, IR-native): replace the node at `path` with the
/// node wrapped in the kind's shape. Lambda and record need a label; the
/// other kinds carry no user vocabulary. Reserved-word validation is the
/// text layer's job (weave's M0 contract); lattice's channel is IR-only -
/// recorded boundary, see the Review entry.
pub fn wrap(
  node: ir.Node(Nil),
  path: List(Int),
  kind: WrapKind,
  label: String,
) -> Result(document.Edit, CommandError) {
  case kind {
    WrapLambda | WrapRecord ->
      case label {
        "" -> Error(MissingLabel("wrap", "parameter or field name"))
        _ -> wrap_surgery(node, path, kind, label)
      }
    _ -> wrap_surgery(node, path, kind, label)
  }
}

fn wrap_surgery(
  node: ir.Node(Nil),
  path: List(Int),
  kind: WrapKind,
  label: String,
) -> Result(document.Edit, CommandError) {
  case node_at(node, path) {
    Error(_) -> Error(PathNotFound)
    Ok(inner) -> Ok(document.Replace(path, wrap_node(kind, label, inner)))
  }
}

fn wrap_node(
  kind: WrapKind,
  label: String,
  inner: ir.Node(Nil),
) -> ir.Node(Nil) {
  case kind {
    WrapLambda -> n(ir.Lambda(label, inner))
    WrapList -> apply(apply(n(ir.Cons), inner), n(ir.Tail))
    WrapRecord -> apply(apply(n(ir.Extend(label)), inner), n(ir.Empty))
    WrapLet -> n(ir.Let("_", n(ir.Vacant), inner))
    WrapApplyFun -> apply(inner, n(ir.Vacant))
    WrapApplyArg -> apply(n(ir.Vacant), inner)
    WrapMatch -> apply(n(ir.NoCases), inner)
  }
}

/// The chain kinds `insertMember` dispatches on (weave's `ChainKind`).
pub type ChainKind {
  ChainCons
  ChainExtend
  ChainCase
  ChainApply
  ChainNoCases
}

pub fn chain_kind_name(kind: ChainKind) -> String {
  case kind {
    ChainCons -> "cons"
    ChainExtend -> "extend"
    ChainCase -> "case"
    ChainApply -> "apply"
    ChainNoCases -> "no_cases"
  }
}

// The chain found around a selection: the outermost chain node's path, the
// kind, and the member value paths (outermost member first). Public since
// LR4: the coverage surface reads the kind, the property tests read the
// members, and a host highlights a member by its path.
pub type Chain {
  Chain(root: List(Int), kind: ChainKind, members: List(List(Int)))
}

// The chain without its members: the root path and the kind only. Public
// since LR4 - the enumeration and the coverage surface classify every
// position of the corpus, and materializing a member list per position is
// retention that exhausts the heap on the deep programs (large/04_big_list:
// ~800 chain roots x ~800 member paths x ~800-int paths, 2026-12-16).
pub type ChainRef {
  ChainRef(root: List(Int), kind: ChainKind)
}

/// The innermost chain around `path`, by kind - the W3.5 coverage surface:
/// a host shows the kind before committing. `Error` when no chain encloses
/// the selection (weave's `chain_at`).
pub fn chain_at(
  node: ir.Node(Nil),
  path: List(Int),
) -> Result(Chain, CommandError) {
  find_chain(node, path)
}

/// `chain_at` without the member lists: the same walk, the same classification,
/// the same refusals - only the members stay unbuilt. Hosts that show the
/// kind (the picker, the coverage measurement) and enumeration passes that
/// filter candidates use this; anything that needs the member paths pays for
/// `chain_at`.
pub fn chain_ref_at(
  node: ir.Node(Nil),
  path: List(Int),
) -> Result(ChainRef, CommandError) {
  case ancestors(node, path) {
    Error(_) -> Error(PathNotFound)
    Ok(anc) ->
      case first_ref(anc) {
        Some(ref) -> Ok(ref)
        None -> Error(NoChain)
      }
  }
}

/// `insertMember` (W3.5 semantics, IR-native): insert a hole member after
/// the selected member of the innermost chain around `path`. The label is
/// the record field name (extend) or the tag name (case); cons and apply
/// insert a bare hole and ignore it.
pub fn insert_member(
  node: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(document.Edit, CommandError) {
  case find_chain(node, path) {
    Error(error) -> Error(error)
    Ok(chain) ->
      case chain.kind {
        ChainNoCases ->
          // The empty match takes a first arm whatever the selection inside
          // it is (weave: the arm goes before the `}`).
          case label {
            "" -> Error(MissingLabel("insertMember", "tag name"))
            _ -> first_arm(node, chain.root, label)
          }
        ChainExtend ->
          case label {
            "" -> Error(MissingLabel("insertMember", "field name"))
            _ ->
              marker_surgery(node, chain, path, label, fn(l) { n(ir.Extend(l)) })
          }
        ChainCase ->
          case label {
            "" -> Error(MissingLabel("insertMember", "tag name"))
            _ ->
              marker_surgery(node, chain, path, label, fn(l) { n(ir.Case(l)) })
          }
        ChainCons -> marker_surgery(node, chain, path, "", fn(_) { n(ir.Cons) })
        ChainApply -> apply_member_surgery(node, chain, path)
      }
  }
}

fn first_arm(
  node: ir.Node(Nil),
  root: List(Int),
  label: String,
) -> Result(document.Edit, CommandError) {
  let arm_path = step(root, 0)
  case node_at(node, arm_path) {
    Error(_) -> Error(NoChain)
    Ok(old) ->
      Ok(document.Replace(
        arm_path,
        apply(apply(n(ir.Case(label)), n(ir.Vacant)), old),
      ))
  }
}

/// Insert after a member of a marker chain (record/list/case): the new
/// layer goes in the slot after the member's layer - the next layer, or the
/// chain's terminal - and the node that sits there becomes its rest.
fn marker_surgery(
  node: ir.Node(Nil),
  chain: Chain,
  path: List(Int),
  label: String,
  marker: fn(String) -> ir.Node(Nil),
) -> Result(document.Edit, CommandError) {
  case selected_member(chain, path) {
    Error(error) -> Error(error)
    Ok(member) ->
      case insert_target(node, member) {
        Error(error) -> Error(error)
        Ok(#(target, old)) ->
          Ok(document.Replace(
            target,
            apply(apply(marker(label), n(ir.Vacant)), old),
          ))
      }
  }
}

/// Insert after a member of an apply spine, in one formula for every
/// position: `Replace(root + [0]*steps, Apply(node_at(root + [0]*steps),
/// Vacant))` - a new application of a hole to the partial spine, where
/// `steps` is the member path's [0] count. Verified by hand for f(a)(b):
/// after a -> f(a)(_)(b); after b -> f(a)(b)(_).
fn apply_member_surgery(
  node: ir.Node(Nil),
  chain: Chain,
  path: List(Int),
) -> Result(document.Edit, CommandError) {
  case selected_member(chain, path) {
    Error(error) -> Error(error)
    Ok(member) ->
      case apply_slot(chain, member) {
        Error(error) -> Error(error)
        Ok(slot) ->
          case node_at(node, slot) {
            Error(_) -> Error(NoChain)
            Ok(partial) ->
              Ok(document.Replace(slot, apply(partial, n(ir.Vacant))))
          }
      }
  }
}

fn apply_slot(
  chain: Chain,
  member: List(Int),
) -> Result(List(Int), CommandError) {
  let steps = list.length(member) - list.length(chain.root) - 1
  case steps {
    _ if steps < 0 -> Error(NotAMember)
    _ -> Ok(zeros(chain.root, steps))
  }
}

/// The deepest member whose value path contains the selection - weave's
/// walk up stops at the first chain node, which is that member's layer.
fn selected_member(
  chain: Chain,
  path: List(Int),
) -> Result(List(Int), CommandError) {
  // This stdlib's `list.find` returns `Result(a, Nil)`.
  case list.find(chain.members, fn(member) { is_prefix(member, path) }) {
    Ok(member) -> Ok(member)
    Error(Nil) -> Error(NotAMember)
  }
}

/// The surgery target for inserting after `member`: the slot after the
/// member's layer (`layer + [1]`), with the node that sits there now.
fn insert_target(
  node: ir.Node(Nil),
  member: List(Int),
) -> Result(#(List(Int), ir.Node(Nil)), CommandError) {
  // member = layer + [0, 1]; the target is layer + [1].
  case list.reverse(member) {
    [_, _, ..layer_reversed] -> {
      let layer = list.reverse(layer_reversed)
      let target = step(layer, 1)
      case node_at(node, target) {
        Ok(found) -> Ok(#(target, found))
        Error(_) -> Error(NoChain)
      }
    }
    _ -> Error(NotAMember)
  }
}

/// The innermost chain around the selection: the selection itself included,
/// walk up to the root; the first node that classifies as a chain wins.
/// Weave's `find_chain_walk`, over IR paths. The ancestors are collected in
/// ONE top-down descent (deepest first), so a walk-up never re-descends per
/// ancestor - the first version of this walked up with `case path { init ->`
/// and a bare `init` binds the WHOLE path, which recurred forever (2026-12-16,
/// caught by the first run of the property suite).
fn find_chain(
  node: ir.Node(Nil),
  path: List(Int),
) -> Result(Chain, CommandError) {
  case ancestors(node, path) {
    Error(_) -> Error(PathNotFound)
    Ok(anc) ->
      case first_chain(anc) {
        Some(chain) -> Ok(chain)
        None -> Error(NoChain)
      }
  }
}

/// (reversed path prefix, node) for the root and every step down `path`,
/// DEEPEST first: the last descendant is consed on first. One descent, one
/// child step each - the prefix is carried REVERSED so each step is an O(1)
/// prepend; the first version carried the prefix forward with
/// `list.append`, O(depth) per step and O(depth^2) per call, and the deep
/// cons programs (large/04_big_list, ~1600 deep) exhausted the JS heap
/// (2026-12-16, the first full-suite run).
fn ancestors(
  node: ir.Node(Nil),
  path: List(Int),
) -> Result(List(#(List(Int), ir.Node(Nil))), Nil) {
  collect_ancestors(node, [], path, [])
}

fn collect_ancestors(
  node: ir.Node(Nil),
  prefix_reversed: List(Int),
  remaining: List(Int),
  acc: List(#(List(Int), ir.Node(Nil))),
) -> Result(List(#(List(Int), ir.Node(Nil))), Nil) {
  let acc = [#(prefix_reversed, node), ..acc]
  case remaining {
    [] -> Ok(acc)
    [index, ..rest] ->
      case descend_one(node, index) {
        Error(_) -> Error(Nil)
        Ok(child) ->
          collect_ancestors(child, [index, ..prefix_reversed], rest, acc)
      }
  }
}

/// The deepest ancestor that classifies as a chain. The prefix is reversed
/// per ancestor only as `chain_of` is about to use it - and the walk stops at
/// the first chain, which on a marker chain is a handful of steps above the
/// selection, so the reversals stay O(depth) per call, not O(depth^2).
fn first_chain(ancestors: List(#(List(Int), ir.Node(Nil)))) -> Option(Chain) {
  case ancestors {
    [] -> None
    [#(prefix_reversed, anc_node), ..rest] ->
      case chain_of(anc_node, list.reverse(prefix_reversed)) {
        Some(chain) -> Some(chain)
        None -> first_chain(rest)
      }
  }
}

/// The members-free sibling of `first_chain`: the prefix is reversed once,
/// for the winner, and the walk never builds a member list.
fn first_ref(ancestors: List(#(List(Int), ir.Node(Nil)))) -> Option(ChainRef) {
  case ancestors {
    [] -> None
    [#(prefix_reversed, anc_node), ..rest] ->
      case kind_of(anc_node) {
        Some(kind) -> Some(ChainRef(list.reverse(prefix_reversed), kind))
        None -> first_ref(rest)
      }
  }
}

/// The chain classification, in dispatch order: marker chains first (a
/// record layer must never read as an apply spine), then the match node,
/// the empty match, the apply spine.
fn chain_of(node: ir.Node(Nil), path: List(Int)) -> Option(Chain) {
  case kind_of(node) {
    Some(kind) -> Some(Chain(path, kind, members_of(node, path)))
    None -> None
  }
}

/// The chain kind of a node, or `None` when the node is not a chain head.
/// Structure only - no path, no member lists; this is the predicate the
/// enumeration walks with, so it must stay allocation-free on the node side.
fn kind_of(node: ir.Node(Nil)) -> Option(ChainKind) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(func, _argument) ->
      case marker_of(func) {
        Some(#(ir.Extend(_), _)) -> Some(ChainExtend)
        Some(#(ir.Cons, _)) -> Some(ChainCons)
        Some(#(ir.Case(_), _)) -> Some(ChainCase)
        // marker_of only ever returns the three marker nodes, but the
        // compiler needs the whole `Some` family covered.
        Some(_) -> None
        None ->
          case func {
            // A match node M = Apply(arm_chain, top): the func side is the
            // arm chain, and its first node IS the first arm layer -
            // `Apply(Apply(Case(l), body), rest)`, the same shape a record
            // layer carries (verified against the corpus dump 2026-12-16).
            #(ir.Apply(#(ir.Apply(#(ir.Case(_), _), _), _), _), _) ->
              Some(ChainCase)
            // An empty match M = Apply(NoCases, top).
            #(ir.NoCases, _) -> Some(ChainNoCases)
            // An apply spine: the func side nests one Apply per argument.
            #(ir.Apply(_, _), _) -> Some(ChainApply)
            _ -> None
          }
      }
    _ -> None
  }
}

/// The member value paths of a classified node. Mirrors `kind_of`'s dispatch
/// shape for shape: the case kind splits the same way, the arm-layer node and
/// the match node that carries it read their members from different places.
fn members_of(node: ir.Node(Nil), path: List(Int)) -> List(List(Int)) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(func, _argument) ->
      case marker_of(func) {
        Some(#(ir.Extend(_), _)) -> record_member_paths(path, node)
        Some(#(ir.Cons, _)) -> list_member_paths(path, node)
        Some(#(ir.Case(_), _)) -> case_member_paths(path, node)
        Some(_) -> []
        None ->
          case func {
            // Match node: the arms hang on the func side, one level down.
            #(ir.Apply(#(ir.Apply(#(ir.Case(_), _), _), _), _), _) ->
              case_member_paths(step(path, 0), func)
            #(ir.NoCases, _) -> []
            #(ir.Apply(_, _), _) -> apply_member_paths(path, node)
            _ -> []
          }
      }
    _ -> []
  }
}

/// The marker an Apply's func side carries, when it is a chain marker
/// applied to its value: `Apply(Extend(l), v)` -> the Extend node.
fn marker_of(func: ir.Node(Nil)) -> Option(ir.Node(Nil)) {
  let #(exp, _meta) = func
  case exp {
    ir.Apply(inner, _value) ->
      case inner {
        #(ir.Extend(_), _) | #(ir.Cons, _) | #(ir.Case(_), _) -> Some(inner)
        _ -> None
      }
    _ -> None
  }
}

/// Member value paths of a record chain: `layer + [0, 1]`, descending via
/// `[1]`, until a non-layer node (the EMPTY terminal).
fn record_member_paths(
  path: List(Int),
  layer: ir.Node(Nil),
) -> List(List(Int)) {
  marker_member_paths(path, layer, fn(node) {
    let #(exp, _meta) = node
    case exp {
      ir.Apply(func, _argument) ->
        case marker_of(func) {
          Some(#(ir.Extend(_), _)) -> True
          _ -> False
        }
      _ -> False
    }
  })
}

fn list_member_paths(path: List(Int), layer: ir.Node(Nil)) -> List(List(Int)) {
  marker_member_paths(path, layer, fn(node) {
    let #(exp, _meta) = node
    case exp {
      ir.Apply(func, _argument) ->
        case marker_of(func) {
          Some(#(ir.Cons, _)) -> True
          _ -> False
        }
      _ -> False
    }
  })
}

fn case_member_paths(path: List(Int), layer: ir.Node(Nil)) -> List(List(Int)) {
  marker_member_paths(path, layer, fn(node) {
    let #(exp, _meta) = node
    case exp {
      ir.Apply(func, _argument) ->
        case marker_of(func) {
          Some(#(ir.Case(_), _)) -> True
          _ -> False
        }
      _ -> False
    }
  })
}

fn marker_member_paths(
  path: List(Int),
  layer: ir.Node(Nil),
  is_layer: fn(ir.Node(Nil)) -> Bool,
) -> List(List(Int)) {
  case is_layer(layer) {
    True -> {
      let #(exp, _meta) = layer
      case exp {
        ir.Apply(_func, argument) -> [
          step(step(path, 0), 1),
          ..marker_member_paths(step(path, 1), argument, is_layer)
        ]
        _ -> []
      }
    }
    False -> []
  }
}

/// An apply spine's members: the argument slot at each level, outermost
/// first (`root + [1]`, then down the func side). The spine needs at least
/// the one nested Apply `chain_of` matched, so the list is never empty.
fn apply_member_paths(path: List(Int), node: ir.Node(Nil)) -> List(List(Int)) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(func, _argument) -> [
      step(path, 1),
      ..apply_member_paths(step(path, 0), func)
    ]
    _ -> []
  }
}

// ---------------------------------------------------------------------------
// Path helpers
// ---------------------------------------------------------------------------

fn n(exp: ir.Expression(Nil)) -> ir.Node(Nil) {
  #(exp, Nil)
}

fn apply(func: ir.Node(Nil), argument: ir.Node(Nil)) -> ir.Node(Nil) {
  n(ir.Apply(func, argument))
}

fn step(path: List(Int), index: Int) -> List(Int) {
  list.append(path, [index])
}

fn zeros(path: List(Int), times: Int) -> List(Int) {
  case times {
    0 -> path
    _ -> zeros(step(path, 0), times - 1)
  }
}

fn is_prefix(prefix: List(Int), of: List(Int)) -> Bool {
  case prefix, of {
    [], _ -> True
    [p, ..rest], [o, ..more] if p == o -> is_prefix(rest, more)
    _, _ -> False
  }
}

/// The node a path names, walking `ir.children` order down from the root.
/// Public since LR4: the read-side counterpart of `document.replace_at` -
/// hosts show what the selection is, the property tests verify a command's
/// result position by position. Since LR7 this is `document.at` with the
/// error mapped to `Nil` - one walk, two surfaces.
pub fn node_at(
  node: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Nil) {
  result.map_error(document.at(node, path), fn(_) { Nil })
}

/// The number of `Variable(name)` nodes in the tree (LR7's binder-rename
/// check): a binder renamed away from `name` leaves every other occurrence
/// of `name` dangling, so the app refuses the rename when the candidate
/// document still holds this count. Conservative by design - a shadowed
/// occurrence also refuses, and the refusal REPORTS the count instead of
/// breaking the program (the LR7 gate); shadow-aware renaming is a recorded
/// boundary, not a silent one.
pub fn count_occurrences(node: ir.Node(Nil), name: String) -> Int {
  let #(exp, _meta) = node
  let self = case exp {
    ir.Variable(label) ->
      case label == name {
        True -> 1
        False -> 0
      }
    _ -> 0
  }
  self
  + list.fold(child_nodes(node), 0, fn(total, child) {
    total + count_occurrences(child, name)
  })
}

fn child_nodes(node: ir.Node(Nil)) -> List(ir.Node(Nil)) {
  let #(exp, _meta) = node
  case exp {
    ir.Lambda(_label, body) -> [body]
    ir.Apply(func, argument) -> [func, argument]
    ir.Let(_label, definition, body) -> [definition, body]
    _ -> []
  }
}

/// One child step down - the single step `node_at` recurses on, and the step
/// `ancestors` collects with, so the two share one definition of a child.
fn descend_one(node: ir.Node(Nil), index: Int) -> Result(ir.Node(Nil), Nil) {
  let #(exp, _meta) = node
  case index, exp {
    0, ir.Lambda(_label, body) -> Ok(body)
    0, ir.Apply(func, _argument) -> Ok(func)
    0, ir.Let(_label, definition, _body) -> Ok(definition)
    1, ir.Apply(_func, argument) -> Ok(argument)
    1, ir.Let(_label, _definition, body) -> Ok(body)
    _, _ -> Error(Nil)
  }
}

/// A short name for a node, for refusal messages.
fn describe(exp: ir.Expression(Nil)) -> String {
  case exp {
    ir.Variable(l) -> "variable " <> l
    ir.Lambda(l, _) -> "lambda " <> l
    ir.Apply(_, _) -> "an application"
    ir.Let(_, _, _) -> "a let"
    ir.Binary(_) -> "a binary"
    ir.Integer(v) -> "the integer " <> int.to_string(v)
    ir.String(_) -> "a string"
    ir.Tail -> "a tail marker"
    ir.Cons -> "a cons marker"
    ir.Vacant -> "a hole"
    ir.Empty -> "an empty marker"
    ir.Extend(l) -> "an extend marker (" <> l <> ")"
    ir.Select(l) -> "a select (" <> l <> ")"
    ir.Overwrite(l) -> "an overwrite marker (" <> l <> ")"
    ir.Tag(l) -> "a tag (" <> l <> ")"
    ir.Case(l) -> "a case marker (" <> l <> ")"
    ir.NoCases -> "a no-cases marker"
    ir.Perform(l) -> "a perform (" <> l <> ")"
    ir.Handle(l) -> "a handle (" <> l <> ")"
    ir.Builtin(i) -> "the builtin !" <> i
    ir.Reference(_) -> "a reference"
  }
}
