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
import eyg/ir/dag_json
import filepath
import gleam/bit_array
import gleam/dynamic/decode as d
import gleam/json
import gleam/list
import gleam/result
import gleam/string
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

/// The CID the bytes hash to, under the module codec. Public because M1's
/// recompute-on-read and the bundle verification ask the same question:
/// "do these bytes live at this name?" Module blocks are always dag-json;
/// an attachment block is hashed under the private-use code its tag
/// allocates, so callers verifying a named CID use `cid_of_bytes_with_code`
/// with the code the CID itself carries.
pub fn cid_of_bytes(bytes: BitArray) -> system.Effect(Result(v1.Cid, String)) {
  cid_of_bytes_with_code(dag_json.code(), bytes)
}

/// The CID `bytes` hash to under `code` — the tag-bound hash check of
/// §6.3: universal, and for attachments bound to the codec the CID
/// claims. `cid.from_block_with` takes the hash as a continuation; the
/// Hash effect's resume argument is that continuation (the bridge
/// loam/execute's do_effect uses for the same call).
pub fn cid_of_bytes_with_code(
  code: Int,
  bytes: BitArray,
) -> system.Effect(Result(v1.Cid, String)) {
  cid.from_block_with(code, bytes, fn(b) { system.Hash(effect.Sha256, b, _) })(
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
  use calculation <- system.then(cid_of_bytes_with_code(cid.content_type, bytes))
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
  use calculation <- system.then(cid_of_bytes_with_code(
    cid.content_type,
    contents,
  ))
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
  use calculation <- system.then(cid_of_bytes_with_code(cid.content_type, bytes))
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

/// The persisted attachment index: one entry per landed attachment,
/// keyed by `(for, cid)`. A bare `cid` lookup loses which module the
/// attachment belongs to, and GC needs the persisted attachment graph,
/// not just the tar manifest (§6.3). The index is a plain JSON array
/// beside the blocks; it is rewritten whole on each `index_add`, and a
/// missing or unreadable index reads as empty (a miss, not a crash —
/// `lookup_attachment` then refuses by association, never by guessing).
const index_name = "attachments.json"

pub type IndexEntry {
  IndexEntry(for: v1.Cid, tag: String, cid: v1.Cid)
}

fn index_path(store: Store) -> String {
  filepath.join(store.directory, index_name)
}

pub fn index_all(store: Store) -> system.Effect(List(IndexEntry)) {
  use info <- system.then(system.file_info(index_path(store)))
  case info {
    Error(_) -> system.Done([])
    Ok(metadata) -> read_index(index_path(store), metadata.size)
  }
}

fn read_index(path: String, size: Int) -> system.Effect(List(IndexEntry)) {
  case size {
    0 -> system.Done([])
    _ -> {
      use contents <- system.then(system.read_file_range(path, 0, size))
      case contents {
        Error(_) -> system.Done([])
        Ok(bytes) -> system.Done(decode_index(bytes))
      }
    }
  }
}

fn decode_index(bytes: BitArray) -> List(IndexEntry) {
  case json.parse_bits(bytes, d.list(index_decoder())) {
    Ok(raw) ->
      list.filter_map(raw, fn(entry) {
        use for_cid <- result.try(parse_cid(entry.0))
        use cid_cid <- result.try(parse_cid(entry.2))
        Ok(IndexEntry(for: for_cid, tag: entry.1, cid: cid_cid))
      })
    Error(_) -> []
  }
}

fn index_decoder() -> d.Decoder(#(String, String, String)) {
  use for_ <- d.field("for", d.string)
  use tag <- d.field("tag", d.string)
  use cid_ <- d.field("cid", d.string)
  d.success(#(for_, tag, cid_))
}

fn parse_cid(text: String) -> Result(v1.Cid, Nil) {
  case v1.from_string(text) {
    Ok(#(cid, <<>>)) -> Ok(cid)
    _ -> Error(Nil)
  }
}

/// Record an attachment in the index, idempotently: an entry already
/// present by CID is not duplicated. The tag is written as the manifest
/// stated it (unknown tags included — retention is verbatim).
pub fn index_add(
  store: Store,
  for: v1.Cid,
  tag: String,
  cid: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  use current <- system.then(index_all(store))
  case
    list.any(current, fn(entry) { v1.to_string(entry.cid) == v1.to_string(cid) })
  {
    True -> system.Done(Ok(Nil))
    False -> {
      let next =
        list.sort(
          list.append(current, [IndexEntry(for:, tag:, cid:)]),
          fn(a, b) { string.compare(v1.to_string(a.cid), v1.to_string(b.cid)) },
        )
      write_index(store, next)
    }
  }
}

fn write_index(
  store: Store,
  entries: List(IndexEntry),
) -> system.Effect(Result(Nil, String)) {
  use created <- system.then(system.create_directory(store.directory))
  case created {
    Error(reason) ->
      system.Done(Error("the store directory could not be created: " <> reason))
    Ok(Nil) -> {
      let bytes =
        json.to_string(
          json.array(entries, of: fn(entry) {
            json.object([
              #("for", json.string(v1.to_string(entry.for))),
              #("tag", json.string(entry.tag)),
              #("cid", json.string(v1.to_string(entry.cid))),
            ])
          }),
        )
        |> bit_array.from_string
      system.write_file_bits(index_path(store), bytes)
      |> system.map(fn(_) { Ok(Nil) })
    }
  }
}

/// The raw-bytes attachment fetch (§6.3), distinct from module
/// `lookup_reference` (which returns an evaluated `Module`). The tag is
/// a function of the CID's code, so no tag argument is needed. An
/// attachment is answered only when the index associates its CID with
/// the named `for`: a block file that exists but was never indexed
/// under this module is a miss, because association is the index's
/// fact, not the file's.
pub fn lookup_attachment(
  store: Store,
  for: v1.Cid,
  cid: v1.Cid,
) -> system.Effect(Read) {
  use indexed <- system.then(index_all(store))
  case
    list.any(indexed, fn(entry) {
      v1.to_string(entry.for) == v1.to_string(for)
      && v1.to_string(entry.cid) == v1.to_string(cid)
    })
  {
    False -> system.Done(Missing)
    True -> get(store, cid)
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
