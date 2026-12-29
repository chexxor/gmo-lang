//// The repair layer (grout.md §8 V3): delete, grout & repair.
////
//// The grouter reduces over EYG IR (grout.md §2, correction 3): the paper's
//// convex/concave grout over a token stream becomes `Vacant` surgery —
////
//// - **clear-on-delete**: the node at a path becomes `Vacant`, in place.
////   Always legal — `Vacant` fits any slot (I1), so nothing is ever orphaned.
////   The N2 infix rule is this operation's consequence, not a special case:
////   a builtin whose argument slot is vacated holds `Vacant` *in the slot*,
////   the spine intact.
//// - **chain surgery**: `remove_member` removes one member of a record /
////   list / match / argument spine and rebuilds the spine with the remaining
////   members and its terminator. The refusals carry the classes weave W3.5
////   measured over the corpus: the `f()` class (removing a call's only
////   argument leaves `f()`, which EYG refuses — "unexpected `)`"), the
////   empty-match class (`NoCases` has no arms to remove) and the
////   else-terminated class (a chain whose bottom is an else expression has
////   no known terminator to rebuild under).
//// - **the fill round trip**: `grout`, the repair pass, is the identity on
////   every state the surface produces and a fixed point everywhere — the
////   holes round trip (abstract then fill == identity) proves
////   refill-after-abstract, and V3 re-verifies it at every corpus position
////   (the P5 sweep). "Vacant collapse after a fill" is that round trip: the
////   document collapses back to its canonical form, and the pass that
////   witnesses the collapse is idempotent (P5).
////
//// Every operation is total over `(doc, path)`: an edit that cannot apply
//// returns a `create.Refusal` with its reason, and the document is untouched
//// (the holes posture — nothing is refused halfway).

import eyg/ir/tree as ir
import gleam/list
import gleam/option.{type Option, None, Some}
import grout/create
import holes/document as holes

// ---------------------------------------------------------------------------
// clear — delete to a hole, never an orphan
// ---------------------------------------------------------------------------

/// Clear-on-delete: the node at `path` becomes `Vacant`, in place. Always
/// legal — including the root (the document becomes the seed again) and a
/// builtin's argument slot (the spine stays intact: N2's rule).
pub fn clear(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), create.Refusal) {
  case holes.replace_at(doc, path, ir.vacant()) {
    Ok(updated) -> Ok(updated)
    Error(error) -> Error(create.Inherent(what: describe_edit(error)))
  }
}

// ---------------------------------------------------------------------------
// remove_member — chain surgery with recorded refusals
// ---------------------------------------------------------------------------

/// Remove the chain member that contains the node at `path` — the innermost
/// member wins, at any depth: a chain inside a let's definition, a member
/// value or a match subject is reached by descending the non-chain nodes
/// above it.
///
/// Dispatch mirrors `create.insert_member`, in reverse:
/// - record / list / match spine: one member leaves, the spine rebuilds with
///   the remaining members and its terminator; the sole member's removal
///   collapses the spine to the terminator (Empty / Tail / NoCases — a list
///   loses its last member as `Empty`, not a bare `Tail`);
/// - subject match (`App(chain, subject)`): the arms live in the chain part,
///   which rides in the FUNC position; the surgery happens there and the
///   subject — a sibling of the members, at `[1]` — rides along untouched;
/// - call spine: one argument leaves; the sole argument's removal refuses —
///   the `f()` class, inherent (weave W3.5: EYG refuses `f()`);
/// - a field access (`App(Sel(field), receiver)`) is not a chain (W3.5's
///   paren dispatch rule) — refuses;
/// - anything not under a chain member refuses.
pub fn remove_member(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), create.Refusal) {
  case holes.node_at(doc, path) {
    Ok(#(ir.NoCases, _)) ->
      Error(create.Inherent(what: "the match has no arms to remove"))
    Ok(_) ->
      case find_member(doc, [], path) {
        None -> Error(create.Inherent(what: "not a chain member"))
        Some(found) -> remove_found(doc, found)
      }
    Error(error) -> Error(create.Inherent(what: describe_edit(error)))
  }
}

/// What `find_member` located.
type Found {
  Found(
    // the spine's path: the chain node itself. For a subject match
    // (App(chain, subject)) this is the chain part — the subject is a sibling
    // of the members, not one, and rides along untouched.
    spine_path: List(Int),
    kind: create.ChainKind,
    // the member's 0-based index and the member count — the count of the
    // WHOLE spine, carried through the recursion (the remaining list's length
    // is not it: the `f()` class decides on the whole)
    index: Int,
    count: Int,
  )
}

/// The innermost chain member whose subtree contains `path` (or that `path`
/// is). At every spine the member's subtree is searched first — the innermost
/// member wins; a member that holds no deeper member is the answer.
fn find_member(
  doc: ir.Node(Nil),
  base: List(Int),
  path: List(Int),
) -> Option(Found) {
  case holes.node_at(doc, base) {
    Ok(node) -> go_find(doc, base, path, node)
    Error(_) -> None
  }
}

fn go_find(
  doc: ir.Node(Nil),
  base: List(Int),
  path: List(Int),
  node: ir.Node(Nil),
) -> Option(Found) {
  // Record / list / match chains: members down the argument position, ending
  // in Empty / Tail / NoCases.
  case spine_at(node) {
    Some(#(kind, members)) ->
      scan_members(doc, base, path, members, kind, 0, list.length(members))
    // No spine here. A subject match (App(chain, subject)) is the one node
    // whose chain rides in the FUNC position: the chain part at [0] is a
    // NoCases-terminated match spine, and the surgery happens there — the
    // subject sits at [1], a sibling of the members, and rides along.
    None ->
      case node {
        #(ir.Apply(func, _argument), _) ->
          case spine_at(func) {
            Some(#(create.ChainMatch, _members)) ->
              case find_member(doc, list.append(base, [0]), path) {
                Some(found) -> Some(found)
                None -> descend(doc, base, path, node)
              }
            _ ->
              case call_spine(doc, base, path, node) {
                Some(found) -> Some(found)
                None -> descend(doc, base, path, node)
              }
          }
        _ ->
          case call_spine(doc, base, path, node) {
            Some(found) -> Some(found)
            None -> descend(doc, base, path, node)
          }
      }
  }
}

/// The innermost chain member below `node`: no chain at this node or in any
/// subtree — `None`. Children are searched in order; a subtree hit is the
/// answer, so the innermost member containing `path` wins — a chain inside a
/// let's definition, a record or list member value, or a match subject.
fn descend(
  doc: ir.Node(Nil),
  base: List(Int),
  path: List(Int),
  node: ir.Node(Nil),
) -> Option(Found) {
  descend_go(doc, base, path, ir.children(node), 0)
}

fn descend_go(
  doc: ir.Node(Nil),
  base: List(Int),
  path: List(Int),
  kids: List(ir.Node(Nil)),
  index: Int,
) -> Option(Found) {
  case kids {
    [] -> None
    [_kid, ..rest] ->
      case find_member(doc, list.append(base, [index]), path) {
        Some(found) -> Some(found)
        None -> descend_go(doc, base, path, rest, index + 1)
      }
  }
}

/// The spine of `node` if it is a record / list / match chain: the kind and
/// the members (down the argument position). The LEFTMOST HEAD decides the
/// kind (the V2 convention, weave W3.5) — `go_spine` alone is not enough: a
/// call spine whose last argument happens to end in `Empty` (`f(people,
/// {k: v})`) buries the terminator at the bottom of its argument chain, and
/// `go_spine` would collect the call's func chain as "record members". The
/// head gate refuses that class: a call spine is `call_spine`'s business.
fn spine_at(
  node: ir.Node(Nil),
) -> Option(#(create.ChainKind, List(ir.Node(Nil)))) {
  case create.chain_kind(node) {
    create.ChainRecord ->
      case create.spine_members(node, #(ir.Empty, Nil)) {
        Some(members) -> Some(#(create.ChainRecord, members))
        None -> None
      }
    create.ChainList ->
      case create.spine_members(node, #(ir.Tail, Nil)) {
        Some(members) -> Some(#(create.ChainList, members))
        None -> None
      }
    create.ChainMatch ->
      case create.spine_members(node, #(ir.NoCases, Nil)) {
        Some(members) -> Some(#(create.ChainMatch, members))
        None -> None
      }
    create.ChainApply -> None
  }
}

/// Which member of a spine contains `path`. Member i sits at
/// `base ++ [1] x i ++ [0]` (the spine nests through the ARGUMENT position);
/// the innermost member containing the path wins — a member whose subtree
/// holds a deeper member is not the answer. `count` is the WHOLE spine's
/// member count, carried through the recursion.
fn scan_members(
  doc: ir.Node(Nil),
  base: List(Int),
  path: List(Int),
  members: List(ir.Node(Nil)),
  kind: create.ChainKind,
  index: Int,
  count: Int,
) -> Option(Found) {
  case members {
    [] -> None
    [_member, ..rest] -> {
      let member_path =
        list.append(list.append(base, list.repeat(1, index)), [0])
      case is_prefix(member_path, path) {
        True ->
          case find_member(doc, member_path, path) {
            Some(deeper) -> Some(deeper)
            None ->
              Some(Found(
                spine_path: base,
                kind: kind,
                index: index,
                count: count,
              ))
          }
        False -> scan_members(doc, base, path, rest, kind, index + 1, count)
      }
    }
  }
}

/// The call spine: arguments nest through the FUNC position —
/// `App(App(App(f, a), b), c)` — so argument j (0-based) sits at
/// `base ++ [0] x (n - 1 - j) ++ [1]` and the head at `base ++ [0] x n`.
/// The sole argument's removal is the `f()` class: inherent. A `Select`
/// argument marks a field access, not a chain (W3.5's paren dispatch rule).
/// The leftmost head must be a CALLEE: an `Overwrite`-headed chain is a
/// spread record `{k: v, ..base}`'s overwrite application, not a call — its
/// "arguments" are the spread's value and base, not removable arguments.
fn call_spine(
  doc: ir.Node(Nil),
  base: List(Int),
  path: List(Int),
  node: ir.Node(Nil),
) -> Option(Found) {
  // Only a plain call spine: a record/list/match spine (well-formed or not)
  // is spine_at's or the subject check's business — a spread-tailed list
  // ([1, ..t]) must NOT be treated as a call spine, or removing an "argument"
  // would produce a malformed App(Cons, x).
  case create.chain_kind(node), callee_head(node) {
    create.ChainApply, True ->
      case arguments_of(node) {
        None -> None
        Some(#(_head, args)) ->
          call_spine_go(doc, base, path, args, 0, list.length(args))
      }
    _, _ -> None
  }
}

/// Whether the leftmost head of an Apply chain is a callee — not a chain
/// marker (Extend / Cons / Case — `chain_kind` already routes those away) and
/// not a terminator or spread marker (Empty / Tail / NoCases / Overwrite),
/// whose application is a spine shape, not a call.
fn callee_head(node: ir.Node(Nil)) -> Bool {
  case node {
    #(ir.Apply(func, _argument), _) -> callee_head(func)
    #(ir.Extend(_), _) -> False
    #(ir.Cons, _) -> False
    #(ir.Case(_), _) -> False
    #(ir.Overwrite(_), _) -> False
    #(ir.Empty, _) -> False
    #(ir.Tail, _) -> False
    #(ir.NoCases, _) -> False
    _ -> True
  }
}

fn call_spine_go(
  doc: ir.Node(Nil),
  base: List(Int),
  path: List(Int),
  args: List(ir.Node(Nil)),
  index: Int,
  count: Int,
) -> Option(Found) {
  case args {
    [] -> None
    [_arg, ..rest] -> {
      let arg_path =
        list.append(list.append(base, list.repeat(0, count - 1 - index)), [1])
      case is_prefix(arg_path, path) {
        True ->
          // The innermost member wins: the argument's own subtree is
          // searched first (f([1, 2]) — the list's elements are members).
          case find_member(doc, arg_path, path) {
            Some(deeper) -> Some(deeper)
            None ->
              Some(Found(
                spine_path: base,
                kind: create.ChainApply,
                index: index,
                count: count,
              ))
          }
        False -> call_spine_go(doc, base, path, rest, index + 1, count)
      }
    }
  }
}

/// The call spine's head expression and arguments, in head order: peel the
/// arguments from the outside; a field access (`App(Sel(field), receiver)` —
/// W3.5's paren dispatch rule) is the callee, its receiver is NOT an
/// argument, and a bare field access is not a chain at all (`None`).
fn arguments_of(
  node: ir.Node(Nil),
) -> Option(#(ir.Node(Nil), List(ir.Node(Nil)))) {
  case node {
    #(ir.Apply(func, argument), _) ->
      case func {
        #(ir.Select(_), _) -> None
        _ ->
          case arguments_of(func) {
            Some(#(head, args)) -> Some(#(head, list.append(args, [argument])))
            None -> Some(#(func, [argument]))
          }
      }
    _ -> None
  }
}

/// Apply the located removal.
fn remove_found(
  doc: ir.Node(Nil),
  found: Found,
) -> Result(ir.Node(Nil), create.Refusal) {
  let Found(spine_path: spine_path, kind: kind, index: index, count: count) =
    found
  case kind {
    create.ChainRecord ->
      remove_chain(doc, spine_path, index, create.ChainRecord)
    create.ChainList -> remove_chain(doc, spine_path, index, create.ChainList)
    create.ChainMatch -> remove_chain(doc, spine_path, index, create.ChainMatch)
    create.ChainApply -> remove_argument(doc, spine_path, index, count)
  }
}

/// The standard terminator of a spine kind: the spine ENDS in it.
fn terminator_of(kind: create.ChainKind) -> ir.Node(Nil) {
  case kind {
    create.ChainRecord -> #(ir.Empty, Nil)
    create.ChainList -> #(ir.Tail, Nil)
    create.ChainMatch -> #(ir.NoCases, Nil)
    create.ChainApply -> #(ir.Empty, Nil)
  }
}

/// The terminator a REBUILT spine ends in: a list that loses its last member
/// is the empty list — `Empty`, not a bare `Tail` (a Tail alone is a spread
/// tail, not `[]`). Every other kind rebuilds under its standard terminator.
fn rebuild_terminator(
  kind: create.ChainKind,
  kept: List(ir.Node(Nil)),
) -> ir.Node(Nil) {
  case kind, kept {
    create.ChainList, [] -> #(ir.Empty, Nil)
    _, _ -> terminator_of(kind)
  }
}

/// Remove member `index` from the spine at `spine_path` and rebuild it with
/// the remaining members. The sole member's removal collapses the spine
/// (record/match to the terminator, list to `Empty`). A subject match's
/// `spine_path` is the chain part: the subject is a sibling and rides along.
fn remove_chain(
  doc: ir.Node(Nil),
  spine_path: List(Int),
  index: Int,
  kind: create.ChainKind,
) -> Result(ir.Node(Nil), create.Refusal) {
  case holes.node_at(doc, spine_path) {
    Ok(node) ->
      case create.spine_members(node, terminator_of(kind)) {
        Some(members) ->
          case nth(members, index) {
            Some(_removed) -> {
              let kept = keep_all_but(members, index)
              let rebuilt =
                create.rebuild_spine(kept, rebuild_terminator(kind, kept))
              holes.replace_at(doc, spine_path, rebuilt) |> map_edit_error()
            }
            None -> Error(create.Inherent(what: "no such member"))
          }
        None ->
          Error(create.Inherent(
            what: "not a spine ending in the right terminator",
          ))
      }
    Error(error) -> Error(create.Inherent(what: describe_edit(error)))
  }
}

/// Remove argument `index` from the call spine at `spine_path`. The sole
/// argument refuses — the `f()` class, inherent.
fn remove_argument(
  doc: ir.Node(Nil),
  spine_path: List(Int),
  index: Int,
  count: Int,
) -> Result(ir.Node(Nil), create.Refusal) {
  case count {
    1 ->
      Error(create.Inherent(
        what: "removing a call's only argument leaves f(), which EYG refuses",
      ))
    _ ->
      case holes.node_at(doc, spine_path) {
        Ok(node) ->
          case arguments_of(node) {
            Some(#(head, args)) ->
              case nth(args, index) {
                Some(_removed) -> {
                  let kept = keep_all_but(args, index)
                  let rebuilt =
                    list.fold(list.reverse(kept), head, fn(acc, a) {
                      #(ir.Apply(acc, a), Nil)
                    })
                  holes.replace_at(doc, spine_path, rebuilt) |> map_edit_error()
                }
                None -> Error(create.Inherent(what: "no such argument"))
              }
            None -> Error(create.Inherent(what: "no call spine here"))
          }
        Error(error) -> Error(create.Inherent(what: describe_edit(error)))
      }
  }
}

// ---------------------------------------------------------------------------
// the repair pass — grout
// ---------------------------------------------------------------------------

/// The grouter: the normalization pass that runs after every modification.
/// Over EYG IR it is the identity on every state the surface produces — the
/// surgery rebuilds spines whole (terminator included) — and it is total over
/// any document: a spine whose terminator disagrees with its members' kind is
/// re-terminated to the kind the leftmost head says, and the result is a fixed
/// point. P5 is the claim this pass makes at every corpus position:
/// `grout(grout(x)) == grout(x)`.
pub fn grout(doc: ir.Node(Nil)) -> ir.Node(Nil) {
  normalize(doc)
}

/// Bottom-up normalization: rebuild every node from its normalized children,
/// then re-terminate the spine if this level's terminator disagrees with the
/// kind the leftmost head says. Nested spines are reached through the child
/// recursion (a subject match's chain part is a child of the root).
fn normalize(node: ir.Node(Nil)) -> ir.Node(Nil) {
  let #(exp, meta) = node
  case exp {
    ir.Apply(func, argument) -> {
      let rebuilt = #(ir.Apply(normalize(func), normalize(argument)), meta)
      reterminate(rebuilt)
    }
    ir.Lambda(label, body) -> #(ir.Lambda(label, normalize(body)), meta)
    ir.Let(label, definition, body) -> #(
      ir.Let(label, normalize(definition), normalize(body)),
      meta,
    )
    // Leaves have no children to normalize (ir.children is empty).
    other -> #(other, meta)
  }
}

/// Re-terminate a spine whose terminator disagrees with its kind. A spine
/// already ending in the right terminator rebuilds to itself (the fixed
/// point); a spine of this kind under a DIFFERENT terminator has its members
/// collected under that terminator and rebuilds under the right one; anything
/// else (a subject match, a plain call) is returned unchanged.
fn reterminate(node: ir.Node(Nil)) -> ir.Node(Nil) {
  case create.chain_kind(node) {
    create.ChainApply -> node
    create.ChainRecord -> reterminate_to(node, #(ir.Empty, Nil))
    create.ChainList -> reterminate_to(node, #(ir.Tail, Nil))
    create.ChainMatch -> reterminate_to(node, #(ir.NoCases, Nil))
  }
}

fn reterminate_to(
  node: ir.Node(Nil),
  terminator: ir.Node(Nil),
) -> ir.Node(Nil) {
  // The right terminator first: the fixed point.
  case create.spine_members(node, terminator) {
    Some(members) -> create.rebuild_spine(members, terminator)
    None ->
      // A wrong-terminator spine: collect under whichever terminator fits,
      // rebuild under the right one.
      case create.spine_members(node, #(ir.Empty, Nil)) {
        Some(members) -> create.rebuild_spine(members, terminator)
        None ->
          case create.spine_members(node, #(ir.Tail, Nil)) {
            Some(members) -> create.rebuild_spine(members, terminator)
            None ->
              case create.spine_members(node, #(ir.NoCases, Nil)) {
                Some(members) -> create.rebuild_spine(members, terminator)
                None -> node
              }
          }
      }
  }
}

fn map_edit_error(
  value: Result(ir.Node(Nil), holes.EditError),
) -> Result(ir.Node(Nil), create.Refusal) {
  case value {
    Ok(node) -> Ok(node)
    Error(error) -> Error(create.Inherent(what: describe_edit(error)))
  }
}

fn describe_edit(error: holes.EditError) -> String {
  case error {
    holes.NoNode -> "no node at the path"
    holes.NotAHole -> "not a hole"
    holes.AlreadyAHole -> "already a hole"
    holes.NotStructural -> "not structural"
  }
}

/// The item at `index`, or None when the list is too short.
fn nth(items: List(a), index: Int) -> Option(a) {
  case items {
    [] -> None
    [first, ..rest] ->
      case index {
        0 -> Some(first)
        _ -> nth(rest, index - 1)
      }
  }
}

/// Every item except the one at `index` (out-of-range: unchanged).
fn keep_all_but(items: List(a), index: Int) -> List(a) {
  case items {
    [] -> []
    [item, ..rest] ->
      case index {
        0 -> rest
        _ -> list.append([item], keep_all_but(rest, index - 1))
      }
  }
}

/// `prefix` is a prefix of `path` (every element equal, prefix no longer).
fn is_prefix(prefix: List(Int), path: List(Int)) -> Bool {
  case prefix, path {
    [], _ -> True
    [p, ..rest_prefix], [q, ..rest_path] ->
      p == q && is_prefix(rest_prefix, rest_path)
    _, _ -> False
  }
}
