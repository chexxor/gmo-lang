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
import eyg/cli/share
import eyg/hub/cache
import eyg/ir/attachment
import eyg/ir/cid
import eyg/ir/dag_json
import eyg/ir/tree as ir
import filepath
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
  use packed <- system.then(pack(entry, config))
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
) -> system.Effect(Result(#(BitArray, v1.Cid), String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, entry))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  // The `"""` string blocks are read only under the flag, the same dialect `run`
  // and `check` read (`opt_in.blocks`).
  use parsed <- system.try(source.parse_input_with(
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
  use loaded <- system.then(share.load(dir, path, parsed, cache.empty()))
  use #(module, dependencies) <- system.try(
    result.map_error(loaded, fn(reference) {
      "unknown reference: " <> ir.reference_to_string(reference)
    }),
  )
  let #(root, _) = module
  use blocks <- system.try(block_deps([module, ..dependencies]))
  // The release descriptor binds the roots (and, when attachments land,
  // the attachment set) under the release codec; a bundle packed here has
  // no declared release, so name/version are empty and seq is 0.
  let descriptor_bytes = bundle.descriptor_bytes("", "", 0, [root], [])
  use release_cid <- system.then(
    cid.from_block_with(attachment.release_code, descriptor_bytes, fn(b) {
      system.Hash(effect.Sha256, b, _)
    })(fn(calculated) { system.Done(Ok(calculated)) }),
  )
  use release_cid <- system.try(release_cid)
  let release =
    bundle.Release(
      name: "",
      version: "",
      seq: 0,
      cid: release_cid,
      bytes: descriptor_bytes,
    )
  use bytes <- system.try(bundle.build([root], blocks, release, [], []))
  system.Done(Ok(#(bytes, root)))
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
        Ok(#(classes, instances)) -> {
          use pass <- system.then(opt_in.elaborate_tree(
            classes,
            instances,
            config,
            tree,
          ))
          case pass {
            Ok(#(rewritten, _)) -> system.Done(Ok(rewritten))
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
