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

import eyg/parser.{format_error}
import eyg/parser/cst
import eyg/parser/selection
import gleam/bit_array
import gleam/list
import gleam/option.{None, Some}
import gleam/result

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
