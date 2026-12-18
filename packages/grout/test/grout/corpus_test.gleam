//// The V0 corpus sweeps for the grout projection (grout.md §8, D6 evidence).
////
//// Three groups of tests over all 32 corpus programs:
////
//// 1. The projection round trip (the LR10-direction differential):
////    `parse(source) -> to_ir -> project -> re-parse -> to_ir`, IR-equal
////    (spans aside, compared through `dag_json.to_string` — the same
////    hermetic comparison `gleam_parser`'s own cst tests use).
//// 2. The shard quadruple sweep: every shard's path addresses a node of the
////    original tree (`dangling_paths` empty), every span in bounds, no two
////    spans overlap, and the projected text scans to a clean tile partition
////    (`tiles.check_partition`).
//// 3. Demos — the headless evidence V0's acceptance asks for: per-program
////    shard counts, and the full tile partition render of `small/04_record`.

import eyg/ir/dag_json
import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/bit_array
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import grout/corpus_snapshot.{programs}
import grout/projection.{type ProjectionError, Unrepresentable, project}
import grout/shards.{
  type Role, type Shard, Arrow, Bang, Bar, Binder, Close, Colon, Dot, Equals,
  Key, KeywordImport, KeywordLet, KeywordMatch, Leaf, Open, Sep, Spread,
  dangling_paths, in_document_order,
}
import tiles/tile.{
  type Kind, type Tile, Brace, Paren, Square, check_partition, scan,
}

pub fn projection_round_trip_test() {
  let failures =
    list.flat_map(programs, fn(entry) {
      let #(name, source) = entry
      case round_trip(name, source) {
        Ok(Nil) -> []
        Error(message) -> [message]
      }
    })
  failures |> should.equal([])
}

pub fn shard_quadruple_sweep_test() {
  let failures =
    list.flat_map(programs, fn(entry) {
      let #(name, source) = entry
      sweep_shards(name, source)
    })
  failures |> should.equal([])
}

pub fn corpus_shard_counts_demo_test() {
  io.println("V0 demo: projected shard counts over the corpus")
  list.each(programs, fn(entry) {
    let #(name, source) = entry
    let summary = case source_ir(name, source) {
      Error(message) -> "PARSE FAILED: " <> message
      Ok(original) ->
        case project(original) {
          Error(error) -> "REFUSED: " <> describe_error(error)
          Ok(projected) ->
            int.to_string(list.length(projected.shards))
            <> " shards, "
            <> int.to_string(
              bit_array.byte_size(bit_array.from_string(projected.text)),
            )
            <> " bytes"
        }
    }
    io.println(name <> ": " <> summary)
  })
}

pub fn record_partition_render_demo_test() {
  let assert Ok(#(_name, source)) =
    list.find(programs, fn(entry) {
      let #(name, _source) = entry
      name == "small/04_record"
    })
  let assert Ok(original) = source_ir("small/04_record", source)
  let assert Ok(projected) = project(original)
  io.println("V0 demo: small/04_record, projected text:")
  io.println(projected.text)
  io.println("shards (document order):")
  list.each(in_document_order(projected.shards), fn(shard) {
    io.println(
      "  ["
      <> int.to_string(shard.span.0)
      <> ","
      <> int.to_string(shard.span.1)
      <> "] "
      <> role_text(shard.role)
      <> " @"
      <> path_text(shard.path),
    )
  })
  let doc = scan(projected.text)
  io.println(
    "tile partition violations: "
    <> int.to_string(list.length(check_partition(doc))),
  )
  io.println("tile tree:")
  list.each(doc.tiles, fn(tile) { render_tile(tile, 0) })
}

// ---------------------------------------------------------------------------
// The round trip
// ---------------------------------------------------------------------------

fn round_trip(name: String, source: String) -> Result(Nil, String) {
  case source_ir(name, source) {
    Error(message) -> Error(message)
    Ok(original) ->
      case project(original) {
        Error(error) ->
          Error("projection refused " <> name <> ": " <> describe_error(error))
        Ok(projected) ->
          case source_ir(name, projected.text) {
            Error(message) ->
              Error(
                "projected text of " <> name <> " does not parse: " <> message,
              )
            Ok(rebuilt) ->
              case dag_json.to_string(original) == dag_json.to_string(rebuilt) {
                True -> Ok(Nil)
                False -> Error("round trip changed the IR of " <> name)
              }
          }
      }
  }
}

fn source_ir(name: String, source: String) -> Result(ir.Node(Nil), String) {
  case cst.parse(source) {
    Error(_) -> Error("parse failed for " <> name)
    Ok(parsed) -> {
      case cst.to_ir(parsed) {
        None -> Error("no IR for " <> name)
        Some(node) -> Ok(ir.clear_annotation(node))
      }
    }
  }
}

// ---------------------------------------------------------------------------
// The shard quadruple sweep
// ---------------------------------------------------------------------------

fn sweep_shards(name: String, source: String) -> List(String) {
  case source_ir(name, source) {
    Error(message) -> [message]
    Ok(original) ->
      case project(original) {
        Error(error) -> [
          "projection refused " <> name <> ": " <> describe_error(error),
        ]
        Ok(projected) -> {
          let size = bit_array.byte_size(bit_array.from_string(projected.text))
          let dangling = dangling_paths(original, projected.shards)
          let violations =
            list.map(dangling, fn(shard) {
              "dangling path in " <> name <> ": " <> path_text(shard.path)
            })
          let spans =
            span_failures(
              name,
              in_document_order(projected.shards),
              size,
              0,
              [],
            )
          let partition =
            list.map(check_partition(scan(projected.text)), fn(violation) {
              name <> ": partition: " <> violation
            })
          list.append(violations, list.append(spans, partition))
        }
      }
  }
}

/// In-bounds and disjointness of every shard span, over document-ordered
/// shards: a span must satisfy 0 <= start < end <= size, and each start must
/// not fall inside the previous span.
fn span_failures(
  name: String,
  shards: List(Shard),
  size: Int,
  previous_end: Int,
  acc: List(String),
) -> List(String) {
  case shards {
    [] -> acc
    [shard, ..rest] -> {
      let start = shard.span.0
      let end = shard.span.1
      let acc = case start < 0 || end > size || start >= end {
        True -> [
          "span out of bounds in "
            <> name
            <> ": ["
            <> int.to_string(start)
            <> ","
            <> int.to_string(end)
            <> "] of "
            <> int.to_string(size),
          ..acc
        ]
        False -> acc
      }
      let acc = case start < previous_end {
        True -> [
          "overlapping spans in " <> name <> " at " <> int.to_string(start),
          ..acc
        ]
        False -> acc
      }
      span_failures(name, rest, size, end, acc)
    }
  }
}

// ---------------------------------------------------------------------------
// Rendering helpers for the demos
// ---------------------------------------------------------------------------

fn describe_error(error: ProjectionError) -> String {
  case error {
    Unrepresentable(what, path) -> what <> " at [" <> path_text(path) <> "]"
  }
}

fn path_text(path: List(Int)) -> String {
  list.map(path, fn(step) { int.to_string(step) })
  |> string.join(",")
}

fn role_text(role: Role) -> String {
  case role {
    Open -> "open"
    Close -> "close"
    Sep -> "sep"
    Key(label) -> "key(" <> label <> ")"
    Binder(label) -> "binder(" <> label <> ")"
    Arrow -> "arrow"
    Dot -> "dot"
    Colon -> "colon"
    Spread -> "spread"
    Bang -> "bang"
    Equals -> "equals"
    Bar -> "bar"
    KeywordLet -> "keyword(let)"
    KeywordMatch -> "keyword(match)"
    KeywordImport -> "keyword(import)"
    Leaf -> "leaf"
  }
}

fn kind_text(kind: Kind) -> String {
  case kind {
    Paren -> "paren"
    Brace -> "brace"
    Square -> "square"
  }
}

fn render_tile(tile: Tile, depth: Int) -> Nil {
  let indent = string.repeat("  ", depth)
  io.println(
    indent
    <> kind_text(tile.kind)
    <> " ["
    <> int.to_string(tile.span.0)
    <> ","
    <> int.to_string(tile.span.1)
    <> "]",
  )
  list.each(tile.children, fn(child) { render_tile(child, depth + 1) })
}
