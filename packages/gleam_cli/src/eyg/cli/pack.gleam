//// `eyg pack`: a module and everything it imports, in one file.
////
//// The bundle carries the entry module's block and the blocks of its local
//// import closure, each named by the CID its bytes hash to, plus a manifest
//// that states the spec and names the roots. It never touches the hub: a
//// bundle is content to hand over, and the hub resolves names, it does not
//// ship bundles. A reference the closure cannot resolve locally - a `@pkg`
//// or versioned import - halts the pack with the reference named; packing
//// does not guess what the entry meant.

import eyg/cli/internal/bundle
import eyg/cli/share
import eyg/hub/cache
import eyg/ir/dag_json
import eyg/ir/tree as ir
import filepath
import gleam/json
import gleam/list
import gleam/result
import loam/source as source_io
import loam/system
import multiformats/cid/v1
import touch_grass/source

pub fn execute(
  entry: source.Input,
  out: String,
) -> system.Effect(Result(Int, String)) {
  use packed <- system.then(pack(entry))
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
) -> system.Effect(Result(#(BitArray, v1.Cid), String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, entry))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  use parsed <- system.try(source.parse_input(code, input))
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
  use bytes <- system.try(bundle.build([root], blocks))
  system.Done(Ok(#(bytes, root)))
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
