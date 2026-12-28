//// `eyg bundle`: a module and everything it imports, in one file.
////
//// The bundle carries the entry module's block and the blocks of its local
//// import closure, each named by the CID its bytes hash to, plus a manifest
//// that states the spec and names the roots. It never touches the hub: a
//// bundle is content to hand over, and the hub resolves names, it does not
//// ship bundles. A reference the closure cannot resolve locally - a `@pkg`
//// or versioned import - halts the pack with the reference named; packing
//// does not guess what the entry meant.

import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/cli/internal/opt_in
import eyg/cli/internal/source_map
import eyg/cli/share
import eyg/hub/cache
import eyg/ir/attachment
import eyg/ir/cid
import eyg/ir/dag_json
import eyg/ir/tree as ir
import filepath
import gleam/bit_array
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import loam/source as source_io
import loam/system
import midas/effect
import multiformats/cid/v1
import touch_grass/source

pub fn execute(
  entry: source.Input,
  out: String,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  execute_with_source(entry, out, config, False)
}

/// `execute`, with `--with-source`: the bundle carries an
/// `eyg/source/1` block (the user-written bytes, unnormalized) and an
/// `eyg/sourcemap/1` block (occurrence-address -> span, keyed from the
/// same bytes) for the entry and every dependency block, so a
/// diagnostic against a landed block can draw a caret. Off by
/// default: source is opt-in per publish, never by default.
pub fn execute_with_source(
  entry: source.Input,
  out: String,
  config: config.Config,
  with_source: Bool,
) -> system.Effect(Result(Int, String)) {
  use packed <- system.then(pack(entry, config, with_source))
  use #(bytes, root) <- system.try(packed)
  use out_dir <- system.then(create_out_dir(out))
  use Nil <- system.try(out_dir)
  use written <- system.then(system.write_file_bits(out, bytes))
  use Nil <- system.try(result.replace_error(
    written,
    "the bundle could not be written",
  ))
  use Nil <- system.then(system.stdout(v1.to_string(root)))
  system.Done(Ok(0))
}

fn pack(
  entry: source.Input,
  config: config.Config,
  with_source: Bool,
) -> system.Effect(Result(#(BitArray, v1.Cid), String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, entry))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  // The `"""` string blocks are read only under the flag, the same dialect `run`
  // and `check` read (`opt_in.blocks`).
  // A module whose spine is only `let` declarations packs
  // through the block parse (a `Vacant`-tailed tree) rather
  // than failing on the missing trailing expression.
  use parsed <- system.try(share.parse_module(
    code,
    input,
    opt_in.blocks(config.opt_in),
  ))
  // The class-dictionary pass runs before hashing (the 0.2 decision: pre-elaborate
  // in pack), so a bundle made from a class-using module carries the resolved
  // selection, not the hole, and the consumer needs no table.
  use parsed <- system.then(elaborate_entry(parsed, cwd, config))
  use parsed <- system.try(parsed)
  let #(dir, path) = case parsed.1.origin {
    source.Host(path:) -> #(filepath.directory_name(path), path)
    // A source without a file resolves imports against the working directory.
    source.Inline -> #(cwd, "")
    source.Content(..) -> #(cwd, "")
    source.Release(..) -> #(cwd, "")
  }
  use loaded <- system.then(case with_source {
    True -> share.load_with_sources(dir, path, parsed, cache.empty())
    False ->
      share.load(dir, path, parsed, cache.empty())
      |> system.map(fn(result) {
        result.map(result, fn(pair) { #(pair.0, pair.1, []) })
      })
  })
  use #(module, dependencies, sources) <- system.try(
    result.map_error(loaded, fn(error) {
      case error {
        share.UnknownReference(reference) ->
          "unknown reference: " <> ir.reference_to_string(reference)
        share.FreeName(name) -> "free name: " <> name
      }
    }),
  )
  let #(root, _) = module
  use blocks <- system.try(block_deps([module, ..dependencies]))
  use attachment_pair <- system.then(case with_source {
    True -> source_attachments(root, code, sources)
    False -> system.Done(Ok(#([], [])))
  })
  use #(attachments, attachment_blocks) <- system.try(attachment_pair)
  // The release descriptor binds the roots (and, when attachments land,
  // the attachment set) under the release codec; a bundle packed here has
  // no declared release, so name/version are empty and seq is 0.
  let descriptor_bytes = bundle.descriptor_bytes("", "", 0, [root], attachments)
  use release_cid <- system.then(hash_with(
    attachment.release_code,
    descriptor_bytes,
  ))
  use release_cid <- system.try(release_cid)
  let release =
    bundle.Release(
      name: "",
      version: "",
      seq: 0,
      cid: release_cid,
      bytes: descriptor_bytes,
    )
  use bytes <- system.try(bundle.build(
    [root],
    blocks,
    release,
    attachments,
    attachment_blocks,
  ))
  system.Done(Ok(#(bytes, root)))
}

/// Hash `bytes` under an attachment/release codec: the CID the block
/// is named by, computed the way `store.put` verifies it.
fn hash_with(
  code: Int,
  bytes: BitArray,
) -> system.Effect(Result(v1.Cid, String)) {
  cid.from_block_with(code, bytes, fn(b) { system.Hash(effect.Sha256, b, _) })(
    fn(calculated) { system.Done(Ok(calculated)) },
  )
}

/// The `eyg/source/1` + `eyg/sourcemap/1` attachment pair for one
/// module: the user-written bytes hashed under the source codec,
/// and the map keyed from those same bytes under the sourcemap
/// codec. A source that does not parse has no map, and packing with
/// `--with-source` refuses rather than ship a sourceless map.
fn source_attachments_for(
  module_cid: v1.Cid,
  text: String,
) -> system.Effect(
  Result(#(List(bundle.Attachment), List(#(v1.Cid, BitArray))), String),
) {
  let source_bytes = bit_array.from_string(text)
  use source_cid <- system.then(hash_with(attachment.source_code, source_bytes))
  use source_cid <- system.try(source_cid)
  use map_bytes <- system.try(source_map.from_source(source_cid, text))
  use map_cid <- system.then(hash_with(attachment.sourcemap_code, map_bytes))
  use map_cid <- system.try(map_cid)
  system.Done(
    Ok(
      #(
        [
          bundle.Attachment(
            for: module_cid,
            tag: "eyg/source/1",
            cid: source_cid,
          ),
          bundle.Attachment(
            for: module_cid,
            tag: "eyg/sourcemap/1",
            cid: map_cid,
          ),
        ],
        [#(source_cid, source_bytes), #(map_cid, map_bytes)],
      ),
    ),
  )
}

fn source_attachments(
  root: v1.Cid,
  entry_code: String,
  sources: List(#(v1.Cid, String)),
) -> system.Effect(
  Result(#(List(bundle.Attachment), List(#(v1.Cid, BitArray))), String),
) {
  source_attachments_for_all([#(root, entry_code), ..sources], [], [])
}

fn source_attachments_for_all(
  pending: List(#(v1.Cid, String)),
  attachments: List(bundle.Attachment),
  blocks: List(#(v1.Cid, BitArray)),
) -> system.Effect(
  Result(#(List(bundle.Attachment), List(#(v1.Cid, BitArray))), String),
) {
  case pending {
    [] -> system.Done(Ok(#(attachments, blocks)))
    [#(cid, text), ..rest] -> {
      use pair <- system.then(source_attachments_for(cid, text))
      use pair <- system.try(pair)
      source_attachments_for_all(
        rest,
        list.append(attachments, pair.0),
        list.append(blocks, pair.1),
      )
    }
  }
}

/// Elaborate the entry module with the class table the caller named, so the packed
/// block carries the resolved selection instead of the hole. Without the flag the
/// tree is packed as it stands. A table the command cannot read, or a pass that
/// cannot fill every hole, is a refusal: the pass prints the same `error:`/`hint:`
/// lines `eyg elaborate` prints, and nothing is packed - a half-rewritten module is
/// not a module.
fn elaborate_entry(
  tree: ir.Node(source.Location),
  cwd: String,
  config: config.Config,
) -> system.Effect(Result(ir.Node(source.Location), String)) {
  case config.opt_in.classes {
    None -> system.Done(Ok(tree))
    Some(table) -> {
      use decoded <- system.then(opt_in.read_table(table, cwd))
      case decoded {
        Error(message) -> system.Done(Error(message))
        Ok(#(classes, instances, table_cid)) -> {
          use pass <- system.then(opt_in.elaborate_tree(
            classes,
            instances,
            config,
            tree,
            table_cid,
            cwd,
          ))
          case pass {
            Ok(#(rewritten, _, _)) -> system.Done(Ok(rewritten))
            Error(failures) -> {
              use Nil <- system.then(
                list.map(failures, opt_in.failure_lines)
                |> list.flatten
                |> list.map(system.stdout)
                |> system.each(),
              )
              system.Done(Error("the entry module could not be elaborated"))
            }
          }
        }
      }
    }
  }
}

fn create_out_dir(out: String) -> system.Effect(Result(Nil, String)) {
  let dir = filepath.directory_name(out)
  case dir {
    "" -> system.Done(Ok(Nil))
    _ -> create_dir_or_refuse(dir)
  }
}

fn create_dir_or_refuse(dir: String) -> system.Effect(Result(Nil, String)) {
  use created <- system.then(system.create_directory(dir))
  case created {
    Ok(_) -> system.Done(Ok(Nil))
    Error(_) ->
      system.Done(Error("the output directory could not be created: " <> dir))
  }
}

/// Each block's declared dependencies are the content references its own bytes
/// carry, restricted to blocks the bundle delivers. The blocks are already
/// rewritten (every relative import is a content reference), so the manifest
/// states what the IR says, not what the packer infers.
fn block_deps(
  all: List(#(v1.Cid, BitArray)),
) -> Result(List(#(v1.Cid, BitArray, List(v1.Cid))), String) {
  let names = list.map(all, fn(block) { v1.to_string(block.0) })
  list.try_map(all, fn(block) {
    case json.parse_bits(block.1, dag_json.decoder(Nil)) {
      Error(_) ->
        Error("a bundle block is not valid IR: " <> v1.to_string(block.0))
      Ok(node) -> {
        let dependencies =
          list.filter_map(ir.list_references(node), fn(reference) {
            case reference {
              ir.Content(cid:) ->
                case list.contains(names, v1.to_string(cid)) {
                  True -> Ok(cid)
                  False -> Error(Nil)
                }
              _ -> Error(Nil)
            }
          })
        Ok(#(block.0, block.1, dependencies))
      }
    }
  })
}
