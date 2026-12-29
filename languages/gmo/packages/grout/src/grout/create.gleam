//// The V2 construction layer (grout.md §8 V2): every action that builds a
//// document from nothing, plus the lexical token rules that turn typed text
//// into leaves.
////
//// The document is the holes model — an IR term that may carry `ir.Vacant`
//// anywhere a sub-expression may sit — and every action here is total over
//// `(document, position, argument)`: a position that does not name a node, a
//// hole that is not a hole, a leaf that is not a leaf are all refusals with a
//// REASON, never a partial edit (the holes prototype's posture, P0.3).
////
//// The action set is the §6 action map's V2 row, at the IR level:
////
//// - `wrap` — the seven kinds of commands.md's wrap request
////   (lambda/let/apply_fun/apply_arg/record/list/match), the same wire names
////   gleam_parser's `transform.gleam` owns. The text-layer surgery lives
////   there (weave's LSP host); grout's document is IR, so the kinds are
////   re-expressed as document shapes, one per kind, and the shapes are the
////   corpus's own (every shape below was read off the corpus IR, 2026-12-18:
////   a record `{a: 1, b: 2}` is `App(App(Ext(a), 1), App(App(Ext(b), 2),
////   Empty))` — members at the func position down the argument chain, Empty
////   terminator; a list `[1, 2]` is the same spine with `Cons` members and a
////   `Tail` terminator; a match chain the same with `Case` members and a
////   `NoCases` terminator; a plain call `f(a, b)` nests through the FUNC
////   position instead).
//// - `insert_member` — the chain dispatch of commands.md's M3 row: record /
////   list / match / apply-argument, chosen by the spine's leftmost head.
//// - `insert_sibling` — a Vacant at the screen-order position among siblings;
////   only chain spines have sibling slots, fixed-arity nodes refuse (the
////   refusal IS the finding, recorded not hidden).
//// - `abstract` / `split` — extract-let and hollow-out, the holes prototype's
////   own operations (`holes.document`), bound to the command vocabulary.
//// - the leaf family — variable/integer/string/builtin/reference/hole/tagged/
////   field-access/overwrite/empty/no-cases/spread, the producers for every
////   node shape the 32 corpus programs carry (the shape inventory is the V2
////   sweep's coverage argument).
//// - `token_commit` — §6b's typing rule: a committed token becomes a leaf by
////   its lexical shape (digits → Integer, quoted → String, `!name` → Builtin,
////   `todo` → Vacant — the parser's own desugarings; anything else → Variable).
////   The five string escapes are exactly the projection's (`quote` inverts
////   them one for one), so a typed string round-trips the LR10 direction.
////
//// Nothing here touches the selection: actions address positions
//// (`List(Int)`, child indices from the root — the holes `Path`), and the
//// command layer (`grout/commands`) is what binds them to the cursor.

import eyg/ir/tree as ir
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import holes/document as holes

/// Why an action was refused. Nothing is refused halfway: a refusal leaves the
/// document untouched.
///
/// The V2 pass criterion (review N5) classifies every buildability refusal:
/// `Inherent` is the language's own boundary (no slot, no shape), `MissingAction`
/// is an action the set does not have — and the missing-action class must be
/// EMPTY for V2 to pass.
pub type Refusal {
  /// The language has no slot or shape for this action here (fixed arity,
  /// not-a-hole, unrepresentable token).
  Inherent(what: String)
  /// No action in the set produces this node shape (the sweep's failure class).
  MissingAction(what: String)
}

/// The wrap kinds of commands.md, the same wire names gleam_parser's
/// `transform.gleam` owns (the two must stay in step; the decode side is the
/// CLI's lsp.gleam).
pub type WrapKind {
  /// `(label) -> { node }`
  WrapLambda
  /// `[node]`
  WrapList
  /// `{label: node}`
  WrapRecord
  /// `let label = node` with a hole one statement up — the body is a fresh
  /// hole (W3.3's posture, at the IR level).
  WrapLet
  /// `node(todo)` — the selection becomes a function, the argument is a hole.
  WrapApplyFun
  /// `todo(node)` — the selection becomes an argument, the callee is a hole.
  WrapApplyArg
  /// `match node { }` — the selection is the scrutinee, the arms are what the
  /// user adds (`insert_member`, kind `MemberMatch`).
  WrapMatch
}

/// The wire name of a kind — gleam_parser's `wrap_kind_name`, same strings.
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

/// The member kinds of commands.md's insertMember: dispatch on the innermost
/// chain kind.
pub type MemberKind {
  /// A record field: `App(Ext(label), todo)`.
  MemberRecord
  /// A list element: `App(Cons, todo)`.
  MemberList
  /// A match arm: `App(Case(label), todo)`.
  MemberMatch
  /// An argument on a plain call spine: `App(spine, todo)`.
  MemberArgument
}

/// The chain a spine root belongs to — the leftmost head decides, the same
/// dispatch gleam_parser's `transform.chain_at` performs over the corpus.
pub type ChainKind {
  ChainRecord
  ChainList
  ChainMatch
  /// Everything else: a plain call spine (an argument can be appended) or a
  /// node with no spine at all.
  ChainApply
}

pub fn chain_kind(node: ir.Node(Nil)) -> ChainKind {
  case leftmost_head(node) {
    #(ir.Extend(_), _) -> ChainRecord
    #(ir.Cons, _) -> ChainList
    #(ir.Case(_), _) -> ChainMatch
    _ -> ChainApply
  }
}

/// The seed: the empty root hole. Every build starts here (the lattice LR5
/// posture).
pub fn seed() -> ir.Node(Nil) {
  ir.vacant()
}

// ---------------------------------------------------------------------------
// wrap — the seven kinds, as document shapes
// ---------------------------------------------------------------------------

/// Wrap the node at `path` in a kind. `label` is the lambda parameter, the
/// let binder, or the record field name; the other kinds ignore it.
pub fn wrap(
  doc: ir.Node(Nil),
  path: List(Int),
  kind: WrapKind,
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  use node <- result.try(here(doc, path))
  let #(_exp, meta) = node
  let wrapped = case kind {
    WrapLambda -> #(ir.Lambda(label, node), meta)
    WrapLet -> #(ir.Let(label, node, ir.vacant()), meta)
    WrapApplyFun -> #(ir.Apply(node, ir.vacant()), meta)
    WrapApplyArg -> #(ir.Apply(ir.vacant(), node), meta)
    WrapRecord -> #(
      ir.Apply(member(#(ir.Extend(label), Nil), node), end(#(ir.Empty, Nil))),
      meta,
    )
    WrapList -> #(
      ir.Apply(member(#(ir.Cons, Nil), node), end(#(ir.Tail, Nil))),
      meta,
    )
    WrapMatch -> #(ir.Apply(end(#(ir.NoCases, Nil)), node), meta)
  }
  replace(doc, path, wrapped)
}

/// Replace the node at `path` — the holes replacement with its refusal mapped.
fn replace(
  doc: ir.Node(Nil),
  path: List(Int),
  replacement: ir.Node(Nil),
) -> Result(ir.Node(Nil), Refusal) {
  case holes.replace_at(doc, path, replacement) {
    Ok(node) -> Ok(node)
    Error(error) -> Error(Inherent(what: describe_edit_error(error)))
  }
}

/// One chain member: `App(head, value)`.
fn member(head: ir.Node(Nil), value: ir.Node(Nil)) -> ir.Node(Nil) {
  #(ir.Apply(head, value), Nil)
}

/// A spine terminator, meta cleared (the document's meta is Nil throughout).
fn end(node: ir.Node(Nil)) -> ir.Node(Nil) {
  let #(exp, _) = node
  #(exp, Nil)
}

/// The leftmost head of a spine: descend the FUNC position until a non-Apply
/// node — the head decides the chain kind (record / list / match / plain).
fn leftmost_head(node: ir.Node(Nil)) -> ir.Node(Nil) {
  case node {
    #(ir.Apply(func, _argument), _) -> leftmost_head(func)
    _ -> node
  }
}

// ---------------------------------------------------------------------------
// insert_member — the chain dispatch
// ---------------------------------------------------------------------------

/// Insert a member into the chain at `path`. The kind dispatches on the
/// spine's leftmost head (record / list / match), or appends an argument to a
/// plain call spine; the new member's value is a fresh hole.
///
/// Chain kinds climb: the cursor's shard path names a member, a marker or a
/// value — never the spine root the chain edit needs (F-G1: once one record
/// member exists, no shard path addresses the root, so every second-member
/// insert refused). A failed chain edit retries at the parent path, nearest
/// first, so a nested chain still edits the chain the cursor is inside.
pub fn insert_member(
  doc: ir.Node(Nil),
  path: List(Int),
  kind: MemberKind,
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  result.map(insert_member_resolved(doc, path, kind, label), fn(pair) { pair.1 })
}

/// `insert_member` with the path the chain edit actually landed on — the
/// climbed spine root, not the cursor's shard path. The command layer's
/// landing rule needs it: the new hole lives under the root, not under the
/// cursor's member (F-G1).
pub fn insert_member_resolved(
  doc: ir.Node(Nil),
  path: List(Int),
  kind: MemberKind,
  label: String,
) -> Result(#(List(Int), ir.Node(Nil)), Refusal) {
  case kind {
    MemberArgument ->
      result.map(insert_member_once(doc, path, kind, label), fn(node) {
        #(path, node)
      })
    _ -> climb_resolved(path, fn(p) { insert_member_once(doc, p, kind, label) })
  }
}

fn insert_member_once(
  doc: ir.Node(Nil),
  path: List(Int),
  kind: MemberKind,
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  use node <- result.try(here(doc, path))
  let new_node = case kind {
    MemberRecord -> {
      case spine_edit(node, end(#(ir.Empty, Nil))) {
        Ok(members) ->
          Ok(
            rebuild(members, [member(#(ir.Extend(label), Nil), ir.vacant())], #(
              ir.Empty,
              Nil,
            )),
          )
        Error(refusal) -> Error(refusal)
      }
    }
    MemberList -> {
      case spine_edit(node, end(#(ir.Tail, Nil))) {
        Ok(members) ->
          Ok(
            rebuild(members, [member(#(ir.Cons, Nil), ir.vacant())], #(
              ir.Tail,
              Nil,
            )),
          )
        Error(refusal) -> Error(refusal)
      }
    }
    MemberMatch -> add_clause(node, label)
    MemberArgument -> Ok(#(ir.Apply(node, ir.vacant()), Nil))
  }
  use updated <- result.try(new_node)
  replace(doc, path, updated)
}

/// The spine edit shared by record and list: collect the members down the
/// argument chain (the terminator check decides "is this a spine of this
/// kind"), append the new member, rebuild.
fn spine_edit(
  node: ir.Node(Nil),
  terminator: ir.Node(Nil),
) -> Result(List(ir.Node(Nil)), Refusal) {
  case go_spine(node, terminator, []) {
    Some(members) -> Ok(members)
    None ->
      Error(Inherent(what: "not a spine ending in " <> describe(terminator)))
  }
}

/// Collect the members of a spine: at every `App(member, rest)` the member
/// sits at the FUNC position and the rest at the ARGUMENT position, until the
/// terminator. A FUNC position that is not a proper member of the terminator's
/// kind stops the walk — a node that is not such a spine is `None`, the caller
/// turns that into a refusal.
fn go_spine(
  node: ir.Node(Nil),
  terminator: ir.Node(Nil),
  acc: List(ir.Node(Nil)),
) -> Option(List(ir.Node(Nil))) {
  case node {
    #(ir.Apply(func, argument), _) ->
      case proper_member(func, terminator) {
        True -> go_spine(argument, terminator, [func, ..acc])
        False -> None
      }
    _ ->
      case node == terminator {
        True -> Some(list.reverse(acc))
        False -> None
      }
  }
}

/// The member shape of the terminator's kind: a record member (`Empty`
/// terminator) applies the `Extend` marker, a list member (`Tail`) applies
/// `Cons`, a match member (`NoCases`) applies `Case`. Without this gate the
/// walk descends through a member whose VALUE is an application chain ending
/// in the terminator — `{admin: True({})}` collects `[Extend admin, Tag True]`
/// as its own spine — and V3's surgery then removes the marker instead of the
/// member (the V3 P5 project-refusal class).
fn proper_member(func: ir.Node(Nil), terminator: ir.Node(Nil)) -> Bool {
  case func {
    #(ir.Apply(#(ir.Extend(_), _), _), _) -> terminator == #(ir.Empty, Nil)
    #(ir.Apply(#(ir.Cons, _), _), _) -> terminator == #(ir.Tail, Nil)
    #(ir.Apply(#(ir.Case(_), _), _), _) -> terminator == #(ir.NoCases, Nil)
    _ -> False
  }
}

/// Rebuild a spine: the members in order, then the new member, then the
/// terminator — `App(m1, App(m2, ... App(new, terminator)))`.
fn rebuild(
  members: List(ir.Node(Nil)),
  extra: List(ir.Node(Nil)),
  terminator: ir.Node(Nil),
) -> ir.Node(Nil) {
  list.fold(list.reverse(list.append(members, extra)), terminator, fn(acc, m) {
    #(ir.Apply(m, acc), Nil)
  })
}

/// The members of a spine: every `App(member, rest)` chain down the ARGUMENT
/// position to `terminator`. `None` when the node is not such a spine — the
/// repair layer (V3) and the chain dispatch share this one walk.
pub fn spine_members(
  node: ir.Node(Nil),
  terminator: ir.Node(Nil),
) -> Option(List(ir.Node(Nil))) {
  go_spine(node, terminator, [])
}

/// Rebuild a spine from its members and terminator: `App(m1, App(m2, ... ))`.
pub fn rebuild_spine(
  members: List(ir.Node(Nil)),
  terminator: ir.Node(Nil),
) -> ir.Node(Nil) {
  rebuild(members, [], terminator)
}

/// Add a match arm to the chain at `node`: `App(Case(label), todo)` before the
/// `NoCases` terminator. Three shapes arrive here: a pure chain (members down
/// the argument chain, `NoCases` terminator), a bare empty chain (the
/// `NoCases` leaf alone), and a subject match (`App(chain, subject)` — the
/// arms go into the chain part, the subject is untouched).
fn add_clause(
  node: ir.Node(Nil),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  // A match tag is a constructor: the clause rule reads an `Uppername` in
  // tag position (`Ok(n) -> …`), so a label that does not open with an
  // uppercase letter could never parse back. Refuse at the action instead of
  // creating a document the projection cannot render — the language's own
  // boundary, recorded as an `Inherent` refusal.
  case string.to_graphemes(label) {
    [] -> Error(Inherent(what: "a match tag needs a name"))
    [first, ..] ->
      case is_upper_char(first) {
        True -> add_clause_spine(node, label)
        False ->
          Error(Inherent(
            what: "a match tag is a constructor and opens with an uppercase letter, not `"
            <> label
            <> "`",
          ))
      }
  }
}

fn add_clause_spine(
  node: ir.Node(Nil),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  let clause = member(#(ir.Case(label), Nil), ir.vacant())
  case go_spine(node, end(#(ir.NoCases, Nil)), []) {
    Some(members) -> Ok(rebuild(members, [clause], #(ir.NoCases, Nil)))
    None ->
      case node {
        #(ir.NoCases, _) ->
          Ok(#(ir.Apply(clause, end(#(ir.NoCases, Nil))), Nil))
        #(ir.Apply(func, argument), _) ->
          case func.0 {
            ir.Case(_) -> {
              case add_clause(func, label) {
                Ok(new_func) -> Ok(#(ir.Apply(new_func, argument), Nil))
                Error(refusal) -> Error(refusal)
              }
            }
            ir.NoCases ->
              // `App(NoCases, subject)` — the shape `WrapMatch` produces:
              // the bare chain is the func position; grow it into a chain
              // with the new clause before the terminator (F-G2).
              Ok(#(
                ir.Apply(
                  #(ir.Apply(clause, end(#(ir.NoCases, Nil))), Nil),
                  argument,
                ),
                Nil,
              ))
            _ -> Error(Inherent(what: "no match chain here"))
          }
        _ -> Error(Inherent(what: "no match chain here"))
      }
  }
}

// ---------------------------------------------------------------------------
// insert_sibling — a Vacant among siblings
// ---------------------------------------------------------------------------

/// Insert a Vacant at the screen-order position among the siblings of the node
/// at `path`. Only chain spines have sibling slots (commands.md's M3 row): a
/// record/list/match spine appends one member — V2 appends at the end, the
/// screen order of a spine being its source order; a fixed-arity node (a Let,
/// a bare Apply) refuses, and the refusal is recorded, not hidden.
pub fn insert_sibling(
  doc: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  result.map(insert_sibling_resolved(doc, path, label), fn(pair) { pair.1 })
}

/// `insert_sibling` with the resolved (climbed) chain path, like
/// `insert_member_resolved`.
pub fn insert_sibling_resolved(
  doc: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(#(List(Int), ir.Node(Nil)), Refusal) {
  use node <- result.try(here(doc, path))
  case chain_kind(node) {
    ChainRecord -> insert_member_resolved(doc, path, MemberRecord, label)
    ChainList -> insert_member_resolved(doc, path, MemberList, "")
    ChainMatch -> insert_member_resolved(doc, path, MemberMatch, label)
    ChainApply ->
      case node {
        #(ir.Apply(_, _), _) ->
          Error(Inherent(
            what: "a call spine has no sibling slot; its arguments are chain members",
          ))
        _ -> Error(Inherent(what: "fixed-arity nodes have no sibling slot"))
      }
  }
}

// ---------------------------------------------------------------------------
// abstract / split — the holes prototype's own operations, bound
// ---------------------------------------------------------------------------

/// Extract-let (commands.md's `abstract`, morph's `transformation.assign` at
/// the IR level): the term at `path` is bound to `name` and referenced in its
/// place — `let name = term in name` at the position.
pub fn abstract(
  doc: ir.Node(Nil),
  path: List(Int),
  name: String,
) -> Result(ir.Node(Nil), Refusal) {
  use node <- result.try(here(doc, path))
  case node {
    #(ir.Vacant, _) -> Error(Inherent(what: "already a hole"))
    _ ->
      replace(doc, path, #(ir.Let(name, node, #(ir.Variable(name), Nil)), Nil))
  }
}

/// Split: hollow out the structural term at `path` — the same constructor
/// stays, every direct child becomes a hole — and the original term is handed
/// back as a snippet (the holes prototype's `split`).
pub fn split(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(#(ir.Node(Nil), ir.Node(Nil)), Refusal) {
  case holes.split(doc, path) {
    Ok(pair) -> Ok(pair)
    Error(holes.NoNode) -> Error(Inherent(what: "no node at the path"))
    Error(holes.NotStructural) ->
      Error(Inherent(what: "a leaf has no children to split"))
    Error(holes.AlreadyAHole) -> Error(Inherent(what: "already a hole"))
    Error(holes.NotAHole) -> Error(Inherent(what: "not a hole"))
  }
}

// ---------------------------------------------------------------------------
// the leaf family — a producer for every corpus node shape
// ---------------------------------------------------------------------------

/// A variable: typing an identifier commits to this (token_commit's fallthrough).
pub fn insert_variable(
  doc: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, #(ir.Variable(label), Nil))
}

/// Rename the `Variable` leaf at `path` (round 4, Milestone 1): the leaf
/// only — a binder is a `Let`/`Lambda` label, not a node, and renaming it
/// must rename its uses (a separate operation). The name must be an
/// identifier; anything else refuses and the document is untouched.
///
pub fn rename_variable(
  doc: ir.Node(Nil),
  path: List(Int),
  name: String,
) -> Result(ir.Node(Nil), Refusal) {
  case is_identifier(name) {
    False -> Error(Inherent(what: "a variable name must be an identifier"))
    True ->
      case here(doc, path) {
        Error(refusal) -> Error(refusal)
        Ok(#(ir.Variable(_old), meta)) ->
          replace(doc, path, #(ir.Variable(name), meta))
        Ok(_) -> Error(Inherent(what: "rename lands on a variable name"))
      }
  }
}

/// An integer: typing digits commits to this.
pub fn insert_integer(
  doc: ir.Node(Nil),
  path: List(Int),
  value: Int,
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, #(ir.Integer(value), Nil))
}

/// A string: typing a quoted token commits to this (the five escapes inverted
/// one for one against the projection's `quote`).
pub fn insert_string(
  doc: ir.Node(Nil),
  path: List(Int),
  value: String,
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, #(ir.String(value), Nil))
}

/// Unwrap a string literal: delete both quotes and keep the contents
/// as a variable (Hazel's `unwrap_quote` — delete the token and
/// retype its content, which re-lexes as a name). Refused when the
/// node is not a string or its contents are not an identifier, so
/// callers fall back to the ordinary clear-on-delete.
pub fn unwrap_string(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  case here(doc, path) {
    Error(refusal) -> Error(refusal)
    Ok(#(ir.String(value), meta)) ->
      case is_identifier(value) {
        // Re-lex by the same rule as parsing: a leading uppercase
        // letter is a tag (`"Hazel"` -> `Hazel` the tag), otherwise
        // a variable.
        True ->
          case string.to_graphemes(value) {
            [first, ..] ->
              case is_upper_char(first) {
                True -> replace(doc, path, #(ir.Tag(value), meta))
                False -> replace(doc, path, #(ir.Variable(value), meta))
              }
            [] -> replace(doc, path, #(ir.Variable(value), meta))
          }
        False ->
          Error(Inherent(what: "string contents are not a variable name"))
      }
    Ok(_) -> Error(Inherent(what: "unwrap lands on a non-string"))
  }
}

/// Wrap a bare leaf in quotes (Hazel's `wrap_quote` — Insert.re:
/// typing `"` over a selection deletes the selected text and inserts
/// `"` + text + `"` as one token). The value is derived from the
/// node itself, so the wrapped string is exactly the leaf's surface
/// text: a variable/tag name, or an integer's digits. A string, a
/// hole or a compound node refuses — Hazel's `is_valid_quote_content`
/// check (no newline, no delimiter in the text) is inherent for the
/// identifier/digit shapes this accepts.
///
/// MIT notice (Hazel, hazel-lang/hazel, Copyright (c) 2022 Hazel
/// contributors): the wrap/unwrap pair in this module follows
/// Hazel's `wrap_quote`/`unwrap_quote` design.
pub fn wrap_in_string(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  case here(doc, path) {
    Ok(#(ir.Variable(value), meta)) ->
      replace(doc, path, #(ir.String(value), meta))
    Ok(#(ir.Tag(value), meta)) -> replace(doc, path, #(ir.String(value), meta))
    Ok(#(ir.Integer(value), meta)) ->
      replace(doc, path, #(ir.String(int.to_string(value)), meta))
    Ok(_) -> Error(Inherent(what: "quote wrap lands on a non-leaf"))
    Error(refusal) -> Error(refusal)
  }
}

/// A builtin: typing `!name` commits to this.
pub fn insert_builtin(
  doc: ir.Node(Nil),
  path: List(Int),
  identifier: String,
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, #(ir.Builtin(identifier), Nil))
}

/// A package reference (the `import "..."` leaf of the realistic programs).
pub fn insert_reference(
  doc: ir.Node(Nil),
  path: List(Int),
  location: String,
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, #(ir.Reference(ir.Relative(location: location)), Nil))
}

/// A tagged value: `Tag(label)` applied to a fresh hole — the corpus's tagged
/// literals (`True({})` is `App(Tag(True), Empty)`) fill the hole with Empty.
pub fn insert_tagged(
  doc: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, member(#(ir.Tag(label), Nil), ir.vacant()))
}

/// A field access: `Sel(label)` applied to a fresh hole — `user.name` is
/// `App(Sel(name), Var(user))`.
pub fn insert_field_access(
  doc: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, member(#(ir.Select(label), Nil), ir.vacant()))
}

/// A record update: `{..base, label: value}` is
/// `App(App(Ovw(label), value), base)` — both slots start as holes.
pub fn insert_overwrite(
  doc: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, #(
    ir.Apply(member(#(ir.Overwrite(label), Nil), ir.vacant()), ir.vacant()),
    Nil,
  ))
}

/// The empty record `{}` — also the argument of a tagged literal.
pub fn insert_empty(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, #(ir.Empty, Nil))
}

/// The empty match chain — a subject-less `match { }` IS the `NoCases` leaf;
/// arms are added with `insert_member`, kind `MemberMatch`.
pub fn insert_no_cases(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, #(ir.NoCases, Nil))
}

/// A plain hole — `todo`, the parser's own desugaring of the keyword.
pub fn insert_hole(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  at_hole(doc, path, ir.vacant())
}

/// A record spread tail: `{a: 1, ..base}` ends its spine in the spread
/// expression instead of `Empty` — this replaces the `Empty` terminator of
/// the record spine at `path` with a fresh hole. This branch's parser
/// builds spread records as `Extend` chains over the spread expression
/// (not `Overwrite` chains), so the record spine's terminator swap is
/// the record form of `insert_spread`.
pub fn insert_record_spread(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  use node <- result.try(here(doc, path))
  case spine_edit(node, end(#(ir.Empty, Nil))) {
    Ok(members) -> replace(doc, path, rebuild(members, [], ir.vacant()))
    Error(refusal) -> Error(refusal)
  }
}

/// A spread tail: `[head, ..tail]` ends its spine in the tail expression
/// instead of `Tail` — this replaces the `Tail` terminator of the list spine
/// at `path` with a fresh hole.
pub fn insert_spread(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  use node <- result.try(here(doc, path))
  case spine_edit(node, end(#(ir.Tail, Nil))) {
    Ok(members) -> replace(doc, path, rebuild(members, [], ir.vacant()))
    Error(refusal) -> Error(refusal)
  }
}

/// The else branch of a match chain: `match x { c1; c2 | (y) -> body }` ends
/// its chain with the else expression in place of the `NoCases` terminator —
/// the corpus's own shape (read off the IR, 2026-12-18: eight programs carry
/// it, and the chain's bottom IS the else's expression, no `NoCases` under
/// it). This replaces the chain's `NoCases` terminator with a fresh hole, the
/// same terminator swap the list spine's spread tail performs on `Tail`.
pub fn insert_else(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  result.map(insert_else_resolved(doc, path), fn(pair) { pair.1 })
}

/// `insert_else` with the resolved (climbed) chain path. The cursor the wrap
/// leaves sits on the subject, not the chain (F-G2).
pub fn insert_else_resolved(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(#(List(Int), ir.Node(Nil)), Refusal) {
  climb_resolved(path, fn(p) { insert_else_once(doc, p) })
}

fn insert_else_once(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  use node <- result.try(here(doc, path))
  case spine_edit(node, end(#(ir.NoCases, Nil))) {
    Ok(members) -> replace(doc, path, rebuild(members, [], ir.vacant()))
    Error(refusal) -> Error(refusal)
  }
}

/// Retry `attempt` at the parent path while the current path has a parent,
/// nearest first; the first success wins (with the path it landed on), and
/// when every attempt refuses the first refusal is reported (the cursor's
/// own position, not an ancestor's).
fn climb_resolved(
  path: List(Int),
  attempt: fn(List(Int)) -> Result(ir.Node(Nil), Refusal),
) -> Result(#(List(Int), ir.Node(Nil)), Refusal) {
  case attempt(path) {
    Ok(node) -> Ok(#(path, node))
    Error(first) ->
      case parent_of(path) {
        None -> Error(first)
        Some(parent) ->
          case climb_resolved(parent, attempt) {
            Ok(pair) -> Ok(pair)
            Error(_) -> Error(first)
          }
      }
  }
}

/// The parent path: drop the last step (paths are root-first; dropping the
/// first yields a suffix, not an ancestor — the same trap cursor.gleam's
/// `parent_path` records).
fn parent_of(path: List(Int)) -> Option(List(Int)) {
  case path {
    [] -> None
    [_only] -> Some([])
    [step, ..rest] ->
      case parent_of(rest) {
        Some(parent_rest) -> Some([step, ..parent_rest])
        None -> None
      }
  }
}

/// Replace the hole at `path` with `leaf` — every leaf producer is this, with
/// the not-a-hole refusal.
fn at_hole(
  doc: ir.Node(Nil),
  path: List(Int),
  leaf: ir.Node(Nil),
) -> Result(ir.Node(Nil), Refusal) {
  use node <- result.try(here(doc, path))
  case node {
    #(ir.Vacant, _) -> replace(doc, path, leaf)
    _ -> Error(Inherent(what: "not a hole"))
  }
}

// ---------------------------------------------------------------------------
// token_commit — §6b's typing rule, at the lexical level
// ---------------------------------------------------------------------------

/// Commit an in-progress token at the hole at `path`: the token becomes a leaf
/// by its lexical shape. `todo` is the parser's own desugaring to `Vacant`;
/// `!name` a builtin; digits (optionally signed) an integer; a quoted token a
/// string with the projection's five escapes inverted; anything else a
/// variable. An empty token, or one with no lexical shape, is a refusal.
pub fn token_commit(
  doc: ir.Node(Nil),
  path: List(Int),
  token: String,
) -> Result(ir.Node(Nil), Refusal) {
  case token {
    "" -> Error(Inherent(what: "nothing to commit"))
    "todo" -> insert_hole(doc, path)
    _ ->
      case string.starts_with(token, "!") {
        True ->
          case string.slice(token, 1, string.length(token) - 1) {
            "" -> Error(Inherent(what: "a builtin needs a name"))
            name ->
              case is_identifier(name) {
                True -> insert_builtin(doc, path, name)
                False -> Error(Inherent(what: "not a token shape: " <> token))
              }
          }
        False ->
          case integer_token(token) {
            Some(value) -> insert_integer(doc, path, value)
            None ->
              case string_length_at_least(token, 2) {
                True ->
                  case
                    string.starts_with(token, "\"")
                    && string.ends_with(token, "\"")
                  {
                    True -> {
                      let inner =
                        string.slice(token, 1, string.length(token) - 2)
                      insert_string(
                        doc,
                        path,
                        unescape(string.to_graphemes(inner)),
                      )
                    }
                    False ->
                      case is_identifier(token) {
                        True -> insert_variable(doc, path, token)
                        False ->
                          Error(Inherent(what: "not a token shape: " <> token))
                      }
                  }
                False ->
                  case is_identifier(token) {
                    True -> insert_variable(doc, path, token)
                    False ->
                      Error(Inherent(what: "not a token shape: " <> token))
                  }
              }
          }
      }
  }
}

/// The leaf a token lexes to — the same shapes as `token_commit`,
/// as a bare expression. `todo` lexes to `Vacant`.
fn lex_leaf(token: String) -> Result(ir.Expression(Nil), Refusal) {
  case token {
    "" -> Error(Inherent(what: "nothing to commit"))
    "todo" -> Ok(ir.Vacant)
    _ ->
      case string.starts_with(token, "!") {
        True ->
          case string.slice(token, 1, string.length(token) - 1) {
            "" -> Error(Inherent(what: "a builtin needs a name"))
            name ->
              case is_identifier(name) {
                True -> Ok(ir.Builtin(name))
                False -> Error(Inherent(what: "not a token shape: " <> token))
              }
          }
        False ->
          case integer_token(token) {
            Some(value) -> Ok(ir.Integer(value))
            None ->
              case string_length_at_least(token, 2) {
                True ->
                  case
                    string.starts_with(token, "\"")
                    && string.ends_with(token, "\"")
                  {
                    True ->
                      Ok(
                        ir.String(
                          unescape(
                            string.to_graphemes(string.slice(
                              token,
                              1,
                              string.length(token) - 2,
                            )),
                          ),
                        ),
                      )
                    False ->
                      case is_identifier(token) {
                        True -> Ok(ir.Variable(token))
                        False ->
                          Error(Inherent(what: "not a token shape: " <> token))
                      }
                  }
                False ->
                  case is_identifier(token) {
                    True -> Ok(ir.Variable(token))
                    False ->
                      Error(Inherent(what: "not a token shape: " <> token))
                  }
              }
          }
      }
  }
}

/// Replace the leaf at `path` with the leaf `token` lexes to — the
/// commit half of a node edit (`EditNode` seeds the token from the
/// leaf; typing edits it; this lands it). Unlike `token_commit` the
/// position must already hold a leaf: a hole takes `token_commit`.
/// The token may change the leaf's kind (`31` -> `"31"`), as a
/// typed token does at a hole.
pub fn token_replace(
  doc: ir.Node(Nil),
  path: List(Int),
  token: String,
) -> Result(ir.Node(Nil), Refusal) {
  use leaf <- result.try(lex_leaf(token))
  use node <- result.try(here(doc, path))
  case node.0 {
    ir.Vacant
    | ir.Variable(_)
    | ir.Integer(_)
    | ir.String(_)
    | ir.Builtin(_)
    | ir.Tag(_) -> replace(doc, path, #(leaf, node.1))
    _ -> Error(Inherent(what: "token replace lands on a non-leaf"))
  }
}

/// The surface token text of a leaf, for seeding a node edit
/// (`EditNode`): the name, the label, `!name`, the digits, or the
/// quoted string — exactly what typing would produce. Non-leaves
/// refuse.
pub fn leaf_token_text(
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(String, Refusal) {
  case here(doc, path) {
    Error(refusal) -> Error(refusal)
    Ok(#(ir.Variable(name), _)) -> Ok(name)
    Ok(#(ir.Tag(label), _)) -> Ok(label)
    Ok(#(ir.Builtin(name), _)) -> Ok("!" <> name)
    Ok(#(ir.Integer(value), _)) -> Ok(int.to_string(value))
    Ok(#(ir.String(value), _)) -> Ok(quote_leaf(value))
    Ok(_) -> Error(Inherent(what: "not a leaf"))
  }
}

/// Quote a string for the surface — the five escapes, one for one
/// against `unescape` (and the projection's `quote`).
fn quote_leaf(value: String) -> String {
  let escaped =
    value
    |> string.replace("\\", "\\\\")
    |> string.replace("\"", "\\\"")
    |> string.replace("\n", "\\n")
    |> string.replace("\r", "\\r")
    |> string.replace("\t", "\\t")
  "\"" <> escaped <> "\""
}

/// A signed integer token, or `None` when the token is not all digits.
fn integer_token(token: String) -> Option(Int) {
  let body = case string.starts_with(token, "-") {
    True -> string.slice(token, 1, string.length(token) - 1)
    False -> token
  }
  case all_digits(body) {
    True ->
      case int.parse(token) {
        Ok(value) -> Some(value)
        Error(_) -> None
      }
    False -> None
  }
}

/// Every grapheme a digit; the empty body is not digits (the token `-` alone
/// has no shape and falls through to the refusal).
fn all_digits(body: String) -> Bool {
  case string.to_graphemes(body) {
    [] -> False
    [first, ..rest] ->
      is_digit_char(first) && list.all(rest, fn(g) { is_digit_char(g) })
  }
}

/// An EYG identifier shape: a letter or underscore, then letters, digits or
/// underscores. (The corpus's identifiers are all this shape; a token with
/// anything else has no lexical shape and is refused.)
fn is_identifier(token: String) -> Bool {
  case string.to_graphemes(token) {
    [] -> False
    [first, ..rest] ->
      case is_ident_char(first, True) {
        False -> False
        True -> list.all(rest, fn(g) { is_ident_char(g, False) })
      }
  }
}

fn is_ident_char(grapheme: String, first: Bool) -> Bool {
  case grapheme {
    "_" -> True
    _ ->
      case is_digit_char(grapheme) {
        True -> !first
        False -> is_lower_char(grapheme) || is_upper_char(grapheme)
      }
  }
}

fn is_digit_char(grapheme: String) -> Bool {
  in_range(grapheme, "0", "9")
}

fn is_lower_char(grapheme: String) -> Bool {
  in_range(grapheme, "a", "z")
}

fn is_upper_char(grapheme: String) -> Bool {
  in_range(grapheme, "A", "Z")
}

/// `lo <= grapheme <= hi` by code point, the way gleam_parser's transform
/// checks a label's first byte (order.Lt / order.Eq / order.Gt).
fn in_range(grapheme: String, lo: String, hi: String) -> Bool {
  case string.compare(grapheme, lo) {
    order.Lt -> False
    _ ->
      case string.compare(grapheme, hi) {
        order.Gt -> False
        _ -> True
      }
  }
}

fn string_length_at_least(token: String, n: Int) -> Bool {
  string.length(token) >= n
}

/// Invert the projection's `quote`: `\\`, `\"`, `\n`, `\r`, `\t` — the five
/// escapes are the whole vocabulary the round trip needs. An unknown escape
/// keeps both graphemes (the projection never produces them, so a token
/// carrying one is typed, and typed text is kept as written).
fn unescape(graphemes: List(String)) -> String {
  string.join(go_unescape(graphemes, []), "")
}

fn go_unescape(graphemes: List(String), acc: List(String)) -> List(String) {
  case graphemes {
    [] -> list.reverse(acc)
    [g, ..rest] ->
      case g {
        "\\" ->
          case rest {
            ["n", ..tail] -> go_unescape(tail, ["\n", ..acc])
            ["r", ..tail] -> go_unescape(tail, ["\r", ..acc])
            ["t", ..tail] -> go_unescape(tail, ["\t", ..acc])
            ["\"", ..tail] -> go_unescape(tail, ["\"", ..acc])
            ["\\", ..tail] -> go_unescape(tail, ["\\", ..acc])
            [other, ..tail] -> go_unescape(tail, [g, other, ..acc])
            [] -> list.reverse([g, ..acc])
          }
        _ -> go_unescape(rest, [g, ..acc])
      }
  }
}

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

/// The node at `path`, with the holes walk's `NoNode` refusal.
fn here(doc: ir.Node(Nil), path: List(Int)) -> Result(ir.Node(Nil), Refusal) {
  case holes.node_at(doc, path) {
    Ok(node) -> Ok(node)
    Error(holes.NoNode) -> Error(Inherent(what: "no node at the path"))
    Error(other) -> Error(Inherent(what: describe_edit_error(other)))
  }
}

fn describe(node: ir.Node(Nil)) -> String {
  let #(exp, _) = node
  case exp {
    ir.Empty -> "Empty"
    ir.Tail -> "Tail"
    ir.NoCases -> "NoCases"
    _ -> "?"
  }
}

fn describe_edit_error(error: holes.EditError) -> String {
  case error {
    holes.NoNode -> "no node at the path"
    holes.NotAHole -> "not a hole"
    holes.AlreadyAHole -> "already a hole"
    holes.NotStructural -> "not structural"
  }
}
