//// The `.eygpkg` container: a manifest plus the blocks it declares.
////
//// The format is the one [spec/pkg_format.md] freezes: the manifest
//// states `spec: "eyg/pkg/1"`, names the bundle's **roots**, inventories
//// every module block with its direct dependencies, and carries two
//// mandatory fields beside them — `attachments` (possibly empty) and
//// `release` (the descriptor CID). The descriptor is a
//// `blocks/<cid>` tar entry that is **not** in the `blocks` inventory:
//// the inventory is the module closure, and `release` points at the
//// block that binds the roots and the attachment set together, so a
//// lockfile pinning one descriptor CID pins both.
////
//// The manifest is not part of any CID that names the bundle. This
//// module is pure: it assembles and parses containers, and it refuses
//// every shape it cannot prove well-formed. It does not hash —
//// verifying that bytes live at the CID they are named by is the
//// store's job at landing time (`loam/store.put`), which is where a
//// wrong block would otherwise become permanent.
////
//// Tar-level security (symlinks, absolute paths, `..`, caps) is
//// [internal/tar]; this layer adds the bundle-level rules on top: the
//// exact entry vocabulary (`manifest.json` and `blocks/<cid>`), CID
//// name round-trips, manifest/tar agreement in both directions, the
//// spec version check, descriptor agreement, and the strictness
//// rule that an unknown top-level manifest field is refused by name
//// while an unknown *attachment tag* is retained (§6.1).

import eyg/cli/internal/tar
import eyg/ir/attachment
import gleam/bit_array
import gleam/dict
import gleam/dynamic
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import multiformats/cid/v1

pub const spec = "eyg/pkg/1"

/// The descriptor's spec, distinct from the bundle spec: the descriptor
/// is a block, and its tag is a function of its CID's codec.
pub const release_spec = "eyg/release/1"

const manifest_name = "manifest.json"

const blocks_prefix = "blocks/"

pub type Block {
  Block(cid: v1.Cid, dependencies: List(v1.Cid))
}

/// One attachment declaration: the block named by `cid` belongs to the
/// module `for` and is read under `tag`. The tag is a function of the
/// CID's codec (§6.1); the declaration states it so a reader that does
/// not know the code can still retain the entry verbatim.
pub type Attachment {
  Attachment(for: v1.Cid, tag: String, cid: v1.Cid)
}

/// The decoded descriptor: the release identity that binds a bundle's
/// roots and attachment set. `name`, `version` and `seq` are the
/// declared release identity; `eyg bundle` packs with them empty and
/// `seq` 0 (a bundle has no declared release yet), and a hub release
/// sets them when it signs the descriptor.
pub type Descriptor {
  Descriptor(
    name: String,
    version: String,
    seq: Int,
    roots: List(v1.Cid),
    attachments: List(Attachment),
  )
}

/// A descriptor ready to write: its bytes, and the CID the caller
/// hashed them under. Hashing is an effect and this module is pure,
/// so the caller computes the CID (`eyg/ir/cid.from_block_with` under
/// `attachment.release_code`) and hands both over; `build` re-parses
/// the bytes and refuses a descriptor that disagrees with the
/// manifest it would sit beside.
pub type Release {
  Release(name: String, version: String, seq: Int, cid: v1.Cid, bytes: BitArray)
}

pub type Manifest {
  Manifest(
    spec: String,
    roots: List(v1.Cid),
    release: v1.Cid,
    blocks: List(Block),
    attachments: List(Attachment),
  )
}

/// A parsed container: the manifest, the module blocks the tar
/// carried, the attachment blocks, and the descriptor block.
pub type Container {
  Container(
    manifest: Manifest,
    blocks: List(#(v1.Cid, BitArray)),
    attachment_blocks: List(#(v1.Cid, BitArray)),
    descriptor: #(v1.Cid, BitArray),
  )
}

// ---------------------------------------------------------------- writing

/// The descriptor bytes for a release, in canonical form: fixed key
/// order, attachments canonically sorted, no machine-dependent bytes.
/// The caller hashes these under `attachment.release_code` to get the
/// descriptor CID the manifest's `release` field names.
pub fn descriptor_bytes(
  name: String,
  version: String,
  seq: Int,
  roots: List(v1.Cid),
  attachments: List(Attachment),
) -> BitArray {
  json.to_string(
    json.object([
      #("spec", json.string(release_spec)),
      #("name", json.string(name)),
      #("version", json.string(version)),
      #("seq", json.int(seq)),
      #("roots", json.array(list.map(roots, v1.to_string), of: json.string)),
      #(
        "attachments",
        json.array(sort_attachments(attachments), of: attachment_json),
      ),
    ]),
  )
  |> bit_array.from_string
}

fn sort_attachments(attachments: List(Attachment)) -> List(Attachment) {
  list.sort(attachments, fn(a, b) {
    case string.compare(v1.to_string(a.for), v1.to_string(b.for)) {
      order.Eq -> string.compare(a.tag, b.tag)
      other -> other
    }
  })
}

fn attachment_json(attachment: Attachment) -> json.Json {
  json.object([
    #("for", json.string(v1.to_string(attachment.for))),
    #("tag", json.string(attachment.tag)),
    #("cid", json.string(v1.to_string(attachment.cid))),
  ])
}

fn attachment_from_raw(
  raw: #(String, String, String),
) -> Result(Attachment, String) {
  use for_cid <- result.try(one(raw.0, "an attachment's `for`"))
  use cid <- result.try(one(raw.2, "an attachment"))
  Ok(Attachment(for: for_cid, tag: raw.1, cid:))
}

/// The bundle bytes for `roots`, their `blocks`, the `release`
/// descriptor and its `attachments` (each delivered in
/// `attachment_blocks`). Every block is named `blocks/<cid>`; a root
/// that is not one of the blocks is refused, because a bundle
/// delivered without what it exists to deliver is not a bundle.
pub fn build(
  roots: List(v1.Cid),
  blocks: List(#(v1.Cid, BitArray, List(v1.Cid))),
  release: Release,
  attachments: List(Attachment),
  attachment_blocks: List(#(v1.Cid, BitArray)),
) -> Result(BitArray, String) {
  case roots {
    [] ->
      Error("a bundle needs at least one root: the CID it exists to deliver")
    _ ->
      case check_blocks(roots, blocks) {
        Error(reason) -> Error(reason)
        Ok(Nil) ->
          case check_release(release, roots, attachments, attachment_blocks) {
            Error(reason) -> Error(reason)
            Ok(Nil) ->
              write_bundle(
                roots,
                blocks,
                release,
                attachments,
                attachment_blocks,
              )
          }
      }
  }
}

fn check_release(
  release: Release,
  roots: List(v1.Cid),
  attachments: List(Attachment),
  attachment_blocks: List(#(v1.Cid, BitArray)),
) -> Result(Nil, String) {
  case release.cid.content_type == attachment.release_code {
    False ->
      Error("the release descriptor is not named under the eyg/release/1 codec")
    True ->
      case check_attachments(attachments, attachment_blocks) {
        Error(reason) -> Error(reason)
        Ok(Nil) ->
          case parse_descriptor(release.bytes) {
            Error(reason) -> Error(reason)
            Ok(descriptor) ->
              case
                descriptor.name == release.name
                && descriptor.version == release.version
                && descriptor.seq == release.seq
              {
                False ->
                  Error(
                    "the release descriptor does not match the release it is handed as",
                  )
                True ->
                  case
                    same_cid_set(descriptor.roots, roots)
                    && same_attachment_set(descriptor.attachments, attachments)
                  {
                    True -> Ok(Nil)
                    False ->
                      Error(
                        "the release descriptor disagrees with the manifest: roots and attachments must agree",
                      )
                  }
              }
          }
      }
  }
}

fn same_cid_set(a: List(v1.Cid), b: List(v1.Cid)) -> Bool {
  list.sort(a, by_cid_string) == list.sort(b, by_cid_string)
}

fn by_cid_string(a: v1.Cid, b: v1.Cid) -> order.Order {
  string.compare(v1.to_string(a), v1.to_string(b))
}

fn same_attachment_set(a: List(Attachment), b: List(Attachment)) -> Bool {
  list.sort(a, by_attachment_key) == list.sort(b, by_attachment_key)
}

fn by_attachment_key(a: Attachment, b: Attachment) -> order.Order {
  case string.compare(v1.to_string(a.for), v1.to_string(b.for)) {
    order.Eq ->
      case string.compare(a.tag, b.tag) {
        order.Eq -> string.compare(v1.to_string(a.cid), v1.to_string(b.cid))
        other -> other
      }
    other -> other
  }
}

fn check_attachments(
  attachments: List(Attachment),
  attachment_blocks: List(#(v1.Cid, BitArray)),
) -> Result(Nil, String) {
  let carried = list.map(attachment_blocks, fn(block) { block.0 })
  case has_duplicates(carried) {
    True -> Error("the bundle carries the same attachment block twice")
    False ->
      case duplicate_for_tag(attachments) {
        True ->
          Error("the bundle declares two attachments for the same (for, tag)")
        False ->
          case
            list.all(attachments, fn(attachment) {
              attachment.is_attachment_code(attachment.cid.content_type)
            })
          {
            False ->
              Error("an attachment CID is not named under an attachment codec")
            True ->
              case
                list.all(attachments, fn(attachment) {
                  case attachment.code_of_tag(attachment.tag) {
                    Ok(code) -> code == attachment.cid.content_type
                    Error(_) -> True
                  }
                })
              {
                False ->
                  Error(
                    "an attachment's tag does not match the codec its CID names",
                  )
                True ->
                  case
                    list.all(attachments, fn(attachment) {
                      list.any(carried, fn(cid) {
                        cid_equals(cid, attachment.cid)
                      })
                    })
                  {
                    True -> Ok(Nil)
                    False ->
                      Error(
                        "the bundle declares an attachment it does not carry",
                      )
                  }
              }
          }
      }
  }
}

fn duplicate_for_tag(attachments: List(Attachment)) -> Bool {
  case attachments {
    [] -> False
    [first, ..rest] ->
      case
        list.any(rest, fn(other) {
          cid_equals(other.for, first.for) && other.tag == first.tag
        })
      {
        True -> True
        False -> duplicate_for_tag(rest)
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
  release: Release,
  attachments: List(Attachment),
  attachment_blocks: List(#(v1.Cid, BitArray)),
) -> Result(BitArray, String) {
  let entries =
    list.append(
      [
        tar.Entry(
          name: manifest_name,
          contents: manifest_bytes(roots, blocks, release, attachments),
        ),
      ],
      list.append(
        list.map(blocks, fn(block) {
          tar.Entry(name: entry_name(block.0), contents: block.1)
        }),
        list.append(
          list.map(attachment_blocks, fn(block) {
            tar.Entry(name: entry_name(block.0), contents: block.1)
          }),
          [tar.Entry(name: entry_name(release.cid), contents: release.bytes)],
        ),
      ),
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
  release: Release,
  attachments: List(Attachment),
) -> BitArray {
  json.to_string(
    json.object([
      #("spec", json.string(spec)),
      #("roots", json.array(list.map(roots, v1.to_string), of: json.string)),
      #("release", json.string(v1.to_string(release.cid))),
      #("blocks", json.array(blocks, of: block_json)),
      #(
        "attachments",
        json.array(sort_attachments(attachments), of: attachment_json),
      ),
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
  use #(module_blocks, attachment_blocks, descriptor) <- result.try(
    split_carried(cid_blocks, manifest),
  )
  use Nil <- result.try(check_container(
    manifest,
    module_blocks,
    attachment_blocks,
    descriptor,
  ))
  Ok(Container(
    manifest:,
    blocks: module_blocks,
    attachment_blocks:,
    descriptor:,
  ))
}

fn manifest_of(entries: List(tar.Entry)) -> Result(Manifest, String) {
  case list.filter(entries, fn(entry) { entry.name == manifest_name }) {
    [] -> Error("the bundle has no manifest.json")
    [first] -> decode_manifest(first.contents)
    _ -> Error("the bundle has more than one manifest.json")
  }
}

/// Decode the manifest as a key/value map first, so a top-level field this
/// toolchain does not know is refused by name — the strictness guard
/// against old/new parser divergence (§6.1). Unknown *attachment* tags
/// are not fields and are retained; only the field set is strict.
fn decode_manifest(contents: BitArray) -> Result(Manifest, String) {
  case json.parse_bits(contents, decode.dict(decode.string, decode.dynamic)) {
    Error(_) -> Error("the bundle manifest is not valid JSON")
    Ok(fields) ->
      case unknown_field(fields) {
        Some(name) ->
          Error(
            "the bundle manifest carries an unknown field `"
            <> name
            <> "`: this toolchain knows spec, roots, release, blocks and attachments",
          )
        None ->
          case decode_manifest_fields(fields) {
            Error(_) -> Error("the bundle manifest does not decode")
            Ok(raw) -> manifest_of_raw(raw)
          }
      }
  }
}

fn unknown_field(fields: dict.Dict(String, dynamic.Dynamic)) -> Option(String) {
  let known = ["spec", "roots", "release", "blocks", "attachments"]
  case
    dict.keys(fields)
    |> list.filter(fn(key) { !list.contains(known, key) })
    |> list.first
  {
    Ok(name) -> Some(name)
    Error(_) -> None
  }
}

fn get_field(
  fields: dict.Dict(String, dynamic.Dynamic),
  key: String,
) -> Result(dynamic.Dynamic, Nil) {
  dict.get(fields, key)
}

fn decode_manifest_fields(
  fields: dict.Dict(String, dynamic.Dynamic),
) -> Result(
  #(
    String,
    List(String),
    String,
    List(#(String, List(String))),
    List(#(String, String, String)),
  ),
  Nil,
) {
  use spec <- result.try(
    get_field(fields, "spec")
    |> result.try(fn(v) {
      decode.run(v, decode.string) |> result.replace_error(Nil)
    }),
  )
  use roots <- result.try(
    get_field(fields, "roots")
    |> result.try(fn(v) {
      decode.run(v, decode.list(decode.string)) |> result.replace_error(Nil)
    }),
  )
  use release <- result.try(
    get_field(fields, "release")
    |> result.try(fn(v) {
      decode.run(v, decode.string) |> result.replace_error(Nil)
    }),
  )
  use blocks <- result.try(
    get_field(fields, "blocks")
    |> result.try(fn(v) {
      decode.run(v, decode.list(raw_block_decoder()))
      |> result.replace_error(Nil)
    }),
  )
  use attachments <- result.try(
    get_field(fields, "attachments")
    |> result.try(fn(v) {
      decode.run(v, decode.list(raw_attachment_decoder()))
      |> result.replace_error(Nil)
    }),
  )
  Ok(#(spec, roots, release, blocks, attachments))
}

fn raw_block_decoder() -> decode.Decoder(#(String, List(String))) {
  use cid <- decode.field("cid", decode.string)
  use dependencies <- decode.field("dependencies", decode.list(decode.string))
  decode.success(#(cid, dependencies))
}

fn raw_attachment_decoder() -> decode.Decoder(#(String, String, String)) {
  use for_ <- decode.field("for", decode.string)
  use tag <- decode.field("tag", decode.string)
  use cid <- decode.field("cid", decode.string)
  decode.success(#(for_, tag, cid))
}

fn manifest_of_raw(
  raw: #(
    String,
    List(String),
    String,
    List(#(String, List(String))),
    List(#(String, String, String)),
  ),
) -> Result(Manifest, String) {
  let #(spec_text, roots_text, release_text, blocks_raw, attachments_raw) = raw
  case spec_text {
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
          case parse_cids(roots_text) {
            Error(reason) -> Error(reason)
            Ok(roots) ->
              case roots {
                [] ->
                  Error(
                    "the bundle manifest names no roots: a bundle exists to deliver something",
                  )
                _ ->
                  case one(release_text, "the release descriptor") {
                    Error(reason) -> Error(reason)
                    Ok(release) ->
                      case parse_blocks(blocks_raw) {
                        Error(reason) -> Error(reason)
                        Ok(blocks) ->
                          case parse_attachments(attachments_raw) {
                            Error(reason) -> Error(reason)
                            Ok(attachments) ->
                              Ok(Manifest(
                                spec: spec,
                                roots:,
                                release:,
                                blocks:,
                                attachments:,
                              ))
                          }
                      }
                  }
              }
          }
      }
  }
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

fn parse_blocks(
  raws: List(#(String, List(String))),
) -> Result(List(Block), String) {
  list.try_map(raws, fn(raw) {
    use cid <- result.try(one(raw.0, "a block"))
    use dependencies <- result.try(
      list.try_map(raw.1, fn(text) { one(text, "a dependency") }),
    )
    Ok(Block(cid:, dependencies:))
  })
}

fn parse_attachments(
  raws: List(#(String, String, String)),
) -> Result(List(Attachment), String) {
  list.try_map(raws, attachment_from_raw)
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

/// Split the carried blocks by the manifest's own inventory: declared
/// blocks, the descriptor named by `release`, and everything else as
/// attachment blocks. A descriptor the tar does not carry is a named
/// refusal, not a guess.
fn split_carried(
  carried: List(#(v1.Cid, BitArray)),
  manifest: Manifest,
) -> Result(
  #(List(#(v1.Cid, BitArray)), List(#(v1.Cid, BitArray)), #(v1.Cid, BitArray)),
  String,
) {
  let declared = list.map(manifest.blocks, fn(block) { block.cid })
  case
    list.filter(carried, fn(block) { cid_equals(block.0, manifest.release) })
  {
    [] ->
      Error(
        "the bundle manifest names a release descriptor the bundle does not contain",
      )
    [descriptor] -> {
      let module_blocks =
        list.filter(carried, fn(block) {
          list.any(declared, fn(cid) { cid_equals(cid, block.0) })
        })
      let attachment_blocks =
        list.filter(carried, fn(block) {
          !cid_equals(block.0, manifest.release)
          && !list.any(declared, fn(cid) { cid_equals(cid, block.0) })
        })
      Ok(#(module_blocks, attachment_blocks, descriptor))
    }
    _ -> Error("the bundle carries the release descriptor more than once")
  }
}

/// The agreement rules: the manifest and the tar say the same thing in both
/// directions, every root is delivered, attachments are unique per
/// `(for, tag)` and codec-bound, and the descriptor agrees with the
/// manifest it sits beside. By the time this runs every carried name has
/// round-tripped as a CID, so agreement is agreement of CIDs, not of
/// strings.
fn check_container(
  manifest: Manifest,
  blocks: List(#(v1.Cid, BitArray)),
  attachment_blocks: List(#(v1.Cid, BitArray)),
  descriptor: #(v1.Cid, BitArray),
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
                    True ->
                      case
                        check_attachments(
                          manifest.attachments,
                          attachment_blocks,
                        )
                      {
                        Error(reason) -> Error(reason)
                        Ok(Nil) ->
                          case
                            list.all(manifest.attachments, fn(attachment) {
                              list.any(attachment_blocks, fn(block) {
                                cid_equals(block.0, attachment.cid)
                              })
                            })
                          {
                            False ->
                              Error(
                                "the bundle declares an attachment it does not carry",
                              )
                            True ->
                              case
                                list.all(attachment_blocks, fn(block) {
                                  list.any(manifest.attachments, fn(attachment) {
                                    cid_equals(attachment.cid, block.0)
                                  })
                                })
                              {
                                False ->
                                  Error(
                                    "the bundle carries an attachment block the manifest does not declare",
                                  )
                                True -> check_descriptor(manifest, descriptor)
                              }
                          }
                      }
                  }
              }
          }
      }
  }
}

/// Descriptor agreement (§6.1): the descriptor the tar carries must
/// be named under the `eyg/release/1` codec, must decode, and must
/// state the same roots and attachment set as the manifest — a
/// descriptor disagreeing with the manifest is refused by name, so
/// roots and attachments cannot be mixed across releases.
fn check_descriptor(
  manifest: Manifest,
  descriptor: #(v1.Cid, BitArray),
) -> Result(Nil, String) {
  case descriptor.0.content_type == attachment.release_code {
    False ->
      Error("the release descriptor is not named under the eyg/release/1 codec")
    True ->
      case parse_descriptor(descriptor.1) {
        Error(reason) -> Error(reason)
        Ok(decoded) ->
          case
            same_cid_set(decoded.roots, manifest.roots)
            && same_attachment_set(decoded.attachments, manifest.attachments)
          {
            True -> Ok(Nil)
            False ->
              Error(
                "the release descriptor disagrees with the manifest: roots and attachments must agree",
              )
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

// ---------------------------------------------------------------- descriptor

/// Decode descriptor bytes. The field set is strict, like the
/// manifest's: a descriptor with an unknown top-level field is
/// refused by name, because the descriptor is the authenticated
/// binding of roots and attachments and a field this toolchain
/// cannot read must not silently pass.
pub fn parse_descriptor(bytes: BitArray) -> Result(Descriptor, String) {
  case json.parse_bits(bytes, decode.dict(decode.string, decode.dynamic)) {
    Error(_) -> Error("the release descriptor is not valid JSON")
    Ok(fields) ->
      case unknown_descriptor_field(fields) {
        Some(name) ->
          Error(
            "the release descriptor carries an unknown field `"
            <> name
            <> "`: this toolchain knows spec, name, version, seq, roots and attachments",
          )
        None ->
          case decode_descriptor_fields(fields) {
            Error(_) -> Error("the release descriptor does not decode")
            Ok(raw) -> descriptor_of_raw(raw)
          }
      }
  }
}

fn unknown_descriptor_field(
  fields: dict.Dict(String, dynamic.Dynamic),
) -> Option(String) {
  let known = ["spec", "name", "version", "seq", "roots", "attachments"]
  case
    dict.keys(fields)
    |> list.filter(fn(key) { !list.contains(known, key) })
    |> list.first
  {
    Ok(name) -> Some(name)
    Error(_) -> None
  }
}

fn decode_descriptor_fields(
  fields: dict.Dict(String, dynamic.Dynamic),
) -> Result(
  #(String, String, String, Int, List(String), List(#(String, String, String))),
  Nil,
) {
  use spec <- result.try(
    get_field(fields, "spec")
    |> result.try(fn(v) {
      decode.run(v, decode.string) |> result.replace_error(Nil)
    }),
  )
  use name <- result.try(
    get_field(fields, "name")
    |> result.try(fn(v) {
      decode.run(v, decode.string) |> result.replace_error(Nil)
    }),
  )
  use version <- result.try(
    get_field(fields, "version")
    |> result.try(fn(v) {
      decode.run(v, decode.string) |> result.replace_error(Nil)
    }),
  )
  use seq <- result.try(
    get_field(fields, "seq")
    |> result.try(fn(v) {
      decode.run(v, decode.int) |> result.replace_error(Nil)
    }),
  )
  use roots <- result.try(
    get_field(fields, "roots")
    |> result.try(fn(v) {
      decode.run(v, decode.list(decode.string)) |> result.replace_error(Nil)
    }),
  )
  use attachments <- result.try(
    get_field(fields, "attachments")
    |> result.try(fn(v) {
      decode.run(v, decode.list(raw_attachment_decoder()))
      |> result.replace_error(Nil)
    }),
  )
  Ok(#(spec, name, version, seq, roots, attachments))
}

fn descriptor_of_raw(
  raw: #(
    String,
    String,
    String,
    Int,
    List(String),
    List(#(String, String, String)),
  ),
) -> Result(Descriptor, String) {
  let #(spec_text, name, version, seq, roots_text, attachments_raw) = raw
  case spec_text == release_spec {
    False ->
      Error(
        "the release descriptor states spec "
        <> spec_text
        <> "; this toolchain knows "
        <> release_spec,
      )
    True ->
      case parse_cids(roots_text) {
        Error(reason) -> Error(reason)
        Ok(roots) ->
          case parse_attachments(attachments_raw) {
            Error(reason) -> Error(reason)
            Ok(attachments) ->
              Ok(Descriptor(name:, version:, seq:, roots:, attachments:))
          }
      }
  }
}
