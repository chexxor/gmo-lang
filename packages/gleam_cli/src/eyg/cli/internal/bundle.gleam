//// The `.eygpkg` container: a manifest plus the blocks it declares.
////
//// The format is the one [spec/pkg_format.md] froze at M0a: the manifest
//// states `spec: "eyg/pkg/1"`, names the bundle's **roots**, and inventories
//// every block with its direct dependencies. The bundle is addressed by its
//// roots, not by a self-referential CID - the manifest is not part of any
//// CID that names the bundle.
////
//// This module is pure: it assembles and parses containers, and it refuses
//// every shape it cannot prove well-formed. It does not hash - verifying
//// that bytes live at the CID they are named by is the store's job at
//// landing time (`loam/store.put`), which is where a wrong block would
//// otherwise become permanent.
////
//// Tar-level security (symlinks, absolute paths, `..`, caps) is
//// [internal/tar]; this layer adds the bundle-level rules on top: the exact
//// entry vocabulary (`manifest.json` and `blocks/<cid>`), CID name
//// round-trips, manifest/tar agreement in both directions, and the spec
//// version check.

import eyg/cli/internal/tar
import gleam/bit_array
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import multiformats/cid/v1

pub const spec = "eyg/pkg/1"

const manifest_name = "manifest.json"

const blocks_prefix = "blocks/"

pub type Block {
  Block(cid: v1.Cid, dependencies: List(v1.Cid))
}

pub type Manifest {
  Manifest(spec: String, roots: List(v1.Cid), blocks: List(Block))
}

/// A parsed container: the manifest and the block bytes the tar carried.
pub type Container {
  Container(manifest: Manifest, blocks: List(#(v1.Cid, BitArray)))
}

// ---------------------------------------------------------------- writing

/// The bundle bytes for `roots` and their blocks. Every block is named
/// `blocks/<cid>` and listed in the manifest; a root that is not one of the
/// blocks is refused, because a bundle delivered without what it exists to
/// deliver is not a bundle.
pub fn build(
  roots: List(v1.Cid),
  blocks: List(#(v1.Cid, BitArray, List(v1.Cid))),
) -> Result(BitArray, String) {
  case roots {
    [] ->
      Error("a bundle needs at least one root: the CID it exists to deliver")
    _ ->
      case check_blocks(roots, blocks) {
        Error(reason) -> Error(reason)
        Ok(Nil) -> write_bundle(roots, blocks)
      }
  }
}

fn check_blocks(
  roots: List(v1.Cid),
  blocks: List(#(v1.Cid, BitArray, List(v1.Cid))),
) -> Result(Nil, String) {
  let cids = list.map(blocks, fn(block) { block.0 })
  case has_duplicates(cids) {
    True -> Error("the bundle lists the same block twice")
    False ->
      case roots_delivered(roots, cids) {
        False ->
          Error(
            "a bundle root is not one of its blocks: every root must be delivered",
          )
        True ->
          case dependencies_delivered(blocks, cids) {
            False ->
              Error(
                "the bundle declares dependencies it does not carry: a bundle is refused incomplete",
              )
            True -> Ok(Nil)
          }
      }
  }
}

fn dependencies_delivered(
  blocks: List(#(v1.Cid, BitArray, List(v1.Cid))),
  cids: List(v1.Cid),
) -> Bool {
  case blocks {
    [] -> True
    [block, ..rest] ->
      case
        list.all(block.2, fn(dependency) {
          list.any(cids, fn(cid) { cid_equals(cid, dependency) })
        })
      {
        True -> dependencies_delivered(rest, cids)
        False -> False
      }
  }
}

fn roots_delivered(roots: List(v1.Cid), cids: List(v1.Cid)) -> Bool {
  case roots {
    [] -> True
    [root, ..rest] ->
      case list.any(cids, fn(cid) { cid_equals(cid, root) }) {
        True -> roots_delivered(rest, cids)
        False -> False
      }
  }
}

fn has_duplicates(cids: List(v1.Cid)) -> Bool {
  case cids {
    [] -> False
    [first, ..rest] ->
      case list.any(rest, fn(cid) { cid_equals(cid, first) }) {
        True -> True
        False -> has_duplicates(rest)
      }
  }
}

fn write_bundle(
  roots: List(v1.Cid),
  blocks: List(#(v1.Cid, BitArray, List(v1.Cid))),
) -> Result(BitArray, String) {
  let entries =
    list.append(
      [tar.Entry(name: manifest_name, contents: manifest_bytes(roots, blocks))],
      list.map(blocks, fn(block) {
        tar.Entry(name: entry_name(block.0), contents: block.1)
      }),
    )
  tar.write(entries)
}

fn entry_name(cid: v1.Cid) -> String {
  blocks_prefix <> v1.to_string(cid)
}

fn cid_equals(a: v1.Cid, b: v1.Cid) -> Bool {
  v1.to_string(a) == v1.to_string(b)
}

fn manifest_bytes(
  roots: List(v1.Cid),
  blocks: List(#(v1.Cid, BitArray, List(v1.Cid))),
) -> BitArray {
  json.to_string(
    json.object([
      #("spec", json.string(spec)),
      #("roots", json.array(list.map(roots, v1.to_string), of: json.string)),
      #("blocks", json.array(blocks, of: block_json)),
    ]),
  )
  |> bit_array.from_string
}

fn block_json(block: #(v1.Cid, BitArray, List(v1.Cid))) -> json.Json {
  json.object([
    #("cid", json.string(v1.to_string(block.0))),
    #(
      "dependencies",
      json.array(list.map(block.2, v1.to_string), of: json.string),
    ),
  ])
}

// ---------------------------------------------------------------- parsing

/// Parse bundle bytes into a container, refusing every shape this toolchain
/// does not know. The refusal is the point: a bundle that states a spec this
/// toolchain does not know is rejected, not guessed at.
pub fn parse(bytes: BitArray) -> Result(Container, String) {
  use entries <- result.try(tar.read(bytes, tar.default_limits))
  use manifest <- result.try(manifest_of(entries))
  use blocks <- result.try(blocks_of(entries))
  use cid_blocks <- result.try(
    list.try_map(blocks, fn(entry) {
      case cid_of_entry(entry) {
        Ok(cid) -> Ok(#(cid, entry.contents))
        Error(reason) -> Error(reason)
      }
    }),
  )
  use Nil <- result.try(check_container(manifest, cid_blocks))
  Ok(Container(manifest:, blocks: cid_blocks))
}

fn manifest_of(entries: List(tar.Entry)) -> Result(Manifest, String) {
  case list.filter(entries, fn(entry) { entry.name == manifest_name }) {
    [] -> Error("the bundle has no manifest.json")
    [first] -> decode_manifest(first.contents)
    _ -> Error("the bundle has more than one manifest.json")
  }
}

fn decode_manifest(contents: BitArray) -> Result(Manifest, String) {
  case json.parse_bits(contents, raw_decoder()) {
    Error(_) -> Error("the bundle manifest is not valid JSON")
    Ok(raw) ->
      case raw.spec {
        "" -> Error("the bundle manifest does not state a spec version")
        other ->
          case other == spec {
            False ->
              Error(
                "the bundle states spec "
                <> other
                <> "; this toolchain knows "
                <> spec,
              )
            True ->
              case parse_cids(raw.roots) {
                Error(reason) -> Error(reason)
                Ok(roots) ->
                  case roots {
                    [] ->
                      Error(
                        "the bundle manifest names no roots: a bundle exists to deliver something",
                      )
                    _ ->
                      case parse_blocks(raw.blocks) {
                        Error(reason) -> Error(reason)
                        Ok(blocks) -> Ok(Manifest(spec: spec, roots:, blocks:))
                      }
                  }
              }
          }
      }
  }
}

type RawManifest {
  RawManifest(spec: String, roots: List(String), blocks: List(RawBlock))
}

type RawBlock {
  RawBlock(cid: String, dependencies: List(String))
}

fn raw_decoder() {
  use spec <- decode.field("spec", decode.string)
  use roots <- decode.field("roots", decode.list(decode.string))
  use blocks <- decode.field("blocks", decode.list(raw_block_decoder()))
  decode.success(RawManifest(spec:, roots:, blocks:))
}

fn raw_block_decoder() {
  use cid <- decode.field("cid", decode.string)
  use dependencies <- decode.field("dependencies", decode.list(decode.string))
  decode.success(RawBlock(cid:, dependencies:))
}

fn parse_cids(texts: List(String)) -> Result(List(v1.Cid), String) {
  list.try_map(texts, fn(text) {
    case v1.from_string(text) {
      Ok(#(cid, <<>>)) -> Ok(cid)
      Ok(_) -> Error("a CID in the manifest does not round-trip: " <> text)
      Error(_) -> Error("a CID in the manifest is not a CID: " <> text)
    }
  })
}

fn parse_blocks(raws: List(RawBlock)) -> Result(List(Block), String) {
  list.try_map(raws, fn(raw) {
    use cid <- result.try(one(raw.cid, "a block"))
    use dependencies <- result.try(
      list.try_map(raw.dependencies, fn(text) { one(text, "a dependency") }),
    )
    Ok(Block(cid:, dependencies:))
  })
}

fn one(text: String, what: String) -> Result(v1.Cid, String) {
  case v1.from_string(text) {
    Ok(#(cid, <<>>)) -> Ok(cid)
    Ok(_) -> Error(what <> " does not round-trip as a CID: " <> text)
    Error(_) -> Error(what <> " is not a CID: " <> text)
  }
}

fn blocks_of(entries: List(tar.Entry)) -> Result(List(tar.Entry), String) {
  case
    list.try_map(
      list.filter(entries, fn(entry) { entry.name != manifest_name }),
      fn(entry) {
        case string.starts_with(entry.name, blocks_prefix) {
          True -> Ok(entry)
          False ->
            Error("the bundle has an entry that is not a block: " <> entry.name)
        }
      },
    )
  {
    Error(reason) -> Error(reason)
    Ok(blocks) -> Ok(blocks)
  }
}

/// The agreement rules: the manifest and the tar say the same thing in both
/// directions, and every root is delivered. By the time this runs every
/// carried name has round-tripped as a CID, so agreement is agreement of
/// CIDs, not of strings.
fn check_container(
  manifest: Manifest,
  blocks: List(#(v1.Cid, BitArray)),
) -> Result(Nil, String) {
  let declared = list.map(manifest.blocks, fn(block) { block.cid })
  let carried = list.map(blocks, fn(block) { block.0 })
  case has_duplicates(declared) {
    True -> Error("the manifest lists the same block twice")
    False ->
      case has_duplicates(carried) {
        True -> Error("the bundle carries the same block twice")
        False ->
          case
            list.all(manifest.blocks, fn(block) {
              list.any(carried, fn(cid) { cid_equals(cid, block.cid) })
            })
          {
            False ->
              Error(
                "the manifest lists blocks the bundle does not contain: a bundle is refused incomplete",
              )
            True ->
              case
                list.all(carried, fn(cid) {
                  list.any(declared, fn(other) { cid_equals(other, cid) })
                })
              {
                False ->
                  Error(
                    "the bundle carries blocks the manifest does not declare",
                  )
                True ->
                  case
                    list.all(manifest.roots, fn(root) {
                      list.any(declared, fn(cid) { cid_equals(cid, root) })
                    })
                  {
                    False ->
                      Error(
                        "a bundle root is not one of its blocks: every root must be delivered",
                      )
                    True -> Ok(Nil)
                  }
              }
          }
      }
  }
}

fn cid_of_entry(entry: tar.Entry) -> Result(v1.Cid, String) {
  case
    string.starts_with(entry.name, blocks_prefix),
    v1.from_string(string.slice(
      entry.name,
      string.length(blocks_prefix),
      string.length(entry.name) - string.length(blocks_prefix),
    ))
  {
    True, Ok(#(cid, <<>>)) -> Ok(cid)
    True, Ok(_) ->
      Error("a bundle block name does not round-trip: " <> entry.name)
    True, Error(_) ->
      Error("a bundle block is not named by a CID: " <> entry.name)
    False, _ ->
      Error("the bundle has an entry that is not a block: " <> entry.name)
  }
}
