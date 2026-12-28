//// The record store: one file per record CID under `record-blocks/`,
//// verified before it lands and verified again by reading it back.
////
//// The module block store (`loam/store`) verifies against DAG-JSON CIDs -
//// the codec IR modules hash with. Namespace records hash with the
//// DAG-CBOR codec (spec/ns_format.md: the record CID is the hash of the
//// canonical bytes), so a record block is never stored in the module
//// store: different codec, different namespace, different directory. The
//// rule is the one the store states for itself - a block lands only when
//// its bytes hash to its name, and a block that fails the read-back check
//// is removed, never left half-landed.
////
//// What lands here is the record's CANONICAL bytes - the content the CID
//// names. The envelope (the signed evidence) is transport: it is verified
//// at fetch time and need not persist, because the record it attests is
//// content-addressed by its canonical bytes.

import filepath
import loam/ns_record
import loam/os
import loam/system
import multiformats/cid/v1

pub type Store {
  Store(directory: String)
}

/// The record block directory: `.../eyg/record-blocks`, beside the module
/// blocks and the name witnesses.
pub fn open(dirs: os.Directories) -> Store {
  Store(filepath.join(filepath.join(dirs.data_dir, "eyg"), "record-blocks"))
}

/// The path a record CID's bytes live at. The filename IS the verified CID,
/// so the address itself is never a path to walk.
pub fn path_for(store: Store, cid: v1.Cid) -> String {
  filepath.join(store.directory, v1.to_string(cid))
}

/// What a read found. Corruption is a distinct outcome from a miss, for the
/// reason the module store gives: a caller that folds corruption into a
/// miss serves over a poisoned store, and nobody finds out until the anchor
/// is gone.
pub type Read {
  /// The block is there and its bytes hash to the record CID.
  Found(bytes: BitArray)
  /// No block under this CID.
  Missing
  /// A block is there but its bytes do not hash to the CID.
  Corrupt(reason: String)
}

/// Land `bytes` under `cid`, verified twice: the bytes must hash to the
/// record CID before the write, and the written file must re-hash to it
/// after. A block that fails the read-back check is removed.
pub fn put(
  store: Store,
  cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(Nil, String)) {
  use calculated <- system.then(ns_record.cid_of_canonical_bytes(bytes))
  case calculated {
    Error(reason) -> system.Done(Error(reason))
    Ok(computed) ->
      case v1.to_string(computed) == v1.to_string(cid) {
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
      system.Done(Error(
        "the record block directory could not be created: " <> reason,
      ))
    Ok(Nil) ->
      system.then(system.write_file_bits(path, bytes), fn(written) {
        case written {
          Error(_) ->
            system.Done(Error("the record block could not be written"))
          Ok(Nil) -> read_back_verified(path, cid)
        }
      })
  }
}

fn read_back_verified(
  path: String,
  cid: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  // The read-back is a raw byte read, like the module store's: canonical
  // CBOR bytes are binary, and a string read would corrupt them.
  system.then(system.file_info(path), fn(info) {
    case info {
      Error(_) ->
        remove_failed(
          path,
          "the record block was written but could not be read back",
        )
      Ok(metadata) ->
        system.then(
          system.read_file_range(path, 0, metadata.size),
          fn(contents) {
            case contents {
              Error(_) ->
                remove_failed(
                  path,
                  "the record block was written but could not be read back",
                )
              Ok(bytes) -> verify_landed(path, cid, bytes)
            }
          },
        )
    }
  })
}

/// The read-back bytes must re-hash to the record CID the block is stored
/// under; a block that fails is removed, never left half-landed.
fn verify_landed(
  path: String,
  cid: v1.Cid,
  contents: BitArray,
) -> system.Effect(Result(Nil, String)) {
  system.then(ns_record.cid_of_canonical_bytes(contents), fn(calculated) {
    case calculated {
      Error(reason) ->
        remove_failed(path, "the record block was written but " <> reason)
      Ok(computed) ->
        case v1.to_string(computed) == v1.to_string(cid) {
          True -> system.Done(Ok(Nil))
          False ->
            remove_failed(
              path,
              "the record block was written but does not hash to its name",
            )
        }
    }
  })
}

fn remove_failed(
  path: String,
  reason: String,
) -> system.Effect(Result(Nil, String)) {
  system.then(system.delete_file(path), fn(_) { system.Done(Error(reason)) })
}

/// Read a record block, verified: the bytes must re-hash to the CID they
/// are stored under. A miss is `Missing`; a block that does not hash to its
/// name is `Corrupt`, never a silent miss.
pub fn get(store: Store, cid: v1.Cid) -> system.Effect(Read) {
  let path = path_for(store, cid)
  system.then(system.file_info(path), fn(info) {
    case info {
      Error(_) -> system.Done(Missing)
      Ok(metadata) ->
        system.then(
          system.read_file_range(path, 0, metadata.size),
          fn(contents) {
            case contents {
              Error(_) -> system.Done(corrupt(cid, "could not be read"))
              Ok(bytes) -> verify_read(cid, bytes)
            }
          },
        )
    }
  })
}

fn verify_read(cid: v1.Cid, bytes: BitArray) -> system.Effect(Read) {
  system.then(ns_record.cid_of_canonical_bytes(bytes), fn(calculated) {
    case calculated {
      Error(reason) -> system.Done(corrupt(cid, reason))
      Ok(computed) ->
        case v1.to_string(computed) == v1.to_string(cid) {
          True -> system.Done(Found(bytes))
          False -> system.Done(corrupt(cid, "does not hash to its name"))
        }
    }
  })
}

fn corrupt(cid: v1.Cid, detail: String) -> Read {
  Corrupt("the record block for " <> v1.to_string(cid) <> " " <> detail)
}
