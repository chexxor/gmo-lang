//// The weave W1.1 gate, headless: a client that speaks the protocol to
//// `lsp.handle` directly - framing, initialize, didOpen/didChange/didClose,
//// publishDiagnostics, exit. The stdio shell adds no logic, so what is proven
//// here is what the server does; the demo harness (demo/lsp_client.cjs)
//// proves the same protocol over real stdio.

import eyg/cli/lsp
import eyg/parser/cst
import eyg/parser/selection
import eyg/parser/transform as eyg_transform
import gleam/dynamic/decode
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import simplifile

const clean_program = "let x = 5\nx"

const broken_program = "let x = "

const type_error_program = "let x = 5\nlet y = !int_add(x, \"2\")\ny"

const hint_program = "let x = 5\nlet y = !int_add(x, 3)\ny"

const imported_program =
  "let {list} = import \"../../../eyg_packages/standard/index.eyg.json\"\nlist"

// Weave W2.1 mirror programs: the corpus constructs the command-level
// property needs, hermetic per navigation-spec.md §4. `shared_program` is
// the 13_shared_list shape - one let-bound value feeding two positions, the
// anchor where the naive edit is ambiguous (lever L2.3).
const shared_program =
  "let items = [1, 2, 3]\nlet pair = {first: items, second: items}\npair"

const record_select_program =
  "let person = {name: \"Alice\", age: 30}\nlet name = person.name\n{name}"

fn frame(text: String) -> String {
  "Content-Length: "
  <> int.to_string(string.byte_size(text))
  <> "\r\n\r\n"
  <> text
}

fn did_open(uri: String, text: String) -> String {
  "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"textDocument\":{\"uri\":\""
  <> uri
  <> "\",\"languageId\":\"eyg\",\"version\":1,\"text\":\""
  <> text
  <> "\"}}}"
}

fn escaped(text: String) -> String {
  text
  |> string.replace("\\", "\\\\")
  |> string.replace("\n", "\\n")
  |> string.replace("\r", "\\r")
  |> string.replace("\"", "\\\"")
}

fn did_open_escaped(uri: String, text: String) -> String {
  did_open(uri, escaped(text))
}

fn did_change(uri: String, text: String) -> String {
  "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didChange\",\"params\":{\"textDocument\":{\"uri\":\""
  <> uri
  <> "\",\"version\":2},\"contentChanges\":[{\"text\":\""
  <> escaped(text)
  <> "\"}]}}"
}

pub fn frame_single_message_test() {
  let buffer = frame("{\"a\":1}")
  let assert Ok(#(messages, rest)) = lsp.frame_all(buffer)
  assert messages == ["{\"a\":1}"]
  assert rest == ""
}

pub fn frame_two_messages_one_chunk_test() {
  let buffer = frame("{\"a\":1}") <> frame("{\"b\":2}")
  let assert Ok(#(messages, rest)) = lsp.frame_all(buffer)
  assert messages == ["{\"a\":1}", "{\"b\":2}"]
  assert rest == ""
}

pub fn frame_partial_headers_test() {
  let buffer = "Content-Length: 7"
  let assert Ok(#(messages, rest)) = lsp.frame_all(buffer)
  assert messages == []
  assert rest == buffer
}

pub fn frame_partial_body_test() {
  let buffer = "Content-Length: 20\r\n\r\n{\"a\":1}"
  let assert Ok(#(messages, rest)) = lsp.frame_all(buffer)
  assert messages == []
  assert rest == buffer
}

pub fn frame_missing_content_length_test() {
  let assert Error(_) = lsp.frame_all("GET / HTTP/1.1\r\n\r\n")
}

pub fn initialize_test() {
  let message =
    "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{}}"
  let #(_state, responses, stop) = lsp.handle(lsp.initial(), message)
  assert stop == False
  assert list.length(responses) == 1
  let response = list.first(responses) |> result_unwrap_or("")
  assert string.contains(response, "\"id\":1")
  assert string.contains(response, "\"textDocumentSync\":1")
  assert string.contains(response, "\"positionEncoding\":\"utf-16\"")
  assert string.contains(response, "inlayHintProvider")
}

pub fn did_open_clean_program_test() {
  let uri = "file:///tmp/clean.eyg"
  let message = did_open_escaped(uri, clean_program)
  let #(_state, responses, stop) = lsp.handle(lsp.initial(), message)
  assert stop == False
  assert list.length(responses) == 1
  let response = list.first(responses) |> result_unwrap_or("")
  assert string.contains(response, "textDocument/publishDiagnostics")
  assert string.contains(response, uri)
  // A clean program publishes an empty diagnostics list, not silence.
  assert string.contains(response, "\"diagnostics\":[]")
}

pub fn did_open_broken_program_test() {
  let uri = "file:///tmp/broken.eyg"
  let message = did_open_escaped(uri, broken_program)
  let #(_, responses, _) = lsp.handle(lsp.initial(), message)
  let response = list.first(responses) |> result_unwrap_or("")
  assert string.contains(response, "\"severity\":1")
  assert string.contains(response, "\"source\":\"eyg\"")
  // The parse failure is positioned, and the range starts at line 0.
  assert string.contains(response, "\"line\":0")
  assert string.contains(response, "\"diagnostics\":[]") == False
}

pub fn did_change_replaces_diagnostics_test() {
  let uri = "file:///tmp/changing.eyg"
  let #(state_after_open, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let #(_, responses, _) =
    lsp.handle(state_after_open, did_change(uri, broken_program))
  let response = list.first(responses) |> result_unwrap_or("")
  assert string.contains(response, "\"severity\":1")
}

pub fn did_close_clears_test() {
  let uri = "file:///tmp/closing.eyg"
  let open = did_open_escaped(uri, broken_program)
  let #(state_after_open, _, _) = lsp.handle(lsp.initial(), open)
  let close =
    "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didClose\",\"params\":{\"textDocument\":{\"uri\":\""
  let close = close <> uri <> "\"}}}"
  let #(_, responses, _) = lsp.handle(state_after_open, close)
  let response = list.first(responses) |> result_unwrap_or("")
  assert string.contains(response, "\"diagnostics\":[]")
}

pub fn unknown_method_test() {
  let message = "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"eyg/nope\"}"
  let #(_, responses, _) = lsp.handle(lsp.initial(), message)
  let response = list.first(responses) |> result_unwrap_or("")
  assert string.contains(response, "\"code\":-32601")
}

pub fn shutdown_returns_null_test() {
  let message = "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"shutdown\"}"
  let #(_, responses, _) = lsp.handle(lsp.initial(), message)
  let response = list.first(responses) |> result_unwrap_or("")
  assert string.contains(response, "\"result\":null")
}

pub fn did_open_type_error_test() {
  let uri = "file:///tmp/typed.eyg"
  let message = did_open_escaped(uri, type_error_program)
  let #(_, responses, _) = lsp.handle(lsp.initial(), message)
  let response = list.first(responses) |> result_unwrap_or("")
  // The checker's own words, in the LSP shape: a positioned severity-1
  // diagnostic whose message is the type mismatch.
  assert string.contains(response, "\"severity\":1")
  assert string.contains(response, "type mismatch")
  assert string.contains(response, "\"source\":\"eyg\"")
}

pub fn imported_program_keeps_parse_diagnostics_test() {
  // The recorded Lookup boundary: an import the pure context cannot resolve
  // stops the checker, and the document keeps parse diagnostics only - no
  // type errors are invented, and the document is not refused. The W3.9
  // file tier adds its own advisory for the import - the target is not on
  // disk where the document lives - which is the file tier's report, not
  // the checker's: the boundary is about type errors.
  let uri = "file:///tmp/imported.eyg"
  let message = did_open_escaped(uri, imported_program)
  let #(_, responses, _) = lsp.handle(lsp.initial(), message)
  let response = list.first(responses) |> result_unwrap_or("")
  assert string.contains(response, "does not exist on disk")
  assert string.contains(response, "\"severity\":2")
  // The checker still stops at Lookup: no type failure is invented.
  assert string.contains(response, "type mismatch") == False
  assert string.contains(response, "\"severity\":1") == False
}

pub fn exit_stops_test() {
  let message = "{\"jsonrpc\":\"2.0\",\"method\":\"exit\"}"
  let #(_, responses, stop) = lsp.handle(lsp.initial(), message)
  assert stop == True
  assert responses == []
}

// Weave W1.4: the structural-selection custom requests. Each response is
// cross-checked against the pure algebra the server computes over - the wire
// and the module cannot disagree without a test failing.

pub fn select_node_returns_the_innermost_node_test() {
  let uri = "file:///tmp/select.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let message = request(11, "eyg/selectNode", doc_params(uri, "\"offset\":8"))
  let #(_, responses, _) = lsp.handle(state, message)
  let response = result_unwrap_or(list.first(responses), "")
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(expected) = selection.select_at(parsed, 8)
  let assert Some(#(start, end)) = selection.span_at(parsed, expected)
  assert string.contains(response, "\"path\":" <> path_json(expected))
  assert string.contains(response, "\"span\":" <> span_json(start, end))
}

pub fn select_parent_and_child_round_trip_test() {
  let uri = "file:///tmp/round.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(inner) = selection.select_at(parsed, 8)
  // Grow: the parent of the landing, same shape over the wire.
  let parent_message =
    request(
      12,
      "eyg/selectParent",
      doc_params(uri, "\"path\":" <> path_json(inner)),
    )
  let #(state2, responses, _) = lsp.handle(state, parent_message)
  let parent_response = result_unwrap_or(list.first(responses), "")
  let parent = selection.expand(inner)
  let assert Some(#(p_start, p_end)) = selection.span_at(parsed, parent)
  assert string.contains(parent_response, "\"path\":" <> path_json(parent))
  assert string.contains(
    parent_response,
    "\"span\":" <> span_json(p_start, p_end),
  )
  // Shrink back at the same anchor: the anchored round trip, over the wire.
  let child_message =
    request(
      13,
      "eyg/selectChild",
      doc_params(uri, "\"path\":" <> path_json(parent) <> ",\"offset\":8"),
    )
  let #(_, child_responses, _) = lsp.handle(state2, child_message)
  let child_response = result_unwrap_or(list.first(child_responses), "")
  assert string.contains(child_response, "\"path\":" <> path_json(inner))
}

pub fn expand_selection_encloses_a_range_test() {
  let uri = "file:///tmp/expand.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let message =
    request(14, "eyg/expandSelection", doc_params(uri, "\"start\":0,\"end\":9"))
  let #(_, responses, _) = lsp.handle(state, message)
  let response = result_unwrap_or(list.first(responses), "")
  let assert Some(enclosed) = selection.enclosing(parsed, 0, 9)
  let assert Some(#(start, end)) = selection.span_at(parsed, enclosed)
  assert start <= 0
  assert 9 <= end
  assert string.contains(response, "\"path\":" <> path_json(enclosed))
}

// Weave M3 (W3.1): the selection chain the adapter's SelectionRange
// provider builds VS Code's expand-selection from. Same cross-check
// discipline as the W1.4 family: the chain is the landing plus its
// ancestors, recomputed here with the pure module over the wire.

pub fn selection_chain_returns_ancestors_innermost_first_test() {
  let uri = "file:///tmp/chain.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let message =
    request(19, "eyg/selectionChain", doc_params(uri, "\"offset\":8"))
  let #(_, responses, _) = lsp.handle(state, message)
  let response = result_unwrap_or(list.first(responses), "")
  let assert Ok(chain) = json.parse(response, chain_decoder())
  // Recomputed with the pure module: the landing, then every ancestor, up
  // to the root where expand is its own fixed point.
  let assert Some(landing) = selection.select_at(parsed, 8)
  let expected = chain_walk(landing)
  assert list.map(chain, fn(entry) { entry.0 }) == expected
  // Every entry's span is the module's span for that path.
  list.each(list.zip(chain, expected), fn(pair) {
    let #(entry, path) = pair
    let assert Some(#(start, end)) = selection.span_at(parsed, path)
    assert entry.1 == [start, end]
  })
  // The chain ends at the root, and the root is its own parent: no more.
  let assert Ok(root_path) = list.last(expected)
  assert root_path == []
}

pub fn selection_chain_rejects_a_bad_offset_test() {
  let uri = "file:///tmp/chain_oor.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let #(_, response) =
    wire_request(state, uri, 20, "eyg/selectionChain", "\"offset\":9999")
  assert string.contains(response, "\"code\":-32602")
  assert string.contains(response, "outside the document") == True
}

/// The chain walk the test recomputes: the landing's path and every
/// ancestor above it, innermost first, stopping where expand stops.
fn chain_walk(path: selection.Path) -> List(selection.Path) {
  let parent = selection.expand(path)
  case parent == path {
    True -> [path]
    False -> [path, ..chain_walk(parent)]
  }
}

fn chain_decoder() -> decode.Decoder(List(#(List(Int), List(Int)))) {
  decode.at(["result", "chain"], decode.list(chain_entry_decoder()))
}

fn chain_entry_decoder() -> decode.Decoder(#(List(Int), List(Int))) {
  decode.then(decode.at(["path"], decode.list(decode.int)), fn(path) {
    decode.map(decode.at(["span"], decode.list(decode.int)), fn(span) {
      #(path, span)
    })
  })
}

pub fn structural_requests_reject_bad_params_test() {
  // Unknown document.
  let message =
    request(
      15,
      "eyg/selectNode",
      doc_params("file:///tmp/nope.eyg", "\"offset\":0"),
    )
  let #(_, responses, _) = lsp.handle(lsp.initial(), message)
  let response = result_unwrap_or(list.first(responses), "")
  assert string.contains(response, "\"code\":-32602")
  // Out-of-range offset.
  let uri = "file:///tmp/oor.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let oor_message =
    request(16, "eyg/selectNode", doc_params(uri, "\"offset\":9999"))
  let #(_, oor_responses, _) = lsp.handle(state, oor_message)
  let oor_response = result_unwrap_or(list.first(oor_responses), "")
  assert string.contains(oor_response, "\"code\":-32602")
  assert string.contains(oor_response, "outside the document")
  // A path that does not exist.
  let parent_message =
    request(17, "eyg/selectParent", doc_params(uri, "\"path\":[99]"))
  let #(_, parent_responses, _) = lsp.handle(state, parent_message)
  let parent_response = result_unwrap_or(list.first(parent_responses), "")
  assert string.contains(parent_response, "\"code\":-32602")
  assert string.contains(parent_response, "does not exist")
}

pub fn structural_requests_need_a_parsable_document_test() {
  // Selection needs a CST; a broken document has none, and the refusal says
  // so instead of inventing a selection.
  let uri = "file:///tmp/broken_select.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, broken_program))
  let message = request(18, "eyg/selectNode", doc_params(uri, "\"offset\":0"))
  let #(_, responses, _) = lsp.handle(state, message)
  let response = result_unwrap_or(list.first(responses), "")
  assert string.contains(response, "\"code\":-32603")
}

// Weave W2.1: the command-level selection property - up-then-down = identity
// and no dead ends, through the request surface adapters actually use. The
// corpus-wide algebra proof lives in gleam_parser's corpus_selection_test
// (32/32 programs); this proves the four eyg/ requests implement that
// algebra, over mirror programs covering the corpus constructs including the
// shared-anchor shape. The source's M2 signal for weave - "does expand-shrink
// satisfy up then down = identity as a property test?" - is answered YES at
// both layers.

/// The cap on iterated cycles: one full chain costs depth(p) steps; a cycle
/// that does not converge inside the cap is a failure, not a skip.
const cycle_cap = 64

pub fn up_then_down_identity_through_requests_test() {
  let mirrors = [
    #("clean", clean_program),
    #("shared", shared_program),
    #("record", record_select_program),
  ]
  let results =
    list.map(mirrors, fn(mirror) { wire_cycle_mirror(mirror.0, mirror.1) })
  let failures = list.flatten(list.map(results, fn(result) { result.0 }))
  // The vacuity guard: a mirror with too few anchors would pass without
  // exercising the cycle. Every mirror here has several statement-level
  // positions, so the floor is a real check, not a formality.
  let thin =
    list.filter(results, fn(result) { result.1 < 3 })
    |> list.map(fn(result) { "mirror too thin: " <> int.to_string(result.1) })
  let anchors =
    list.fold(results, 0, fn(acc, result) { int.add(acc, result.1) })
  io.println(
    "weave W2.1: "
    <> int.to_string(list.length(mirrors))
    <> " mirror programs, "
    <> int.to_string(anchors)
    <> " anchors, up-then-down identity and no dead ends through the four requests",
  )
  list.each(failures, fn(failure) { io.println("weave W2.1: " <> failure) })
  assert thin == []
  assert failures == []
}

fn wire_cycle_mirror(
  program_name: String,
  program: String,
) -> #(List(String), Int) {
  let uri = "file:///tmp/w21_" <> program_name <> ".eyg"
  let #(state, _, _) = lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let assert Ok(parsed) = cst.parse(program)
  // The anchors: distinct span starts of nodes that hold a byte - the same
  // anchor definition the algebra test uses, deduplicated (the cycle is a
  // function of the offset alone).
  let anchors =
    selection.all_paths(parsed)
    |> list.filter_map(fn(path) {
      case selection.span_at(parsed, path) {
        Some(#(start, end)) if start < end -> Ok(start)
        _ -> Error(Nil)
      }
    })
    |> list.unique
  let failures =
    list.flatten(
      list.map(anchors, fn(anchor) {
        wire_cycle(state, uri, parsed, program_name, anchor)
      }),
    )
  #(failures, list.length(anchors))
}

/// One anchor through the request surface: selectNode lands; selectParent
/// grows the landing to the root in exactly depth steps with no dead end and
/// the root as its own parent; selectChild back at the anchor returns the
/// same landing. Every step is cross-checked against the pure algebra - the
/// wire and the module cannot disagree without a failure here.
fn wire_cycle(
  state: lsp.State,
  uri: String,
  parsed: cst.Cst,
  program_name: String,
  anchor: Int,
) -> List(String) {
  let prefix = program_name <> " anchor(" <> int.to_string(anchor) <> ")"

  // Down: the request's landing is the algebra's landing.
  let #(state, node_response) =
    wire_request(
      state,
      uri,
      100,
      "eyg/selectNode",
      "\"offset\":" <> int.to_string(anchor),
    )
  case response_path(node_response) {
    Error(_) -> [prefix <> " selectNode returned no path"]
    Ok(reached) ->
      case selection.select_at(parsed, anchor) {
        Some(expected) if expected != reached -> [
          prefix <> " selectNode disagrees with select_at",
        ]
        _ -> wire_cycle_up(state, uri, parsed, prefix, anchor, reached)
      }
  }
}

fn wire_cycle_up(
  state: lsp.State,
  uri: String,
  parsed: cst.Cst,
  prefix: String,
  anchor: Int,
  reached: List(Int),
) -> List(String) {
  // Up: grow one step at a time to the root; the root is a fixed point.
  let grown = grow_to_root(state, uri, prefix, reached, 0)
  case grown {
    Error(failure) -> [failure]
    Ok(#(state, steps)) ->
      case steps == list.length(reached) {
        False -> [
          prefix
          <> " reached the root in "
          <> int.to_string(steps)
          <> " steps, expected "
          <> int.to_string(list.length(reached)),
        ]
        True -> {
          let #(state, root_response) =
            wire_request(state, uri, 102, "eyg/selectParent", "\"path\":[]")
          case response_path(root_response) {
            Error(_) -> [prefix <> " selectParent at the root returned no path"]
            Ok(root) if root == [] ->
              wire_cycle_down(state, uri, parsed, prefix, anchor, reached)
            Ok(other) -> [
              prefix <> " the root is not its own parent: " <> path_label(other),
            ]
          }
        }
      }
  }
}

fn grow_to_root(
  state: lsp.State,
  uri: String,
  prefix: String,
  path: List(Int),
  steps: Int,
) -> Result(#(lsp.State, Int), String) {
  case path {
    [] -> Ok(#(state, steps))
    _ if steps >= cycle_cap ->
      Error(prefix <> " did not reach the root inside the cap")
    _ -> {
      let #(state, parent_response) =
        wire_request(
          state,
          uri,
          101,
          "eyg/selectParent",
          "\"path\":" <> path_json(path),
        )
      case response_path(parent_response) {
        Error(_) -> Error(prefix <> " selectParent returned no path")
        Ok(next) ->
          case selection.expand(path) {
            expanded if next != expanded ->
              Error(prefix <> " selectParent disagrees with expand")
            _ if next == path ->
              Error(prefix <> " selectParent dead-ended below the root")
            _ -> grow_to_root(state, uri, prefix, next, steps + 1)
          }
      }
    }
  }
}

fn wire_cycle_down(
  state: lsp.State,
  uri: String,
  parsed: cst.Cst,
  prefix: String,
  anchor: Int,
  reached: List(Int),
) -> List(String) {
  // Down: from the root, shrink at the anchor until the fixed point; the
  // fixed point is the landing selectNode returned (the anchored round trip,
  // through the wire).
  let landed =
    shrink_to_fixed_point(state, uri, parsed, prefix, anchor, [], [], 0)
  case landed {
    Error(failure) -> [failure]
    Ok(#(_, final)) if final != reached -> [
      prefix
      <> " the shrink chain ended at "
      <> path_label(final)
      <> ", selectNode landed at "
      <> path_label(reached),
    ]
    Ok(_) -> []
  }
}

fn shrink_to_fixed_point(
  state: lsp.State,
  uri: String,
  parsed: cst.Cst,
  prefix: String,
  anchor: Int,
  path: List(Int),
  seen: List(List(Int)),
  steps: Int,
) -> Result(#(lsp.State, List(Int)), String) {
  case steps >= cycle_cap {
    True -> Error(prefix <> " the shrink chain did not converge inside the cap")
    False ->
      case list.contains(seen, path) {
        True -> Error(prefix <> " the shrink chain revisited a path")
        False -> {
          let fields =
            "\"path\":"
            <> path_json(path)
            <> ",\"offset\":"
            <> int.to_string(anchor)
          let #(state, child_response) =
            wire_request(state, uri, 103, "eyg/selectChild", fields)
          case response_path(child_response) {
            Error(_) -> Error(prefix <> " selectChild returned no path")
            Ok(next) ->
              case selection.shrink(parsed, path, anchor) {
                expected if next != expected ->
                  Error(prefix <> " selectChild disagrees with shrink")
                _ ->
                  case next == path {
                    True -> Ok(#(state, next))
                    False ->
                      shrink_to_fixed_point(
                        state,
                        uri,
                        parsed,
                        prefix,
                        anchor,
                        next,
                        [path, ..seen],
                        steps + 1,
                      )
                  }
              }
          }
        }
      }
  }
}

fn wire_request(
  state: lsp.State,
  uri: String,
  id: Int,
  method: String,
  fields: String,
) -> #(lsp.State, String) {
  let #(state2, responses, _) =
    lsp.handle(state, request(id, method, doc_params(uri, fields)))
  #(state2, result_unwrap_or(list.first(responses), ""))
}

// Weave W2.2: the transformation requests. Each response is cross-checked
// against the pure transform module - the wire and the module cannot
// disagree without a test failing - and a refusal names the reason.

pub fn wrap_request_transforms_the_document_test() {
  let uri = "file:///tmp/w22_wrap.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  // The landing at offset 8 is the selection the adapter would hold.
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(
      state,
      uri,
      110,
      "eyg/wrap",
      "\"path\":" <> path_json(path) <> ",\"kind\":\"lambda\",\"label\":\"p\"",
    )
  let text = result_unwrap_or(response_text(response), "")
  // The wire and the module agree.
  let assert Ok(expected) =
    eyg_transform.wrap(clean_program, path, eyg_transform.WrapLambda, "p")
  assert text == expected
  // And the result is the expected document, round-tripping.
  assert text == "let x = (p) -> { 5 }\nx"
  let assert Ok(reparsed) = cst.parse(text)
  assert cst.render(reparsed) == text
}

pub fn abstract_request_binds_the_selection_test() {
  let uri = "file:///tmp/w22_abstract.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(
      state,
      uri,
      111,
      "eyg/abstract",
      "\"path\":" <> path_json(path) <> ",\"name\":\"sum\"",
    )
  let text = result_unwrap_or(response_text(response), "")
  let assert Ok(expected) = eyg_transform.abstract(clean_program, path, "sum")
  assert text == expected
  assert text == "let sum = 5\nlet x = sum\nx"
  let assert Ok(reparsed) = cst.parse(text)
  assert cst.render(reparsed) == text
}

pub fn transform_requests_refuse_and_say_why_test() {
  let uri = "file:///tmp/w22_refuse.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  // A path that does not exist.
  let #(state, response) =
    wire_request(
      state,
      uri,
      112,
      "eyg/wrap",
      "\"path\":[99],\"kind\":\"lambda\",\"label\":\"p\"",
    )
  assert string.contains(response, "\"code\":-32602")
  assert string.contains(response, "the path does not exist in the document")
    == True
  // An unknown wrap kind (the path is real, so the refusal is the kind).
  let #(state, response) =
    wire_request(
      state,
      uri,
      113,
      "eyg/wrap",
      "\"path\":" <> path_json(path) <> ",\"kind\":\"tuple\",\"label\":\"p\"",
    )
  assert string.contains(response, "\"code\":-32602")
  assert string.contains(response, "wrap kind must be") == True
  // A reserved name (navigation-spec.md finding F4).
  let #(state, response) =
    wire_request(
      state,
      uri,
      114,
      "eyg/abstract",
      "\"path\":" <> path_json(path) <> ",\"name\":\"handle\"",
    )
  assert string.contains(response, "\"code\":-32602")
  assert string.contains(response, "is reserved") == True
  // An unparseable document: no CST, no transformation (-32603).
  let #(state, _, _) = lsp.handle(state, did_open_escaped(uri, broken_program))
  let #(state, response) =
    wire_request(
      state,
      uri,
      115,
      "eyg/wrap",
      "\"path\":" <> path_json(path) <> ",\"kind\":\"lambda\",\"label\":\"p\"",
    )
  let _ = state
  assert string.contains(response, "\"code\":-32603")
}

// Weave M3 (W3.2-W3.4): clear, insertSibling and the kind picker's input.
// Same discipline as the W2.2 pair: cross-checked against the pure
// transform module, refusals say why.

pub fn clear_request_replaces_the_selection_test() {
  let uri = "file:///tmp/w32_clear.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(state, uri, 120, "eyg/clear", "\"path\":" <> path_json(path))
  let text = result_unwrap_or(response_text(response), "")
  let assert Ok(expected) = eyg_transform.clear(clean_program, path)
  assert text == expected
  assert text == "let x = todo\nx"
}

pub fn insert_sibling_request_holes_above_test() {
  let uri = "file:///tmp/w34_sibling.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(
      state,
      uri,
      121,
      "eyg/insertSibling",
      "\"path\":" <> path_json(path),
    )
  let text = result_unwrap_or(response_text(response), "")
  let assert Ok(expected) = eyg_transform.insert_sibling(clean_program, path)
  assert text == expected
  assert text == "let _ = todo\nlet x = 5\nx"
}

pub fn wrap_kinds_request_lists_every_kind_test() {
  let uri = "file:///tmp/w33_kinds.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(
      state,
      uri,
      122,
      "eyg/wrapKinds",
      "\"path\":" <> path_json(path),
    )
  // The structural answers cross-checked against the pure module: every
  // kind, its applicability and its reason agree.
  let assert Ok(entries) = eyg_transform.wrap_applicability(clean_program, path)
  let assert Ok(kinds) = json.parse(response, kinds_decoder())
  assert list.length(kinds) == list.length(entries)
  list.each(entries, fn(entry) {
    let assert Ok(wire) = list.find(kinds, fn(kind) { kind.0 == entry.name })
    assert wire.1 == entry.applicable
    assert wire.2 == entry.reason
    // A refusal never carries a type-check answer.
    case entry.applicable {
      False -> {
        assert wire.3 == None
        Nil
      }
      True -> Nil
    }
  })
  // The ordering rule: the classes 0,1,2,3 never decrease along the list.
  let classes = list.map(kinds, class_of)
  assert list.sort(classes, fn(a, b) { int.compare(a, b) }) == classes
}

pub fn m3_requests_refuse_and_say_why_test() {
  let uri = "file:///tmp/w32_refuse.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  // A path that does not exist.
  let #(state, response) =
    wire_request(state, uri, 123, "eyg/clear", "\"path\":[99]")
  assert string.contains(response, "\"code\":-32602")
  assert string.contains(response, "the path does not exist in the document")
    == True
  // wrapKinds without a path.
  let #(state, response) =
    wire_request(state, uri, 124, "eyg/wrapKinds", "\"label\":\"p\"")
  assert string.contains(response, "\"code\":-32602")
  assert string.contains(response, "wrapKinds takes a path") == True
  // insertSibling on an unparseable document: no CST (-32603).
  let #(state, _, _) = lsp.handle(state, did_open_escaped(uri, broken_program))
  let #(state, response) =
    wire_request(state, uri, 125, "eyg/insertSibling", "\"path\":[0]")
  assert string.contains(response, "\"code\":-32603")
  let _ = state
}

// Weave M3 (W3.5, W3.6): the chain tier - insertMember, removeMember,
// moveUp, moveDown. Same discipline as the floor: the wire and the pure
// transform module cannot disagree without a test failing, and a refusal
// names the reason.

const chain_list_program = "let xs = [1, 2]\nxs"

const chain_list3_program = "let xs = [1, 2, 3]\nxs"

const chain_record_program = "let r = {a: 1}\nr"

const chain_move_program = "let a = 1\nlet b = 2\nb"

const chain_dependent_program = "let a = 1\nlet b = a\nb"

pub fn insert_member_request_inserts_a_hole_test() {
  let uri = "file:///tmp/w35_insert.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, chain_list_program))
  // Offset 10 is the `1` member; cons ignores the label.
  let assert Ok(parsed) = cst.parse(chain_list_program)
  let assert Some(path) = selection.select_at(parsed, 10)
  let #(_, response) =
    wire_request(
      state,
      uri,
      126,
      "eyg/insertMember",
      "\"path\":" <> path_json(path) <> ",\"label\":\"\"",
    )
  let text = result_unwrap_or(response_text(response), "")
  let assert Ok(expected) =
    eyg_transform.insert_member(chain_list_program, path, "")
  assert text == expected
  assert text == "let xs = [1, todo, 2]\nxs"
}

pub fn insert_member_request_takes_a_label_test() {
  let uri = "file:///tmp/w35_insert_label.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, chain_record_program))
  // Offset 12 is the `1` of the record member; the label is the field name.
  let assert Ok(parsed) = cst.parse(chain_record_program)
  let assert Some(path) = selection.select_at(parsed, 12)
  let #(_, response) =
    wire_request(
      state,
      uri,
      127,
      "eyg/insertMember",
      "\"path\":" <> path_json(path) <> ",\"label\":\"b\"",
    )
  let text = result_unwrap_or(response_text(response), "")
  let assert Ok(expected) =
    eyg_transform.insert_member(chain_record_program, path, "b")
  assert text == expected
  assert text == "let r = {a: 1, b: todo}\nr"
}

pub fn remove_member_request_removes_the_member_test() {
  let uri = "file:///tmp/w35_remove.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, chain_list3_program))
  // Offset 10 is the head member; it takes the comma after it.
  let assert Ok(parsed) = cst.parse(chain_list3_program)
  let assert Some(path) = selection.select_at(parsed, 10)
  let #(_, response) =
    wire_request(
      state,
      uri,
      128,
      "eyg/removeMember",
      "\"path\":" <> path_json(path),
    )
  let text = result_unwrap_or(response_text(response), "")
  let assert Ok(expected) =
    eyg_transform.remove_member(chain_list3_program, path)
  assert text == expected
  assert text == "let xs = [ 2, 3]\nxs"
}

pub fn move_up_request_swaps_independent_bindings_test() {
  let uri = "file:///tmp/w36_move_up.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, chain_move_program))
  // Offset 18 is the `2` of the second binding.
  let assert Ok(parsed) = cst.parse(chain_move_program)
  let assert Some(path) = selection.select_at(parsed, 18)
  let #(_, response) =
    wire_request(state, uri, 129, "eyg/moveUp", "\"path\":" <> path_json(path))
  let text = result_unwrap_or(response_text(response), "")
  let assert Ok(expected) = eyg_transform.move_up(chain_move_program, path)
  assert text == expected
  assert text == "let b = 2\nlet a = 1\nb"
}

pub fn move_down_request_swaps_independent_bindings_test() {
  let uri = "file:///tmp/w36_move_down.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, chain_move_program))
  // Offset 8 is the `1` of the first binding.
  let assert Ok(parsed) = cst.parse(chain_move_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(
      state,
      uri,
      130,
      "eyg/moveDown",
      "\"path\":" <> path_json(path),
    )
  let text = result_unwrap_or(response_text(response), "")
  let assert Ok(expected) = eyg_transform.move_down(chain_move_program, path)
  assert text == expected
  assert text == "let b = 2\nlet a = 1\nb"
}

pub fn chain_requests_refuse_and_say_why_test() {
  let uri = "file:///tmp/w35_refuse.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, chain_list_program))
  // insertMember without a label.
  let #(state, response) =
    wire_request(state, uri, 131, "eyg/insertMember", "\"path\":[6]")
  assert string.contains(response, "\"code\":-32602")
  assert string.contains(response, "insertMember takes a path and a label")
    == True
  // removeMember on a path that does not exist.
  let #(state, response) =
    wire_request(state, uri, 132, "eyg/removeMember", "\"path\":[99]")
  assert string.contains(response, "\"code\":-32602")
  assert string.contains(response, "the path does not exist in the document")
    == True
  // moveUp of a binding that references the one it would jump over.
  let #(state, _, _) =
    lsp.handle(state, did_open_escaped(uri, chain_dependent_program))
  let assert Ok(parsed) = cst.parse(chain_dependent_program)
  let assert Some(path) = selection.select_at(parsed, 18)
  let #(state, response) =
    wire_request(state, uri, 133, "eyg/moveUp", "\"path\":" <> path_json(path))
  assert string.contains(response, "\"code\":-32602")
  assert string.contains(response, "cannot move: the binding references <a>")
    == True
  let _ = state
}

// Weave W3.7: the transform table over the wire, and the node-mode flag.

pub fn applicable_request_table_test() {
  let uri = "file:///tmp/w37_table.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, chain_list3_program))
  let assert Ok(parsed) = cst.parse(chain_list3_program)
  let assert Some(path) = selection.select_at(parsed, 10)
  let #(state, response) =
    wire_request(
      state,
      uri,
      140,
      "eyg/applicable",
      "\"path\":" <> path_json(path),
    )
  let actions = result_unwrap_or(json.parse(response, applicable_decoder()), [])
  // The command ids, in table order - the shared vocabulary.
  assert list.map(actions, fn(action) { action.0 })
    == [
      "selectNode",
      "selectParent",
      "selectChild",
      "wrap",
      "abstract",
      "clear",
      "insertSibling",
      "addImport",
      "insertMember",
      "removeMember",
      "moveUp",
      "moveDown",
      "installHandler",
      "performCall",
    ]
  // The baseline is enabled, and so is the chain surgery at a member.
  let assert Ok(parent) = action_by_id(actions, "selectParent")
  assert parent.3 == True
  let assert Ok(insert) = action_by_id(actions, "insertMember")
  assert insert.3 == True
  let assert Ok(remove) = action_by_id(actions, "removeMember")
  assert remove.3 == True
  // The presentation rides the table: title and keybinding.
  let assert Ok(wrap) = action_by_id(actions, "wrap")
  assert wrap.1 == "Wrap Selection..."
  assert wrap.2 == Some("ctrl+alt+w")
  // A single-let program: both moves refuse, each with its reason.
  let assert Ok(move_up) = action_by_id(actions, "moveUp")
  assert move_up.3 == False
  assert string.is_empty(move_up.4) == False
  let assert Ok(move_down) = action_by_id(actions, "moveDown")
  assert move_down.3 == False
  let _ = state
}

pub fn applicable_request_move_test() {
  // Independent bindings: moveUp at the second is enabled.
  let uri = "file:///tmp/w37_move.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, chain_move_program))
  let assert Ok(parsed) = cst.parse(chain_move_program)
  let assert Some(path_b) = selection.select_at(parsed, 18)
  let #(state, response) =
    wire_request(
      state,
      uri,
      141,
      "eyg/applicable",
      "\"path\":" <> path_json(path_b),
    )
  let actions = result_unwrap_or(json.parse(response, applicable_decoder()), [])
  let assert Ok(move_up) = action_by_id(actions, "moveUp")
  assert move_up.3 == True
  // Dependent bindings: moveUp at the mover refuses, and the table carries
  // the surgery's own reason.
  let #(state, _, _) =
    lsp.handle(state, did_open_escaped(uri, chain_dependent_program))
  let assert Ok(parsed_dep) = cst.parse(chain_dependent_program)
  let assert Some(path_dep) = selection.select_at(parsed_dep, 18)
  let #(state, response) =
    wire_request(
      state,
      uri,
      142,
      "eyg/applicable",
      "\"path\":" <> path_json(path_dep),
    )
  let actions = result_unwrap_or(json.parse(response, applicable_decoder()), [])
  let assert Ok(move_up) = action_by_id(actions, "moveUp")
  assert move_up.3 == False
  assert string.contains(move_up.4, "references <a>") == True
  let _ = state
}

pub fn node_mode_request_test() {
  let uri = "file:///tmp/w37_node_mode.eyg"
  let program = "let x = 5\nx"
  let #(state, _, _) = lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let assert Ok(parsed) = cst.parse(program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let assert Some(#(start, end)) = selection.span_at(parsed, path)
  // The exact node span: node mode.
  let #(state, response) =
    wire_request(
      state,
      uri,
      143,
      "eyg/nodeMode",
      "\"start\":" <> int.to_string(start) <> ",\"end\":" <> int.to_string(end),
    )
  assert json.parse(response, decode.at(["result", "node"], decode.bool))
    == Ok(True)
  // An empty range (the cursor) is never a node.
  let #(state, response) =
    wire_request(
      state,
      uri,
      144,
      "eyg/nodeMode",
      "\"start\":"
        <> int.to_string(start)
        <> ",\"end\":"
        <> int.to_string(start),
    )
  assert json.parse(response, decode.at(["result", "node"], decode.bool))
    == Ok(False)
  // A range larger than the node: not a match.
  let #(state, response) =
    wire_request(
      state,
      uri,
      145,
      "eyg/nodeMode",
      "\"start\":4,\"end\":" <> int.to_string(end),
    )
  assert json.parse(response, decode.at(["result", "node"], decode.bool))
    == Ok(False)
  let _ = state
}

// Weave M3 (W3.8): the effect surface on the wire - the two semantic
// surgeries, the label inventories the picker offers, and the two
// diagnostics the compiler won't give you, published by didOpen.

pub fn effect_labels_inventory_test() {
  let message = request(150, "eyg/effectLabels", "{}")
  let #(_, responses, _) = lsp.handle(lsp.initial(), message)
  let response = result_unwrap_or(list.first(responses), "")
  // The inventory is the computer harness's own surface: the labels the
  // pure checker seeds its context from.
  assert string.contains(response, "\"StandardOut\"") == True
  assert string.contains(response, "\"ReadFile\"") == True
  assert string.contains(response, "\"WriteFile\"") == True
  assert string.contains(response, "\"Fetch\"") == True
}

pub fn install_handler_request_test() {
  let uri = "file:///tmp/w38_install.eyg"
  let program = "let x = 5\nx"
  let #(state, _, _) = lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let assert Ok(parsed) = cst.parse(program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(
      state,
      uri,
      151,
      "eyg/installHandler",
      "\"path\":" <> path_json(path) <> ",\"label\":\"StandardOut\"",
    )
  let text = result_unwrap_or(response_text(response), "")
  // The wire and the module agree.
  let assert Ok(expected) =
    eyg_transform.install_handler(program, path, "StandardOut")
  assert text == expected
  assert text == "let x = handle StandardOut(todo, (_) -> { 5 })\nx"
  let assert Ok(reparsed) = cst.parse(text)
  assert cst.render(reparsed) == text
}

pub fn perform_call_request_test() {
  let uri = "file:///tmp/w38_perform.eyg"
  let program = "let x = 5\nx"
  let #(state, _, _) = lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let assert Ok(parsed) = cst.parse(program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(
      state,
      uri,
      152,
      "eyg/performCall",
      "\"path\":" <> path_json(path) <> ",\"label\":\"Log\"",
    )
  let text = result_unwrap_or(response_text(response), "")
  let assert Ok(expected) = eyg_transform.perform_call(program, path, "Log")
  assert text == expected
  assert text == "let x = perform Log(5)\nx"
  let assert Ok(reparsed) = cst.parse(text)
  assert cst.render(reparsed) == text
}

pub fn unhandled_effects_request_test() {
  let uri = "file:///tmp/w38_unhandled.eyg"
  let program = "let f = (_) -> { perform StandardOut(\"x\") }\nf"
  let #(state, _, _) = lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let assert Ok(parsed) = cst.parse(program)
  // The landing inside the perform: the enclosing function's row is the
  // picker's source.
  let assert Some(path) = selection.select_at(parsed, 17)
  let #(_, response) =
    wire_request(
      state,
      uri,
      153,
      "eyg/unhandledEffects",
      "\"path\":" <> path_json(path),
    )
  assert string.contains(response, "\"StandardOut\"") == True
}

pub fn effect_diagnostics_publish_test() {
  // D1: the top-level perform, published as an advisory (severity 2).
  let uri = "file:///tmp/w38_d1.eyg"
  let d1 = "let greeting = perform StandardOut(\"hi\")\ngreeting"
  let #(_, responses, _) = lsp.handle(lsp.initial(), did_open_escaped(uri, d1))
  let response = result_unwrap_or(list.first(responses), "")
  assert string.contains(response, "\"severity\":2") == True
  assert string.contains(response, "module's top level") == True
  assert string.contains(response, "StandardOut") == True
  // D2: the handler that does not cover.
  let uri2 = "file:///tmp/w38_d2.eyg"
  let d2 =
    "let f = (_) -> {\n"
    <> "  let covered = handle StandardOut(todo, (_) -> { 1 })\n"
    <> "  let stray = perform StandardOut(\"y\")\n"
    <> "  covered\n"
    <> "}\nf"
  let #(_, responses, _) = lsp.handle(lsp.initial(), did_open_escaped(uri2, d2))
  let response = result_unwrap_or(list.first(responses), "")
  assert string.contains(response, "\"severity\":2") == True
  assert string.contains(response, "does not cover") == True
}

// Weave W3.9: the file tier - the definition request, the add-import
// surgery, and the D3 import diagnostics. The definition tests own their
// fixtures: a target file is written before the request and removed after,
// so the disk answers the file tier's one question honestly.

pub fn definition_resolves_a_relative_import_test() {
  let target = "/tmp/eyg_w39_target.eyg"
  let assert Ok(_) = simplifile.write(target, "0\n")
  let uri = "file:///tmp/eyg_w39_main.eyg"
  let program = "let _ = import \"eyg_w39_target.eyg\"\n0"
  let #(state, _, _) = lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  // The offset lands inside the import's string: the innermost reference
  // holding it is the import itself.
  let #(_, response) =
    wire_request(state, uri, 160, "eyg/definition", "\"offset\":17")
  assert string.contains(
      response,
      "\"target\":\"file:///tmp/eyg_w39_target.eyg\"",
    )
    == True
  assert string.contains(response, "\"kind\":\"file\"") == True
  let _ = simplifile.delete(target)
}

pub fn definition_refuses_a_missing_target_test() {
  let uri = "file:///tmp/w39_missing_target.eyg"
  let program = "let _ = import \"eyg_w39_missing_xyz.eyg\"\n0"
  let #(state, _, _) = lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let #(_, response) =
    wire_request(state, uri, 161, "eyg/definition", "\"offset\":17")
  assert string.contains(response, "\"code\":-32602") == True
  assert string.contains(response, "does not exist on disk") == True
  assert string.contains(response, "eyg_w39_missing_xyz.eyg") == True
}

pub fn definition_refuses_a_non_file_document_test() {
  // A published module's document: the relative import has no file tier.
  let uri = "virtual://w39/published.eyg"
  let program = "let _ = import \"util.eyg\"\n0"
  let #(state, _, _) = lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let #(_, response) =
    wire_request(state, uri, 162, "eyg/definition", "\"offset\":17")
  assert string.contains(response, "\"code\":-32602") == True
  assert string.contains(response, "the document is not a file") == True
}

pub fn definition_refuses_a_node_naming_no_module_test() {
  let uri = "file:///tmp/w39_no_module.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let #(_, response) =
    wire_request(state, uri, 163, "eyg/definition", "\"offset\":8")
  assert string.contains(response, "\"code\":-32602") == True
  assert string.contains(response, "names no module") == True
}

pub fn add_import_request_test() {
  let uri = "file:///tmp/w39_import.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(
      state,
      uri,
      164,
      "eyg/addImport",
      "\"path\":" <> path_json(path) <> ",\"importPath\":\"util.eyg\"",
    )
  let text = result_unwrap_or(response_text(response), "")
  // The wire and the module agree.
  let assert Ok(expected) =
    eyg_transform.add_import(clean_program, path, "util.eyg")
  assert text == expected
  assert text == "let _ = import \"util.eyg\"\nlet x = 5\nx"
  let assert Ok(reparsed) = cst.parse(text)
  assert cst.render(reparsed) == text
}

pub fn add_import_refuses_an_empty_path_test() {
  let uri = "file:///tmp/w39_import_empty.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, clean_program))
  let assert Ok(parsed) = cst.parse(clean_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let #(_, response) =
    wire_request(
      state,
      uri,
      165,
      "eyg/addImport",
      "\"path\":" <> path_json(path) <> ",\"importPath\":\"\"",
    )
  assert string.contains(response, "\"code\":-32602") == True
  assert string.contains(response, "needs a path") == True
}

pub fn import_missing_target_diagnostic_test() {
  // D3's missing-target case: the document is a file, the candidate
  // resolves, the disk says no - an advisory at the import expression.
  let uri = "file:///tmp/w39_missing.eyg"
  let program = "let _ = import \"eyg_w39_missing_xyz.eyg\"\n0"
  let #(_, responses, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let response = result_unwrap_or(list.first(responses), "")
  assert string.contains(response, "\"severity\":2") == True
  assert string.contains(response, "does not exist on disk") == True
  assert string.contains(response, "eyg_w39_missing_xyz.eyg") == True
}

pub fn import_published_module_diagnostic_test() {
  // D3's published-module case: the document's uri is not a file, so the
  // relative import has no directory to resolve against.
  let uri = "virtual://w39/published.eyg"
  let program = "let _ = import \"util.eyg\"\n0"
  let #(_, responses, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let response = result_unwrap_or(list.first(responses), "")
  assert string.contains(response, "\"severity\":2") == True
  assert string.contains(response, "not a file") == True
}

pub fn import_on_disk_target_is_silent_test() {
  // An import whose target is on disk carries no diagnostic - D3 fires on
  // the failure, not on the import.
  let target = "/tmp/eyg_w39_silent_target.eyg"
  let assert Ok(_) = simplifile.write(target, "0\n")
  let uri = "file:///tmp/w39_silent.eyg"
  let program = "let _ = import \"eyg_w39_silent_target.eyg\"\n0"
  let #(_, responses, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, program))
  let response = result_unwrap_or(list.first(responses), "")
  assert string.contains(response, "\"diagnostics\":[]") == True
  let _ = simplifile.delete(target)
}

fn applicable_decoder() -> decode.Decoder(
  List(#(String, String, Option(String), Bool, String)),
) {
  decode.at(["result", "actions"], decode.list(applicable_entry_decoder()))
}

fn action_by_id(
  actions: List(#(String, String, Option(String), Bool, String)),
  id: String,
) -> Result(#(String, String, Option(String), Bool, String), Nil) {
  list.find(actions, fn(action) { action.0 == id })
}

fn applicable_entry_decoder() -> decode.Decoder(
  #(String, String, Option(String), Bool, String),
) {
  decode.then(decode.at(["id"], decode.string), fn(id) {
    decode.then(decode.at(["title"], decode.string), fn(title) {
      decode.then(
        decode.at(["keybinding"], decode.optional(decode.string)),
        fn(keybinding) {
          decode.then(decode.at(["enabled"], decode.bool), fn(enabled) {
            decode.map(decode.at(["reason"], decode.string), fn(reason) {
              #(id, title, keybinding, enabled, reason)
            })
          })
        },
      )
    })
  })
}

/// The picker class of one wire entry, recomputed here: the rule the server
/// orders by (applicable-and-type-checking, applicable-no-question,
/// applicable-hole-fails, refused).
fn class_of(kind: #(String, Bool, String, Option(Bool))) -> Int {
  case kind.1 {
    False -> 3
    True ->
      case kind.3 {
        Some(True) -> 0
        None -> 1
        Some(False) -> 2
      }
  }
}

fn kinds_decoder() -> decode.Decoder(
  List(#(String, Bool, String, Option(Bool))),
) {
  decode.at(["result", "kinds"], decode.list(kind_decoder()))
}

fn kind_decoder() -> decode.Decoder(#(String, Bool, String, Option(Bool))) {
  decode.then(decode.at(["name"], decode.string), fn(name) {
    decode.then(decode.at(["applicable"], decode.bool), fn(applicable) {
      decode.then(decode.at(["reason"], decode.string), fn(reason) {
        decode.map(
          decode.at(["type_checks"], decode.optional(decode.bool)),
          fn(type_checks) { #(name, applicable, reason, type_checks) },
        )
      })
    })
  })
}

fn response_text(response: String) -> Result(String, json.DecodeError) {
  json.parse(response, decode.at(["result", "text"], decode.string))
}

fn response_path(response: String) -> Result(List(Int), json.DecodeError) {
  json.parse(response, decode.at(["result", "path"], decode.list(decode.int)))
}

fn path_label(path: List(Int)) -> String {
  "/" <> string.join(list.map(path, int.to_string), with: "/")
}

fn request(id: Int, method: String, params: String) -> String {
  "{\"jsonrpc\":\"2.0\",\"id\":"
  <> int.to_string(id)
  <> ",\"method\":\""
  <> method
  <> "\",\"params\":"
  <> params
  <> "}"
}

// Weave W1.5: inlay hints - the expected types at the positions that carry
// them.

pub fn inlay_hint_lets_and_call_arguments_test() {
  let uri = "file:///tmp/hints.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, hint_program))
  let message = request(20, "textDocument/inlayHint", doc_params(uri, ""))
  let #(_, responses, _) = lsp.handle(state, message)
  let response = result_unwrap_or(list.first(responses), "")
  // The program's positions all infer Integer: two definitions (x, y) and
  // two call arguments (x, 3) carry an expected type.
  assert string.contains(response, "\"label\":\": Integer\"")
  assert count_occurrences(response, ": Integer") >= 4
}

pub fn inlay_hint_skips_error_nodes_test() {
  let uri = "file:///tmp/hint_err.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, type_error_program))
  let message = request(21, "textDocument/inlayHint", doc_params(uri, ""))
  let #(_, responses, _) = lsp.handle(state, message)
  let response = result_unwrap_or(list.first(responses), "")
  // The clean `x` definition still hints; the broken `"2"` argument gets no
  // hint - its diagnostic already blames it, and a best-effort type there
  // would contradict it.
  assert string.contains(response, "\"label\":\": Integer\"")
  assert string.contains(response, "\": String\"") == False
}

pub fn inlay_hint_broken_document_is_empty_test() {
  let uri = "file:///tmp/hint_broken.eyg"
  let #(state, _, _) =
    lsp.handle(lsp.initial(), did_open_escaped(uri, broken_program))
  let message = request(22, "textDocument/inlayHint", doc_params(uri, ""))
  let #(_, responses, _) = lsp.handle(state, message)
  let response = result_unwrap_or(list.first(responses), "")
  // No hints, and no error: the diagnostics channel carries the failure.
  assert string.contains(response, "\"result\":[]")
}

pub fn inlay_hint_unknown_document_test() {
  let message =
    request(
      23,
      "textDocument/inlayHint",
      doc_params("file:///tmp/nope.eyg", ""),
    )
  let #(_, responses, _) = lsp.handle(lsp.initial(), message)
  let response = result_unwrap_or(list.first(responses), "")
  assert string.contains(response, "\"code\":-32602")
}

fn count_occurrences(text: String, needle: String) -> Int {
  list.length(string.split(text, needle)) - 1
}

fn doc_params(uri: String, fields: String) -> String {
  case fields {
    "" -> "{\"textDocument\":{\"uri\":\"" <> uri <> "\"}}"
    _ -> "{\"textDocument\":{\"uri\":\"" <> uri <> "\"}," <> fields <> "}"
  }
}

fn path_json(path: List(Int)) -> String {
  "[" <> string.join(list.map(path, int.to_string), with: ",") <> "]"
}

fn span_json(start: Int, end: Int) -> String {
  "[" <> int.to_string(start) <> "," <> int.to_string(end) <> "]"
}

fn result_unwrap_or(value: Result(a, b), fallback: a) -> a {
  case value {
    Ok(inner) -> inner
    Error(_) -> fallback
  }
}
