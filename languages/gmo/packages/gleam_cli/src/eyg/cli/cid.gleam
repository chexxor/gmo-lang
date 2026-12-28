//// `eyg cid`: the root CID of a module, computed without uploading anything.
////
//// This is the same number `eyg share` uploads under: both commands run the
//// same loader (`share.load`) over the same bytes, so two hosts computing the
//// same file agree on one CID. The command stops where `share` continues -
//// there is no upload, no hub write, nothing leaves the machine.
////
//// Like `share`, an import the closure cannot resolve locally (a `@pkg` or
//// versioned reference with no cached release) halts with the reference named;
//// `cid` does not guess what the entry meant.

import eyg/cli/share
import eyg/hub/cache
import eyg/ir/tree as ir
import filepath
import gleam/result
import loam/source as source_io
import loam/system
import multiformats/cid/v1
import touch_grass/source

pub fn execute(input: source.Input) -> system.Effect(Result(Int, String)) {
  use cid <- system.then(root_cid(input))
  use cid <- system.try(cid)
  use Nil <- system.then(system.stdout(v1.to_string(cid)))
  system.Done(Ok(0))
}

/// The root CID of the module `input` names, walking its import closure the
/// way `share` does. Exposed so tests (and later commands) can compare it
/// against the CID `share` or `pack` report for the same bytes.
pub fn root_cid(input: source.Input) -> system.Effect(Result(v1.Cid, String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, input))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  use parsed <- system.try(source.parse_input(code, input))
  // TODO deduplicate this preamble with share.upload (share.gleam carries the
  // same TODO): every command that loads a module repeats these four steps.
  let #(dir, path) = case parsed.1.origin {
    source.Host(path:) -> #(filepath.directory_name(path), path)
    // A source without a file resolves imports against the working directory.
    source.Inline -> #(cwd, "")
    source.Content(..) -> #(cwd, "")
    source.Release(..) -> #(cwd, "")
  }
  use loaded <- system.then(share.load(dir, path, parsed, cache.empty()))
  use #(module, _dependencies) <- system.try(
    result.map_error(loaded, fn(error) {
      case error {
        share.UnknownReference(reference) ->
          "unknown reference: " <> ir.reference_to_string(reference)
        share.FreeName(name) -> "free name: " <> name
      }
    }),
  )
  let #(root, _block) = module
  system.Done(Ok(root))
}
