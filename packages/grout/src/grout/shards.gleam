//// The shard layer: `(path, role)` addressing over the sugar rendering (V0,
//// grout.md §8; review B1).
////
//// A shard is NOT "a token at a path". The sugar rendering is order-changing
//// and many-to-one at the spine: `user.name` is `Apply(Select("name"),
//// Variable("user"))`, whose leaf tokens appear in reverse tree order;
//// record/list/case delimiters belong to the *chain*, not to any single
//// node; `{}`/`[]` render `Empty`/`Tail` *instead of* a token; `f()` is a
//// spine with a slot and no token. So a shard is a `(path, role)` pair:
////
////   - `path`  — the innermost IR node or chain whose structure requires the
////     token. Paths are child-index chains in `ir.children` order
////     (Apply: 0 = func, 1 = argument; Lambda: 0 = body;
////     Let: 0 = definition, 1 = body).
////   - `owner` — the node whose span the shard belongs to (the chain, for
////     delimiters). `span(node)` below is the plan's definition; owner is
////     what makes chain delimiters belong to their chain without pretending
////     the delimiters are nodes.
////   - `role`  — which structural feature the token realises. Delimiters are
////     chain properties (`Open`/`Close`/`Sep`/`Key`), never nodes (B1).
////   - `span`  — the token's byte span in the projected text.
////
//// The role vocabulary is B1's: generic delimiters (`Open`/`Close`/`Sep`) —
//// which group a delimiter opens is in the path and the tile, not the role —
//// plus `Key`/`Binder` for named members, the operators the rendering needs,
//// the three keywords it emits, and `Leaf` for atoms.
////
//// Path rules the projection applies (the V0 design decisions, recorded in
//// the Review entry):
////
//// - A leaf token's path is the leaf node's own path.
//// - Chain delimiters (`{`/`}`/`[`/`]` and the `,` between members) take the
////   path of the chain's OUTERMOST marker node (the first `Extend`/`Cons`/
////   `Case` in source order); a degenerate chain (`{}`, `[]`, `match x {}`)
////   takes its terminal node (`Empty`/`Tail`/`NoCases`). A `,` takes the
////   NEXT member's marker — the comma introduces it (B1's worked example).
//// - A call's parens and commas take the path of the spine's outermost
////   Apply (B1's `f()` row).
//// - Field access `.name`: the `.` and the name take the path of the
////   `Apply(Select(name), value)` node; the name is a `Key`.
//// - Grouped lambda binders `(x, y) ->`: each binder takes the path of the
////   lambda it binds (the inner lambda for `y`); the prefix delimiters, the
////   arrow and the body braces take the OUTERMOST lambda's path.
//// - A match branch `Tag(n) ->`: the tag is a `Key` at the `Case` node's
////   path; the branch binder and the branch's own lambda delimiters take the
////   branch lambda's path. `match`, its braces take the match node's path.
//// - The desugared bindings of a destructuring `let {a, b} = v` take the
////   `Let("$", ..)` node's path; the inner desugared `Let`s they become are
////   the recorded span-overlap degradation (weave W3.5), not re-addressed.

import eyg/ir/tree as ir
import gleam/list
import gleam/order.{type Order, Eq, Gt, Lt}
import gleam/result

/// Which structural feature a token realises (B1's vocabulary).
pub type Role {
  /// An opener: `(`, `{`, `[`.
  Open
  /// A closer: `)`, `}`, `]`.
  Close
  /// A separator: `,`.
  Sep
  /// A label naming a member: a record field, a field access, a match tag.
  Key(String)
  /// A name that binds: a let binder, a lambda binder, a match branch binder.
  Binder(String)
  /// `->`.
  Arrow
  /// `.` of a field access.
  Dot
  /// `:` of a record field.
  Colon
  /// `..` of a spread.
  Spread
  /// `!` of a builtin.
  Bang
  /// `=` of a let.
  Equals
  /// `|` of a match otherwise branch.
  Bar
  /// The `let` keyword.
  KeywordLet
  /// The `match` keyword.
  KeywordMatch
  /// The `import` keyword.
  KeywordImport
  /// An atom: integer, string, variable, builtin name, tag, `todo`, reference.
  Leaf
}

/// One addressed token of the projected text.
pub type Shard {
  Shard(path: List(Int), owner: List(Int), role: Role, span: #(Int, Int))
}

/// True when `shard` belongs to the node at `node_path`: its path IS the node
/// or descends from it, or the node OWNS the shard — so a chain's delimiters
/// belong to the chain without being nodes of it (the plan's `span(node)`,
/// grout.md §8 V0, as a predicate).
pub fn covers(node_path: List(Int), shard: Shard) -> Bool {
  let Shard(path: path, owner: owner, ..) = shard
  path == node_path || is_descendant(node_path, path) || owner == node_path
}

/// The plan's `span(node)`: every shard the node covers (see `covers`).
pub fn span_of(node_path: List(Int), shards: List(Shard)) -> List(Shard) {
  list.filter(shards, fn(shard) { covers(node_path, shard) })
}

/// True when `child` is `parent` plus one or more steps (strict descent).
fn is_descendant(parent: List(Int), child: List(Int)) -> Bool {
  case parent, child {
    [], _ -> child != []
    [_, ..], [] -> False
    [step, ..rest_parent], [step2, ..rest_child] ->
      step == step2 && is_descendant(rest_parent, rest_child)
  }
}

/// The shards in document order, by text span — the order V1's cursor walks.
pub fn in_document_order(shards: List(Shard)) -> List(Shard) {
  list.sort(shards, fn(a, b) {
    let Shard(span: #(start_a, _), ..) = a
    let Shard(span: #(start_b, _), ..) = b
    int_order(start_a, start_b)
  })
}

fn int_order(a: Int, b: Int) -> Order {
  case a < b {
    True -> Lt
    False ->
      case a > b {
        True -> Gt
        False -> Eq
      }
  }
}

/// Every path a shard names must address a node of `root` — the shard→path
/// round trip of the V0 signal. Returns the shards whose path does NOT
/// address a node of the tree (empty = the round trip holds).
pub fn dangling_paths(root: ir.Node(Nil), shards: List(Shard)) -> List(Shard) {
  list.filter(shards, fn(shard) {
    let Shard(path: path, ..) = shard
    result.is_error(at(root, path))
  })
}

/// Walk a child-index path down `root` (the read-side walk; the same steps
/// lattice's `document.at` uses). `Err` when the path runs off the tree.
pub fn at(root: ir.Node(Nil), path: List(Int)) -> Result(ir.Node(Nil), Nil) {
  case path {
    [] -> Ok(root)
    [step, ..rest] -> descend(root, step, rest)
  }
}

fn descend(
  node: ir.Node(Nil),
  step: Int,
  rest: List(Int),
) -> Result(ir.Node(Nil), Nil) {
  let #(exp, _meta) = node
  case step, exp {
    0, ir.Lambda(_label, body) -> at(body, rest)
    0, ir.Apply(func, _argument) -> at(func, rest)
    0, ir.Let(_label, definition, _body) -> at(definition, rest)
    1, ir.Apply(_func, argument) -> at(argument, rest)
    1, ir.Let(_label, _definition, body) -> at(body, rest)
    _, _ -> Error(Nil)
  }
}
