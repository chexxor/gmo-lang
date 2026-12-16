//// The weave M1 LSP server's pure protocol core (docs/plan/structured-
//// editors/weave.md W1.1).
////
//// Everything here is a pure function: message framing, JSON-RPC decoding,
//// dispatch, diagnostics conversion, response encoding. The stdio shell
//// (`lsp_stdio.gleam`) owns the event loop and the byte writes; nothing in
//// this module touches a stream. That split is what makes the protocol
//// testable without a host (test/eyg/cli/lsp_test.gleam) and keeps the
//// server's logic host-agnostic - the same core can serve any transport.
////
//// Diagnostics: parse failures, plus - when the program parses - type
//// failures from the same checker the `eyg check` command runs
//// (`diagnostics.from_analysis` over `infer.check`'s reports), so an LSP
//// editor sees what the CLI would say, positioned by the byte spans the
//// parser and the checker blame. W1.2 depth: the checker here is the pure
//// state machine - a document whose imports the pure context cannot resolve
//// stops at `Lookup` and keeps parse diagnostics only (the boundary is
//// recorded in weave.md). Inlay hints (W1.3) land on top of this core.
////
//// Known boundary, recorded: LSP positions are declared utf-16, but columns
//// are computed with `location.position_at`, which counts graphemes. For the
//// ASCII corpus the two agree exactly; an emoji-heavy source can shift a
//// column by the surrogate width. The fix is a utf16-code-unit walk; it is
//// not needed at prototype depth.

import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/type_/binding.{type Mono}
import eyg/analysis/type_/binding/debug as type_debug
import eyg/analysis/type_/binding/error
import eyg/analysis/type_/isomorphic as t
import eyg/cli/check
import eyg/cli/diagnostics
import eyg/cli/effect_diagnostics
import eyg/cli/lsp_files
import eyg/ir/tree as ir
import eyg/parser/cst.{type Cst}
import eyg/parser/diagnostic as eyg_diagnostic
import eyg/parser/location
import eyg/parser/selection
import eyg/parser/transform
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import loam/platform/computer
import touch_grass/interface
import touch_grass/source

pub type State {
  /// Every open document, by uri.
  State(documents: Dict(String, String))
}

pub fn initial() -> State {
  State(documents: dict.new())
}

pub type Message {
  Message(method: String, id: Option(Dynamic), params: Option(Dynamic))
}

/// Pull every complete Content-Length framed message out of the buffer.
/// Returns the message bodies (raw JSON text, earliest first) plus whatever
/// remains for the next chunk.
///
/// Two recorded choices. Headers are ASCII by the LSP spec, so `split_once`
/// on the separator cuts headers from body safely and the header text can be
/// parsed as text; the body is then sliced by bytes, because Content-Length
/// counts bytes and the body may be any UTF-8. A buffer that cannot hold a
/// complete message returns what it has and keeps the rest - the shell feeds
/// it the next chunk. A header that claims no Content-Length is a broken
/// client: `Error`.
pub fn frame_all(buffer: String) -> Result(#(List(String), String), String) {
  frame_loop(buffer, [])
}

fn frame_loop(
  buffer: String,
  messages: List(String),
) -> Result(#(List(String), String), String) {
  case string.split_once(buffer, "\r\n\r\n") {
    Error(Nil) -> Ok(#(list.reverse(messages), buffer))
    Ok(#(headers, _after)) ->
      case content_length(headers) {
        Error(reason) -> Error(reason)
        Ok(length) -> {
          let bits = bit_array.from_string(buffer)
          let body_start = string.byte_size(headers) + 4
          case string.byte_size(buffer) >= body_start + length {
            False -> Ok(#(list.reverse(messages), buffer))
            True ->
              case bit_array.slice(bits, body_start, length) {
                Error(Nil) -> Error("message body ran past the buffer")
                Ok(body_bits) ->
                  case bit_array.to_string(body_bits) {
                    Error(Nil) -> Error("message body is not valid utf8")
                    Ok(body) ->
                      // A negative take would mean "the last N bytes"; the
                      // rest is the first (total - consumed) bytes from the
                      // body end on.
                      case
                        bit_array.slice(
                          bits,
                          body_start + length,
                          bit_array.byte_size(bits) - body_start - length,
                        )
                      {
                        Error(Nil) -> Error("rest ran past the buffer")
                        Ok(rest_bits) ->
                          case bit_array.to_string(rest_bits) {
                            Error(Nil) ->
                              Error("trailing bytes are not valid utf8")
                            Ok(rest) -> frame_loop(rest, [body, ..messages])
                          }
                      }
                  }
              }
          }
        }
      }
  }
}

fn content_length(headers: String) -> Result(Int, String) {
  case find_content_length(string.split(headers, "\r\n")) {
    Error(Nil) -> Error("message headers carry no Content-Length")
    Ok(value) ->
      case int.parse(value) {
        Error(Nil) -> Error("Content-Length is not a number: " <> value)
        Ok(length) -> Ok(length)
      }
  }
}

fn find_content_length(lines: List(String)) -> Result(String, Nil) {
  case lines {
    [] -> Error(Nil)
    [line, ..rest] -> {
      let lowered = string.lowercase(line)
      case string.starts_with(lowered, "content-length:") {
        True -> Ok(string.trim_start(string.drop_start(lowered, 15)))
        False -> find_content_length(rest)
      }
    }
  }
}

/// Handle one framed message. Returns the new state, the messages to write
/// back (raw JSON text - the shell adds the framing), and whether the server
/// should stop (`exit`).
pub fn handle(state: State, message: String) -> #(State, List(String), Bool) {
  case json.parse(message, message_decoder()) {
    Error(_) -> #(state, [error_message(None, -32_700, "invalid JSON")], False)
    Ok(decoded) -> dispatch(state, decoded)
  }
}

fn message_decoder() -> decode.Decoder(Message) {
  decode.then(decode.at(["method"], decode.string), fn(method) {
    decode.then(optional_dynamic_field("id"), fn(id) {
      decode.then(optional_dynamic_field("params"), fn(params) {
        decode.success(Message(method:, id:, params:))
      })
    })
  })
}

/// An optional JSON-RPC field: notifications carry neither `id` nor `params`,
/// so a missing field decodes to `None` rather than failing the message.
fn optional_dynamic_field(key: String) -> decode.Decoder(Option(Dynamic)) {
  decode.one_of(
    decode.map(decode.at([key], decode.dynamic), fn(value) { Some(value) }),
    or: [decode.success(None)],
  )
}

fn dispatch(state: State, message: Message) -> #(State, List(String), Bool) {
  case message.method {
    "initialize" -> #(
      state,
      [response_message(message.id, initialize_result())],
      False,
    )
    "initialized" -> #(state, [], False)
    "shutdown" -> #(state, [response_message(message.id, json.null())], False)
    "exit" -> #(state, [], True)
    "textDocument/didOpen" -> open(state, message.params)
    "textDocument/didChange" -> change(state, message.params)
    "textDocument/didClose" -> close(state, message.params)
    "textDocument/inlayHint" -> inlay_hint(state, message)
    // Weave W1.4: structural selection over the lossless CST. The requests
    // carry byte offsets, not LSP positions - the adapter converts, and on
    // the ASCII corpus the two encodings agree (the recorded boundary).
    "eyg/selectNode" -> structural_request(state, message, select_node_compute)
    "eyg/selectParent" ->
      structural_request(state, message, select_parent_compute)
    "eyg/selectChild" ->
      structural_request(state, message, select_child_compute)
    "eyg/expandSelection" ->
      structural_request(state, message, expand_selection_compute)
    // Weave M3 (W3.1): the selection chain - the landing's path and every
    // ancestor up to the root, innermost first. The adapter's SelectionRange
    // provider builds VS Code's expand-selection from this; the tree walk
    // stays in the server (weave pitfall 3).
    "eyg/selectionChain" ->
      structural_request(state, message, selection_chain_compute)
    // Weave W2.2: the transformation surface - the trunk command vocabulary
    // subset (commands.md: wrap, abstract; split is a recorded gap) served
    // over the CST. The response carries the transformed document text; the
    // host applies it as a didChange. A refusal (-32602) names the reason;
    // nothing malformed is ever returned - transform.gleam validates every
    // result against the M0 contract before it leaves the module.
    "eyg/wrap" -> transform_request(state, message, wrap_compute)
    "eyg/abstract" -> transform_request(state, message, abstract_compute)
    // Weave M3 (W3.2-W3.4): the command floor - clear, insertSibling, and
    // the kind picker's input. Same request shape and error discipline as
    // the W2.2 pair.
    "eyg/clear" -> transform_request(state, message, clear_compute)
    "eyg/insertSibling" ->
      transform_request(state, message, insert_sibling_compute)
    "eyg/wrapKinds" -> transform_request(state, message, wrap_kinds_compute)
    // Weave M3 (W3.5, W3.6): the chain tier - insertMember, removeMember,
    // moveUp, moveDown. Same request shape and error discipline: the
    // response carries the transformed document text, a refusal (-32602)
    // names the reason, nothing malformed is ever returned.
    "eyg/insertMember" ->
      transform_request(state, message, insert_member_compute)
    "eyg/removeMember" ->
      transform_request(state, message, remove_member_compute)
    "eyg/moveUp" -> transform_request(state, message, move_up_compute)
    "eyg/moveDown" -> transform_request(state, message, move_down_compute)
    // Weave M3 (W3.7): the transform table - the one answer to "what can I
    // do here", rendered three ways by the host (code actions, keybindings,
    // the inlay affordance strip). Same request discipline as the transform
    // family; the response is the table, not transformed text.
    "eyg/applicable" -> transform_request(state, message, applicable_compute)
    // Weave M3 (W3.7): the node-mode flag - is the byte range exactly a
    // node's span? The adapter gates the structural HUD on it.
    "eyg/nodeMode" -> structural_request(state, message, node_mode_compute)
    // Weave M3 (W3.8): the effect surface - the two semantic surgeries and
    // the label inventories the picker offers. The inventory request takes
    // no params; the other three follow the transform family's discipline.
    "eyg/installHandler" ->
      transform_request(state, message, install_handler_compute)
    "eyg/performCall" -> transform_request(state, message, perform_call_compute)
    "eyg/unhandledEffects" ->
      transform_request(state, message, unhandled_effects_compute)
    "eyg/effectLabels" -> #(
      state,
      [response_message(message.id, effect_labels_json())],
      False,
    )
    // Weave M3 (W3.9): the file tier - go to definition on the reference
    // under the cursor, and the add-import surgery. The definition request
    // is the one place the server asks the disk a question (lsp_files, the
    // recorded deviation); addImport follows the transform family's
    // discipline.
    "eyg/definition" -> definition_request(state, message)
    "eyg/addImport" -> transform_request(state, message, add_import_compute)
    _ -> #(
      state,
      [
        error_message(
          message.id,
          -32_601,
          "method not found: " <> message.method,
        ),
      ],
      False,
    )
  }
}

fn initialize_result() -> Json {
  json.object([
    #(
      "capabilities",
      json.object([
        // Full sync: every change carries the whole document, which is what
        // the diagnostics pipeline consumes (parse over text).
        #("textDocumentSync", json.int(1)),
        #("positionEncoding", json.string("utf-16")),
        // Weave W1.5: expected types at the positions that carry them - let
        // definitions and call arguments. The hints ride the standard
        // inlayHint channel; the host renders and toggles them.
        #(
          "inlayHintProvider",
          json.object([#("resolveProvider", json.bool(False))]),
        ),
      ]),
    ),
  ])
}

fn open(state: State, params: Option(Dynamic)) -> #(State, List(String), Bool) {
  case params {
    None -> #(state, [], False)
    Some(params) ->
      case uri_of(params), text_of(params) {
        Some(uri), Some(text) -> {
          let state = State(dict.insert(state.documents, uri, text))
          #(state, [diagnostics_message(uri, text)], False)
        }
        _, _ -> #(state, [], False)
      }
  }
}

fn change(
  state: State,
  params: Option(Dynamic),
) -> #(State, List(String), Bool) {
  case params {
    None -> #(state, [], False)
    Some(params) ->
      case uri_of(params), changed_text_of(params) {
        Some(uri), Some(text) -> {
          let state = State(dict.insert(state.documents, uri, text))
          #(state, [diagnostics_message(uri, text)], False)
        }
        _, _ -> #(state, [], False)
      }
  }
}

fn close(
  state: State,
  params: Option(Dynamic),
) -> #(State, List(String), Bool) {
  case params {
    None -> #(state, [], False)
    Some(params) ->
      case uri_of(params) {
        Some(uri) -> {
          let state = State(dict.delete(state.documents, uri))
          #(state, [publish(uri, [])], False)
        }
        None -> #(state, [], False)
      }
  }
}

/// The shared shape of the four structural-selection requests (weave W1.4):
/// open document -> parse the CST -> hand it to the request's compute with
/// the raw params. The request is pure over the document the server already
/// holds; nothing here touches a stream. Errors: -32602 for params the
/// request cannot use (no uri, unknown document, out-of-range offset, missing
/// path), -32603 when the document does not parse - selection needs a CST,
/// and a broken document has none.
fn structural_request(
  state: State,
  message: Message,
  compute: fn(Cst, Dynamic) -> Result(Json, String),
) -> #(State, List(String), Bool) {
  case message.params {
    None -> #(
      state,
      [error_message(message.id, -32_602, "the request takes params")],
      False,
    )
    Some(params) ->
      case uri_of(params) {
        None -> #(
          state,
          [
            error_message(
              message.id,
              -32_602,
              "params carry no textDocument.uri",
            ),
          ],
          False,
        )
        Some(uri) ->
          case dict.get(state.documents, uri) {
            Error(Nil) -> #(
              state,
              [
                error_message(
                  message.id,
                  -32_602,
                  "document is not open: " <> uri,
                ),
              ],
              False,
            )
            Ok(text) ->
              case cst.parse(text) {
                Error(_) -> #(
                  state,
                  [
                    error_message(
                      message.id,
                      -32_603,
                      "document does not parse; structural selection needs a CST",
                    ),
                  ],
                  False,
                )
                Ok(parsed) ->
                  case compute(parsed, params) {
                    Error(reason) -> #(
                      state,
                      [error_message(message.id, -32_602, reason)],
                      False,
                    )
                    Ok(result) -> #(
                      state,
                      [response_message(message.id, result)],
                      False,
                    )
                  }
              }
          }
      }
  }
}

/// The innermost node under the cursor: the entry point every adapter uses
/// to turn a position into a selection the server can grow and shrink.
fn select_node_compute(parsed: Cst, params: Dynamic) -> Result(Json, String) {
  case int_field(params, "offset") {
    Error(_) -> Error("selectNode takes an offset")
    Ok(offset) ->
      case selection.select_at(parsed, offset) {
        None ->
          Error(
            "offset " <> int.to_string(offset) <> " is outside the document",
          )
        Some(path) -> Ok(selection_json(parsed, path))
      }
  }
}

/// Grow the selection one step up: the parent of the given path. The root
/// is its own parent (the fixed point), so the request never dead-ends.
fn select_parent_compute(parsed: Cst, params: Dynamic) -> Result(Json, String) {
  case int_list_field(params, "path") {
    Error(_) -> Error("selectParent takes a path")
    Ok(path) ->
      case selection.span_at(parsed, path) {
        None -> Error("the path does not exist in the document")
        Some(_) -> Ok(selection_json(parsed, selection.expand(path)))
      }
  }
}

/// Shrink the selection one step down: the child of the given path under
/// the anchor offset. At a leaf, or with no child under the anchor, the
/// selection is unchanged - the fixed point, no dead end.
fn select_child_compute(parsed: Cst, params: Dynamic) -> Result(Json, String) {
  case int_list_field(params, "path"), int_field(params, "offset") {
    Ok(path), Ok(offset) ->
      case selection.span_at(parsed, path) {
        None -> Error("the path does not exist in the document")
        Some(_) ->
          Ok(selection_json(parsed, selection.shrink(parsed, path, offset)))
      }
    _, _ -> Error("selectChild takes a path and an offset")
  }
}

/// Grow a text range to the node that encloses it whole: the smallest node
/// whose span contains start..end. A range no child contains whole stops at
/// the deepest ancestor that does (the fixed point).
fn expand_selection_compute(
  parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_field(params, "start"), int_field(params, "end") {
    Ok(start), Ok(end) ->
      case end >= start {
        False -> Error("the end offset is before the start offset")
        True ->
          case selection.enclosing(parsed, start, end) {
            None -> Error("the range is outside the document")
            Some(path) -> Ok(selection_json(parsed, path))
          }
      }
    _, _ -> Error("expandSelection takes a start and an end offset")
  }
}

/// Weave M3 (W3.1): the selection chain under the cursor. Every entry is
/// the same shape as the structural selections - the path the adapter holds
/// for the next request and the inclusive byte span - and the list runs
/// innermost first, ending at the root. The adapter assembles VS Code's
/// SelectionRange parent chains from it without walking the tree itself.
fn selection_chain_compute(
  parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_field(params, "offset") {
    Error(_) -> Error("selectionChain takes an offset")
    Ok(offset) ->
      case selection.select_at(parsed, offset) {
        None ->
          Error(
            "offset " <> int.to_string(offset) <> " is outside the document",
          )
        Some(path) ->
          Ok(
            json.object([
              #(
                "chain",
                json.preprocessed_array(
                  list.filter_map(chain_paths(path), fn(entry) {
                    case selection.span_at(parsed, entry) {
                      Some(#(start, end)) ->
                        Ok(
                          json.object([
                            #(
                              "path",
                              json.preprocessed_array(list.map(entry, json.int)),
                            ),
                            #(
                              "span",
                              json.preprocessed_array([
                                json.int(start),
                                json.int(end),
                              ]),
                            ),
                          ]),
                        )
                      None -> Error(Nil)
                    }
                  }),
                ),
              ),
            ]),
          )
      }
  }
}

/// The landing's path and every ancestor above it, innermost first: the
/// server's expand is the parent step, and the root is its own parent, so
/// the walk stops where the chain does.
fn chain_paths(path: selection.Path) -> List(selection.Path) {
  let parent = selection.expand(path)
  case parent == path {
    True -> [path]
    False -> [path, ..chain_paths(parent)]
  }
}

/// The shared shape of the two transformation requests (weave W2.2): open
/// document -> parse the CST -> hand text and parsed tree to the compute.
/// Same error discipline as the structural requests: -32602 for params the
/// request cannot use or a transformation the module refuses, -32603 when
/// the document does not parse - a transformation needs a CST like selection
/// does.
fn transform_request(
  state: State,
  message: Message,
  compute: fn(String, Cst, Dynamic) -> Result(Json, String),
) -> #(State, List(String), Bool) {
  case message.params {
    None -> #(
      state,
      [error_message(message.id, -32_602, "the request takes params")],
      False,
    )
    Some(params) ->
      case uri_of(params) {
        None -> #(
          state,
          [
            error_message(
              message.id,
              -32_602,
              "params carry no textDocument.uri",
            ),
          ],
          False,
        )
        Some(uri) ->
          case dict.get(state.documents, uri) {
            Error(Nil) -> #(
              state,
              [
                error_message(
                  message.id,
                  -32_602,
                  "document is not open: " <> uri,
                ),
              ],
              False,
            )
            Ok(text) ->
              case cst.parse(text) {
                Error(_) -> #(
                  state,
                  [
                    error_message(
                      message.id,
                      -32_603,
                      "document does not parse; transformations need a CST",
                    ),
                  ],
                  False,
                )
                Ok(parsed) ->
                  case compute(text, parsed, params) {
                    Error(reason) -> #(
                      state,
                      [error_message(message.id, -32_602, reason)],
                      False,
                    )
                    Ok(result) -> #(
                      state,
                      [response_message(message.id, result)],
                      False,
                    )
                  }
              }
          }
      }
  }
}

/// Wrap the selected node: `path`, `kind` ("lambda", "list", "record") and
/// `label` (the parameter or field name; unused for "list"). The response
/// carries the whole transformed document.
fn wrap_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case
    int_list_field(params, "path"),
    string_field(params, "kind"),
    string_field(params, "label")
  {
    Ok(path), Ok(kind), Ok(label) ->
      case decode_wrap_kind(kind) {
        None ->
          Error(
            "wrap kind must be "
            <> string.join(
              list.map(transform.all_wrap_kinds(), fn(kind) {
                "\"" <> transform.wrap_kind_name(kind) <> "\""
              }),
              with: ", ",
            ),
          )
        Some(wrap_kind) ->
          case transform.wrap(text, path, wrap_kind, label) {
            Ok(result) -> Ok(json.object([#("text", json.string(result))]))
            Error(reason) -> Error(reason)
          }
      }
    _, _, _ -> Error("wrap takes a path, a kind and a label")
  }
}

/// Clear (W3.2): replace the selected node with a hole (`todo`). The
/// response carries the whole transformed document.
fn clear_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path") {
    Ok(path) ->
      case transform.clear(text, path) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    Error(_) -> Error("clear takes a path")
  }
}

/// Insert a sibling hole (W3.4): `let _ = todo` above the selected line.
/// The response carries the whole transformed document.
fn insert_sibling_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path") {
    Ok(path) ->
      case transform.insert_sibling(text, path) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    Error(_) -> Error("insertSibling takes a path")
  }
}

/// Insert a chain member after the selected one (W3.5): `path` and `label`
/// - the record's field name or the match's tag name. Cons and apply
/// members insert a bare hole and ignore the label; the adapter sends "".
/// The response carries the whole transformed document.
fn insert_member_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path"), string_field(params, "label") {
    Ok(path), Ok(label) ->
      case transform.insert_member(text, path, label) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    _, _ -> Error("insertMember takes a path and a label")
  }
}

/// Remove the selected chain member (W3.5): the member's text and exactly
/// one separator comma. The response carries the whole transformed
/// document.
fn remove_member_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path") {
    Ok(path) ->
      case transform.remove_member(text, path) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    Error(_) -> Error("removeMember takes a path")
  }
}

/// Move the selected binding above the previous one (W3.6): allowed only
/// when the mover does not reference the binding it jumps over. The
/// response carries the whole transformed document.
fn move_up_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path") {
    Ok(path) ->
      case transform.move_up(text, path) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    Error(_) -> Error("moveUp takes a path")
  }
}

/// Move the selected binding below the next one (W3.6): the mirror of
/// moveUp - allowed only when the next binding does not reference the
/// mover. The response carries the whole transformed document.
fn move_down_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path") {
    Ok(path) ->
      case transform.move_down(text, path) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    Error(_) -> Error("moveDown takes a path")
  }
}

/// Weave W3.7: the transform table - one answer to "what can I do here".
/// The table core (ids, enabled, reasons) is `transform.applicable`'s - the
/// dry run of the commands' own functions - and this layer adds the
/// presentation: the title and the keybinding per command. The three
/// renderers (code actions, keybindings, the inlay affordance strip) consume
/// one table; a command that appears in only one renderer is a bug the
/// headless gate checks for.
fn applicable_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path") {
    Error(_) -> Error("applicable takes a path")
    Ok(path) ->
      Ok(
        json.object([
          #("path", json.preprocessed_array(list.map(path, json.int))),
          #(
            "actions",
            json.preprocessed_array(
              list.map(transform.applicable(text, path), fn(row) {
                let #(title, keybinding) = applicable_presentation(row.id)
                json.object([
                  #("id", json.string(row.id)),
                  #("title", json.string(title)),
                  #("keybinding", case keybinding {
                    Some(key) -> json.string(key)
                    None -> json.null()
                  }),
                  #("enabled", json.bool(row.enabled)),
                  #("reason", json.string(row.reason)),
                ])
              }),
            ),
          ),
        ]),
      )
  }
}

/// The presentation per command id: the title the host shows and the
/// keybinding the adapter's package.json binds (None for the prompt-driven
/// commands). The mirror test checks this table against package.json in
/// both directions.
fn applicable_presentation(id: String) -> #(String, Option(String)) {
  case id {
    "selectNode" -> #("Select Node", Some("ctrl+alt+s"))
    "selectParent" -> #("Select Parent", Some("ctrl+alt+up"))
    "selectChild" -> #("Select Child", Some("ctrl+alt+down"))
    "wrap" -> #("Wrap Selection...", Some("ctrl+alt+w"))
    "abstract" -> #("Abstract Selection to Let", None)
    "clear" -> #("Clear Selection", Some("ctrl+alt+k"))
    "insertSibling" -> #("Insert Sibling Hole", Some("ctrl+alt+i"))
    "addImport" -> #("Add Import...", None)
    "insertMember" -> #("Insert Chain Member", Some("ctrl+alt+m"))
    "removeMember" -> #("Remove Chain Member", Some("ctrl+alt+backspace"))
    "moveUp" -> #("Move Binding Up", Some("ctrl+alt+shift+up"))
    "moveDown" -> #("Move Binding Down", Some("ctrl+alt+shift+down"))
    "installHandler" -> #("Install Handler...", Some("ctrl+alt+h"))
    "performCall" -> #("Wrap in Perform...", Some("ctrl+alt+p"))
    _ -> #(id, None)
  }
}

/// Install a handler (W3.8): the semantic command of the effects surface.
/// The label comes from the picker - the enclosing function's unhandled
/// effects first, the inventory as the fallback. The response carries the
/// whole transformed document; the M0 contract has already decided it inside
/// the command.
fn install_handler_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path"), string_field(params, "label") {
    Ok(path), Ok(label) ->
      case transform.install_handler(text, path, label) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    _, _ -> Error("installHandler takes a path and a label")
  }
}

/// Wrap in perform (W3.8): the selection becomes `perform <Label>(node)`,
/// the label from the inventory picker. Same response discipline.
fn perform_call_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path"), string_field(params, "label") {
    Ok(path), Ok(label) ->
      case transform.perform_call(text, path, label) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    _, _ -> Error("performCall takes a path and a label")
  }
}

/// Add an import (W3.9): `let _ = import "<importPath>"` above the selected
/// node's line - the file tier's authoring command. The path comes from the
/// prompt; same response discipline as the transform family.
fn add_import_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path"), string_field(params, "importPath") {
    Ok(path), Ok(import_path) ->
      case transform.add_import(text, path, import_path) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    _, _ -> Error("addImport takes a path and an importPath")
  }
}

/// The semantic source of the install-handler picker (W3.8): the effect row
/// of the enclosing function's inferred type - the labels an unhandled
/// effect report would name. The innermost lambda whose span holds the
/// selection; a selection at the module's top level reads the module's own
/// row (the D1 position). The pure checker stops at an unresolvable import
/// (the W1.2 boundary): the request says so, and the host falls back to the
/// full inventory.
fn unhandled_effects_compute(
  text: String,
  parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path") {
    Error(_) -> Error("unhandledEffects takes a path")
    Ok(path) ->
      case selection.span_at(parsed, path) {
        None -> Error("the path does not exist in the document")
        Some(span) ->
          case cst.to_ir(parsed) {
            None -> Error("the document does not convert to IR")
            Some(tree) -> {
              let context =
                infer.pure()
                |> infer.with_effects(interface.types(computer.effects()))
                |> infer.with_declarations(check.extern_declarations(text))
              case infer.check(context, tree) {
                infer.Done(analysis) -> {
                  let target = case innermost_lambda(tree, span) {
                    Some(lambda) -> lambda
                    None -> tree
                  }
                  case infer.info_at(analysis, target.1) {
                    Ok(info) ->
                      Ok(
                        json.object([
                          #(
                            "labels",
                            json.preprocessed_array(list.map(
                              effect_row_labels(info.type_),
                              json.string,
                            )),
                          ),
                        ]),
                      )
                    Error(Nil) ->
                      Error(
                        "the checker has no type for the enclosing function",
                      )
                  }
                }
                infer.Lookup(reference: _, resume: _) ->
                  Error(
                    "the pure checker stops at an unresolvable import; the "
                    <> "effect inventory is the fallback",
                  )
              }
            }
          }
      }
  }
}

/// The effect inventory (W3.8's picker source): every label the computer
/// harness declares - the effect surface the pure checker seeds its context
/// from. The prefill of arguments from expected types is completion-shaped
/// and recorded as future work; the labels are the surface's own.
fn effect_labels_json() -> Json {
  json.object([
    #(
      "labels",
      json.preprocessed_array(
        list.map(interface.types(computer.effects()), fn(pair) {
          json.string(pair.0)
        }),
      ),
    ),
  ])
}

/// Go to definition (W3.9): the node under `offset` names a module - an
/// import, or any reference - and the request resolves it to the module's
/// uri. The selection is the innermost node under the offset; the reference
/// is the innermost `Reference` node whose span holds that selection whole.
///
/// The file tier answers a relative reference: the candidate resolves
/// against the document's own directory, and only a target the disk says
/// exists is a definition (lsp_files - the recorded deviation: this request
/// asks the disk, and the refusal names the fact). A published reference
/// (@pkg, @pkg:v, a pin, a content address) has no file tier here: the
/// refusal names the hub, and never guesses a path.
fn definition_request(
  state: State,
  message: Message,
) -> #(State, List(String), Bool) {
  case message.params {
    None -> #(
      state,
      [error_message(message.id, -32_602, "the request takes params")],
      False,
    )
    Some(params) ->
      case uri_of(params), int_field(params, "offset") {
        Some(uri), Ok(offset) ->
          case dict.get(state.documents, uri) {
            Error(Nil) -> #(
              state,
              [
                error_message(
                  message.id,
                  -32_602,
                  "document is not open: " <> uri,
                ),
              ],
              False,
            )
            Ok(text) ->
              case cst.parse(text) {
                Error(_) -> #(
                  state,
                  [
                    error_message(
                      message.id,
                      -32_603,
                      "document does not parse; definition needs a CST",
                    ),
                  ],
                  False,
                )
                Ok(parsed) ->
                  case selection.select_at(parsed, offset) {
                    None -> #(
                      state,
                      [
                        error_message(
                          message.id,
                          -32_602,
                          "the offset is outside the document",
                        ),
                      ],
                      False,
                    )
                    Some(path) ->
                      case selection.span_at(parsed, path) {
                        None -> #(
                          state,
                          [
                            error_message(
                              message.id,
                              -32_602,
                              "the selection holds no span",
                            ),
                          ],
                          False,
                        )
                        Some(span) ->
                          case cst.to_ir(parsed) {
                            None -> #(
                              state,
                              [
                                error_message(
                                  message.id,
                                  -32_603,
                                  "the document does not convert to IR",
                                ),
                              ],
                              False,
                            )
                            Some(tree) ->
                              case reference_at(tree, span) {
                                None -> #(
                                  state,
                                  [
                                    error_message(
                                      message.id,
                                      -32_602,
                                      "the selected node names no module",
                                    ),
                                  ],
                                  False,
                                )
                                Some(reference) ->
                                  case resolve_reference(uri, reference) {
                                    Ok(result) -> #(
                                      state,
                                      [response_message(message.id, result)],
                                      False,
                                    )
                                    Error(reason) -> #(
                                      state,
                                      [
                                        error_message(
                                          message.id,
                                          -32_602,
                                          reason,
                                        ),
                                      ],
                                      False,
                                    )
                                  }
                              }
                          }
                      }
                  }
              }
          }
        _, _ -> #(
          state,
          [
            error_message(
              message.id,
              -32_602,
              "definition takes a textDocument.uri and an offset",
            ),
          ],
          False,
        )
      }
  }
}

/// The innermost `Reference` node whose span holds the selection whole -
/// the module the selection names. References do not nest, so the first
/// containment the walk meets is the answer; the walk is the effect-
/// diagnostics' shape: every branch, definition and argument.
fn reference_at(
  node: ir.Node(location.Span),
  span: location.Span,
) -> Option(ir.Reference) {
  let #(exp, meta) = node
  case exp {
    ir.Reference(reference) ->
      case holds(meta, span) {
        True -> Some(reference)
        False -> None
      }
    _ -> reference_in_children(ir.children(node), span)
  }
}

fn reference_in_children(
  children: List(ir.Node(location.Span)),
  span: location.Span,
) -> Option(ir.Reference) {
  case children {
    [] -> None
    [child, ..rest] ->
      case reference_at(child, span) {
        Some(reference) -> Some(reference)
        None -> reference_in_children(rest, span)
      }
  }
}

/// The file tier's answer to one reference. A relative reference resolves
/// against the document's directory and the disk's yes-or-no; a published
/// one names the hub that owns it.
fn resolve_reference(
  document_uri: String,
  reference: ir.Reference,
) -> Result(Json, String) {
  case reference {
    ir.Relative(location: location) ->
      case lsp_files.resolve(document_uri, location) {
        None ->
          Error(
            "the document is not a file: a published module's relative "
            <> "imports have no file tier to resolve against",
          )
        Some(candidate) ->
          case lsp_files.file_exists(candidate) {
            True ->
              Ok(
                json.object([
                  #("target", json.string(lsp_files.uri_of_path(candidate))),
                  #("kind", json.string("file")),
                ]),
              )
            False ->
              Error("the import target does not exist on disk: " <> location)
          }
      }
    ir.Package(package: package) ->
      Error(
        "@"
        <> package
        <> " is a published reference: the hub resolves it, this server "
        <> "has no hub tier",
      )
    ir.Version(package: package, version: version) ->
      Error(
        "@"
        <> package
        <> ":"
        <> int.to_string(version)
        <> " is a published reference: the hub resolves it, this server "
        <> "has no hub tier",
      )
    ir.Pinned(_) ->
      Error(
        "a pinned reference is content: the hub resolves it, this server "
        <> "has no hub tier",
      )
    ir.Content(_) ->
      Error(
        "a content reference is a CID: the hub resolves it, this server "
        <> "has no hub tier",
      )
  }
}

/// The innermost lambda whose span holds the selection - the enclosing
/// function of the selection. `None` when the selection sits under no
/// lambda at all (the module's top level).
fn innermost_lambda(
  node: ir.Node(location.Span),
  span: location.Span,
) -> Option(ir.Node(location.Span)) {
  let #(exp, meta) = node
  case exp {
    ir.Lambda(_parameter, body) ->
      case holds(meta, span) {
        True ->
          case innermost_lambda(body, span) {
            Some(deeper) -> Some(deeper)
            None -> Some(node)
          }
        False -> None
      }
    ir.Let(_label, definition, body) ->
      case innermost_lambda(definition, span) {
        Some(found) -> Some(found)
        None -> innermost_lambda(body, span)
      }
    ir.Apply(func, argument) ->
      case innermost_lambda(func, span) {
        Some(found) -> Some(found)
        None -> innermost_lambda(argument, span)
      }
    _ -> None
  }
}

fn holds(outer: location.Span, inner: location.Span) -> Bool {
  inner.0 >= outer.0 && inner.1 <= outer.1
}

/// The labels in a type's effect row: the middle of the Fun is the row (the
/// checker's own shape - `argument <effect> -> return`), and the row is the
/// EffectExtend chain to the Empty tail. The depth cap is the checker's own
/// defence against a pathological row.
fn effect_row_labels(type_: Mono) -> List(String) {
  do_effect_row_labels(type_, 0)
}

fn do_effect_row_labels(type_: Mono, depth: Int) -> List(String) {
  case depth > 256 {
    True -> []
    False ->
      case type_ {
        t.EffectExtend(label, _lift, rest) -> [
          label,
          ..do_effect_row_labels(rest, depth + 1)
        ]
        t.Fun(_argument, eff, _return) -> do_effect_row_labels(eff, depth + 1)
        _ -> []
      }
  }
}

/// Weave W3.7: the node-mode flag. `true` when the byte range is exactly
/// the span of the node the server finds at its start - the selection-
/// exactly-matches-a-node-span predicate the adapter's `eyg.nodeMode`
/// context key is built from. An empty range (the cursor) is never a node:
/// no node has a zero-width span, so the comparison fails on its own.
fn node_mode_compute(parsed: Cst, params: Dynamic) -> Result(Json, String) {
  case int_field(params, "start"), int_field(params, "end") {
    Ok(start), Ok(end) -> {
      let node = case selection.select_at(parsed, start) {
        Some(path) ->
          case selection.span_at(parsed, path) {
            Some(#(span_start, span_end)) ->
              span_start == start && span_end == end
            None -> False
          }
        None -> False
      }
      Ok(json.object([#("node", json.bool(node))]))
    }
    _, _ -> Error("nodeMode takes a start and an end")
  }
}

/// The kind picker's input (W3.3): every wrap kind, whether it is applicable
/// at the path, and - for the kinds that leave a hole - whether the hole
/// type-checks: the wrapped document's only checker report is the hole's own
/// Todo. The ordering rule, recorded: applicable-and-type-checking first,
/// then applicable kinds with no type-check question (no hole, or the
/// Lookup boundary), then applicable kinds the hole fails to type-check in,
/// then refusals - each class in picker order. The type-check run is the
/// same checker the diagnostics run (effects and extern declarations in the
/// context); a document whose imports stop at `Lookup` carries no
/// type_checks - the W1.2 boundary again.
fn wrap_kinds_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path") {
    Error(_) -> Error("wrapKinds takes a path")
    Ok(path) ->
      case transform.wrap_applicability(text, path) {
        Error(reason) -> Error(reason)
        Ok(entries) -> {
          let enriched =
            list.map(entries, fn(entry) {
              let type_checks = wrap_kind_type_checks(text, path, entry)
              #(wrap_class(entry, type_checks), entry, type_checks)
            })
          let ordered =
            list.append(
              list.append(
                list.append(
                  class_entries(enriched, 0),
                  class_entries(enriched, 1),
                ),
                class_entries(enriched, 2),
              ),
              class_entries(enriched, 3),
            )
          Ok(
            json.object([
              #(
                "kinds",
                json.preprocessed_array(
                  list.map(ordered, fn(triple) {
                    let #(entry, type_checks) = #(triple.1, triple.2)
                    wrap_kind_json(entry, type_checks)
                  }),
                ),
              ),
            ]),
          )
        }
      }
  }
}

/// The picker class of one entry: 0 applicable-and-type-checking, 1
/// applicable with no question, 2 applicable but the hole fails, 3 refused.
fn wrap_class(
  entry: transform.WrapApplicability,
  type_checks: Option(Bool),
) -> Int {
  case entry.applicable {
    False -> 3
    True ->
      case type_checks {
        Some(True) -> 0
        None -> 1
        Some(False) -> 2
      }
  }
}

fn class_entries(
  enriched: List(#(Int, transform.WrapApplicability, Option(Bool))),
  class: Int,
) -> List(#(Int, transform.WrapApplicability, Option(Bool))) {
  list.filter(enriched, fn(triple) { triple.0 == class })
}

/// The type-check question for one kind: only the hole-leaving kinds carry
/// it (lambda/list/record leave no hole), and only when the surgery is
/// applicable.
fn wrap_kind_type_checks(
  text: String,
  path: selection.Path,
  entry: transform.WrapApplicability,
) -> Option(Bool) {
  case entry.applicable {
    False -> None
    True ->
      case decode_wrap_kind(entry.name) {
        None -> None
        Some(kind) ->
          case hole_kind(kind) {
            False -> None
            True ->
              case transform.wrap(text, path, kind, "p") {
                Error(_) -> None
                Ok(wrapped) -> wrapped_type_checks(wrapped)
              }
          }
      }
  }
}

/// The kinds that leave a hole behind: the type-check question applies to
/// them and only to them.
fn hole_kind(kind: transform.WrapKind) -> Bool {
  case kind {
    transform.WrapLambda | transform.WrapList | transform.WrapRecord -> False
    transform.WrapLet
    | transform.WrapApplyFun
    | transform.WrapApplyArg
    | transform.WrapMatch -> True
  }
}

/// Whether the hole type-checks: the wrapped document's only checker report
/// is the hole's own Todo. `None` at the boundaries: the document does not
/// parse (the M0 contract validated it, so this should not happen), or the
/// analysis stops at a `Lookup` - an import the pure context cannot resolve,
/// the W1.2 boundary.
fn wrapped_type_checks(wrapped: String) -> Option(Bool) {
  case source.parse_diagnostic(wrapped, source.Code(wrapped), "") {
    Error(_) -> None
    Ok(parsed) -> {
      let context =
        infer.pure()
        |> infer.with_effects(interface.types(computer.effects()))
        |> infer.with_declarations(check.extern_declarations(wrapped))
      case infer.check(context, parsed) {
        infer.Done(analysis) ->
          Some(
            list.all(infer.all_reports(analysis), fn(report) {
              case report.reason {
                error.Todo -> True
                _ -> False
              }
            }),
          )
        infer.Lookup(reference: _, resume: _) -> None
      }
    }
  }
}

fn wrap_kind_json(
  entry: transform.WrapApplicability,
  type_checks: Option(Bool),
) -> Json {
  json.object([
    #("name", json.string(entry.name)),
    #("applicable", json.bool(entry.applicable)),
    #("reason", json.string(entry.reason)),
    #("type_checks", case type_checks {
      Some(checks) -> json.bool(checks)
      None -> json.null()
    }),
  ])
}

/// Extract let (commands.md `abstract`): bind the selected node to `name`.
/// The response carries the whole transformed document.
fn abstract_compute(
  text: String,
  _parsed: Cst,
  params: Dynamic,
) -> Result(Json, String) {
  case int_list_field(params, "path"), string_field(params, "name") {
    Ok(path), Ok(name) ->
      case transform.abstract(text, path, name) {
        Ok(result) -> Ok(json.object([#("text", json.string(result))]))
        Error(reason) -> Error(reason)
      }
    _, _ -> Error("abstract takes a path and a name")
  }
}

fn decode_wrap_kind(kind: String) -> Option(transform.WrapKind) {
  case kind {
    "lambda" -> Some(transform.WrapLambda)
    "list" -> Some(transform.WrapList)
    "record" -> Some(transform.WrapRecord)
    // The M3 floor kinds (W3.3); the names live in transform.wrap_kind_name.
    "let" -> Some(transform.WrapLet)
    "apply_fun" -> Some(transform.WrapApplyFun)
    "apply_arg" -> Some(transform.WrapApplyArg)
    "match" -> Some(transform.WrapMatch)
    _ -> None
  }
}

/// The shape every structural request returns: the path - which the adapter
/// holds for the next request - and the byte span the adapter maps onto its
/// text range. Spans are UTF-8 byte offsets into the document; on the ASCII
/// corpus they equal UTF-16 offsets, the same recorded boundary the LSP
/// positions carry.
fn selection_json(parsed: Cst, path: selection.Path) -> Json {
  case selection.span_at(parsed, path) {
    Some(#(start, end)) ->
      json.object([
        #("path", json.preprocessed_array(list.map(path, json.int))),
        #("span", json.preprocessed_array([json.int(start), json.int(end)])),
      ])
    None -> json.null()
  }
}

fn int_field(
  params: Dynamic,
  key: String,
) -> Result(Int, List(decode.DecodeError)) {
  decode.run(params, decode.at([key], decode.int))
}

fn string_field(
  params: Dynamic,
  key: String,
) -> Result(String, List(decode.DecodeError)) {
  decode.run(params, decode.at([key], decode.string))
}

fn int_list_field(
  params: Dynamic,
  key: String,
) -> Result(List(Int), List(decode.DecodeError)) {
  decode.run(params, decode.at([key], decode.list(decode.int)))
}

/// Weave W1.5: `textDocument/inlayHint`. The expected types at the positions
/// that carry them - every `let` definition and every call argument - from
/// the same checker the diagnostics run. Rules, recorded:
///
/// - A node whose checker status is an error gets no hint: the diagnostic
///   already blames it, and a best-effort type there would contradict it.
/// - A node with no position (the synthesized `#(0, 0)` spans of the M0
///   finding) gets no hint.
/// - The request's `range` is ignored at prototype depth: the whole document
///   is hinted, and the host filters what it shows.
/// - An unparseable document answers with no hints (the diagnostics channel
///   carries the failure); a document whose imports stop at `Lookup` keeps
///   the same boundary as type diagnostics - no types, no invented hints.
fn inlay_hint(state: State, message: Message) -> #(State, List(String), Bool) {
  case message.params {
    None -> #(
      state,
      [error_message(message.id, -32_602, "the request takes params")],
      False,
    )
    Some(params) ->
      case uri_of(params) {
        None -> #(
          state,
          [
            error_message(
              message.id,
              -32_602,
              "params carry no textDocument.uri",
            ),
          ],
          False,
        )
        Some(uri) ->
          case dict.get(state.documents, uri) {
            Error(Nil) -> #(
              state,
              [
                error_message(
                  message.id,
                  -32_602,
                  "document is not open: " <> uri,
                ),
              ],
              False,
            )
            Ok(text) -> #(
              state,
              [response_message(message.id, inlay_hints_json(text))],
              False,
            )
          }
      }
  }
}

fn inlay_hints_json(text: String) -> Json {
  let hints = case source.parse_diagnostic(text, source.Code(text), "") {
    Error(_) -> []
    Ok(parsed) -> type_inlay_hints(text, parsed)
  }
  json.preprocessed_array(hints)
}

/// The hints for a parsed document, over one inference run - the same
/// context the type diagnostics build. `Lookup` (an import the pure context
/// cannot resolve) stops the analysis: the document keeps its parse
/// diagnostics and gets no hints, the W1.2 boundary again.
fn type_inlay_hints(
  text: String,
  parsed: ir.Node(source.Location),
) -> List(Json) {
  let context =
    infer.pure()
    |> infer.with_effects(interface.types(computer.effects()))
    |> infer.with_declarations(check.extern_declarations(text))
  case infer.check(context, parsed) {
    infer.Done(analysis) -> collect_hints(text, analysis, parsed, [])
    infer.Lookup(reference: _, resume: _) -> []
  }
}

/// Pre-order walk: the interesting children of every node (a `let`
/// definition, an `Apply` argument), then the node's own children. The root
/// gets no hint: the whole program is not a position that expects a type.
fn collect_hints(
  text: String,
  analysis: infer.Analysis(source.Location),
  node: ir.Node(source.Location),
  hints: List(Json),
) -> List(Json) {
  let #(exp, _meta) = node
  let interesting = case exp {
    ir.Let(label: _, definition:, body: _) -> [definition]
    ir.Apply(func: _, argument:) -> [argument]
    _ -> []
  }
  let hints =
    list.fold(interesting, hints, fn(acc, child) {
      case hint_for(text, analysis, child) {
        Some(hint) -> [hint, ..acc]
        None -> acc
      }
    })
  list.fold(ir.children(node), hints, fn(acc, child) {
    collect_hints(text, analysis, child, acc)
  })
}

fn hint_for(
  text: String,
  analysis: infer.Analysis(source.Location),
  child: ir.Node(source.Location),
) -> Option(Json) {
  let #(_, meta) = child
  case meta {
    source.Location(origin: _, source: source.Text(code: _, span: span)) ->
      case location.is_empty(span) {
        True -> None
        False ->
          case infer.info_at(analysis, meta) {
            Ok(info) ->
              case info.status {
                Ok(_) -> Some(inlay_hint_json(text, span, info.type_))
                Error(_) -> None
              }
            Error(Nil) -> None
          }
      }
    source.Location(origin: _, source: source.Json) -> None
  }
}

fn inlay_hint_json(text: String, span: location.Span, type_: Mono) -> Json {
  json.object([
    // The hint trails the expression: `let x = 5: Integer`,
    // `!int_add(x: Integer, 3: Integer)`.
    #("position", position_json(lsp_position(text, span.1))),
    #("label", json.string(": " <> type_debug.mono(type_))),
    #("paddingLeft", json.bool(False)),
  ])
}

fn uri_of(params: Dynamic) -> Option(String) {
  run_to_option(decode.run(
    params,
    decode.at(["textDocument", "uri"], decode.string),
  ))
}

fn text_of(params: Dynamic) -> Option(String) {
  run_to_option(decode.run(
    params,
    decode.at(["textDocument", "text"], decode.string),
  ))
}

fn change_text_decoder() -> decode.Decoder(String) {
  use text <- decode.field("text", decode.string)
  decode.success(text)
}

fn changed_text_of(params: Dynamic) -> Option(String) {
  // Full sync (textDocumentSync 1): contentChanges carries exactly one
  // element, the whole document; the first is the document.
  let decoder = {
    use changes <- decode.field(
      "contentChanges",
      decode.list(change_text_decoder()),
    )
    decode.success(changes)
  }
  case decode.run(params, decoder) {
    Ok([first, ..]) -> Some(first)
    Ok([]) -> None
    Error(_) -> None
  }
}

fn run_to_option(value: Result(a, List(decode.DecodeError))) -> Option(a) {
  case value {
    Ok(inner) -> Some(inner)
    Error(_) -> None
  }
}

fn diagnostics_message(uri: String, text: String) -> String {
  publish(uri, parse_diagnostics(uri, text))
}

fn publish(uri: String, diagnostics: List(Json)) -> String {
  json.to_string(
    json.object([
      #("jsonrpc", json.string("2.0")),
      #("method", json.string("textDocument/publishDiagnostics")),
      #(
        "params",
        json.object([
          #("uri", json.string(uri)),
          #("diagnostics", json.preprocessed_array(diagnostics)),
        ]),
      ),
    ]),
  )
}

/// The document's failures, in LSP shape: parse failures, or - when the
/// program parses - type failures from the same checker the `eyg check`
/// command runs, plus the W3.8 effect diagnostics and the W3.9 import
/// diagnostics. What an editor shows is what the CLI would say.
///
/// The effect diagnostics are syntactic (they walk the parsed IR, never the
/// checker), so they fire even where the type checker stops at `Lookup` -
/// the W1.2 boundary below - which is exactly where an editor reader needs
/// them. The import diagnostics are the file tier's: the missing-target
/// case asks the disk (the recorded deviation), the published-module case
/// reads the document's uri scheme.
fn parse_diagnostics(uri: String, text: String) -> List(Json) {
  case source.parse_diagnostic(text, source.Code(text), "") {
    Error(failure) -> [to_lsp_diagnostic(failure, text)]
    Ok(parsed) ->
      list.append(
        type_diagnostics(parsed, text),
        list.append(
          effect_diagnostics_json(parsed, text),
          import_diagnostics(uri, parsed, text),
        ),
      )
  }
}

/// The W3.8 effect diagnostics in LSP shape: advisory (severity 2), blamed
/// at the construct itself - the perform of D1, the uncovered perform of
/// D2.
fn effect_diagnostics_json(
  parsed: ir.Node(source.Location),
  text: String,
) -> List(Json) {
  list.map(effect_diagnostics.diagnostics(parsed), fn(diagnostic) {
    json.object([
      #(
        "range",
        json.object([
          #("start", position_json(lsp_position(text, diagnostic.span.0))),
          #("end", position_json(lsp_position(text, diagnostic.span.1))),
        ]),
      ),
      #("severity", json.int(2)),
      #("source", json.string("eyg")),
      #("message", json.string(diagnostic.message)),
    ])
  })
}

/// The W3.9 import diagnostics (D3), in LSP shape. Two cases, both blamed
/// at the import expression:
///
/// - **a published module's relative import**: the document's uri is not a
///   file, so the relative location has no directory to resolve against -
///   a published module's references are content, pins or package names;
/// - **a missing target**: the document is a file, the candidate resolves,
///   and the file tier says the target is not on disk - the only question
///   this tier asks the disk (the recorded deviation).
///
/// Both are advisory (severity 2): an import can be mid-edit, and the load
/// failure is the runner's report, not the editor's. A reference the hub
/// owns, or a target on disk, carries no diagnostic.
fn import_diagnostics(
  uri: String,
  parsed: ir.Node(source.Location),
  text: String,
) -> List(Json) {
  import_diagnostics_walk(import_references(parsed), uri, text, [])
}

fn import_diagnostics_walk(
  found: List(#(ir.Reference, location.Span)),
  uri: String,
  text: String,
  out: List(Json),
) -> List(Json) {
  case found {
    [] -> list.reverse(out)
    [first, ..rest] -> {
      let #(reference, span) = first
      case import_problem(uri, reference) {
        None -> import_diagnostics_walk(rest, uri, text, out)
        Some(message) ->
          import_diagnostics_walk(rest, uri, text, [
            to_import_diagnostic(text, span, message),
            ..out
          ])
      }
    }
  }
}

/// What is wrong with one import, if anything. The published-module case
/// reads the document's uri; the missing-target case asks the file tier.
fn import_problem(uri: String, reference: ir.Reference) -> Option(String) {
  case reference {
    ir.Relative(location: location) ->
      case lsp_files.path_of_uri(uri) {
        None ->
          Some(
            "the document is not a file, so this relative import has no "
            <> "directory to resolve against: a published module's "
            <> "references are content, pins or package names",
          )
        Some(_) ->
          case lsp_files.resolve(uri, location) {
            None -> None
            Some(candidate) ->
              case lsp_files.file_exists(candidate) {
                True -> None
                False ->
                  Some("the import target does not exist on disk: " <> location)
              }
          }
      }
    _ -> None
  }
}

fn to_import_diagnostic(
  text: String,
  span: location.Span,
  message: String,
) -> Json {
  json.object([
    #(
      "range",
      json.object([
        #("start", position_json(lsp_position(text, span.0))),
        #("end", position_json(lsp_position(text, span.1))),
      ]),
    ),
    #("severity", json.int(2)),
    #("source", json.string("eyg")),
    #("message", json.string(message)),
  ])
}

/// Every reference in the tree with its span, in visit order: D3's input.
/// The walk is the effect-diagnostics' shape - every branch, definition
/// and argument; a spanless (Json) meta blames the zero byte, the way the
/// effect diagnostics' own span extraction does.
fn import_references(
  node: ir.Node(source.Location),
) -> List(#(ir.Reference, location.Span)) {
  import_references_walk(node, [])
}

fn import_references_walk(
  node: ir.Node(source.Location),
  found: List(#(ir.Reference, location.Span)),
) -> List(#(ir.Reference, location.Span)) {
  let #(exp, meta) = node
  let found = case exp {
    ir.Reference(reference) -> [#(reference, source_span(meta)), ..found]
    _ -> found
  }
  list.fold(ir.children(node), found, fn(acc, child) {
    import_references_walk(child, acc)
  })
}

fn source_span(meta: source.Location) -> location.Span {
  case meta {
    source.Location(origin: _, source: source.Text(code: _, span: span)) -> span
    source.Location(origin: _, source: source.Json) -> #(0, 0)
  }
}

/// Type failures through `infer.check`, which is a pure state machine:
/// reports exist only when the analysis completes.
///
/// Boundary (recorded, weave W1.2): a program that imports something the
/// pure context cannot resolve stops at `Lookup` - the hub and file
/// resolution behind it are effects, and this core is pure. Such a document
/// keeps its parse diagnostics and loses type errors until a shell resolves
/// imports. The pure subset - most of the small and medium corpus - is fully
/// covered; the boundary is a feature of the split, not a silent gap.
fn type_diagnostics(
  parsed: ir.Node(source.Location),
  text: String,
) -> List(Json) {
  let context =
    infer.pure()
    |> infer.with_effects(interface.types(computer.effects()))
    |> infer.with_declarations(check.extern_declarations(text))
  case infer.check(context, parsed) {
    infer.Done(analysis) ->
      list.map(
        diagnostics.from_analysis(infer.all_reports(analysis), ""),
        fn(failure) { to_lsp_diagnostic(failure, text) },
      )
    infer.Lookup(reference: _, resume: _) -> []
  }
}

fn to_lsp_diagnostic(failure: eyg_diagnostic.Diagnostic, text: String) -> Json {
  let span = primary_span(failure)
  json.object([
    #(
      "range",
      json.object([
        #("start", position_json(lsp_position(text, span.0))),
        #("end", position_json(lsp_position(text, span.1))),
      ]),
    ),
    #("severity", json.int(severity_code(failure.severity))),
    #("source", json.string("eyg")),
    #("message", json.string(failure.message)),
  ])
}

fn primary_span(failure: eyg_diagnostic.Diagnostic) -> #(Int, Int) {
  case
    list.find(failure.sites, fn(site) { site.role == eyg_diagnostic.Primary })
  {
    Ok(site) -> site.span
    Error(_) -> #(0, 0)
  }
}

fn lsp_position(text: String, offset: Int) -> #(Int, Int) {
  case location.position_at(text, offset) {
    #(0, 0) -> #(0, 0)
    #(line, column) -> #(line - 1, column - 1)
  }
}

fn position_json(position: #(Int, Int)) -> Json {
  json.object([
    #("line", json.int(position.0)),
    #("character", json.int(position.1)),
  ])
}

fn severity_code(severity: eyg_diagnostic.Severity) -> Int {
  case severity {
    eyg_diagnostic.Error -> 1
    eyg_diagnostic.Warning -> 2
    eyg_diagnostic.Info -> 3
  }
}

fn response_message(id: Option(Dynamic), result: Json) -> String {
  json.to_string(
    json.object([
      #("jsonrpc", json.string("2.0")),
      #("id", id_json(id)),
      #("result", result),
    ]),
  )
}

fn error_message(id: Option(Dynamic), code: Int, message: String) -> String {
  json.to_string(
    json.object([
      #("jsonrpc", json.string("2.0")),
      #("id", id_json(id)),
      #(
        "error",
        json.object([
          #("code", json.int(code)),
          #("message", json.string(message)),
        ]),
      ),
    ]),
  )
}

fn id_json(id: Option(Dynamic)) -> Json {
  case id {
    None -> json.null()
    Some(value) ->
      case decode.run(value, decode.int) {
        Ok(number) -> json.int(number)
        Error(_) ->
          case decode.run(value, decode.string) {
            Ok(text) -> json.string(text)
            Error(_) -> json.null()
          }
      }
  }
}
