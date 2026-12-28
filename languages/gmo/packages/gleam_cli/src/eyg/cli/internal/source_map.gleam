//// The `eyg/sourcemap/1` tenant: occurrence-address -> span entries.
////
//// A source map is canonical JSON naming the `eyg/source/1` block it
//// offsets into and a list of entries, each an occurrence address
//// (the field-key path `eyg/parser/sourcemap` keys) plus a byte
//// offset and length into the exact source bytes. It carries no
//// filesystem paths - only addresses and byte ranges - so a map can
//// travel in a bundle without leaking where the author worked. It is
//// usable without the source block (the entries alone state offsets
//// and lengths), and a diagnostic renders a caret only when both the
//// map and the source are present; absent either, the caller's
//// existing output stands unchanged.

import eyg/parser/sourcemap
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/dynamic
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import loam/store
import loam/system
import multiformats/cid/v1

pub const spec = "eyg/sourcemap/1"

/// One entry, in the tenant's own shape: an address and a byte range
/// into the named source block.
pub type Entry {
  Entry(address: List(String), offset: Int, length: Int)
}

/// A decoded source map: the source CID it offsets into and its
/// entries, in address order.
pub type SourceMap {
  SourceMap(source: v1.Cid, entries: List(Entry))
}

/// Encode entries as canonical source-map bytes: fixed key order,
/// entries sorted by address, no paths, no timestamps.
pub fn encode(source: v1.Cid, entries: List(Entry)) -> BitArray {
  json.to_string(
    json.object([
      #("spec", json.string(spec)),
      #("source", json.string(v1.to_string(source))),
      #(
        "entries",
        json.array(sort_entries(entries), of: fn(entry) {
          json.object([
            #(
              "address",
              json.array(entry.address, of: fn(key) { json.string(key) }),
            ),
            #("offset", json.int(entry.offset)),
            #("length", json.int(entry.length)),
          ])
        }),
      ),
    ]),
  )
  |> bit_array.from_string
}

/// Key a source and encode it directly, in the form `encode` writes.
pub fn from_source(
  source_cid: v1.Cid,
  source_text: String,
) -> Result(BitArray, String) {
  case sourcemap.from_source(source_text) {
    Error(_) -> Error("the source does not parse, so it has no source map")
    Ok(entries) ->
      Ok(encode(
        source_cid,
        list.map(entries, fn(entry) {
          Entry(
            address: entry.address,
            offset: entry.span.0,
            length: entry.span.1 - entry.span.0,
          )
        }),
      ))
  }
}

/// Decode source-map bytes, refusing a spec this toolchain does not
/// know and any entry whose range is not a byte range.
pub fn decode(bytes: BitArray) -> Result(SourceMap, String) {
  use fields <- result.try(
    json.parse_bits(bytes, decode.dict(decode.string, decode.dynamic))
    |> result.map_error(fn(_) { "the source map is not valid JSON" }),
  )
  use spec_text <- result.try(
    field_string(fields, "spec")
    |> result.map_error(fn(_) { "the source map does not state a spec" }),
  )
  case spec_text == spec {
    False ->
      Error(
        "the source map states spec "
        <> spec_text
        <> "; this toolchain knows "
        <> spec,
      )
    True -> {
      use source_text <- result.try(
        field_string(fields, "source")
        |> result.map_error(fn(_) {
          "the source map does not name its source block"
        }),
      )
      use source <- result.try(case v1.from_string(source_text) {
        Ok(#(cid, <<>>)) -> Ok(cid)
        _ -> Error("the source map's source is not a CID: " <> source_text)
      })
      use raw <- result.try(case field(fields, "entries") {
        Error(_) -> Error("the source map does not state its entries")
        Ok(value) ->
          decode.run(value, decode.list(entry_decoder()))
          |> result.map_error(fn(_) { "the source map's entries do not decode" })
      })
      case list.all(raw, fn(entry) { entry.offset >= 0 && entry.length > 0 }) {
        False ->
          Error("a source map entry has a range that is not a byte range")
        True -> Ok(SourceMap(source:, entries: sort_entries(raw)))
      }
    }
  }
}

fn entry_decoder() -> decode.Decoder(Entry) {
  use address <- decode.field("address", decode.list(decode.string))
  use offset <- decode.field("offset", decode.int)
  use length <- decode.field("length", decode.int)
  decode.success(Entry(address:, offset:, length:))
}

fn field(
  fields: Dict(String, dynamic.Dynamic),
  key: String,
) -> Result(dynamic.Dynamic, Nil) {
  dict.get(fields, key)
}

fn field_string(
  fields: Dict(String, dynamic.Dynamic),
  key: String,
) -> Result(String, Nil) {
  field(fields, key)
  |> result.try(fn(value) {
    decode.run(value, decode.string) |> result.replace_error(Nil)
  })
}

fn sort_entries(entries: List(Entry)) -> List(Entry) {
  list.sort(entries, fn(a, b) {
    case compare_addresses(a.address, b.address) {
      order.Eq -> int.compare(a.offset, b.offset)
      other -> other
    }
  })
}

fn compare_addresses(a: List(String), b: List(String)) -> order.Order {
  case a, b {
    [], [] -> order.Eq
    [], _ -> order.Lt
    _, [] -> order.Gt
    [first_a, ..rest_a], [first_b, ..rest_b] ->
      case string.compare(first_a, first_b) {
        order.Eq -> compare_addresses(rest_a, rest_b)
        other -> other
      }
  }
}

/// The 1-based line and character column of a byte offset into
/// `source_text` (ADR-008): spans are bytes inside the tools, and
/// this walk is the one conversion - a multi-byte character
/// advances the column by one character, never by its byte width.
pub fn line_column(source_text: String, offset: Int) -> #(Int, Int) {
  line_column_go(bit_array.from_string(source_text), offset, 1, 1)
}

fn line_column_go(
  bytes: BitArray,
  offset: Int,
  line: Int,
  column: Int,
) -> #(Int, Int) {
  case offset <= 0 {
    True -> #(line, column)
    False ->
      case bytes {
        <<byte:8, rest:bits>> ->
          case byte == 10 {
            True -> line_column_go(rest, offset - 1, line + 1, 1)
            False ->
              line_column_go(rest, offset - rune_width(byte), line, column + 1)
          }
        <<>> -> #(line, column)
        _ -> #(line, column)
      }
  }
}

fn rune_width(byte: Int) -> Int {
  case byte {
    b if b < 128 -> 1
    b if b < 192 -> 0
    b if b < 224 -> 2
    b if b < 240 -> 3
    _ -> 4
  }
}

/// Render a caret under the byte range of `source_text` for a
/// diagnostic, in the shape a reader expects: `line:col`, the line,
/// and a caret row. Byte offsets index the source exactly as the
/// parser's spans do.
pub fn caret(
  source_text: String,
  offset: Int,
  length: Int,
) -> Result(String, String) {
  case string.split(source_text, "\n") {
    [] -> Error("the source has no line at this offset")
    lines -> {
      let #(line, column) = line_column(source_text, offset)
      case list.drop(lines, line - 1) |> list.first {
        Error(_) -> Error("the offset is past the end of the source")
        Ok(text) -> {
          let caret_width = case length > 0 {
            True -> length
            False -> 1
          }
          Ok(
            int.to_string(line)
            <> ":"
            <> int.to_string(column)
            <> "\n"
            <> text
            <> "\n"
            <> string.repeat(" ", column - 1)
            <> string.repeat("^", caret_width),
          )
        }
      }
    }
  }
}

/// The `eyg/source/1` text indexed for `entry` in the store, when
/// one was landed. Absent source: `None`, and the caller renders as
/// it did before the tenant existed.
pub fn lookup_source(
  content_store: store.Store,
  entry: v1.Cid,
) -> system.Effect(Option(String)) {
  use indexed <- system.then(store.index_all(content_store))
  case
    list.find(indexed, fn(entry_) {
      entry_.tag == "eyg/source/1"
      && v1.to_string(entry_.for) == v1.to_string(entry)
    })
  {
    Error(_) -> system.Done(None)
    Ok(indexed_entry) -> {
      use found <- system.then(store.lookup_attachment(
        content_store,
        indexed_entry.for,
        indexed_entry.cid,
      ))
      case found {
        store.Found(bytes:) ->
          case bit_array.to_string(bytes) {
            Ok(text) -> system.Done(Some(text))
            Error(_) -> system.Done(None)
          }
        _ -> system.Done(None)
      }
    }
  }
}

/// The entry for one occurrence address, when the map keys it.
pub fn find_entry(map: SourceMap, address: List(String)) -> Option(Entry) {
  list.find(map.entries, fn(entry) { entry.address == address })
  |> option_from_result
}

fn option_from_result(result: Result(Entry, Nil)) -> Option(Entry) {
  case result {
    Ok(entry) -> Some(entry)
    Error(_) -> None
  }
}

/// The source map indexed for `entry` in the store, when one was
/// landed. Absent map: `None`, and the caller renders as it did
/// before the tenant existed.
pub fn lookup(
  content_store: store.Store,
  entry: v1.Cid,
) -> system.Effect(Option(SourceMap)) {
  use indexed <- system.then(store.index_all(content_store))
  case
    list.find(indexed, fn(entry_) {
      entry_.tag == "eyg/sourcemap/1"
      && v1.to_string(entry_.for) == v1.to_string(entry)
    })
  {
    Error(_) -> system.Done(None)
    Ok(indexed_entry) -> {
      use found <- system.then(store.lookup_attachment(
        content_store,
        indexed_entry.for,
        indexed_entry.cid,
      ))
      case found {
        store.Found(bytes:) ->
          case decode(bytes) {
            Ok(map) -> system.Done(Some(map))
            Error(_) -> system.Done(None)
          }
        _ -> system.Done(None)
      }
    }
  }
}
