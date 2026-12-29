//// The stdio shell of the `seq lsp` server for the JavaScript target:
//// the loop that reads Content-Length framed messages from standard
//// input, feeds them to `seq/lsp.handle`, and writes the replies back
//// with exact framing. Mirrors `seq_compiler/lsp_main.gleam` (BEAM)
//// byte for byte; only the stream operations differ.
////
//// Reads are incremental, one chunk at a time, so an interactive
//// client that waits for a reply before sending the next message
//// works exactly as it does against the BEAM shell. Complete frames
//// are extracted with the protocol core's `lsp.frame_all`.

@target(javascript)
import gleam/bit_array

@target(javascript)
import gleam/int

@target(javascript)
import gleam/list

@target(javascript)
import seq/lsp

@target(javascript)
@external(javascript, "./ffi.mjs", "argv")
fn argv() -> List(String)

@target(javascript)
@external(javascript, "./ffi.mjs", "readChunk")
fn read_chunk(size: Int) -> Result(String, String)

@target(javascript)
@external(javascript, "./ffi.mjs", "writeStdout")
fn write_stdout(text: String) -> Nil

@target(javascript)
@external(javascript, "./ffi.mjs", "halt")
fn halt(code: Int) -> Nil

@target(javascript)
pub fn main() -> Nil {
  case argv() {
    ["lsp", ..] -> serve(lsp.initial(), "")
    _ -> halt(2)
  }
}

@target(javascript)
/// Read until EOF, answering each complete framed message as soon as
/// it arrives. EOF with no complete frame left ends the session
/// cleanly, as the BEAM shell does.
fn serve(state: lsp.State, buffer: String) -> Nil {
  case read_chunk(4096) {
    Error(reason) ->
      case drain(state, buffer) {
        True -> Nil
        False -> {
          // No complete frame could be answered; a read failure other
          // than EOF (e.g. no stdio at all) is reported, not hidden.
          case reason {
            "eof" -> halt(0)
            _ -> {
              write_stdout("seq lsp: " <> reason <> "\n")
              halt(2)
            }
          }
        }
      }
    Ok(chunk) -> {
      let #(state, rest, stop) = process(state, buffer <> chunk)
      case stop {
        True -> halt(0)
        False -> serve(state, rest)
      }
    }
  }
}

@target(javascript)
/// Answer every complete frame in the buffer. Returns the new state,
/// the unanswered remainder, and whether `exit` was seen.
fn process(state: lsp.State, buffer: String) -> #(lsp.State, String, Bool) {
  case lsp.frame_all(buffer) {
    Error(_) -> #(state, buffer, False)
    Ok(#(messages, rest)) -> {
      let #(state, stop) =
        list.fold(messages, #(state, False), fn(acc, message) {
          let #(state, stop_so_far) = acc
          let #(state, responses, stop) = lsp.handle(state, message)
          list.each(responses, write_framed)
          case stop, stop_so_far {
            True, _ -> #(state, True)
            _, True -> #(state, True)
            _, _ -> #(state, False)
          }
        })
      #(state, rest, stop)
    }
  }
}

@target(javascript)
/// At EOF, answer any complete frames left in the buffer (a client may
/// have written its last request before closing). Returns True when a
/// frame was answered, False when the buffer held nothing complete.
fn drain(state: lsp.State, buffer: String) -> Bool {
  case process(state, buffer) {
    #(_, rest, stop) -> rest != buffer || stop
  }
}

@target(javascript)
fn write_framed(message: String) -> Nil {
  write_stdout(
    "Content-Length: "
    <> int.to_string(bit_array.byte_size(bit_array.from_string(message)))
    <> "\r\n\r\n"
    <> message,
  )
}

@target(erlang)
/// Erlang entry point: `seq lsp` is served by `seq_compiler/lsp_main`
/// on the BEAM build; this stub keeps the module non-empty under a BEAM
/// build so `--warnings-as-errors` passes.
pub fn erlang_stub() -> Nil {
  Nil
}
