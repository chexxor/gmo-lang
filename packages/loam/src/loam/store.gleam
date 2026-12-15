//// The content store: one file per CID under `blocks/`, verified before it
//// lands and verified again by reading it back.
////
//// Blocks are **data, not cache**: what `eyg add` lands is the only copy when
//// a bundle never comes back, so the store lives under the data directory.
//// A block whose bytes do not hash to the CID it is stored under is refused;
//// a block that fails the read-back check is removed and reported, never left
//// half-landed.
////
//// `get` does not re-verify - verification on every read is M1's
//// recompute-on-read; this layer verifies at the moment bytes land, which is
//// where a wrong block would otherwise become permanent.

import eyg/ir/cid
import filepath
import gleam/list
import gleam/result
import loam/os
import loam/system
import midas/effect
import multiformats/cid/v1
import simplifile

pub type Store {
  Store(directory: String)
}

/// The store under the platform data directory: `.../eyg/blocks`.
pub fn open(dirs: os.Directories) -> Store {
  Store(filepath.join(filepath.join(dirs.data_dir, "eyg"), "blocks"))
}

/// The path a CID's bytes live at. The filename IS the verified CID, so a
/// bundle entry's name is never a path to walk - it is the address itself.
pub fn path_for(store: Store, cid: v1.Cid) -> String {
  filepath.join(store.directory, v1.to_string(cid))
}

/// The CID the bytes hash to. Public because M1's recompute-on-read and the
/// bundle verification ask the same question: "do these bytes live at this
/// name?".
pub fn cid_of_bytes(bytes: BitArray) -> system.Effect(Result(v1.Cid, String)) {
  // `cid.from_block` takes the hash as a continuation; the Hash effect's
  // resume argument is that continuation (the bridge loam/execute's
  // do_effect uses for the same call).
  cid.from_block(bytes, fn(b) { system.Hash(effect.Sha256, b, _) })(
    fn(calculated) { system.Done(Ok(calculated)) },
  )
}

/// Land `bytes` under `cid`, verified twice: the bytes must hash to the CID
/// before the write, and the written file must re-hash to it after.
pub fn put(
  store: Store,
  cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(Nil, String)) {
  use calculation <- system.then(cid_of_bytes(bytes))
  case calculation {
    Error(reason) -> system.Done(Error(reason))
    Ok(calculated) ->
      case v1.to_string(calculated) == v1.to_string(cid) {
        False ->
          system.Done(Error("the bytes do not hash to " <> v1.to_string(cid)))
        True -> put_verified(store, cid, bytes)
      }
  }
}

fn put_verified(
  store: Store,
  cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(Nil, String)) {
  let path = path_for(store, cid)
  use created <- system.then(system.create_directory(store.directory))
  case created {
    Error(reason) ->
      system.Done(Error("the store directory could not be created: " <> reason))
    Ok(Nil) -> write_block(path, cid, bytes)
  }
}

fn write_block(
  path: String,
  cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(Nil, String)) {
  use written <- system.then(system.write_file_bits(path, bytes))
  case written {
    Error(_) -> system.Done(Error("the block could not be written"))
    Ok(Nil) -> read_back_verified(path, cid)
  }
}

fn read_back_verified(
  path: String,
  cid: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  use contents <- system.then(read_back(path))
  case contents {
    Error(reason) -> remove_failed(path, "the block was written but " <> reason)
    Ok(contents) -> verify_landed(path, cid, contents)
  }
}

/// The read-back bytes must re-hash to the CID the block is stored under; a
/// block that fails is removed, never left half-landed.
fn verify_landed(
  path: String,
  cid: v1.Cid,
  contents: BitArray,
) -> system.Effect(Result(Nil, String)) {
  use calculation <- system.then(cid_of_bytes(contents))
  case calculation {
    Error(reason) -> remove_failed(path, reason)
    Ok(calculated) ->
      case v1.to_string(calculated) == v1.to_string(cid) {
        True -> system.Done(Ok(Nil))
        False ->
          remove_failed(
            path,
            "the written block does not re-hash to " <> v1.to_string(cid),
          )
      }
  }
}

fn remove_failed(
  path: String,
  reason: String,
) -> system.Effect(Result(Nil, String)) {
  system.delete_file(path)
  |> system.map(fn(_) { Error(reason) })
}

/// Read a file's whole contents: its size first, then that many bytes.
fn read_back(path: String) -> system.Effect(Result(BitArray, String)) {
  use info <- system.then(system.file_info(path))
  case info {
    Error(_) -> system.Done(Error("could not be read back (file info failed)"))
    Ok(metadata) ->
      case metadata.size {
        0 -> system.Done(Error("could not be read back (empty file)"))
        size -> read_range(path, size)
      }
  }
}

fn read_range(
  path: String,
  size: Int,
) -> system.Effect(Result(BitArray, String)) {
  use contents <- system.then(system.read_file_range(path, 0, size))
  contents
  |> result.map_error(fn(_) { "could not be read back (range read failed)" })
  |> system.Done
}

/// What a read found. Corruption is a distinct outcome from a miss: a caller
/// that folds corruption into a miss serves hub content over a poisoned
/// store, and nobody finds out until the hub is gone.
pub type Read {
  /// The block is there and its bytes hash to its name.
  Found(bytes: BitArray)
  /// No block under this CID.
  Missing
  /// A block is there but its bytes do not hash to its name, or it cannot be
  /// read at all. The reason names the CID.
  Corrupt(reason: String)
}

/// The block's bytes, verified on read: every byte `get` returns re-hashes to
/// the CID it is stored under, including content this toolchain wrote itself.
/// A miss is `Missing`; a block that does not hash to its name is `Corrupt`,
/// never a silent miss - recompute-on-read is M1's answer to a poisoned store.
pub fn get(store: Store, cid: v1.Cid) -> system.Effect(Read) {
  let path = path_for(store, cid)
  use info <- system.then(system.file_info(path))
  case info {
    Error(_) -> system.Done(Missing)
    Ok(metadata) -> read_verified(path, cid, metadata.size)
  }
}

fn read_verified(path: String, cid: v1.Cid, size: Int) -> system.Effect(Read) {
  case size {
    0 -> system.Done(corrupt(cid, "is empty"))
    _ -> read_then_verify(path, cid, size)
  }
}

fn read_then_verify(
  path: String,
  cid: v1.Cid,
  size: Int,
) -> system.Effect(Read) {
  use contents <- system.then(system.read_file_range(path, 0, size))
  case contents {
    Error(_) -> system.Done(corrupt(cid, "could not be read"))
    Ok(bytes) -> verify_bytes(cid, bytes)
  }
}

fn verify_bytes(cid: v1.Cid, bytes: BitArray) -> system.Effect(Read) {
  use calculation <- system.then(cid_of_bytes(bytes))
  case calculation {
    Error(reason) -> system.Done(corrupt(cid, reason))
    Ok(calculated) ->
      case v1.to_string(calculated) == v1.to_string(cid) {
        True -> system.Done(Found(bytes))
        False -> system.Done(corrupt(cid, "does not hash to its name"))
      }
  }
}

fn corrupt(cid: v1.Cid, detail: String) -> Read {
  Corrupt("the block for " <> v1.to_string(cid) <> " " <> detail)
}

pub fn has(store: Store, cid: v1.Cid) -> system.Effect(Bool) {
  use info <- system.then(system.file_info(path_for(store, cid)))
  system.Done(result.is_ok(info))
}

/// GC by delete: `Ok(True)` when the block was removed, `Ok(False)` when it
/// was already absent, `Error` when the delete itself failed.
pub fn remove(
  store: Store,
  cid: v1.Cid,
) -> system.Effect(Result(Bool, String)) {
  use outcome <- system.then(system.delete_file(path_for(store, cid)))
  case outcome {
    Ok(_) -> system.Done(Ok(True))
    Error(simplifile.Enoent) -> system.Done(Ok(False))
    Error(reason) -> system.Done(Error(simplifile.describe_error(reason)))
  }
}

/// Every block in the store, by CID. Names that do not parse as CIDs are
/// skipped - a stray file in the store directory is not a block.
pub fn all(store: Store) -> system.Effect(List(v1.Cid)) {
  use outcome <- system.then(system.read_directory(store.directory))
  case outcome {
    Error(_) -> system.Done([])
    Ok(names) ->
      system.Done(
        names
        |> list.filter_map(fn(name) {
          case v1.from_string(name) {
            Ok(#(cid, _)) -> Ok(cid)
            Error(_) -> Error(Nil)
          }
        }),
      )
  }
}
