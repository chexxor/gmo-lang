//// Weave M2 (W2.2): the transformation surface over the lossless CST.
////
//// A transformation takes the document text plus a selection (the path the
//// adapters hold from `eyg/selectNode`) and produces NEW text. The CST
//// renders by slicing the original bytes, so a transformation is text
//// surgery driven by spans: the selected node's span is replaced, and (for
//// `abstract`) new text is inserted at the line the node begins on. The
//// bytes outside the surgery are the document's own bytes, untouched.
////
//// The contract every result must pass before it is returned (the M0
//// property applied to each - a test, not an assertion):
////
////   1. the result parses (`cst.parse` is `Ok`);
////   2. the result renders losslessly (`render(parse(result)) == result`);
////   3. the result converts to IR (`cst.to_ir` is `Some`).
////
//// A transformation that would produce anything else is refused with the
//// reason (principle 5: say exactly why). That is the honest degradation at
//// prototype depth: a position where the surgery would not parse - abstract
//// inside a record literal, say - is a refusal, not a guess.
////
//// The vocabulary is the trunk's (`docs/plan/structured-editors/commands.md`):
//// `wrap` (lambda/list/record kinds) and `abstract` (extract let). `split`
//// is a recorded gap in commands.md ("no morph equivalent") and is not
//// served here; an editor that needs it composes extend+delete or morph
//// gains a real implementation.

import eyg/ir/tree as ir
import eyg/parser.{format_error}
import eyg/parser/cst
import eyg/parser/selection
import eyg/parser/token as t
import gleam/bit_array
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string

/// The wrap kinds of commands.md, as grown by the M3 floor (weave W3.3):
/// one request, a kind quick-pick. The label is the lambda parameter or the
/// record field name; the other kinds ignore it.
pub type WrapKind {
  /// `(label) -> { node }`
  WrapLambda
  /// `[node]`
  WrapList
  /// `{label: node}`
  WrapRecord
  /// `let _ = todo` above the node - a hole one statement up (W3.3). The
  /// kind is only valid where the node's line takes a statement; elsewhere
  /// the M0 contract refuses, and says why.
  WrapLet
  /// `node(todo)` - the selection becomes a function, the argument is a
  /// hole.
  WrapApplyFun
  /// `todo(node)` - the selection becomes an argument, the callee is a hole.
  WrapApplyArg
  /// `match node { }` - the selection is the scrutinee, the arms are what
  /// the user adds. A `Case` is a leaf in the IR, so this is an insert-into-
  /// the-selection shape, not a new branch shape.
  WrapMatch
}

/// The wire name of a kind - the `eyg/wrap` kind argument and the quick-pick
/// label. The decode side lives in gleam_cli's lsp.gleam; the two must stay
/// in step.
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

/// Every kind, in picker order: the three shipped kinds first, then the M3
/// floor kinds. The CLI layers the type-shadow ordering on top of this list
/// before presenting it (W3.3).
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

/// Wrap the selected node in a commands.md shape. The node's span is
/// replaced with the wrapped text; the surrounding document bytes are
/// untouched.
pub fn wrap(
  text: String,
  path: selection.Path,
  kind: WrapKind,
  label: String,
) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use span <- result.try(try_node_span(parsed, path))
  use _ <- result.try(try_label(kind, label))
  use node_text <- result.try(slice(text, span))
  let wrapped = wrap_text(kind, label, node_text)
  let replaced = replace_span(text, span, wrapped)
  validate(replaced)
}

/// Extract let (commands.md `abstract`): bind the selected node to `name`
/// and leave `name` in its place. The new `let <name> = <node>` is inserted
/// at the start of the line the node begins on - statement granularity. The
/// surgery is: replace the node's span with the name FIRST (so the insert
/// offset, at or before the span start, is unaffected), then insert.
pub fn abstract(
  text: String,
  path: selection.Path,
  name: String,
) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use span <- result.try(try_node_span(parsed, path))
  use _ <- result.try(try_name(name))
  use node_text <- result.try(slice(text, span))
  let replaced = replace_span(text, span, name)
  let line_start = line_start_of(text, span.0)
  let inserted =
    insert_at(
      replaced,
      line_start,
      "let " <> name <> " = " <> node_text <> "\n",
    )
  validate(inserted)
}

/// Clear (W3.2): replace the selected node with `todo`, the surface form of
/// Vacant. The repair half - the shipped commands are all monotonic.
/// Vacant is a legal expression in any slot, so clear is never refused for
/// shape reasons; the M0 contract still decides every result, and a
/// position that does not take an expression (a binder slot, say) refuses
/// with the reason. The apply rule from the command table is why this
/// replaces the node's OWN span and never descends: clearing an apply to
/// its function would silently drop an argument, change arity, and move the
/// type error somewhere confusing.
pub fn clear(text: String, path: selection.Path) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use span <- result.try(try_node_span(parsed, path))
  validate(replace_span(text, span, "todo"))
}

/// Insert a sibling (W3.4): insert `let _ = todo` as a statement ABOVE the
/// selected node's line. The screen-order rule (the command table's one
/// rule to property-test): a block is nested `let`s, and the editor shows
/// statements top to bottom, so the new statement belongs above the one the
/// user is looking at - not wherever the tree's child order would put it.
/// The insertion point is the byte offset the node's line starts at; the M0
/// contract decides whether the position takes a statement (inside a record
/// literal it does not, and says why).
pub fn insert_sibling(
  text: String,
  path: selection.Path,
) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use span <- result.try(try_node_span(parsed, path))
  let line_start = line_start_of(text, span.0)
  validate(insert_at(text, line_start, "let _ = todo\n"))
}

/// Install a handler (W3.8): wrap the selected node in
/// `handle <Label>(todo, (_) -> { node })` - the install pattern the
/// standard library uses (eyg_packages/aok/source/expect.eyg): the handler
/// slot is a hole the user fills with the real relay, and the continuation
/// takes the lift value and evaluates the selection. `handle` consumes the
/// label: the enclosing function's effect row shrinks by the handled label
/// (the gleam_cli checker assertion proves it).
///
/// One `handle` installs one effect label; handling several effects is N
/// nested wraps, and the nesting order matters when handlers share state -
/// recorded, not hidden (weave.md W3.8).
pub fn install_handler(
  text: String,
  path: selection.Path,
  label: String,
) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use span <- result.try(try_node_span(parsed, path))
  use _ <- result.try(try_effect_label(label))
  use node_text <- result.try(slice(text, span))
  let wrapped = "handle " <> label <> "(todo, (_) -> { " <> node_text <> " })"
  validate(replace_span(text, span, wrapped))
}

/// Wrap in perform (W3.8): wrap the selected node in
/// `perform <Label>(node)` - the perform the effect picker fills. The
/// label is an effect name: the parser requires an `Uppername` after
/// `perform`, so a label that is not one never produces a program.
pub fn perform_call(
  text: String,
  path: selection.Path,
  label: String,
) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use span <- result.try(try_node_span(parsed, path))
  use _ <- result.try(try_effect_label(label))
  use node_text <- result.try(slice(text, span))
  let wrapped = "perform " <> label <> "(" <> node_text <> ")"
  validate(replace_span(text, span, wrapped))
}

/// Add an import (W3.9): insert `let _ = import "<import_path>"` as a
/// statement ABOVE the selected node's line - the same screen-order rule
/// insertSibling follows (a block is nested lets, and the new statement
/// belongs above the one the user is looking at). The import path is the
/// module's location; the M0 contract decides whether the position takes a
/// statement, as it does for every insert.
pub fn add_import(
  text: String,
  path: selection.Path,
  import_path: String,
) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use span <- result.try(try_node_span(parsed, path))
  use _ <- result.try(try_import_path(import_path))
  let line_start = line_start_of(text, span.0)
  let insertion = "let _ = import \"" <> import_path <> "\"\n"
  validate(insert_at(text, line_start, insertion))
}

/// The import-path rule, said here so the refusal costs a sentence and not
/// a parse error: non-empty, and free of the quote character - the string
/// literal the path lands in ends at the first `"`, so a path carrying one
/// never produces the module the user named.
fn try_import_path(import_path: String) -> Result(Nil, String) {
  case import_path {
    "" -> Error("the import needs a path: the module's location")
    _ ->
      case string.contains(import_path, "\"") {
        True ->
          Error("the import path carries a quote: <" <> import_path <> ">")
        False -> Ok(Nil)
      }
  }
}

/// The effect-label rule, said here so the refusal costs a sentence and not
/// a parse error: non-empty, and starting with an uppercase ASCII letter -
/// the parser's `Uppername` after `perform`/`handle` is the authority, this
/// is the same rule in the command's own words.
fn try_effect_label(label: String) -> Result(Nil, String) {
  let bits = bit_array.from_string(label)
  case bit_array.byte_size(bits) {
    0 -> Error("the effect command needs a label: the effect name")
    _ ->
      case byte_at(bits, 0) {
        Ok(first) ->
          case string.compare(first, "A") {
            order.Eq | order.Gt ->
              case string.compare(first, "Z") {
                order.Lt | order.Eq -> Ok(Nil)
                order.Gt -> uppercase_refusal(label)
              }
            order.Lt -> uppercase_refusal(label)
          }
        Error(Nil) ->
          Error(
            "the effect label starts with a byte that is not a character: <"
            <> label
            <> ">",
          )
      }
  }
}

fn uppercase_refusal(label: String) -> Result(Nil, String) {
  Error("effect labels start with an uppercase letter: <" <> label <> ">")
}

fn wrap_text(kind: WrapKind, label: String, node: String) -> String {
  case kind {
    WrapLambda -> "(" <> label <> ") -> { " <> node <> " }"
    WrapList -> "[" <> node <> "]"
    WrapRecord -> "{" <> label <> ": " <> node <> "}"
    WrapLet -> "let _ = todo\n" <> node
    WrapApplyFun -> node <> "(todo)"
    WrapApplyArg -> "todo(" <> node <> ")"
    WrapMatch -> "match " <> node <> " { }"
  }
}

fn try_parse(text: String) -> Result(cst.Cst, String) {
  case cst.parse(text) {
    Ok(parsed) -> Ok(parsed)
    Error(reason) ->
      Error("the document does not parse: " <> format_error(reason, text))
  }
}

fn try_node_span(
  parsed: cst.Cst,
  path: selection.Path,
) -> Result(#(Int, Int), String) {
  case selection.span_at(parsed, path) {
    None -> Error("the path does not exist in the document")
    Some(span) ->
      case span.0 < span.1 {
        True -> Ok(span)
        False -> Error("the selected node holds no bytes")
      }
  }
}

fn try_label(kind: WrapKind, label: String) -> Result(Nil, String) {
  case kind {
    // Only the lambda parameter and the record field name need a label;
    // the M3 kinds carry no user vocabulary of their own.
    WrapLambda | WrapRecord ->
      case label {
        "" -> Error("wrap needs a label (the parameter or field name)")
        _ ->
          case reserved(label) {
            True -> Error(reserved_word_message(label))
            False -> Ok(Nil)
          }
      }
    WrapList | WrapLet | WrapApplyFun | WrapApplyArg | WrapMatch -> Ok(Nil)
  }
}

/// What each wrap kind would do at a position - the input to the W3.3 kind
/// picker. The structural question only: whether the surgery parses here and
/// survives the M0 contract. Label validity (lambda/record) is checked at
/// execution - the picker evaluates the shapes with a placeholder label -
/// and the CLI layers the type shadow on top of this list for the prefill
/// ordering (W3.3).
pub type WrapApplicability {
  WrapApplicability(name: String, applicable: Bool, reason: String)
}

pub fn wrap_applicability(
  text: String,
  path: selection.Path,
) -> Result(List(WrapApplicability), String) {
  use parsed <- result.try(try_parse(text))
  use span <- result.try(try_node_span(parsed, path))
  use node_text <- result.try(slice(text, span))
  Ok(
    list.map(all_wrap_kinds(), fn(kind) {
      let replaced = replace_span(text, span, wrap_text(kind, "p", node_text))
      case validate(replaced) {
        Ok(_) ->
          WrapApplicability(
            name: wrap_kind_name(kind),
            applicable: True,
            reason: "",
          )
        Error(reason) ->
          WrapApplicability(
            name: wrap_kind_name(kind),
            applicable: False,
            reason: reason,
          )
      }
    }),
  )
}

fn try_name(name: String) -> Result(Nil, String) {
  case name {
    "" -> Error("abstract needs a name")
    _ ->
      case reserved(name) {
        True -> Error(reserved_word_message(name))
        False -> Ok(Nil)
      }
  }
}

/// The reserved-word trap (navigation-spec.md finding F4): effect-handler
/// vocabulary cannot be binding names. The parser is the authority - anything
/// else it rejects, validation rejects - but the documented trap gets an
/// explicit message.
fn reserved(label: String) -> Bool {
  label == "handle" || label == "perform" || label == "extern"
}

fn reserved_word_message(label: String) -> String {
  "<"
  <> label
  <> "> is reserved: effect-handler vocabulary cannot be a binding name"
}

/// The contract every result passes: parse, render losslessly, convert to
/// IR. Anything less is refused with the reason.
fn validate(result: String) -> Result(String, String) {
  case cst.parse(result) {
    Error(reason) ->
      Error(
        "the transformed text does not parse: " <> format_error(reason, result),
      )
    Ok(reparsed) ->
      case cst.render(reparsed) == result {
        False -> Error("the transformed text does not render losslessly")
        True ->
          case cst.to_ir(reparsed) {
            None -> Error("the transformed text does not convert to IR")
            Some(_) -> Ok(result)
          }
      }
  }
}

fn slice(text: String, span: #(Int, Int)) -> Result(String, String) {
  let #(start, end) = span
  let bits = bit_array.from_string(text)
  case bit_array.slice(bits, start, end - start) {
    Ok(piece) ->
      case bit_array.to_string(piece) {
        Ok(text) -> Ok(text)
        Error(Nil) -> Error("the selected span cuts a utf8 grapheme")
      }
    Error(Nil) -> Error("the selected span is outside the document")
  }
}

fn replace_span(
  text: String,
  span: #(Int, Int),
  replacement: String,
) -> String {
  let #(start, end) = span
  let size = bit_array.byte_size(bit_array.from_string(text))
  let before = slice_or_empty(text, 0, start)
  let after = slice_or_empty(text, end, size)
  before <> replacement <> after
}

fn insert_at(text: String, offset: Int, insertion: String) -> String {
  let size = bit_array.byte_size(bit_array.from_string(text))
  slice_or_empty(text, 0, offset)
  <> insertion
  <> slice_or_empty(text, offset, size)
}

/// A slice that cannot fail at the call sites above (the spans are checked
/// against the document first); the fallback keeps the total functions
/// total.
fn slice_or_empty(text: String, start: Int, end: Int) -> String {
  case slice(text, #(start, end)) {
    Ok(text) -> text
    Error(_) -> ""
  }
}

/// The byte offset of the line the given offset begins on: scan back over
/// bytes (not characters, so the offset stays a byte offset) to a newline.
fn line_start_of(text: String, offset: Int) -> Int {
  let bits = bit_array.from_string(text)
  line_start_walk(bits, offset)
}

fn line_start_walk(bits: BitArray, pos: Int) -> Int {
  case pos {
    0 -> 0
    _ ->
      // A one-byte slice decodes only for ASCII; a multi-byte lead byte
      // fails to decode alone and the scan continues past it.
      case bit_array.slice(bits, pos - 1, 1) {
        Ok(one) ->
          case bit_array.to_string(one) {
            Ok("\n") -> pos
            _ -> line_start_walk(bits, pos - 1)
          }
        Error(Nil) -> line_start_walk(bits, pos - 1)
      }
  }
}

// ---------------------------------------------------------------------------
// Weave M3 chain tier (W3.5 + W3.6): insertMember / removeMember dispatching
// on the innermost chain around the selection, and the dependency-aware
// binding move. The command table's rule: a sequence is a chain of members,
// and "add a field / element / arm / argument" is one command pair dispatching
// on the chain kind - cons (list), extend (record), case (match arm), apply
// (call argument) - plus the empty match, whose first arm is the insert.
//
// The CST shapes the dispatch reads (probed against the corpus, 2026-12-16):
// a cons/extend member is an `Apply` whose first expression child is the
// `Cons`/`Extend` branch and whose second is the member's value; a match arm
// is an `Apply` whose first expression child is a `Case` branch. Spans
// degrade where the IR nest does (the M0 finding): an arm whose rest is a
// sibling carries only its own bytes, and the surgery reads the CST shape,
// never the IR nest. Every result passes the same M0 contract as the W2.2
// pair: refuse rather than guess.
// ---------------------------------------------------------------------------

/// The chain kinds insertMember/removeMember dispatch on. `ChainNoCases` is
/// the empty match: it has no members, and the insert adds its first arm.
pub type ChainKind {
  ChainCons
  ChainExtend
  ChainCase
  ChainApply
  ChainNoCases
}

/// The wire name of a kind - recorded for the coverage measurement and any
/// future picker; the dispatch itself never presents a name to the user.
pub fn chain_kind_name(kind: ChainKind) -> String {
  case kind {
    ChainCons -> "cons"
    ChainExtend -> "extend"
    ChainCase -> "case"
    ChainApply -> "apply"
    ChainNoCases -> "no_cases"
  }
}

/// The surgery target the dispatch found: the kind, the byte span the
/// surgery acts on (the member's value, the arm, or the empty match's `}`),
/// and - for extend only - where the member's text starts (the label leaf,
/// not the value: removing a record member takes the label with it).
type ChainTarget {
  ChainTarget(
    kind: ChainKind,
    target_span: #(Int, Int),
    label_start: Option(Int),
  )
}

/// The innermost chain around the selected node - the dispatch alone, for
/// the W3.5 coverage measurement and any host that wants to show the kind
/// before committing. Refuses when no chain encloses the selection.
pub fn chain_at(
  text: String,
  path: selection.Path,
) -> Result(ChainKind, String) {
  use parsed <- result.try(try_parse(text))
  use _ <- result.try(try_node_span(parsed, path))
  use target <- result.try(find_chain(parsed, path))
  Ok(target.kind)
}

/// Insert a chain member after the selected one (W3.5). The label is the
/// record field name (extend) or the tag name (case); cons and apply insert
/// a bare `todo` and ignore it. The new member is a hole - the floor's
/// pattern (insertSibling's `let _ = todo`) - and the M0 contract decides
/// every result: an arm whose tag arity does not match refuses with the
/// parser's reason rather than guessing.
pub fn insert_member(
  text: String,
  path: selection.Path,
  label: String,
) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use _ <- result.try(try_node_span(parsed, path))
  use target <- result.try(find_chain(parsed, path))
  use insertion <- result.try(member_insertion(target.kind, label))
  let offset = case target.kind {
    // The empty match's first arm goes before the `}`; every other kind
    // goes after the selected member's value (the arm, for case).
    ChainNoCases -> target.target_span.0
    _ -> target.target_span.1
  }
  validate(insert_at(text, offset, insertion))
}

/// Remove the selected chain member (W3.5, the repair half). The member's
/// text goes with exactly one separator comma: the one after it when there
/// is one - the comma before it then stays as the separator of the members
/// that remain - and the one before it when there is not (a last or single
/// member). An arm has no comma - whitespace separates arms - and the scan
/// simply finds none. The empty match refuses: there is no member to remove.
pub fn remove_member(
  text: String,
  path: selection.Path,
) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use _ <- result.try(try_node_span(parsed, path))
  use target <- result.try(find_chain(parsed, path))
  case target.kind {
    ChainNoCases -> Error("the match has no arms to remove")
    _ -> {
      let member_start = case target.label_start {
        Some(start) -> start
        None -> target.target_span.0
      }
      let member_end = target.target_span.1
      let after = comma_after(text, member_end)
      let deletion = case after > member_end {
        True -> replace_span(text, #(member_start, after), "")
        False ->
          replace_span(
            text,
            #(comma_before(text, member_start), member_end),
            "",
          )
      }
      validate(deletion)
    }
  }
}

/// Move the selected binding above the previous one (W3.6): the statement
/// swap is allowed only when the moved binding does not reference the one it
/// jumps over - after the swap the mover sits above the jumped binding, so
/// a reference would dangle. The dependency test is the IR's own free
/// variables over the mover's value; a name the mover's subtree binds
/// itself is not a reference, and a name bound above both is irrelevant.
pub fn move_up(text: String, path: selection.Path) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use selection_span <- result.try(try_node_span(parsed, path))
  use #(let_node, let_path) <- result.try(find_let(parsed, path))
  use _value <- result.try(let_value(let_node, selection_span))
  use above <- result.try(case span_of(let_node) {
    Some(let_span) -> let_above(parsed, let_path, let_span)
    None -> Error("the binding has no span")
  })
  let label = let_label(above)
  use _ <- result.try(independent(let_node, label, "the binding"))
  case swap_statements(text, above, let_node) {
    Ok(swapped) -> validate(swapped)
    Error(reason) -> Error(reason)
  }
}

/// Move the selected binding below the next one (W3.6): the mirror of
/// move_up - the next binding now sits above the mover, so the check is
/// that the NEXT binding does not reference the mover.
pub fn move_down(text: String, path: selection.Path) -> Result(String, String) {
  use parsed <- result.try(try_parse(text))
  use selection_span <- result.try(try_node_span(parsed, path))
  use #(let_node, _let_path) <- result.try(find_let(parsed, path))
  use _value <- result.try(let_value(let_node, selection_span))
  use below <- result.try(let_below(let_node))
  let label = let_label(let_node)
  use _ <- result.try(independent(below, label, "the next binding"))
  case swap_statements(text, let_node, below) {
    Ok(swapped) -> validate(swapped)
    Error(reason) -> Error(reason)
  }
}

/// The insertion text per kind: cons and apply insert a bare hole; extend
/// and case take the label (field name / tag name); the empty match inserts
/// its first arm.
fn member_insertion(kind: ChainKind, label: String) -> Result(String, String) {
  case kind {
    ChainCons | ChainApply -> Ok(", todo")
    ChainExtend ->
      case try_member_label("field", label) {
        Ok(name) -> Ok(", " <> name <> ": todo")
        Error(reason) -> Error(reason)
      }
    ChainCase ->
      case try_member_label("tag", label) {
        Ok(name) -> Ok(" " <> name <> "(_) -> { todo }")
        Error(reason) -> Error(reason)
      }
    ChainNoCases ->
      case try_member_label("tag", label) {
        Ok(name) -> Ok(name <> "(_) -> { todo } ")
        Error(reason) -> Error(reason)
      }
  }
}

/// The label check insertMember shares with wrap's: non-empty, not
/// reserved. The kind names the slot in the refusal (field vs tag).
fn try_member_label(slot: String, label: String) -> Result(String, String) {
  case label {
    "" -> Error("insertMember needs a label (the " <> slot <> " name)")
    _ ->
      case reserved(label) {
        True -> Error(reserved_word_message(label))
        False -> Ok(label)
      }
  }
}

/// The dispatch: walk up from the selected node; the innermost chain wins.
/// The walk is bounded - a chain walk that does not converge is a refusal,
/// not a hang (the W1.4 chain_cap precedent).
fn find_chain(
  parsed: cst.Cst,
  path: selection.Path,
) -> Result(ChainTarget, String) {
  find_chain_walk(parsed, path, 0)
}

fn find_chain_walk(
  parsed: cst.Cst,
  path: selection.Path,
  depth: Int,
) -> Result(ChainTarget, String) {
  case depth > 256 {
    True -> Error("no chain around the selection")
    False ->
      case selection.node_at(parsed, path) {
        Some(cst.Branch(node: #(expression, span), children:)) ->
          case classify_chain(expression, span, children) {
            Some(target) -> Ok(target)
            None -> next_chain_step(parsed, path, depth)
          }
        Some(cst.Leaf(span: _, token: _)) ->
          next_chain_step(parsed, path, depth)
        None -> Error("the path does not exist in the document")
      }
  }
}

fn next_chain_step(
  parsed: cst.Cst,
  path: selection.Path,
  depth: Int,
) -> Result(ChainTarget, String) {
  case path {
    // The selection sits at the root: nothing is above it. A root-level
    // node's parent IS the empty path - the root - so `expand` returning
    // [] one step up means "continue at the root", not "exhausted".
    [] -> Error("no chain around the selection")
    _ ->
      case selection.expand(path) {
        parent -> find_chain_walk(parsed, parent, depth + 1)
      }
  }
}

/// Classify one branch: the chain kinds, in the order the dispatch reads
/// them. `None` means "not a chain node here" - the walk continues up, and
/// a match with arms that the selection is not inside simply is not the
/// innermost chain.
fn classify_chain(
  expression: ir.Expression(#(Int, Int)),
  span: #(Int, Int),
  children: List(cst.Node),
) -> Option(ChainTarget) {
  case expression {
    ir.Apply(func: _, argument: _) -> classify_apply(span, children)
    _ -> None
  }
}

fn classify_apply(
  span: #(Int, Int),
  children: List(cst.Node),
) -> Option(ChainTarget) {
  let exprs = expression_children(children)
  case exprs {
    // A cons member: Apply(Cons, value).
    [cst.Branch(node: #(ir.Cons, _), children: _), ..] ->
      member_target(ChainCons, exprs)
    // An extend member: Apply(Extend(label), value). The member's text
    // starts at the label leaf, not at the value: removing a record member
    // takes its label with it.
    [cst.Branch(node: #(ir.Extend(label: _), _), children: extend_children), ..] ->
      case member_target(ChainExtend, exprs) {
        Some(target) ->
          case label_leaf_start(extend_children) {
            Some(start) ->
              Some(ChainTarget(
                kind: ChainExtend,
                target_span: target.target_span,
                label_start: Some(start),
              ))
            None -> None
          }
        None -> None
      }
    // A match arm: Apply(Case(label), branch). The surgery acts on the arm
    // - this Apply branch - so the target span is the branch's own.
    [cst.Branch(node: #(ir.Case(label: _), _), children: _), ..] ->
      Some(ChainTarget(kind: ChainCase, target_span: span, label_start: None))
    // Not a member head. The match itself carries the `match` keyword: an
    // empty match is the no_cases chain (its first arm is the insert); a
    // match with arms is not a chain node here - the selection is either
    // inside an arm (classified before this) or outside any chain, and the
    // walk keeps going up.
    _ ->
      case has_match_keyword(children) {
        True -> empty_match_target(children)
        False ->
          case has_paren_leaf(children) {
            // A call spine carries `(` on its innermost apply and `)` on
            // the outer ones. An Apply without either is not a call: field
            // access `x.y` parses as Apply(x, select(y)), and the list and
            // record grouping wrappers carry their brackets inside the
            // member and tail nodes. Neither is an argument to insert into
            // - the walk keeps going up to the member that encloses it.
            True -> apply_argument_target(exprs)
            False -> None
          }
      }
  }
}

/// The member target for cons/extend: the second expression child is the
/// member's value.
fn member_target(
  kind: ChainKind,
  exprs: List(cst.Node),
) -> Option(ChainTarget) {
  case exprs {
    [_, value, ..] ->
      case span_of(value) {
        Some(span) ->
          Some(ChainTarget(kind: kind, target_span: span, label_start: None))
        None -> None
      }
    _ -> None
  }
}

/// The apply-spine target: the last expression child is the argument the
/// surgery acts on. `f(3, 4)`'s outer Apply argues 4; its inner Apply
/// argues 3 - both are members of the same spine.
fn apply_argument_target(exprs: List(cst.Node)) -> Option(ChainTarget) {
  case list.reverse(exprs) {
    [value, ..] ->
      case span_of(value) {
        Some(span) ->
          Some(ChainTarget(
            kind: ChainApply,
            target_span: span,
            label_start: None,
          ))
        None -> None
      }
    [] -> None
  }
}

/// The empty match: the `}` leaf inside the NoCases branch is the insert
/// point - the first arm goes before it. The NoCases branch spans the whole
/// `{}`, so its own start is the `{`, not the `}`.
fn empty_match_target(children: List(cst.Node)) -> Option(ChainTarget) {
  case find_no_cases_span(children) {
    Some(span) ->
      Some(ChainTarget(kind: ChainNoCases, target_span: span, label_start: None))
    None -> None
  }
}

fn find_no_cases_span(children: List(cst.Node)) -> Option(#(Int, Int)) {
  case children {
    [cst.Branch(node: #(ir.NoCases, _), children: no_cases_children), ..] ->
      case list.reverse(no_cases_children) {
        [last, ..] -> span_of(last)
        [] -> None
      }
    [_, ..rest] -> find_no_cases_span(rest)
    [] -> None
  }
}

fn has_match_keyword(children: List(cst.Node)) -> Bool {
  list.any(children, fn(child) {
    case child {
      cst.Leaf(span: _, token: t.Match) -> True
      _ -> False
    }
  })
}

/// A call's spines carry `(` on the innermost apply and `)` on the outer
/// ones, both as direct children; field access and the grouping wrappers
/// carry neither.
fn has_paren_leaf(children: List(cst.Node)) -> Bool {
  list.any(children, fn(child) {
    case child {
      cst.Leaf(span: _, token: t.LeftParen) -> True
      cst.Leaf(span: _, token: t.RightParen) -> True
      _ -> False
    }
  })
}

/// The start of the member's label leaf: the first `Name` token inside the
/// Extend branch (which carries `{`, the label and the `:`).
fn label_leaf_start(children: List(cst.Node)) -> Option(Int) {
  case find_name_start(children) {
    Some(start) -> Some(start)
    None -> None
  }
}

fn find_name_start(children: List(cst.Node)) -> Option(Int) {
  case children {
    [cst.Leaf(span: span, token: t.Name(_)), ..] -> Some(span.0)
    [_, ..rest] -> find_name_start(rest)
    [] -> None
  }
}

fn expression_children(children: List(cst.Node)) -> List(cst.Node) {
  list.filter(children, fn(child) {
    case child {
      cst.Leaf(span: _, token: _) -> False
      cst.Branch(node: _, children: _) -> True
    }
  })
}

fn span_of(node: cst.Node) -> Option(#(Int, Int)) {
  case node {
    cst.Leaf(span:, token: _) -> Some(span)
    cst.Branch(node: #(_expr, span), children: _) -> Some(span)
  }
}

/// Scan back from `pos - 1` over whitespace: the position of the comma that
/// separates this member from the one before, or `pos` itself when there is
/// none (a head member).
fn comma_before(text: String, pos: Int) -> Int {
  comma_before_walk(bit_array.from_string(text), pos)
}

fn comma_before_walk(bits: BitArray, pos: Int) -> Int {
  case pos {
    0 -> 0
    _ ->
      case byte_at(bits, pos - 1) {
        Ok(",") -> pos - 1
        Ok(" ") | Ok("\t") | Ok("\n") -> comma_before_walk(bits, pos - 1)
        _ -> pos
      }
  }
}

/// Scan forward from `pos` over whitespace: the byte just past the comma
/// that separates this member from the one after, or `pos` itself when
/// there is none - the scan stopping point is not a result, so whitespace
/// without a comma reads as "no comma" (a head or single member's removal
/// takes the value AND its comma, a last member's takes the comma before).
fn comma_after(text: String, pos: Int) -> Int {
  let bits = bit_array.from_string(text)
  let size = bit_array.byte_size(bits)
  comma_after_walk(bits, pos, pos, size)
}

fn comma_after_walk(bits: BitArray, start: Int, pos: Int, size: Int) -> Int {
  case pos >= size {
    True -> start
    False ->
      case byte_at(bits, pos) {
        Ok(",") -> pos + 1
        Ok(" ") | Ok("\t") | Ok("\n") ->
          comma_after_walk(bits, start, pos + 1, size)
        _ -> start
      }
  }
}

fn byte_at(bits: BitArray, pos: Int) -> Result(String, Nil) {
  case bit_array.slice(bits, pos, 1) {
    Ok(one) -> bit_array.to_string(one)
    Error(Nil) -> Error(Nil)
  }
}

// --- the binding move (W3.6) -----------------------------------------------

/// The first `Let` branch at or above the selected node, with the path it
/// was found at: the binding whose value the selection sits in, and the
/// path the walk up continues from.
fn find_let(
  parsed: cst.Cst,
  path: selection.Path,
) -> Result(#(cst.Node, selection.Path), String) {
  find_let_walk(parsed, path, 0)
}

fn find_let_walk(
  parsed: cst.Cst,
  path: selection.Path,
  depth: Int,
) -> Result(#(cst.Node, selection.Path), String) {
  case depth > 256 {
    True -> Error("no binding around the selection")
    False ->
      case selection.node_at(parsed, path) {
        Some(node) ->
          case node {
            cst.Branch(
              node: #(ir.Let(label: _, definition: _, body: _), _),
              children: _,
            ) -> Ok(#(node, path))
            _ ->
              case path {
                [] -> Error("no binding around the selection")
                _ ->
                  case selection.expand(path) {
                    parent -> find_let_walk(parsed, parent, depth + 1)
                  }
              }
          }
        None -> Error("the path does not exist in the document")
      }
  }
}

/// The binding's value: its first expression child, and the selection must
/// sit inside it - the tail of a block is not a binding's value, and moving
/// "the last statement" is not a move this command offers.
fn let_value(
  let_node: cst.Node,
  selection_span: #(Int, Int),
) -> Result(cst.Node, String) {
  case let_node {
    cst.Branch(node: #(_expr, _span), children:) ->
      case expression_children(children) {
        [value, ..] ->
          case span_of(value) {
            Some(value_span) ->
              case
                selection_span.0 >= value_span.0
                && selection_span.1 <= value_span.1
              {
                True -> Ok(value)
                False ->
                  Error("the selection is not inside the binding's value")
              }
            None -> Error("the binding's value has no span")
          }
        [] -> Error("the binding has no value")
      }
    _ -> Error("the selection is not inside a binding")
  }
}

/// The binding above: the nearest `Let` ancestor whose body IS the given
/// binding - the adjacency the swap needs. Without one there is nothing to
/// move past.
fn let_above(
  parsed: cst.Cst,
  path: selection.Path,
  let_span: #(Int, Int),
) -> Result(cst.Node, String) {
  let_above_walk(parsed, path, let_span, 0)
}

fn let_above_walk(
  parsed: cst.Cst,
  path: selection.Path,
  let_span: #(Int, Int),
  depth: Int,
) -> Result(cst.Node, String) {
  case depth > 256 {
    True -> Error("no binding above to move past")
    False ->
      case path {
        // The mover sits at the root: nothing is above it. A root-level
        // node's parent IS the empty path - the root - so `expand`
        // returning [] one step up means "continue at the root".
        [] -> Error("no binding above to move past")
        _ ->
          case selection.expand(path) {
            parent ->
              case selection.node_at(parsed, parent) {
                Some(parent_node) ->
                  case is_adjacent_let(parent_node, let_span) {
                    True -> Ok(parent_node)
                    False -> let_above_walk(parsed, parent, let_span, depth + 1)
                  }
                None -> let_above_walk(parsed, parent, let_span, depth + 1)
              }
          }
      }
  }
}

/// The adjacency test: the binding above IS a `let` whose body is the mover
/// - the mover is the parent's last child, so the two bindings are adjacent
/// statements and the swap is well-defined.
fn is_adjacent_let(node: cst.Node, mover_span: #(Int, Int)) -> Bool {
  case node {
    cst.Branch(
      node: #(ir.Let(label: _, definition: _, body: _), _),
      children: children,
    ) ->
      case list.reverse(children) {
        [last, ..] ->
          case span_of(last) {
            Some(last_span) -> last_span == mover_span
            None -> False
          }
        [] -> False
      }
    _ -> False
  }
}

/// The binding below: the body of the given binding, when the body is
/// itself a binding - the next statement of the block.
fn let_below(let_node: cst.Node) -> Result(cst.Node, String) {
  case let_node {
    cst.Branch(node: #(_expr, _span), children:) ->
      case list.reverse(children) {
        [last, ..] ->
          case last {
            cst.Branch(
              node: #(ir.Let(label: _, definition: _, body: _), _),
              children: _,
            ) -> Ok(last)
            _ -> Error("no binding below to move past")
          }
        [] -> Error("no binding below to move past")
      }
    _ -> Error("the binding has no children")
  }
}

fn let_label(node: cst.Node) -> String {
  case node {
    cst.Branch(node: #(ir.Let(label:, definition: _, body: _), _), children: _) ->
      label
    _ -> ""
  }
}

/// The dependency test: the mover's value must not reference the binding it
/// jumps over - after the swap, that binding sits below the mover, and the
/// reference would dangle. The IR's own free variables answer it: a name the
/// mover's subtree binds itself is not a reference. The subject names which
/// binding references what, for the refusal.
fn independent(
  mover: cst.Node,
  other_label: String,
  subject: String,
) -> Result(Nil, String) {
  case mover {
    cst.Branch(
      node: #(ir.Let(label: _, definition: value, body: _), _),
      children: _,
    ) ->
      case value {
        #(definition_expr, definition_span) ->
          case
            list.contains(
              ir.free_variables(#(definition_expr, definition_span), []),
              other_label,
            )
          {
            True ->
              Error(
                "cannot move: "
                <> subject
                <> " references <"
                <> other_label
                <> ">, which the move would place below it",
              )
            False -> Ok(Nil)
          }
      }
    _ -> Ok(Nil)
  }
}

/// Swap the two bindings' statements: the bytes of each `let name = value`
/// exchange places; every other byte - the trivia between and around them -
/// stays where it is. The first node must be the one above: the ranges do
/// not overlap (the lower binding starts after the upper one's value ends).
fn swap_statements(
  text: String,
  above: cst.Node,
  below: cst.Node,
) -> Result(String, String) {
  case span_of(above), span_of(below), value_end(above), value_end(below) {
    Some(#(above_start, _)),
      Some(#(below_start, _)),
      Some(above_end),
      Some(below_end)
    ->
      case above_start < below_start {
        True -> {
          let size = bit_array.byte_size(bit_array.from_string(text))
          Ok(
            slice_or_empty(text, 0, above_start)
            <> slice_or_empty(text, below_start, below_end)
            <> slice_or_empty(text, above_end, below_start)
            <> slice_or_empty(text, above_start, above_end)
            <> slice_or_empty(text, below_end, size),
          )
        }
        False -> Error("the two bindings are not in source order")
      }
    _, _, _, _ -> Error("a binding's value has no span")
  }
}

/// The end of a binding's value: the value child's span end.
fn value_end(node: cst.Node) -> Option(Int) {
  case node {
    cst.Branch(node: #(_expr, _span), children:) ->
      case expression_children(children) {
        [value, ..] ->
          case span_of(value) {
            Some(#(_start, end)) -> Some(end)
            None -> None
          }
        [] -> None
      }
    _ -> None
  }
}

// ---------------------------------------------------------------------------
// Weave M3 (W3.7): the transform table - one answer to "what can I do here"
// ---------------------------------------------------------------------------

/// One row of the table: the command id (the shared vocabulary the host
/// renders - code actions, keybindings, the inlay affordance strip), whether
/// the command is enabled at the selection, and the reason when it is not.
/// Titles and keybindings are presentation and live in the host layer; the
/// ids and the enabled/reason answers are the table's own.
pub type Applicable {
  Applicable(id: String, enabled: Bool, reason: String)
}

/// The table, in command order: the selection commands (always enabled - the
/// baseline the lightbulb never disappears without), then the transformation
/// family. `enabled` comes from a dry run of the command's OWN function, so
/// the table cannot drift from what the commands do, and a refusal's reason
/// is the surgery's own reason. The dry run has no side effect - the
/// document is not changed - and the real command runs the same function for
/// real. The placeholder label "p" stands in for the label the host asks for
/// at run time (non-empty and unreserved, so label validity is what the dry
/// run measures; a reserved name typed later is the command's own refusal
/// then).
pub fn applicable(text: String, path: selection.Path) -> List(Applicable) {
  [
    Applicable(id: "selectNode", enabled: True, reason: ""),
    Applicable(id: "selectParent", enabled: True, reason: ""),
    Applicable(id: "selectChild", enabled: True, reason: ""),
    // Wrap is one command with the kind picker; enabled when any kind
    // applies at the selection.
    case wrap_applicability(text, path) {
      Error(reason) -> Applicable(id: "wrap", enabled: False, reason: reason)
      Ok(entries) ->
        case list.filter(entries, fn(entry) { entry.applicable }) {
          [] ->
            Applicable(
              id: "wrap",
              enabled: False,
              reason: "no kind applies here",
            )
          _ -> Applicable(id: "wrap", enabled: True, reason: "")
        }
    },
    applicable_dry(text, path, abstract_probe, "abstract"),
    applicable_dry(text, path, clear, "clear"),
    applicable_dry(text, path, insert_sibling, "insertSibling"),
    // The file tier's authoring command (W3.9). The placeholder stands in
    // for the import path the host prompts for: any path the M0 contract
    // accepts measures the surgery, not the path.
    applicable_dry(
      text,
      path,
      fn(text, path) { add_import(text, path, "util.eyg") },
      "addImport",
    ),
    applicable_dry(text, path, insert_member_probe, "insertMember"),
    applicable_dry(text, path, remove_member, "removeMember"),
    applicable_dry(text, path, move_up, "moveUp"),
    applicable_dry(text, path, move_down, "moveDown"),
    // The W3.8 effect pair. The placeholder stands in for the effect label
    // the host picks: uppercase, like every effect name the parser accepts
    // (`Uppername`), so the dry run measures the surgery and not the
    // label's case.
    applicable_dry(
      text,
      path,
      fn(text, path) { install_handler(text, path, "P") },
      "installHandler",
    ),
    applicable_dry(
      text,
      path,
      fn(text, path) { perform_call(text, path, "P") },
      "performCall",
    ),
  ]
}

fn applicable_dry(
  text: String,
  path: selection.Path,
  command: fn(String, selection.Path) -> Result(String, String),
  id: String,
) -> Applicable {
  case command(text, path) {
    Ok(_) -> Applicable(id: id, enabled: True, reason: "")
    Error(reason) -> Applicable(id: id, enabled: False, reason: reason)
  }
}

/// The two commands whose wire shape carries an extra argument stand in
/// with the placeholder label the host would ask for.
fn abstract_probe(
  text: String,
  path: selection.Path,
) -> Result(String, String) {
  abstract(text, path, "p")
}

fn insert_member_probe(
  text: String,
  path: selection.Path,
) -> Result(String, String) {
  insert_member(text, path, "p")
}
