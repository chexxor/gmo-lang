//// The `seq lsp` server's pure protocol core, mirroring
//// `packages/gleam_cli/src/eyg/cli/lsp.gleam`: Content-Length framing,
//// JSON-RPC dispatch, full document sync, diagnostics and inlay hints.
//// Nothing here touches a stream - `seq_compiler/lsp_main.gleam` owns the
//// stdio shell - so the protocol is unit-testable without a host.
////
//// Diagnostics are the CLI's own pipeline failures: a parse error carries
//// the byte span the parser blamed (`seq/diagnostics.span_of`), a check
//// error has no span and is reported at the document start. What an
//// editor shows is what `seq check` would say.
////
//// Inlay hints ride the AST's own annotations - `let`/`with` bindings and
//// `fn` declarations carry their types in the surface AST, so no
//// inference pass is needed. Positions are span ends (the value span of a
//// binding, the node span of a `fn`), computed with the same 1-based
//// line/column helpers as the CLI's excerpts, then shifted to LSP's
//// 0-based encoding. ASCII sources: byte offsets and UTF-16 columns
//// agree, the recorded boundary from the EYG server.

import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import seq/ast
import seq/diagnostics as seq_diagnostics
import seq/lexer
import seq/pipeline
import seq/surface

pub type State {
  /// Every open document, by uri.
  State(documents: Dict(String, String))
}

pub fn initial() -> State {
  State(documents: dict.new())
}

/// Split a byte buffer into complete framed messages plus the remainder.
/// Mirrors the EYG server's framing byte for byte.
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
          let body_start =
            bit_array.byte_size(bit_array.from_string(headers)) + 4
          case
            bit_array.byte_size(bit_array.from_string(buffer))
            >= body_start + length
          {
            False -> Ok(#(list.reverse(messages), buffer))
            True ->
              case bit_array.slice(bits, body_start, length) {
                Error(Nil) -> Error("message body ran past the buffer")
                Ok(body_bits) ->
                  case bit_array.to_string(body_bits) {
                    Error(Nil) -> Error("message body is not valid utf8")
                    Ok(body) ->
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

pub type Message {
  Message(method: String, id: Option(Dynamic), params: Option(Dynamic))
}

/// Handle one framed message. Returns the new state, the messages to
/// write back (raw JSON - the shell adds the framing), and whether the
/// server should stop (`exit`).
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
    "seq/selectNode" -> select_node(state, message)
    "seq/selectParent" -> select_parent(state, message)
    "seq/selectChild" -> select_child(state, message)
    "seq/clear" -> clear(state, message)
    "seq/selectionChain" -> selection_chain(state, message)
    "seq/nodeMode" -> node_mode(state, message)
    "seq/wrapKinds" -> wrap_kinds(state, message)
    "seq/wrap" -> wrap(state, message)
    "seq/insertSibling" -> insert_sibling(state, message)
    "seq/abstract" -> abstract(state, message)
    "seq/insertMember" -> insert_member(state, message)
    "seq/removeMember" -> remove_member(state, message)
    "seq/moveUp" -> move_member(state, message, -1)
    "seq/moveDown" -> move_member(state, message, 1)
    "seq/applicable" -> applicable(state, message)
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
        // Full sync: every change carries the whole document, which is
        // what the diagnostics pipeline consumes.
        #("textDocumentSync", json.int(1)),
        #("positionEncoding", json.string("utf-16")),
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

// ---------------------------------------------------------------------
// Structural requests: the editor's grout surface, over the shared
// `seq/surface` core. A refusal from the surface layer answers as a
// JSON-RPC error carrying its reason - the client reports it and
// applies nothing. Transforms answer `{text}` with the canonical
// re-rendering of the new document.
// ---------------------------------------------------------------------

fn error_response(
  state: State,
  message: Message,
  reason: String,
) -> #(State, List(String), Bool) {
  #(state, [error_message(message.id, -32_602, reason)], False)
}

/// Resolve the request's uri to a parsed surface document, naming
/// the failure the way inlay_hint does.
fn structural_document(
  state: State,
  message: Message,
) -> Result(#(String, surface.Document), String) {
  case message.params {
    None -> Error("the request takes params")
    Some(params) ->
      case uri_of(params) {
        None -> Error("params carry no textDocument.uri")
        Some(uri) ->
          case dict.get(state.documents, uri) {
            Error(Nil) -> Error("document is not open: " <> uri)
            Ok(text) -> result.map(surface.parse(text), fn(doc) { #(uri, doc) })
          }
      }
  }
}

fn int_field(params: Option(Dynamic), key: String) -> Option(Int) {
  case params {
    None -> None
    Some(params) ->
      run_to_option(decode.run(params, decode.at([key], decode.int)))
  }
}

fn string_field(params: Option(Dynamic), key: String) -> Option(String) {
  case params {
    None -> None
    Some(params) ->
      run_to_option(decode.run(params, decode.at([key], decode.string)))
  }
}

fn path_field(params: Option(Dynamic)) -> Option(List(Int)) {
  case params {
    None -> None
    Some(params) ->
      run_to_option(decode.run(
        params,
        decode.at(["path"], decode.list(decode.int)),
      ))
  }
}

fn text_json(text: String) -> Json {
  json.object([#("text", json.string(text))])
}

/// Run a surface command and answer `{text}` with its canonical
/// re-rendering, or the refusal as a JSON-RPC error.
fn transform(
  state: State,
  message: Message,
  command: fn(surface.Document) -> Result(surface.Document, String),
) -> #(State, List(String), Bool) {
  case structural_document(state, message) {
    Error(reason) -> error_response(state, message, reason)
    Ok(#(_, document)) ->
      case command(document) {
        Error(reason) -> error_response(state, message, reason)
        Ok(updated) -> #(
          state,
          [
            response_message(
              message.id,
              text_json(surface.render(updated.program)),
            ),
          ],
          False,
        )
      }
  }
}

/// One node answer: `{path, span}` for the editor's selection.
fn node_json(path: List(Int), span: #(Int, Int)) -> Json {
  json.object([
    #("path", json.preprocessed_array(list.map(path, json.int))),
    #("span", json.preprocessed_array([json.int(span.0), json.int(span.1)])),
  ])
}

fn node_response(
  state: State,
  message: Message,
  path: List(Int),
) -> #(State, List(String), Bool) {
  case structural_document(state, message) {
    Error(reason) -> error_response(state, message, reason)
    Ok(#(_, document)) ->
      case surface.span_at(document, path) {
        Ok(span) -> #(
          state,
          [response_message(message.id, node_json(path, span))],
          False,
        )
        Error(reason) -> error_response(state, message, reason)
      }
  }
}

fn select_node(state: State, message: Message) -> #(State, List(String), Bool) {
  case structural_document(state, message) {
    Error(reason) -> error_response(state, message, reason)
    Ok(#(_, document)) ->
      case int_field(message.params, "offset") {
        None -> error_response(state, message, "params carry no offset")
        Some(offset) ->
          case surface.selection_chain(document, offset) {
            [innermost, ..] -> node_response(state, message, innermost.path)
            [] ->
              error_response(
                state,
                message,
                "no node contains offset " <> int.to_string(offset),
              )
          }
      }
  }
}

fn select_parent(
  state: State,
  message: Message,
) -> #(State, List(String), Bool) {
  case path_field(message.params) {
    None -> error_response(state, message, "params carry no path")
    // The root is its own parent: the fixed point, never a dead end.
    Some(path) ->
      node_response(state, message, option.unwrap(surface.parent(path), path))
  }
}

fn select_child(
  state: State,
  message: Message,
) -> #(State, List(String), Bool) {
  case path_field(message.params), int_field(message.params, "offset") {
    Some(path), Some(offset) ->
      case structural_document(state, message) {
        Error(reason) -> error_response(state, message, reason)
        Ok(#(_, document)) ->
          node_response(
            state,
            message,
            surface.descend_at(document, path, offset),
          )
      }
    _, _ -> error_response(state, message, "params carry path and offset")
  }
}

fn clear(state: State, message: Message) -> #(State, List(String), Bool) {
  case path_field(message.params) {
    None -> error_response(state, message, "params carry no path")
    Some(path) ->
      transform(state, message, fn(document) {
        surface.clear_node(document, path)
      })
  }
}

fn selection_chain(
  state: State,
  message: Message,
) -> #(State, List(String), Bool) {
  case structural_document(state, message) {
    Error(reason) -> error_response(state, message, reason)
    Ok(#(_, document)) ->
      case int_field(message.params, "offset") {
        None -> error_response(state, message, "params carry no offset")
        Some(offset) -> #(
          state,
          [response_message(message.id, chain_json(document, offset))],
          False,
        )
      }
  }
}

fn chain_json(document: surface.Document, offset: Int) -> Json {
  json.preprocessed_array(
    list.map(surface.selection_chain(document, offset), fn(shard) {
      json.object([
        #("path", json.preprocessed_array(list.map(shard.path, json.int))),
        #(
          "span",
          json.preprocessed_array([
            json.int(shard.span.0),
            json.int(shard.span.1),
          ]),
        ),
      ])
    }),
  )
}

fn node_mode(state: State, message: Message) -> #(State, List(String), Bool) {
  case structural_document(state, message) {
    Error(reason) -> error_response(state, message, reason)
    Ok(#(_, document)) ->
      case
        int_field(message.params, "start"),
        int_field(message.params, "end")
      {
        Some(start), Some(end_) -> #(
          state,
          [
            response_message(
              message.id,
              json.object([
                #("node", json.bool(surface.is_node_at(document, start, end_))),
              ]),
            ),
          ],
          False,
        )
        _, _ -> error_response(state, message, "params carry start and end")
      }
  }
}

fn wrap_kinds(state: State, message: Message) -> #(State, List(String), Bool) {
  case structural_document(state, message) {
    Error(reason) -> error_response(state, message, reason)
    Ok(#(_, document)) ->
      case path_field(message.params) {
        None -> error_response(state, message, "params carry no path")
        Some(path) -> #(
          state,
          [
            response_message(
              message.id,
              json.object([
                #(
                  "kinds",
                  json.preprocessed_array(list.map(
                    surface.wrap_kinds(document, path),
                    kind_json,
                  )),
                ),
              ]),
            ),
          ],
          False,
        )
      }
  }
}

fn kind_json(info: surface.WrapKindInfo) -> Json {
  json.object([
    #("name", json.string(info.name)),
    #("applicable", json.bool(info.applicable)),
    #("reason", json.string(info.reason)),
  ])
}

fn wrap(state: State, message: Message) -> #(State, List(String), Bool) {
  case
    path_field(message.params),
    string_field(message.params, "kind"),
    string_field(message.params, "label")
  {
    Some(path), Some(kind), Some(label) ->
      transform(state, message, fn(document) {
        surface.wrap(document, path, kind, label)
      })
    _, _, _ ->
      error_response(state, message, "params carry path, kind and label")
  }
}

fn insert_sibling(
  state: State,
  message: Message,
) -> #(State, List(String), Bool) {
  case path_field(message.params) {
    None -> error_response(state, message, "params carry no path")
    Some(path) ->
      transform(state, message, fn(document) {
        surface.insert_sibling(document, path)
      })
  }
}

fn abstract(state: State, message: Message) -> #(State, List(String), Bool) {
  case path_field(message.params), string_field(message.params, "name") {
    Some(path), Some(name) ->
      transform(state, message, fn(document) {
        surface.abstract(document, path, name)
      })
    _, _ -> error_response(state, message, "params carry path and name")
  }
}

fn insert_member(
  state: State,
  message: Message,
) -> #(State, List(String), Bool) {
  case path_field(message.params), string_field(message.params, "label") {
    Some(path), Some(label) ->
      transform(state, message, fn(document) {
        surface.insert_member(document, path, label)
      })
    _, _ -> error_response(state, message, "params carry path and label")
  }
}

fn remove_member(
  state: State,
  message: Message,
) -> #(State, List(String), Bool) {
  case path_field(message.params) {
    None -> error_response(state, message, "params carry no path")
    Some(path) ->
      transform(state, message, fn(document) {
        surface.remove_member(document, path)
      })
  }
}

fn move_member(
  state: State,
  message: Message,
  delta: Int,
) -> #(State, List(String), Bool) {
  case path_field(message.params) {
    None -> error_response(state, message, "params carry no path")
    Some(path) ->
      transform(state, message, fn(document) {
        surface.move_member(document, path, delta)
      })
  }
}

fn applicable(state: State, message: Message) -> #(State, List(String), Bool) {
  case structural_document(state, message) {
    Error(reason) -> error_response(state, message, reason)
    Ok(#(_, document)) ->
      case path_field(message.params) {
        None -> error_response(state, message, "params carry no path")
        Some(path) -> #(
          state,
          [
            response_message(
              message.id,
              json.object([
                #(
                  "actions",
                  json.preprocessed_array(list.map(
                    surface.applicable(document, path),
                    action_json,
                  )),
                ),
              ]),
            ),
          ],
          False,
        )
      }
  }
}

fn action_json(action: surface.Action) -> Json {
  json.object([
    #("id", json.string(action.id)),
    #("title", json.string(action.title)),
    #("keybinding", case action.keybinding {
      Some(key) -> json.string(key)
      None -> json.null()
    }),
    #("enabled", json.bool(action.enabled)),
    #("reason", json.string(action.reason)),
  ])
}

// ---------------------------------------------------------------------
// Diagnostics: the pipeline's failures in LSP shape.
// ---------------------------------------------------------------------

fn diagnostics_message(uri: String, text: String) -> String {
  publish(uri, diagnostics_json(text))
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

fn diagnostics_json(text: String) -> List(Json) {
  case pipeline.parse_stage(text) {
    Ok(_program) ->
      case pipeline.elaborate_stage(text) {
        Ok(_) -> []
        Error(pipeline.CheckError(message)) -> [
          diagnostic_json(text, 0, 0, message),
        ]
        // parse_stage already succeeded; elaborate re-parses, so a parse
        // error here is unreachable in practice.
        Error(pipeline.ParseError(message)) -> parse_error_json(text, message)
      }
    Error(pipeline.ParseError(message)) -> parse_error_json(text, message)
    Error(pipeline.CheckError(message)) -> [
      diagnostic_json(text, 0, 0, message),
    ]
  }
}

fn parse_error_json(text: String, message: String) -> List(Json) {
  case seq_diagnostics.span_of(message) {
    [start, end_] -> [
      diagnostic_json(text, start, end_, message),
    ]
    _ -> [diagnostic_json(text, 0, 0, message)]
  }
}

/// One diagnostic: severity 1 (error), source "seq", range from the
/// byte offsets (clamped to the source), 0-based line/character.
fn diagnostic_json(
  text: String,
  start: Int,
  end_: Int,
  message: String,
) -> Json {
  json.object([
    #("range", range_json(text, start, end_)),
    #("severity", json.int(1)),
    #("source", json.string("seq")),
    #("message", json.string(message)),
  ])
}

fn range_json(text: String, start: Int, end_: Int) -> Json {
  let start = clamp_offset(text, start)
  let end_ = clamp_offset(text, int.max(start, end_))
  json.object([
    #("start", position_json(text, start)),
    #("end", position_json(text, end_)),
  ])
}

fn position_json(text: String, offset: Int) -> Json {
  let #(line, character) = position_of(text, clamp_offset(text, offset))
  json.object([
    #("line", json.int(line)),
    #("character", json.int(character)),
  ])
}

/// 0-based (line, character) for a byte offset, from the CLI's 1-based
/// helpers.
fn position_of(text: String, offset: Int) -> #(Int, Int) {
  #(
    seq_diagnostics.line_of(text, offset) - 1,
    seq_diagnostics.column_of(text, offset) - 1,
  )
}

fn clamp_offset(text: String, offset: Int) -> Int {
  case offset < 0 {
    True -> 0
    False -> int.min(offset, bit_array.byte_size(bit_array.from_string(text)))
  }
}

// ---------------------------------------------------------------------
// Inlay hints from the surface AST's annotations.
// ---------------------------------------------------------------------

fn inlay_hints_json(text: String) -> Json {
  let hints = case pipeline.parse_stage(text) {
    Ok(ast.Program(main:, ..)) ->
      case lexer.tokenize(text) {
        Ok(tokens) -> expr_hints(text, tokens, main, [])
        Error(_) -> []
      }
    Error(_) -> []
  }
  json.preprocessed_array(hints)
}

/// AST spans are token indices (`seq/parser.span_of`), not byte
/// offsets: resolve a span's exclusive end to a byte offset - the
/// start of the next token, or the end of the source.
/// Resolve an expression's span end to a byte offset. The AST mixes
/// two conventions: leaves (literals, variables, bare constructors)
/// carry the lexer's byte span, composites carry token indices from
/// `seq/parser.span_of` - a token index resolves to the start of the
/// next token, or the end of the source.
fn byte_offset_of_span_end(
  tokens: List(lexer.Token),
  text: String,
  expr: ast.Expr,
) -> Int {
  let span = span_of(expr)
  case expr {
    ast.IntLit(..) -> span.end
    ast.StrLit(..) -> span.end
    ast.BoolLit(..) -> span.end
    ast.UnitLit(..) -> span.end
    ast.Var(..) -> span.end
    ast.CtorLit(..) -> span.end
    _ ->
      case token_at(tokens, span.end) {
        Ok(token) -> token_start(token)
        Error(_) -> bit_array.byte_size(bit_array.from_string(text))
      }
  }
}

fn byte_offset_of_token_start(tokens: List(lexer.Token), index: Int) -> Int {
  case token_at(tokens, index) {
    Ok(token) -> token_start(token)
    Error(_) -> 0
  }
}

/// Indexed access this stdlib version lacks: `list.get`.
fn token_at(tokens: List(lexer.Token), index: Int) -> Result(lexer.Token, Nil) {
  case list.drop(tokens, index) {
    [first, ..] -> Ok(first)
    [] -> Error(Nil)
  }
}

fn token_start(token: lexer.Token) -> Int {
  case token {
    lexer.Ident(span:, ..) -> span.start
    lexer.IntLit(span:, ..) -> span.start
    lexer.StrLit(span:, ..) -> span.start
    lexer.Sym(span:, ..) -> span.start
    lexer.Eof(span:) -> span.start
  }
}

fn hint_json(text: String, offset: Int, label: String) -> Json {
  json.object([
    #("position", position_json(text, offset)),
    #("label", json.string(label)),
    #("paddingLeft", json.bool(True)),
  ])
}

fn ty_string(ty: ast.Ty) -> String {
  case ty {
    ast.TInt -> "Int"
    ast.TStr -> "String"
    ast.TBool -> "Bool"
    ast.TUnit -> "Unit"
    ast.TVar(name) -> name
    ast.TFun(from, to) -> ty_string(from) <> " -> " <> ty_string(to)
    ast.TRec(fields) ->
      "{ "
      <> string.join(
        list.map(fields, fn(field) { field.0 <> ": " <> ty_string(field.1) }),
        ", ",
      )
      <> " }"
    ast.TData(name) -> name
    ast.TCodata(name) -> name
    ast.TForeign(name) -> name
    ast.TList(elem:) -> "[" <> ty_string(elem) <> "]"
  }
}

/// Every surface expression carries a byte span; `Expr` is a sum type,
/// so the span is extracted by matching, not by field access.
fn span_of(expr: ast.Expr) -> ast.Span {
  case expr {
    ast.IntLit(span:, ..) -> span
    ast.StrLit(span:, ..) -> span
    ast.BoolLit(span:, ..) -> span
    ast.UnitLit(span:) -> span
    ast.Var(span:, ..) -> span
    ast.Fn(span:, ..) -> span
    ast.Apply(span:, ..) -> span
    ast.Let(span:, ..) -> span
    ast.If(span:, ..) -> span
    ast.Case(span:, ..) -> span
    ast.RecordLit(span:, ..) -> span
    ast.Select(span:, ..) -> span
    ast.CodataLit(span:, ..) -> span
    ast.CtorLit(span:, ..) -> span
    ast.WithCap(span:, ..) -> span
    ast.RecordUpdate(span:, ..) -> span
    ast.ListLit(span:, ..) -> span
    ast.Builtin(span:, ..) -> span
    ast.ContentRef(span:, ..) -> span
  }
}

/// Pre-order walk over the parsed program. Hints:
///   - `let x: T = v; ...` - ": T" at the end of the value span (the
///     value's type is the annotation, by the checker's contract).
///   - `with cap: T = handler do ...` - ": T" at the end of the handler.
///   - `fn ...` - the full signature at the declaration's start.
/// A document that does not parse gets no hints, never an error.
fn expr_hints(
  text: String,
  tokens: List(lexer.Token),
  expr: ast.Expr,
  hints: List(Json),
) -> List(Json) {
  let hints = case expr {
    ast.Let(
      name: _,
      linear: _,
      ty: Some(ty),
      value: value,
      body: _,
      span: _,
      ..,
    ) -> [
      hint_json(
        text,
        byte_offset_of_span_end(tokens, text, value),
        ": " <> ty_string(ty),
      ),
      ..hints
    ]
    ast.Let(..) -> hints
    ast.WithCap(name: _, ty: ty, handler: handler, body: _, span: _) -> [
      hint_json(
        text,
        byte_offset_of_span_end(tokens, text, handler),
        ": " <> ty_string(ty),
      ),
      ..hints
    ]
    ast.Fn(params: params, ret: Some(ret), span: span, ..) -> [
      hint_json(
        text,
        byte_offset_of_token_start(tokens, span.start),
        ": ("
          <> string.join(
          list.map(params, fn(param) { param.0 <> ": " <> ty_string(param.1) }),
          ", ",
        )
          <> ") -> "
          <> ty_string(ret),
      ),
      ..hints
    ]
    ast.Fn(..) -> hints
    _ -> hints
  }
  expr_hints_children(text, tokens, expr, hints)
}

fn expr_hints_children(
  text: String,
  tokens: List(lexer.Token),
  expr: ast.Expr,
  hints: List(Json),
) -> List(Json) {
  let children = case expr {
    ast.Fn(body:, ..) -> [body]
    ast.Apply(func:, args:, span: _) -> [func, ..args]
    ast.Let(value:, body:, ..) -> [value, body]
    ast.If(cond:, then:, else_:, ..) -> [cond, then, else_]
    ast.Case(scrut:, arms:, else_:, ..) -> [
      scrut,
      ..list.map(arms, fn(arm) { arm.body })
      |> fn(bodies) {
        case else_ {
          Some(e) -> list.append(bodies, [e])
          None -> bodies
        }
      }
    ]
    ast.RecordUpdate(fields:, base:, ..) ->
      list.append(list.map(fields, fn(field) { field.1 }), [base])
    ast.ListLit(elements:, ..) ->
      list.map(elements, fn(elem) {
        case elem {
          ast.Elem(expr:) | ast.Spread(expr:) -> expr
        }
      })
    ast.RecordLit(fields:, ..) -> list.map(fields, fn(field) { field.1 })
    ast.Select(expr:, ..) -> [expr]
    ast.CodataLit(methods:, ..) -> list.map(methods, fn(method) { method.1 })
    ast.CtorLit(arg:, ..) ->
      case arg {
        Some(inner) -> [inner]
        None -> []
      }
    ast.WithCap(handler:, body:, ..) -> [handler, body]
    ast.Builtin(_, args:, ..) -> args
    _ -> []
  }
  list.fold(children, hints, fn(acc, child) {
    expr_hints(text, tokens, child, acc)
  })
}

// ---------------------------------------------------------------------
// JSON-RPC plumbing.
// ---------------------------------------------------------------------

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

fn changed_text_of(params: Dynamic) -> Option(String) {
  // Full sync (textDocumentSync 1): contentChanges carries exactly one
  // element, the whole document; the first is the document.
  let change_decoder =
    decode.then(decode.at(["text"], decode.string), fn(text) {
      decode.success(text)
    })
  let decoder =
    decode.then(
      decode.at(["contentChanges"], decode.list(change_decoder)),
      fn(changes) {
        case changes {
          [first, ..] -> decode.success(first)
          [] -> decode.failure("", "no content changes")
        }
      },
    )
  run_to_option(decode.run(params, decoder))
}

fn run_to_option(value: Result(a, List(decode.DecodeError))) -> Option(a) {
  case value {
    Ok(inner) -> Some(inner)
    Error(_) -> None
  }
}
