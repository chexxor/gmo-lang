//// The compile cache (M5.5): emitted JavaScript under the cache directory.
////
//// `eyg compile` keys the bytes it emits on everything the emission depends
//// on - the resolved program's CID, the compiler and backend versions, the
//// codegen target, the contract CID and the foreign set - and a later
//// identical compile emits the stored bytes without running codegen again.
////
//// The cache lives under the CACHE directory, not the block store: store.gleam
//// keeps blocks under the data directory because `eyg add` may land the only
//// copy; a cache entry is always regenerable and the XDG semantics apply -
//// safe to delete at any time.
////
//// An entry is a frame: the CID the JavaScript bytes hash to, a newline, the
//// bytes. Fetch recomputes that CID before handing bytes over: corruption or
//// poisoning is a miss, and wrong bytes are never emitted - the next store
//// overwrites the entry. Recompute-on-read at cache scale.

import eyg/ir/cid
import filepath
import gleam/bit_array
import gleam/crypto
import gleam/json
import gleam/option.{type Option, None, Some}
import gleam/string
import loam/os
import loam/system
import midas/continuation.{return}
import multiformats/cid/v1

pub type Key {
  Key(
    /// The CID of the canonical (annotation-cleared) resolved program tree -
    /// the exact tree codegen receives, so the root, every inlined dependency
    /// and every relative import are covered by content.
    program: v1.Cid,
    /// The compiler pipeline version (eyg/compiler/version.gleam).
    compiler: String,
    /// The codegen target.
    target: String,
    /// The resolved contract's CID; None is the Default grant. `grant_of`
    /// derives the grant from the contract, so the contract CID subsumes the
    /// grant record itself.
    contract: Option(v1.Cid),
    /// The canonical digest of the foreign set - the grant's codegen-affecting
    /// surface. A differing contract or foreign set is a differing key: entries
    /// are never deduplicated across differing requirement sets.
    foreign: String,
    /// The backend handler version.
    backend: String,
  )
}

pub type Cache {
  Cache(directory: String)
}

/// The cache under the platform cache directory: `.../eyg/compile`.
pub fn open(dirs: os.Directories) -> Cache {
  Cache(filepath.join(filepath.join(dirs.cache_dir, "eyg"), "compile"))
}

/// The CID of a key: its components as one JSON document in a fixed field
/// order. The filename IS the key, as in the block store.
pub fn key_cid(key: Key) -> v1.Cid {
  let document =
    json.object([
      #("backend", json.string(key.backend)),
      #("compiler", json.string(key.compiler)),
      #("contract", case key.contract {
        Some(contract) -> json.string(v1.to_string(contract))
        None -> json.string("")
      }),
      #("foreign", json.string(key.foreign)),
      #("program", json.string(v1.to_string(key.program))),
      #("target", json.string(key.target)),
    ])
  sha256_cid(json.to_string(document) |> bit_array.from_string)
}

/// The path a key's entry lives at.
pub fn path_for(cache: Cache, key: Key) -> String {
  filepath.join(cache.directory, v1.to_string(key_cid(key)))
}

/// The cached JavaScript for a key, verified by its own CID. A miss is
/// Error(Nil): absent, unreadable, or corrupt - a corrupt entry is never
/// handed over.
pub fn fetch(cache: Cache, key: Key) -> system.Effect(Result(String, Nil)) {
  let path = path_for(cache, key)
  use contents <- system.then(system.read_file(path))
  case contents {
    Error(_) -> system.Done(Error(Nil))
    Ok(frame) ->
      case string.split_once(frame, "\n") {
        Error(Nil) -> system.Done(Error(Nil))
        Ok(#(checksum, js)) ->
          system.Done(
            case
              v1.to_string(sha256_cid(bit_array.from_string(js))) == checksum
            {
              True -> Ok(js)
              False -> Error(Nil)
            },
          )
      }
  }
}

/// Store emitted JavaScript under the key. Best effort by contract: a cache
/// that cannot be written does not fail the compile that fills it.
pub fn store(
  cache: Cache,
  key: Key,
  js: String,
) -> system.Effect(Result(Nil, String)) {
  let path = path_for(cache, key)
  use created <- system.then(system.create_directory(cache.directory))
  case created {
    Error(reason) ->
      system.Done(Error(
        "the compile cache directory could not be created: " <> reason,
      ))
    Ok(Nil) -> {
      let checksum = v1.to_string(sha256_cid(bit_array.from_string(js)))
      use written <- system.then(system.write_file(path, checksum <> "\n" <> js))
      system.Done(written)
    }
  }
}

/// The CID the bytes hash to, built through the same path the block store and
/// the refs verifier use: `cid.from_block` with a pure sha256 continuation.
/// The key document is JSON text rather than a dag-json IR block; the codec
/// identifier is cosmetic for a cache filename - this is an address inside
/// this tool's own cache, never a published address.
fn sha256_cid(bytes: BitArray) -> v1.Cid {
  cid.from_block(bytes, fn(data) { return(crypto.hash(crypto.Sha256, data)) })(
    fn(calculated) { calculated },
  )
}
