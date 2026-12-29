//// The sugar projection: IR (with `Vacant` holes) to text, with the shard map
//// that addresses it (V0, grout.md §8; review B1).
////
//// The document IS the IR (correction 1: no new term type); this module is
//// the thin IR→text projection V0.0's resolution called for — lattice's
//// notation chain was rejected as factoring material (it is coupled to
//// lattice's Cell view model), so grout ships its own, verified the LR10
//// way: the round trip is a property, not a hope.
////
//// The round trip grout's differential test asserts, hermetically through
//// `eyg_parser` (no CLI): for a corpus program `p`,
////
////   parse(project(p).text) |> to_ir  ==  p        (structure; spans aside)
////
//// Two surface facts make IR-equivalence the right target, and both are
//// recorded as V0 findings in the Review entry:
////
//// - The surface carries metadata the IR does not: infix declarations
////   (`let infixl 6 add = ...`) and `extern` ascriptions live in the block's
////   declaration table, not in the IR. The projection renders infix uses as
////   prefix calls (`add(a, b)`, the same IR) and `extern x : T` as
////   `let x = todo` (the same IR — `extern` desugars to a Vacant binding);
////   the ascription is unrecoverable from the IR, and that is a property of
////   the IR, not a loss this projection makes.
//// - Comments are trivia: they are not in the IR, so they are not re-emitted.
////
//// Paths are child-index chains over `ir.children`, root-first: child `i` of
//// the node at path `p` is `p ++ [i]` (Apply: 0 = func, 1 = argument;
//// Let: 0 = definition, 1 = body; Lambda: 0 = body) — the same convention
//// `holes` and `lattice.document.at` use, and the one `grout/shards` walks.
////
//// Every emitted token carries its `(path, role)` (see `grout/shards` for
//// the rules); whitespace and newlines are trivia and carry no shard. The
//// renderer never guesses: a node with no surface form in this vocabulary is
//// an `Unrepresentable` — the recorded boundary, the lattice posture.

import eyg/ir/tree as ir
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import grout/shards.{type Role, type Shard, Shard}

/// A projected document: the text and the shard map over it.
pub type Projected {
  Projected(text: String, shards: List(Shard))
}

/// Why a node could not be projected. `what` names the node, `path` where it
/// sits — a recorded boundary, never a silent fallback.
pub type ProjectionError {
  Unrepresentable(what: String, path: List(Int))
}

/// An emitted fragment: its text, and — when it is a token — the shard core
/// (role, path, owner) the projection assigns it. Trivia (separators,
/// newlines) carries `None`.
type Emitted =
  #(String, Option(#(Role, List(Int), List(Int))))

/// Project the whole document: text + shards, or the first unrepresentable
/// node with its path.
pub fn project(root: ir.Node(Nil)) -> Result(Projected, ProjectionError) {
  use emitted <- result.try(render_node(root, [], []))
  Ok(assemble(list.reverse(emitted)))
}

/// Join forward-ordered fragments into text + shards, computing byte spans in
/// one pass (spans are byte offsets everywhere — ADR-008).
fn assemble(emitted: List(Emitted)) -> Projected {
  let #(shards_rev, _size) =
    list.fold(emitted, #([], 0), fn(acc, item) {
      let #(shards_acc, offset) = acc
      let #(fragment, core) = item
      let size = bit_array.byte_size(bit_array.from_string(fragment))
      case core {
        None -> #(shards_acc, offset + size)
        Some(#(role, path, owner)) -> #(
          [
            Shard(path: path, owner: owner, role: role, span: #(
              offset,
              offset + size,
            )),
            ..shards_acc
          ],
          offset + size,
        )
      }
    })
  Projected(
    text: string.join(
      list.map(emitted, fn(item) {
        let #(fragment, _core) = item
        fragment
      }),
      "",
    ),
    shards: list.reverse(shards_rev),
  )
}

// ---------------------------------------------------------------------------
// The renderer
// ---------------------------------------------------------------------------

fn render_node(
  node: ir.Node(Nil),
  path: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  let #(exp, _meta) = node
  case exp {
    ir.Variable(label) -> Ok(emit(out, label, shards.Leaf, path))
    ir.Integer(value) -> Ok(emit(out, int.to_string(value), shards.Leaf, path))
    ir.String(value) -> Ok(emit(out, quote(value), shards.Leaf, path))
    ir.Vacant -> Ok(emit(out, "todo", shards.Leaf, path))
    ir.Builtin(identifier) ->
      Ok(emit(emit(out, "!", shards.Bang, path), identifier, shards.Leaf, path))
    // A tag in value position is an atom; in a match branch it is the
    // branch's key, and the match renderer emits it there.
    ir.Tag(label) -> Ok(emit(out, label, shards.Leaf, path))
    ir.Reference(reference) -> render_reference(reference, path, out)
    // `{}`, `[]` and the empty match render the terminal node instead of a
    // member: the degenerate chain takes its terminal node's path (B1).
    ir.Empty ->
      Ok(emit(emit(out, "{", shards.Open, path), "}", shards.Close, path))
    ir.Tail ->
      Ok(emit(emit(out, "[", shards.Open, path), "]", shards.Close, path))
    ir.NoCases ->
      Ok(emit(
        emit(
          trivia(emit(out, "match", shards.KeywordMatch, path), " "),
          "{",
          shards.Open,
          path,
        ),
        "}",
        shards.Close,
        path,
      ))
    ir.Lambda(_label, _body) -> render_lambdas(node, path, out)
    ir.Let(_label, _definition, _body) -> render_let(node, path, out)
    ir.Apply(_func, _argument) -> render_apply(node, path, out)
    // Chain markers and the rest of the vocabulary: each only ever appears
    // inside the structure that names it; alone they are a boundary to
    // record.
    ir.Extend(_) -> Error(Unrepresentable("a record marker alone", path))
    ir.Cons -> Error(Unrepresentable("a list marker alone", path))
    ir.Case(_) -> Error(Unrepresentable("a match marker alone", path))
    ir.Select(label) ->
      Error(Unrepresentable("a field selector alone: " <> label, path))
    ir.Overwrite(_) -> Error(Unrepresentable("a spread marker alone", path))
    ir.Perform(_) -> Error(Unrepresentable("perform alone", path))
    ir.Handle(_) -> Error(Unrepresentable("handle alone", path))
    ir.Binary(_) -> Error(Unrepresentable("a binary operator", path))
  }
}

fn emit(
  out: List(Emitted),
  text: String,
  role: Role,
  path: List(Int),
) -> List(Emitted) {
  // The owner of a token is the node its path names; chain delimiters pass
  // their owner explicitly (the chain owns them, B1).
  [#(text, Some(#(role, path, path))), ..out]
}

fn trivia(out: List(Emitted), text: String) -> List(Emitted) {
  [#(text, None), ..out]
}

// ---------------------------------------------------------------------------
// References
// ---------------------------------------------------------------------------

fn render_reference(
  reference: ir.Reference,
  path: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  case reference {
    // The corpus's references are imports: `import "..."`. The package forms
    // ride the IR's own renderer, so the CID spelling cannot drift.
    ir.Relative(location) -> {
      let head = trivia(emit(out, "import", shards.KeywordImport, path), " ")
      Ok(emit(head, quote(location), shards.Leaf, path))
    }
    ir.Content(_) | ir.Package(_) | ir.Version(_, _) | ir.Pinned(_) ->
      Ok(emit(out, ir.reference_to_string(reference), shards.Leaf, path))
  }
}

// ---------------------------------------------------------------------------
// Lambdas: grouped binders, `(x, y) -> { body }`
// ---------------------------------------------------------------------------

fn render_lambdas(
  node: ir.Node(Nil),
  path: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  use collected <- result.try(collect_binders(node, path, []))
  let #(binders, body, body_path) = collected
  render_lambda_group(binders, body, body_path, path, out)
}

/// Walk nested lambdas: `(x, y) -> { body }` is
/// Lambda("x", Lambda("y", body)). Returns (binder, path-of-the-lambda-it-
/// binds) pairs in source order, the innermost body node and its path.
fn collect_binders(
  node: ir.Node(Nil),
  path: List(Int),
  acc: List(#(String, List(Int))),
) -> Result(
  #(List(#(String, List(Int))), ir.Node(Nil), List(Int)),
  ProjectionError,
) {
  let #(exp, _meta) = node
  case exp {
    ir.Lambda(label, body) -> {
      case label {
        // A destructuring lambda desugars like a destructuring let; the
        // corpus has none, and reconstructing one is the let's job — if one
        // ever appears, record it rather than guess.
        "$" -> Error(Unrepresentable("a destructuring lambda", path))
        _ ->
          collect_binders(body, list.append(path, [0]), [#(label, path), ..acc])
      }
    }
    _ -> Ok(#(list.reverse(acc), node, path))
  }
}

fn render_lambda_group(
  binders: List(#(String, List(Int))),
  body: ir.Node(Nil),
  body_path: List(Int),
  outer: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  // The prefix delimiters, the arrow and the body braces take the outermost
  // lambda's path; each binder takes the path of the lambda it binds; a comma
  // takes the path of the binder it introduces (the record rule, B1).
  let open_out = emit(out, "(", shards.Open, outer)
  let binders_out = emit_binders(open_out, binders)
  let close_out = emit(binders_out, ")", shards.Close, outer)
  let after_close = trivia(close_out, " ")
  let arrow_out = emit(after_close, "->", shards.Arrow, outer)
  let after_arrow = trivia(arrow_out, " ")
  let open_brace = emit(after_arrow, "{", shards.Open, outer)
  let after_brace = trivia(open_brace, " ")
  // Manual threading for the same reason as render_match: the body is where
  // a nested otherwise chain continues, and its frames are the chain's.
  case render_node(body, body_path, after_brace) {
    Error(error) -> Error(error)
    Ok(body_out) -> {
      let before_close = trivia(body_out, " ")
      Ok(emit(before_close, "}", shards.Close, outer))
    }
  }
}

fn emit_binders(
  out: List(Emitted),
  binders: List(#(String, List(Int))),
) -> List(Emitted) {
  case binders {
    [] -> out
    [#(label, path)] -> emit(out, label, shards.Binder(label), path)
    [#(label, path), next, ..more] -> {
      let #(_, next_path) = next
      let binder_out = emit(out, label, shards.Binder(label), path)
      // The comma introduces the next binder: it takes that binder's path.
      let comma = emit(binder_out, ",", shards.Sep, next_path)
      emit_binders(trivia(comma, " "), [next, ..more])
    }
  }
}

// ---------------------------------------------------------------------------
// Lets: blocks, destructuring
// ---------------------------------------------------------------------------

fn render_let(
  node: ir.Node(Nil),
  path: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  let #(exp, _meta) = node
  case exp {
    ir.Let("$", value, body) -> render_destructuring_let(value, body, path, out)
    ir.Let(_label, _definition, _body) -> {
      // A block is a chain of lets, and the corpus's deepest structure is
      // that chain (500 links in large/01_chain): collect it with a loop,
      // render every link from the collected list, and recurse once for the
      // chain's final body - one stack frame per block, not one per link.
      use collected <- result.try(collect_let_chain(node, path, []))
      let #(levels, tail, tail_path) = collected
      // A tail that opens with `(` glues onto the value as an application
      // unless `in` delimits it: `let x = todo\n(y) -> {…}` re-parses with
      // `(y)` applied to `todo`, and `let x = todo\n(let y = …)(f)` swallows
      // the whole spine into the value. The tail renders into a
      // self-contained region first (the acc is reverse-ordered), so the
      // delimiter decision reads the text, not a guess about it; the region
      // then goes to the head of the acc, where the text's later tokens
      // live. `render_let_levels` ends the chain with the separator.
      use tail_region <- result.try(render_node(tail, tail_path, []))
      let delimited = opens_with_delimiter(tail_region)
      use emitted <- result.try(render_let_levels(out, levels, delimited))
      Ok(list.append(tail_region, emitted))
    }
    _ -> Error(Unrepresentable("not a let", path))
  }
}

/// Collect a chain of lets into (label, definition, path) per link, in
/// source order, plus the chain's final body. A destructuring link (`$`)
/// ends the collection: the destructuring renderer takes it from there.
/// Self-tail recursion - the codegen compiles it to a loop.
fn collect_let_chain(
  node: ir.Node(Nil),
  path: List(Int),
  acc: List(#(String, ir.Node(Nil), List(Int))),
) -> Result(
  #(List(#(String, ir.Node(Nil), List(Int))), ir.Node(Nil), List(Int)),
  ProjectionError,
) {
  let #(exp, _meta) = node
  case exp {
    ir.Let("$", _definition, _next) -> Ok(#(list.reverse(acc), node, path))
    ir.Let(label, definition, next) ->
      collect_let_chain(next, list.append(path, [1]), [
        #(label, definition, path),
        ..acc
      ])
    _ -> Ok(#(list.reverse(acc), node, path))
  }
}

/// Render the collected links. Manual Result threading, not `use`: the
/// recursive call must stay a self tail call for the codegen's loop, so a
/// long chain costs no stack. Each definition renders with its own
/// recursion - a definition's depth is real nesting, not the chain's.
fn render_let_levels(
  out: List(Emitted),
  levels: List(#(String, ir.Node(Nil), List(Int))),
  delimited: Bool,
) -> Result(List(Emitted), ProjectionError) {
  case levels {
    [] -> Ok(out)
    [#(label, definition, level_path), ..rest] -> {
      // The last link's separator is the body's: `in` when the body opens
      // with `(`/`.` (the value would otherwise swallow it as an
      // application), the newline otherwise - the corpus's layout spelling.
      let separator = case rest, delimited {
        [], True -> " in "
        _, _ -> "\n"
      }
      let head = trivia(emit(out, "let", shards.KeywordLet, level_path), " ")
      let binder = emit(head, label, shards.Binder(label), level_path)
      let before_equals = trivia(binder, " ")
      let equals =
        trivia(emit(before_equals, "=", shards.Equals, level_path), " ")
      case render_node(definition, list.append(level_path, [0]), equals) {
        Error(error) -> Error(error)
        Ok(definition_out) ->
          render_let_levels(trivia(definition_out, separator), rest, delimited)
      }
    }
  }
}

/// Does the rendered tail open with `(` or `.`? The acc is reverse-ordered:
/// the text's first token is the region's last entry, so the region is
/// reversed to read its head. A tail opening with either would glue onto the
/// value - an application after `(`, a field access after `.` - and `in`
/// delimits it; the newline is the corpus's spelling everywhere else.
fn opens_with_delimiter(region: List(Emitted)) -> Bool {
  case list.reverse(region) {
    [first, ..] -> {
      let #(fragment, _core) = first
      string.starts_with(fragment, "(") || string.starts_with(fragment, ".")
    }
    [] -> False
  }
}

/// `let {a, b} = value`: the pattern desugars to a chain of lets over
/// `Variable("$")`; the projection reconstructs the pattern from the chain.
/// The pattern tokens take the `Let("$", ..)` node's path; the desugared
/// inner lets they become keep the overlapping spans weave W3.5 recorded —
/// not re-addressed here.
fn render_destructuring_let(
  value: ir.Node(Nil),
  body: ir.Node(Nil),
  path: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  // The pattern body sits at the `$` node's child 1; peel from there so the
  // continuation's path is the real one, not the `$` node's.
  use peeled <- result.try(peel_pattern_chain(body, list.append(path, [1]), []))
  let #(fields, tail, tail_path) = peeled
  let head = trivia(emit(out, "let", shards.KeywordLet, path), " ")
  let open = emit(head, "{", shards.Open, path)
  let fields_out = emit_pattern_fields(open, fields, path)
  let close = emit(fields_out, "}", shards.Close, path)
  let before_equals = trivia(close, " ")
  let equals = trivia(emit(before_equals, "=", shards.Equals, path), " ")
  use value_out <- result.try(render_node(value, list.append(path, [0]), equals))
  // The same delimiter rule as the chain rule: a tail opening with `(`/`.`
  // needs `in`, the newline is the corpus's spelling everywhere else.
  use tail_region <- result.try(render_node(tail, tail_path, []))
  let separator = case opens_with_delimiter(tail_region) {
    True -> " in "
    False -> "\n"
  }
  Ok(list.append(tail_region, trivia(value_out, separator)))
}

fn emit_pattern_fields(
  out: List(Emitted),
  fields: List(String),
  path: List(Int),
) -> List(Emitted) {
  case fields {
    [] -> out
    [field] -> emit(out, field, shards.Key(field), path)
    [field, ..rest] -> {
      let field_out = emit(out, field, shards.Key(field), path)
      let comma = emit(field_out, ",", shards.Sep, path)
      emit_pattern_fields(trivia(comma, " "), rest, path)
    }
  }
}

/// Peel the desugared binding chain: each binding is
/// `Let(var, Apply(Select(field), Variable("$")), rest)`. Returns the field
/// labels in source order, the chain's continuation (the node after the last
/// pattern binding — the rest of the program, or a non-Let tail), and the
/// continuation's path. The pattern ends at the first binding that is not a
/// field of `$`; that binding is the continuation, not an error. A binding
/// whose binder is not the field's own name is a rename
/// (`let {field = binder}`) — refused, not guessed: the projection would drop
/// the rename and change the IR.
fn peel_pattern_chain(
  node: ir.Node(Nil),
  path: List(Int),
  acc: List(String),
) -> Result(#(List(String), ir.Node(Nil), List(Int)), ProjectionError) {
  let #(exp, _meta) = node
  case exp {
    ir.Let(var, binding, rest) -> {
      let rest_path = list.append(path, [1])
      let #(binding_exp, _meta) = binding
      case binding_exp {
        ir.Apply(func, argument) -> {
          let #(func_exp, _meta) = func
          let #(arg_exp, _meta) = argument
          case func_exp, arg_exp {
            ir.Select(field), ir.Variable("$") ->
              case var == field {
                True -> peel_pattern_chain(rest, rest_path, [field, ..acc])
                False -> Error(Unrepresentable("a destructuring rename", path))
              }
            // The binding is not a field of `$`: this is not a pattern link,
            // it is the chain's continuation — the pattern ends here.
            _, _ -> Ok(#(list.reverse(acc), node, path))
          }
        }
        // Not a `$` field selection at all: the pattern ends here.
        _ -> Ok(#(list.reverse(acc), node, path))
      }
    }
    _ -> Ok(#(list.reverse(acc), node, path))
  }
}

// ---------------------------------------------------------------------------
// Applications: field access, matches, member chains, call spines
// ---------------------------------------------------------------------------

// O(1) shape checks for the first member of an Apply spine: a match's
// first clause is `Apply(Case(tag), branch)` (subject-less form, as the
// node's own func, or subject form, as the func's func); a member
// chain's first member is `Apply(marker, value)` with a marker node.
// Only the first member is inspected — the peel itself is still strict.
fn is_match_shape(node: ir.Node(Nil)) -> Bool {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(func, _argument) ->
      case func {
        #(ir.Apply(case_node, _branch), _meta) ->
          case case_node {
            #(ir.Case(_tag), _meta) -> True
            _ -> is_match_shape(func)
          }
        _ -> False
      }
    _ -> False
  }
}

fn is_member_shape(node: ir.Node(Nil)) -> Bool {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(func, _argument) ->
      case func {
        #(ir.Apply(marker, _value), _meta) ->
          case marker {
            #(ir.Extend(_), _meta)
            | #(ir.Overwrite(_), _meta)
            | #(ir.Cons, _meta) -> True
            _ -> False
          }
        _ -> False
      }
    _ -> False
  }
}

fn render_apply(
  node: ir.Node(Nil),
  path: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(func, argument) -> {
      let #(func_exp, _meta) = func
      case func_exp {
        // Field access: `Apply(Select(name), value)` renders as `value.name`.
        // The value is the argument: child 1 of this node.
        ir.Select(label) -> {
          use value_out <- result.try(render_node(
            argument,
            list.append(path, [1]),
            out,
          ))
          let dot = emit(value_out, ".", shards.Dot, path)
          Ok(emit(dot, label, shards.Key(label), path))
        }
        _ -> {
          // A match (with or without subject), then a record/list/overwrite
          // chain, then the call spine. The peels walk the spine and build
          // paths by `list.append` (O(depth) per step), so only attempt a
          // peel when the first member's shape says it can succeed — a
          // plain call used to pay all three walks, each re-appending
          // the same growing path.
          case is_match_shape(node), is_member_shape(node) {
            True, _ ->
              case peel_match(node, path) {
                Ok(peeled) -> {
                  let #(subject, branches, otherwise, seed_path) = peeled
                  render_match(
                    subject,
                    branches,
                    otherwise,
                    seed_path,
                    path,
                    out,
                  )
                }
                Error(Nil) -> render_spine(node, path, out)
              }
            _, True ->
              case peel_member_chain(node, list.reverse(path), []) {
                Ok(#(members, tail, tail_path)) ->
                  render_member_chain(members, tail, tail_path, path, out)
                Error(Nil) -> render_spine(node, path, out)
              }
            _, _ -> render_spine(node, path, out)
          }
        }
      }
    }
    _ -> Error(Unrepresentable("not an application", path))
  }
}

// ---------------------------------------------------------------------------
// Matches: `match s { Tag(n) -> { b } ... | otherwise }`, and the
// subject-less `match { ... }` (the corpus's function-form matches)
// ---------------------------------------------------------------------------

/// One member of a case chain: the tag, the branch, the `Case` node's path
/// and the branch's path (both as they sit under the match node).
type CaseMember =
  #(String, ir.Node(Nil), List(Int), List(Int))

/// Peel a match node into its optional subject, branch members (source
/// order), the otherwise branch (`NoCases` means none) and the seed's path.
/// Two surface forms peel here: the node itself is the clause chain (the
/// subject-less `match { ... }`), or the node is `Apply(chain, subject)`
/// with `chain` the clause chain. `Error(Nil)` when the node is not a match
/// — the caller falls through to the member chain, then the call spine.
fn peel_match(
  node: ir.Node(Nil),
  path: List(Int),
) -> Result(
  #(
    Option(#(ir.Node(Nil), List(Int))),
    List(CaseMember),
    Option(ir.Node(Nil)),
    List(Int),
  ),
  Nil,
) {
  // The subject-less form: the node itself is the clause chain.
  case peel_chain(node, path, []) {
    Ok(#(members, seed, seed_path)) ->
      case members {
        // Zero members is not a match — it is a seed alone (an empty chain
        // or a call); let the caller try the subject form or fall through.
        [] -> peel_subject_form(node, path)
        _ -> Ok(#(None, members, otherwise_of(seed), seed_path))
      }
    Error(Nil) -> peel_subject_form(node, path)
  }
}

/// The subject form: `Apply(chain, subject)` with `chain` the clause chain.
fn peel_subject_form(
  node: ir.Node(Nil),
  path: List(Int),
) -> Result(
  #(
    Option(#(ir.Node(Nil), List(Int))),
    List(CaseMember),
    Option(ir.Node(Nil)),
    List(Int),
  ),
  Nil,
) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(chain, subject) -> {
      case peel_chain(chain, list.append(path, [0]), []) {
        Ok(#(members, seed, seed_path)) ->
          case members {
            [] -> Error(Nil)
            _ ->
              Ok(#(
                Some(#(subject, list.append(path, [1]))),
                members,
                otherwise_of(seed),
                seed_path,
              ))
          }
        Error(Nil) -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

/// The clause-chain seed: `NoCases` is the absence of an otherwise branch;
/// any other expression is the `| expr` branch.
fn otherwise_of(seed: ir.Node(Nil)) -> Option(ir.Node(Nil)) {
  let #(exp, _meta) = seed
  case exp {
    ir.NoCases -> None
    _ -> Some(seed)
  }
}

/// Walk the case chain: `Apply(Apply(Case(tag), branch), rest)` is one
/// member; anything else ends the chain — the node IS the seed (an otherwise
/// branch may be any expression, a call included). `chain_path` is the path
/// the chain currently sits at.
fn peel_chain(
  node: ir.Node(Nil),
  chain_path: List(Int),
  acc: List(CaseMember),
) -> Result(#(List(CaseMember), ir.Node(Nil), List(Int)), Nil) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(member, rest) -> {
      let member_path = list.append(chain_path, [0])
      let rest_path = list.append(chain_path, [1])
      let #(member_exp, _meta) = member
      case member_exp {
        ir.Apply(case_node, branch) -> {
          let #(case_exp, _meta) = case_node
          case case_exp {
            ir.Case(tag) ->
              peel_chain(rest, rest_path, [
                #(
                  tag,
                  branch,
                  list.append(member_path, [0]),
                  list.append(member_path, [1]),
                ),
                ..acc
              ])
            _ -> Error(Nil)
          }
        }
        _ -> Ok(#(list.reverse(acc), node, chain_path))
      }
    }
    _ -> Ok(#(list.reverse(acc), node, chain_path))
  }
}

fn render_match(
  subject: Option(#(ir.Node(Nil), List(Int))),
  branches: List(CaseMember),
  otherwise: Option(ir.Node(Nil)),
  seed_path: List(Int),
  path: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  let head = emit(out, "match", shards.KeywordMatch, path)
  // Manual Result threading, not `use`: on a deeply nested otherwise chain
  // (the corpus's tower nests 150 matches), every continuation frame the
  // codegen would add is a stack frame this chain cannot spare.
  case render_subject(head, subject) {
    Error(error) -> Error(error)
    Ok(after_subject) -> {
      let spaced = trivia(after_subject, " ")
      let open = emit(spaced, "{", shards.Open, path)
      case render_branches(open, branches) {
        Error(error) -> Error(error)
        Ok(branches_out) ->
          case render_otherwise(branches_out, otherwise, seed_path, path) {
            Error(error) -> Error(error)
            Ok(with_otherwise) -> {
              let newline = trivia(with_otherwise, "\n")
              Ok(emit(newline, "}", shards.Close, path))
            }
          }
      }
    }
  }
}

fn render_subject(
  out: List(Emitted),
  subject: Option(#(ir.Node(Nil), List(Int))),
) -> Result(List(Emitted), ProjectionError) {
  case subject {
    None -> Ok(out)
    Some(#(node, node_path)) ->
      // Two subjects collide with the match's own `{`: a let-headed subject
      // takes the match's `{` as its body (`match let y = 1\n2 {…}` re-parses
      // with the clauses read as the let's body), and a record or `{}`
      // subject makes `match {` the subject-less form (`match {x: z} {…}`
      // re-parses with `{x: z}` opening the clauses). The grouping delimits
      // both: `match (let y = 1\n2) {…}`, `match ({x: z}) {…}`. The subject
      // renders into a self-contained region first — the acc is reverse-
      // ordered and a region's parens must meet the region's own start, not
      // the incoming acc's tail — and the collision reads the region's first
      // token, so the rule follows the text, not a guess about the node.
      case render_node(node, node_path, []) {
        Error(error) -> Error(error)
        Ok(region) ->
          case opens_a_clause(region) {
            False -> Ok(list.append(region, trivia(out, " ")))
            True ->
              Ok(list.append(
                subject_parens(region, node_path),
                trivia(out, " "),
              ))
          }
      }
  }
}

/// The grouping around a colliding subject. A `let`-headed subject takes one
/// pair: `let` is not a pattern, so `do_patterns` fails and the group is the
/// only reading. A `{`-headed subject (a record or `{}`) takes two: `{x: z}`
/// is also a destructuring pattern, so `({x: z})` reads as a lambda's pattern
/// list and the match's `{` after it as a lambda missing its arrow. The outer
/// pair closes the group first — a `(` can never open a pattern list, so the
/// record reading is the only one left.
fn subject_parens(region: List(Emitted), path: List(Int)) -> List(Emitted) {
  case subject_opens_a_record(region) {
    True -> wrap_parens(wrap_parens(region, path), path)
    False -> wrap_parens(region, path)
  }
}

/// Does the rendered subject open with a `{`? The acc is reverse-ordered:
/// the text's first token is the region's last entry.
fn subject_opens_a_record(region: List(Emitted)) -> Bool {
  case list.reverse(region) {
    [first, ..] -> {
      let #(fragment, _core) = first
      string.starts_with(fragment, "{")
    }
    [] -> False
  }
}

/// Does the rendered subject open with the `let` keyword or a `{`? Those are
/// the two heads the match's `{` would swallow (see render_subject). A
/// variable named `letters` opens with `letters`, not `let`, and is left
/// alone; `let` itself is a keyword and can never be a variable's name.
fn opens_a_clause(region: List(Emitted)) -> Bool {
  case list.reverse(region) {
    [first, ..] -> {
      let #(fragment, _core) = first
      fragment == "let" || string.starts_with(fragment, "{")
    }
    [] -> False
  }
}

/// Does this node's head render as a let? A let in a delimiter-less position
/// — a spine head, a match subject — is swallowed by its own greedy body or
/// takes the following `{` as a record; the projection wraps those in the
/// grouping parens the grammar now carries.
fn let_headed(node: ir.Node(Nil)) -> Bool {
  let #(exp, _) = node
  case exp {
    ir.Let(_, _, _) -> True
    _ -> False
  }
}

/// Wrap rendered output in grouping parens. The parens take the wrapped
/// node's path (B1: a delimiter belongs to the node it delimits). The
/// accumulator is reverse-ordered (`project` reverses it before assembly):
/// the closing paren goes to its head, so it lands last in the text, and
/// the opening paren to its tail, so it lands first.
fn wrap_parens(out: List(Emitted), path: List(Int)) -> List(Emitted) {
  let closed = emit([], ")", shards.Close, path)
  let opened = emit([], "(", shards.Open, path)
  list.append(list.append(closed, out), opened)
}

fn render_branches(
  out: List(Emitted),
  branches: List(CaseMember),
) -> Result(List(Emitted), ProjectionError) {
  case branches {
    [] -> Ok(out)
    [first, ..rest] -> {
      let #(tag, branch, case_path, branch_path) = first
      // The tag is a key at the Case node's path; the branch renders as its
      // own lambda group when it is one (the corpus's shape) — no space
      // before a lambda's `(`, a space before anything else (so `Ok 5` can
      // never lex as one name).
      let line = trivia(out, "\n  ")
      let tag_out = emit(line, tag, shards.Key(tag), case_path)
      let joined = case branch {
        #(ir.Lambda(_label, _body), _meta) -> tag_out
        _ -> trivia(tag_out, " ")
      }
      use branch_out <- result.try(render_node(branch, branch_path, joined))
      render_branches(branch_out, rest)
    }
  }
}

fn render_otherwise(
  out: List(Emitted),
  otherwise: Option(ir.Node(Nil)),
  seed_path: List(Int),
  path: List(Int),
) -> Result(List(Emitted), ProjectionError) {
  case otherwise {
    None -> Ok(out)
    Some(node) -> {
      let line = trivia(out, "\n  ")
      let bar = emit(line, "|", shards.Bar, path)
      let space = trivia(bar, " ")
      render_node(node, seed_path, space)
    }
  }
}

// ---------------------------------------------------------------------------
// Member chains: records `{k: v}`, spreads `{k: v, ..base}`, lists `[a, b]`
// and spreads `[a, ..tail]` — all `Apply(Apply(marker, value), rest)` chains
// ---------------------------------------------------------------------------

/// What a chain member's marker node says the member is.
type ChainMarker {
  RecordKey(String)
  OverwriteKey(String)
  ListItem
}

// Paths are accumulated REVERSED during the peel (each step is a
// cons, not an O(depth) `list.append`); `member_chain_tail` reverses
// each stored path once. The old four appends per level made a flat
// list quadratic in path construction alone.
/// Peel a member chain: `Apply(Apply(marker, value), rest)`, the outermost
/// Apply carrying the first member in source order, down to the chain's tail
/// (`Empty`/`Tail` or a spread expression). `Error(Nil)` when the node is not
/// a member chain — the caller falls through to the call spine.
fn peel_member_chain(
  node: ir.Node(Nil),
  rev_path: List(Int),
  acc: List(#(ChainMarker, ir.Node(Nil), List(Int), List(Int))),
) -> Result(
  #(
    List(#(ChainMarker, ir.Node(Nil), List(Int), List(Int))),
    ir.Node(Nil),
    List(Int),
  ),
  Nil,
) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(member, rest) -> {
      let member_rev = [0, ..rev_path]
      let rest_rev = [1, ..rev_path]
      let #(member_exp, _meta) = member
      case member_exp {
        ir.Apply(marker, value) -> {
          let marker_rev = [0, ..member_rev]
          let value_rev = [1, ..member_rev]
          let #(marker_exp, _meta) = marker
          case marker_exp {
            ir.Extend(label) ->
              peel_member_chain(rest, rest_rev, [
                #(RecordKey(label), value, value_rev, marker_rev),
                ..acc
              ])
            ir.Overwrite(label) ->
              peel_member_chain(rest, rest_rev, [
                #(OverwriteKey(label), value, value_rev, marker_rev),
                ..acc
              ])
            ir.Cons ->
              peel_member_chain(rest, rest_rev, [
                #(ListItem, value, value_rev, marker_rev),
                ..acc
              ])
            // The inner node is not a chain marker: this node is the chain's
            // tail (a spread expression) or not a chain at all.
            _ -> member_chain_tail(node, rev_path, acc)
          }
        }
        // The outer member is not `Apply(marker, value)`: same story.
        _ -> member_chain_tail(node, rev_path, acc)
      }
    }
    _ -> member_chain_tail(node, rev_path, acc)
  }
}

/// A chain peel stops here. With members already peeled, the node is the
/// chain's tail — a spread expression, or `Empty`/`Tail` — and is returned as
/// such. With nothing peeled, the node is not a member chain at all; refuse
/// rather than guess and let the caller fall through.
fn member_chain_tail(
  node: ir.Node(Nil),
  rev_path: List(Int),
  acc: List(#(ChainMarker, ir.Node(Nil), List(Int), List(Int))),
) -> Result(
  #(
    List(#(ChainMarker, ir.Node(Nil), List(Int), List(Int))),
    ir.Node(Nil),
    List(Int),
  ),
  Nil,
) {
  case acc {
    [] -> Error(Nil)
    _ ->
      Ok(#(
        list.map(list.reverse(acc), fn(entry) {
          let #(marker, value, value_rev, marker_rev) = entry
          #(marker, value, list.reverse(value_rev), list.reverse(marker_rev))
        }),
        node,
        list.reverse(rev_path),
      ))
  }
}

fn member_kind(marker: ChainMarker) -> String {
  case marker {
    RecordKey(_) -> "record"
    OverwriteKey(_) -> "overwrite"
    ListItem -> "list"
  }
}

/// Render a peeled member chain. The chain's delimiters take the OUTERMOST
/// marker's path (B1); each member's key takes its own marker's path; each
/// comma takes the NEXT member's marker — or the tail node's path when the
/// comma introduces a spread; the spread's `..` takes the tail node's path.
fn render_member_chain(
  members: List(#(ChainMarker, ir.Node(Nil), List(Int), List(Int))),
  tail: ir.Node(Nil),
  tail_path: List(Int),
  path: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  case members {
    [] -> Error(Unrepresentable("an empty member chain", path))
    [first, ..rest] -> {
      let #(first_marker, _first_value, _first_value_path, outermost) = first
      let kind = member_kind(first_marker)
      let uniform =
        list.all(rest, fn(item) {
          let #(marker, _value, _value_path, _marker_path) = item
          member_kind(marker) == kind
        })
      case uniform, kind {
        True, "record" -> {
          let #(tail_exp, _meta) = tail
          case tail_exp {
            // A plain record chain ends in `Empty`.
            ir.Empty -> {
              let open = emit(out, "{", shards.Open, outermost)
              use fields <- result.try(render_record_members(open, members))
              Ok(emit(fields, "}", shards.Close, outermost))
            }
            // This branch's parser builds a spread record as an `Extend`
            // chain over the spread expression, not an `Overwrite` chain,
            // so a record chain whose tail is not `Empty` is a spread
            // record: render the fields, then `..` and the tail.
            _ -> {
              let open = emit(out, "{", shards.Open, outermost)
              use fields <- result.try(render_record_members(open, members))
              let comma = emit(fields, ",", shards.Sep, tail_path)
              let spaced = trivia(comma, " ")
              let spread = emit(spaced, "..", shards.Spread, tail_path)
              use tail_out <- result.try(render_node(tail, tail_path, spread))
              Ok(emit(tail_out, "}", shards.Close, outermost))
            }
          }
        }
        True, "overwrite" -> {
          let open = emit(out, "{", shards.Open, outermost)
          use fields <- result.try(render_overwrite_members(open, members))
          let comma = emit(fields, ",", shards.Sep, tail_path)
          let spaced = trivia(comma, " ")
          let spread = emit(spaced, "..", shards.Spread, tail_path)
          use tail_out <- result.try(render_node(tail, tail_path, spread))
          Ok(emit(tail_out, "}", shards.Close, outermost))
        }
        True, "list" ->
          render_list_chain(out, members, tail, tail_path, outermost)
        _, _ -> Error(Unrepresentable("mixed chain markers", path))
      }
    }
  }
}

fn render_record_members(
  out: List(Emitted),
  members: List(#(ChainMarker, ir.Node(Nil), List(Int), List(Int))),
) -> Result(List(Emitted), ProjectionError) {
  case members {
    [] -> Ok(out)
    [#(RecordKey(label), value, value_path, marker_path), ..rest] -> {
      let key_out = emit(out, label, shards.Key(label), marker_path)
      let colon_out = emit(key_out, ":", shards.Colon, marker_path)
      // Manual Result threading, not `use`: the recursive call stays a self
      // tail call, so a long chain costs no stack (the JS target's stack is
      // the corpus's deep chains' ceiling).
      case render_node(value, value_path, trivia(colon_out, " ")) {
        Error(error) -> Error(error)
        Ok(value_out) ->
          case rest {
            [] -> Ok(value_out)
            [#(_next, _next_value, _next_value_path, next_marker_path), ..] ->
              render_record_members(
                trivia(emit(value_out, ",", shards.Sep, next_marker_path), " "),
                rest,
              )
          }
      }
    }
    [#(_other, _value, _value_path, marker_path), ..] ->
      Error(Unrepresentable(
        "a non-record member in a record chain",
        marker_path,
      ))
  }
}

fn render_overwrite_members(
  out: List(Emitted),
  members: List(#(ChainMarker, ir.Node(Nil), List(Int), List(Int))),
) -> Result(List(Emitted), ProjectionError) {
  case members {
    [] -> Ok(out)
    [#(OverwriteKey(label), value, value_path, marker_path), ..rest] -> {
      let key_out = emit(out, label, shards.Key(label), marker_path)
      let colon_out = emit(key_out, ":", shards.Colon, marker_path)
      case render_node(value, value_path, trivia(colon_out, " ")) {
        Error(error) -> Error(error)
        Ok(value_out) ->
          case rest {
            [] -> Ok(value_out)
            [#(_next, _next_value, _next_value_path, next_marker_path), ..] ->
              render_overwrite_members(
                trivia(emit(value_out, ",", shards.Sep, next_marker_path), " "),
                rest,
              )
          }
      }
    }
    [#(_other, _value, _value_path, marker_path), ..] ->
      Error(Unrepresentable(
        "a non-spread member in a spread chain",
        marker_path,
      ))
  }
}

fn render_list_chain(
  out: List(Emitted),
  members: List(#(ChainMarker, ir.Node(Nil), List(Int), List(Int))),
  tail: ir.Node(Nil),
  tail_path: List(Int),
  outermost: List(Int),
) -> Result(List(Emitted), ProjectionError) {
  let open = emit(out, "[", shards.Open, outermost)
  use items <- result.try(render_list_items(open, members))
  let #(tail_exp, _meta) = tail
  case tail_exp {
    // `Tail` is the empty-list terminal: the `]` is already this chain's.
    ir.Tail -> Ok(emit(items, "]", shards.Close, outermost))
    _ -> {
      let comma = emit(items, ",", shards.Sep, tail_path)
      let spaced = trivia(comma, " ")
      let spread = emit(spaced, "..", shards.Spread, tail_path)
      use tail_out <- result.try(render_node(tail, tail_path, spread))
      Ok(emit(tail_out, "]", shards.Close, outermost))
    }
  }
}

fn render_list_items(
  out: List(Emitted),
  members: List(#(ChainMarker, ir.Node(Nil), List(Int), List(Int))),
) -> Result(List(Emitted), ProjectionError) {
  case members {
    [] -> Ok(out)
    [#(ListItem, value, value_path, _marker_path), ..rest] ->
      case render_node(value, value_path, out) {
        Error(error) -> Error(error)
        Ok(value_out) ->
          case rest {
            [] -> Ok(value_out)
            [#(_next, _next_value, _next_value_path, next_marker_path), ..] ->
              render_list_items(
                trivia(emit(value_out, ",", shards.Sep, next_marker_path), " "),
                rest,
              )
          }
      }
    [#(_other, _value, _value_path, marker_path), ..] ->
      Error(Unrepresentable("a non-list member in a list chain", marker_path))
  }
}

// ---------------------------------------------------------------------------
// Call spines
// ---------------------------------------------------------------------------

fn render_spine(
  node: ir.Node(Nil),
  path: List(Int),
  out: List(Emitted),
) -> Result(List(Emitted), ProjectionError) {
  // Collect the left-nested spine: node = Apply(Apply(...(head, a1)..., an)).
  // The call's delimiters all take the spine root's path (B1's `f()` row);
  // each argument keeps its own node path.
  let #(head, head_path, args) = collect_spine(node, path, [])
  // The head renders into a self-contained region (empty starting acc): the
  // acc is reverse-ordered, and a region's parens must meet the region's own
  // start, not the incoming acc's tail.
  use head_only <- result.try(render_node(head, head_path, []))
  // A let-headed head is swallowed by its own greedy body: the flat spelling
  // `let y = 1\n2(f)` re-parses with `(f)` applied to `2`, not to the let.
  // The grouping delimits it: `(let y = 1\n2)(f)`.
  let head_region = case let_headed(head) {
    True -> wrap_parens(head_only, head_path)
    False -> head_only
  }
  // The head region precedes the spine's delimiters in the text: it goes to
  // the head of the list, the incoming acc after it.
  let with_head = list.append(head_region, out)
  let open = emit(with_head, "(", shards.Open, path)
  use args_out <- result.try(render_args(args, open, path))
  Ok(emit(args_out, ")", shards.Close, path))
}

/// Walk the spine: returns the head (the innermost non-Apply node, or a
/// field-access application, at its own path) and the args in source order.
fn collect_spine(
  node: ir.Node(Nil),
  path: List(Int),
  acc: List(#(ir.Node(Nil), List(Int))),
) -> #(ir.Node(Nil), List(Int), List(#(ir.Node(Nil), List(Int)))) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(func, argument) -> {
      let #(func_exp, _meta) = func
      case func_exp {
        // A field access is the spine's head, never a call step: `x.f(y)`.
        ir.Select(_) -> #(node, path, acc)
        _ ->
          collect_spine(func, list.append(path, [0]), [
            #(argument, list.append(path, [1])),
            ..acc
          ])
      }
    }
    // The descent meets the outermost Apply's argument - the LAST argument
    // in source order - first, so prepending accumulates source order; no
    // reversal here (the member chain's peel is the one that reverses).
    _ -> #(node, path, acc)
  }
}

fn render_args(
  args: List(#(ir.Node(Nil), List(Int))),
  out: List(Emitted),
  spine_path: List(Int),
) -> Result(List(Emitted), ProjectionError) {
  case args {
    [] -> Ok(out)
    [#(arg, arg_path)] -> render_node(arg, arg_path, out)
    [#(arg, arg_path), ..rest] -> {
      use emitted <- result.try(render_node(arg, arg_path, out))
      // The call's comma is a spine delimiter: the spine root owns it (B1).
      let sep = emit(emitted, ",", shards.Sep, spine_path)
      render_args(rest, trivia(sep, " "), spine_path)
    }
  }
}

// ---------------------------------------------------------------------------
// Strings
// ---------------------------------------------------------------------------

/// Quote a string for the surface: the lexer accepts `\"`, `\\`, `\t`, `\r`,
/// `\n` and passes raw bytes through, so these five escapes are the whole
/// vocabulary the round trip needs.
fn quote(value: String) -> String {
  let escaped =
    value
    |> string.replace("\\", "\\\\")
    |> string.replace("\"", "\\\"")
    |> string.replace("\n", "\\n")
    |> string.replace("\r", "\\r")
    |> string.replace("\t", "\\t")
  "\"" <> escaped <> "\""
}
