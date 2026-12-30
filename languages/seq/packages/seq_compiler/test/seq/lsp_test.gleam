import gleam/bit_array
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/string
import gleeunit
import seq/lsp

pub fn main() {
  gleeunit.main()
}

const uri = "file:///tmp/test.seq"

/// Frame a JSON-RPC message the way a client sends it.
fn send(message: String) -> String {
  "Content-Length: "
  <> int.to_string(bit_array.byte_size(bit_array.from_string(message)))
  <> "\r\n\r\n"
  <> message
}

fn initialize_message() -> String {
  "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{}}"
}

fn open_message(id: Int, text: String) -> String {
  "{\"jsonrpc\":\"2.0\",\"id\":"
  <> int.to_string(id)
  <> ",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":"
  <> "\""
  <> uri
  <> "\",\"languageId\":\"seq\",\"version\":1,\"text\":"
  <> json.to_string(json.string(text))
  <> "}}}"
}

fn hint_message(id: Int) -> String {
  "{\"jsonrpc\":\"2.0\",\"id\":"
  <> int.to_string(id)
  <> ",\"method\":\"textDocument/inlayHint\",\"params\":{\"textDocument\":{\"uri\":"
  <> "\""
  <> uri
  <> "\"},\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":0}}}}"
}

fn handle_all(
  state: lsp.State,
  messages: List(String),
) -> #(lsp.State, List(String)) {
  list_fold(messages, state, [])
}

fn list_fold(
  messages: List(String),
  state: lsp.State,
  responses: List(String),
) -> #(lsp.State, List(String)) {
  case messages {
    [] -> #(state, responses)
    [message, ..rest] -> {
      let #(state, new_responses, _stop) = lsp.handle(state, message)
      list_fold(rest, state, list.append(responses, new_responses))
    }
  }
}

pub fn initialize_answers_capabilities_test() {
  let #(state, responses) = handle_all(lsp.initial(), [initialize_message()])
  let _ = state
  case responses {
    [response] -> {
      case json.parse(response, decode.dynamic) {
        Ok(_) -> Nil
        Error(_) -> panic as "initialize response is not JSON"
      }
      case string.contains(response, "\"textDocumentSync\":1") {
        True -> Nil
        False -> panic as "initialize result lacks full sync"
      }
      case string.contains(response, "\"inlayHintProvider\"") {
        True -> Nil
        False -> panic as "initialize result lacks inlay hints"
      }
    }
    _ -> panic as "initialize must answer exactly one message"
  }
}

pub fn frame_all_splits_messages_test() {
  let buffer =
    send(initialize_message())
    <> send("{\"jsonrpc\":\"2.0\",\"method\":\"initialized\",\"params\":{}}")
    <> "partial"
  case lsp.frame_all(buffer) {
    Ok(#(messages, rest)) -> {
      case messages {
        [first, _second] -> {
          case string.contains(first, "initialize") {
            True -> Nil
            False -> panic as "first frame is not initialize"
          }
        }
        _ -> panic as "expected two complete frames"
      }
      case rest {
        "partial" -> Nil
        _ -> panic as "remainder must be the partial frame"
      }
    }
    Error(reason) -> panic as { "frame_all failed: " <> reason }
  }
}

pub fn did_open_clean_document_publishes_no_diagnostics_test() {
  let #(state, responses) =
    handle_all(lsp.initial(), [
      initialize_message(),
      open_message(
        2,
        "let infixl 7 mul = (a: Int, b: Int): Int -> { !int_multiply(a, b) }\nlet infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 1 add 2\n x mul 10",
      ),
    ])
  let _ = state
  case responses {
    [_initialize, publish] -> {
      case string.contains(publish, "publishDiagnostics") {
        True -> Nil
        False -> panic as "didOpen must publish diagnostics"
      }
      case string.contains(publish, "\"diagnostics\":[]") {
        True -> Nil
        False -> panic as "clean document must have no diagnostics"
      }
    }
    _ -> panic as "expected initialize + publishDiagnostics"
  }
}

pub fn did_open_parse_error_reports_span_test() {
  let text = "let x: Int = ;"
  let #(state, responses) =
    handle_all(lsp.initial(), [initialize_message(), open_message(2, text)])
  let _ = state
  case responses {
    [_initialize, publish] -> {
      case string.contains(publish, "unexpected ; at 13..14") {
        True -> Nil
        False -> panic as "diagnostic must carry the parser message"
      }
      // Span 13..14 on a one-line document: 0-based line 0, characters 13..14.
      case
        string.contains(
          publish,
          "\"start\":{\"line\":0,\"character\":13},\"end\":{\"line\":0,\"character\":14}",
        )
      {
        True -> Nil
        False -> panic as "diagnostic range must be the blamed span"
      }
    }
    _ -> panic as "expected initialize + publishDiagnostics"
  }
}

pub fn did_open_check_error_reports_document_start_test() {
  let text = "missing"
  let #(state, responses) =
    handle_all(lsp.initial(), [initialize_message(), open_message(2, text)])
  let _ = state
  case responses {
    [_initialize, publish] -> {
      case string.contains(publish, "unbound variable missing") {
        True -> Nil
        False -> panic as "check error must be published"
      }
      case string.contains(publish, "\"character\":0") {
        True -> Nil
        False -> panic as "check error has no span; report at document start"
      }
    }
    _ -> panic as "expected initialize + publishDiagnostics"
  }
}

pub fn inlay_hints_for_let_and_fn_test() {
  // A `;` sequence is not a single expression in SEQ, so the two hint
  // shapes are checked on two documents.
  let let_text =
    "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 42\n let y: Int = x add 1\n y"
  let fn_text = "let f: Int -> Int = (a: Int): Int -> { a }\n f(1)"
  let #(state, responses) =
    handle_all(lsp.initial(), [
      initialize_message(),
      open_message(2, let_text),
      hint_message(3),
    ])
  let _ = state
  case responses {
    [_initialize, _publish, let_hints] -> {
      case string.contains(let_hints, ": Int") {
        True -> Nil
        False -> panic as "let binding must get a type hint"
      }
    }
    _ -> panic as "expected initialize + publish + inlayHint result"
  }
  let #(state, fn_responses) =
    handle_all(lsp.initial(), [
      initialize_message(),
      open_message(2, fn_text),
      hint_message(3),
    ])
  let _ = state
  case fn_responses {
    [_initialize, _publish, fn_hints] -> {
      case string.contains(fn_hints, "(a: Int) -> Int") {
        True -> Nil
        False -> panic as "fn must get a signature hint"
      }
    }
    _ -> panic as "expected initialize + publish + inlayHint result"
  }
}

pub fn inlay_hint_for_unknown_document_is_error_test() {
  let #(state, responses) = handle_all(lsp.initial(), [hint_message(1)])
  let _ = state
  case responses {
    [response] -> {
      case string.contains(response, "document is not open") {
        True -> Nil
        False -> panic as "unknown document must error, not invent hints"
      }
    }
    _ -> panic as "expected one error response"
  }
}

pub fn unknown_method_is_method_not_found_test() {
  let #(state, responses) =
    handle_all(lsp.initial(), [
      "{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"seq/nope\",\"params\":{}}",
    ])
  let _ = state
  case responses {
    [response] -> {
      case string.contains(response, "\"code\":-32601") {
        True -> Nil
        False -> panic as "unknown method must be -32601"
      }
    }
    _ -> panic as "expected one error response"
  }
}

pub fn exit_stops_the_server_test() {
  let #(state, _responses) =
    handle_all(lsp.initial(), ["{\"jsonrpc\":\"2.0\",\"method\":\"exit\"}"])
  let _ = state
  case lsp.handle(lsp.initial(), "{\"jsonrpc\":\"2.0\",\"method\":\"exit\"}") {
    #(_, _, True) -> Nil
    _ -> panic as "exit must set stop"
  }
}

// ---------------------------------------------------------------------
// Structural requests (seq/*): the editor's grout surface.
// ---------------------------------------------------------------------

fn structural_message(id: Int, method: String, params: String) -> String {
  "{\"jsonrpc\":\"2.0\",\"id\":"
  <> int.to_string(id)
  <> ",\"method\":\""
  <> method
  <> "\",\"params\":{\"textDocument\":{\"uri\":\""
  <> uri
  <> "\"},"
  <> params
  <> "}}"
}

/// Open the document, then run one structural request; return the
/// request's response (the last message).
fn run_structural(text: String, method: String, params: String) -> String {
  let #(state, responses) =
    handle_all(lsp.initial(), [
      initialize_message(),
      open_message(2, text),
      structural_message(3, method, params),
    ])
  let _ = state
  case list.last(responses) {
    Ok(response) -> response
    Error(_) -> panic as "expected a response"
  }
}

pub fn select_node_answers_path_and_span_test() {
  // The infix declaration wraps main as a let, so the `1` of
  // `x add 1` sits at [1, 1, 1, 2] and occupies bytes 85..86.
  let response =
    run_structural(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1",
      "seq/selectNode",
      "\"offset\":85",
    )
  case string.contains(response, "\"path\":[1,1,1,2]") {
    True -> Nil
    False -> panic as { "innermost path missing: " <> response }
  }
  case string.contains(response, "\"span\":[85,86]") {
    True -> Nil
    False -> panic as { "literal span missing: " <> response }
  }
}

pub fn select_parent_and_child_walk_the_tree_test() {
  let parent =
    run_structural(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1",
      "seq/selectParent",
      "\"path\":[1,1,1]",
    )
  case string.contains(parent, "\"path\":[1,1]") {
    True -> Nil
    False -> panic as { "parent path missing: " <> parent }
  }
  let child =
    run_structural(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1",
      "seq/selectChild",
      "\"path\":[1,1],\"offset\":85",
    )
  case string.contains(child, "\"path\":[1,1,1]") {
    True -> Nil
    False -> panic as { "child path missing: " <> child }
  }
}

pub fn clear_returns_hole_text_test() {
  let response = run_structural("f(1, 2)", "seq/clear", "\"path\":[1,1]")
  case string.contains(response, "f(_, 2)") {
    True -> Nil
    False -> panic as { "clear text wrong: " <> response }
  }
}

pub fn selection_chain_answers_innermost_first_test() {
  // "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1": byte 85 is the `1`.
  let response =
    run_structural(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1",
      "seq/selectionChain",
      "\"offset\":85",
    )
  case string.contains(response, "\"path\":[1,1,1]") {
    True -> Nil
    False -> panic as { "innermost path missing: " <> response }
  }
  case string.contains(response, "\"path\":[1]") {
    True -> Nil
    False -> panic as { "outermost path missing: " <> response }
  }
}

pub fn node_mode_tests_exact_spans_test() {
  // The literal 5 occupies bytes 13..14.
  let yes =
    run_structural(
      "let x: Int = 5\n x",
      "seq/nodeMode",
      "\"start\":13,\"end\":14",
    )
  case string.contains(yes, "\"node\":true") {
    True -> Nil
    False -> panic as { "exact span must be a node: " <> yes }
  }
  let no =
    run_structural(
      "let x: Int = 5\n x",
      "seq/nodeMode",
      "\"start\":13,\"end\":15",
    )
  case string.contains(no, "\"node\":false") {
    True -> Nil
    False -> panic as { "wider span is not a node: " <> no }
  }
}

pub fn wrap_record_returns_text_test() {
  let response =
    run_structural(
      "add(1, 2)",
      "seq/wrap",
      "\"path\":[1],\"kind\":\"record\",\"label\":\"total\"",
    )
  case string.contains(response, "{ total: add(1, 2) }") {
    True -> Nil
    False -> panic as { "wrap must return the re-rendered text: " <> response }
  }
}

pub fn wrap_kinds_reports_membrane_conditional_let_test() {
  let response = run_structural("add(1, 2)", "seq/wrapKinds", "\"path\":[1]")
  case string.contains(response, "\"name\":\"record\"") {
    True -> Nil
    False -> panic as { "record kind missing: " <> response }
  }
  case string.contains(response, "no annotation gives the binding a type") {
    True -> Nil
    False -> panic as { "let refusal reason missing: " <> response }
  }
}

pub fn remove_member_refusal_is_json_rpc_error_test() {
  // The only argument of a call cannot be removed.
  let response = run_structural("f(1)", "seq/removeMember", "\"path\":[1,1]")
  case string.contains(response, "\"code\":-32602") {
    True -> Nil
    False -> panic as { "refusal must be -32602: " <> response }
  }
  case string.contains(response, "a call needs at least one argument") {
    True -> Nil
    False -> panic as { "refusal reason missing: " <> response }
  }
}

pub fn insert_member_and_move_return_text_test() {
  let inserted =
    run_structural(
      "{ a: 1 }",
      "seq/insertMember",
      "\"path\":[1],\"label\":\"b\"",
    )
  case string.contains(inserted, "{ a: 1, b: _ }") {
    True -> Nil
    False -> panic as { "insertMember text wrong: " <> inserted }
  }
  let moved = run_structural("f(1, 2, 3)", "seq/moveDown", "\"path\":[1,1]")
  case string.contains(moved, "f(2, 1, 3)") {
    True -> Nil
    False -> panic as { "moveDown text wrong: " <> moved }
  }
}

pub fn applicable_table_carries_actions_and_keybindings_test() {
  let response = run_structural("f(1, 2)", "seq/applicable", "\"path\":[1,1]")
  case string.contains(response, "\"id\":\"moveUp\"") {
    True -> Nil
    False -> panic as { "moveUp row missing: " <> response }
  }
  case string.contains(response, "ctrl+alt+shift+up") {
    True -> Nil
    False -> panic as { "moveUp keybinding missing: " <> response }
  }
  case
    string.contains(
      response,
      "\"id\":\"abstract\",\"title\":\"Abstract Selection to Let\",\"keybinding\":null",
    )
  {
    True -> Nil
    False -> panic as { "abstract row (unbound) missing: " <> response }
  }
}

fn change_message(id: Int, text: String) -> String {
  "{\"jsonrpc\":\"2.0\",\"id\":"
  <> int.to_string(id)
  <> ",\"method\":\"textDocument/didChange\",\"params\":{\"textDocument\":{\"uri\":"
  <> "\""
  <> uri
  <> "\"},\"contentChanges\":[{\"text\":"
  <> json.to_string(json.string(text))
  <> "}]}}"
}

pub fn edit_flow_chains_through_one_session_test() {
  // The LSP edit flow in one session: select a node, wrap it, feed the
  // server's own re-rendered text back as a full-sync didChange, then
  // ask for hints and a refusal on the edited document.
  let original =
    "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\n x add 1"
  // Root wrap: a record at program top has no expected type, so the
  // edit re-checks clean (wrapping an operand would be a genuine
  // type mismatch the diagnostics must report).
  let #(state, responses) =
    handle_all(lsp.initial(), [
      initialize_message(),
      open_message(2, original),
      structural_message(
        3,
        "seq/wrap",
        "\"path\":[1],\"kind\":\"record\",\"label\":\"total\"",
      ),
    ])
  case list.last(responses) {
    Ok(wrap) -> {
      // Rendering keeps the infix declaration and application; the
      // result must still parse and check clean, which is what the
      // didChange below proves. The response JSON escapes newlines, so the
      // expectation uses the escaped form.
      case
        string.contains(
          wrap,
          "{ total: let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\\nlet x: Int = 5\\nx add 1 }",
        )
      {
        True -> Nil
        False -> panic as { "wrap text wrong: " <> wrap }
      }
      // Full sync with the returned text; the publish must be clean.
      let #(state, responses) =
        handle_all(state, [
          change_message(
            4,
            "{ total: let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 5\nx add 1 }",
          ),
          hint_message(5),
        ])
      let _ = state
      case responses {
        [publish, hints] -> {
          case string.contains(publish, "\"diagnostics\":[]") {
            True -> Nil
            False -> panic as { "own edit must re-check clean: " <> publish }
          }
          case string.contains(hints, ": Int") {
            True -> Nil
            False -> panic as { "hints on edited document missing: " <> hints }
          }
        }
        _ -> panic as "expected publish + hints after didChange"
      }
    }
    Error(_) -> panic as "expected a wrap response"
  }
}

pub fn structural_request_for_unknown_document_is_error_test() {
  let #(state, responses) =
    handle_all(lsp.initial(), [
      structural_message(3, "seq/removeMember", "\"path\":[1]"),
    ])
  let _ = state
  case responses {
    [response] -> {
      case string.contains(response, "document is not open") {
        True -> Nil
        False -> panic as { "unknown document must error: " <> response }
      }
    }
    _ -> panic as "expected one error response"
  }
}
