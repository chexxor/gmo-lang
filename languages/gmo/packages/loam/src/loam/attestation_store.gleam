//// The attestation store: signed attestations filed under their statement's
//// digest.
////
//// The layout is the record store's rule - a block lands only when its bytes
//// hash to its name, and a block that fails the read-back check is removed,
//// never left half-landed - with one structural addition the plan's wording
//// asks for: the envelope lives at `attestations/<statement CID>/<record
//// CID>`. The attestation lands UNDER the address its statement's bytes hash
//// to, so the directory itself states the ingest rule: an attestation is
//// filed under its statement's digest. Two issuers signing the same statement
//// coexist as two record files in one statement directory - multiple
//// attestations per subject, and any API returning "the" attestation for a
//// CID would be a bug.
////
//// `put` verifies twice before the write - the statement hashes to the
//// directory it is filed under, and the signed bytes (the envelope minus
//// `sigs`, re-canonicalised) hash to the record CID the file is named by -
//// and again after the write, by reading the bytes back. `scan` verifies on
//// read: a record whose bytes do not hash to their names is `Corrupt`, never
//// a silent miss - the module store's answer to a poisoned store.
////
//// The store is the evidence. The `(subject, predicateType, issuer)` index
//// over it (`loam/attestation_index`) is derived data - a cache, rebuildable
//// by scanning this directory, never the only place a claim lives.

import filepath
import gleam/list
import gleam/result
import loam/attestation_record
import loam/cbor
import loam/os
import loam/system
import multiformats/cid/v1

pub type Store {
  Store(directory: String)
}

/// The attestation directory: `.../eyg/attestations`, beside the module
/// blocks and the record blocks.
pub fn open(dirs: os.Directories) -> Store {
  Store(filepath.join(filepath.join(dirs.data_dir, "eyg"), "attestations"))
}

/// The path an attestation's envelope lives at: under the statement CID's
/// directory, named by the record CID. The filenames ARE the verified
/// addresses, so an address is never a path to walk.
pub fn path_for(
  store: Store,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
) -> String {
  filepath.join(
    filepath.join(store.directory, v1.to_string(statement_cid)),
    v1.to_string(record_cid),
  )
}

/// What a read found. Corruption is a distinct outcome from a miss, for the
/// reason the module and record stores give: a caller that folds corruption
/// into a miss serves over a poisoned store, and nobody finds out until the
/// evidence is gone.
pub type Read {
  /// The record is there and its bytes verify against both addresses.
  Found(statement_cid: v1.Cid, record_cid: v1.Cid, bytes: BitArray)
  /// A record is there but its bytes do not hash to their addresses, or it
  /// cannot be read at all. The reason names the addresses.
  Corrupt(reason: String)
}

/// Land the envelope under the statement CID and the record CID, verified
/// twice: the statement must hash to the directory it is filed under, and the
/// signed bytes must hash to the record CID, before the write; the written
/// file must re-verify after it. A record that fails the read-back check is
/// removed.
pub fn put(
  store: Store,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(Nil, String)) {
  use record <- system.try(record_of(bytes))
  use statement_hash <- system.then(cbor.cid_of_canonical_bytes(
    record.statement,
  ))
  use statement_hash <- system.try(statement_hash)
  case v1.to_string(statement_hash) == v1.to_string(statement_cid) {
    False ->
      system.Done(Error(
        "the statement does not hash to the address it is filed under: the bytes hash to "
        <> v1.to_string(statement_hash)
        <> ", not "
        <> v1.to_string(statement_cid),
      ))
    True -> put_with_record_check(store, statement_cid, record_cid, bytes)
  }
}

fn put_with_record_check(
  store: Store,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(Nil, String)) {
  use signed <- system.try(attestation_record.signed_bytes(bytes))
  use record_hash <- system.then(cbor.cid_of_canonical_bytes(signed))
  use record_hash <- system.try(record_hash)
  case v1.to_string(record_hash) == v1.to_string(record_cid) {
    False ->
      system.Done(Error("the bytes do not hash to " <> v1.to_string(record_cid)))
    True -> put_verified(store, statement_cid, record_cid, bytes)
  }
}

fn put_verified(
  store: Store,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(Nil, String)) {
  let path = path_for(store, statement_cid, record_cid)
  use created <- system.then(
    system.create_directory(filepath.join(
      store.directory,
      v1.to_string(statement_cid),
    )),
  )
  case created {
    Error(reason) ->
      system.Done(Error(
        "the attestation directory could not be created: " <> reason,
      ))
    Ok(Nil) -> write_block(path, statement_cid, record_cid, bytes)
  }
}

fn write_block(
  path: String,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(Nil, String)) {
  use written <- system.then(system.write_file_bits(path, bytes))
  case written {
    Error(_) -> system.Done(Error("the attestation could not be written"))
    Ok(Nil) -> read_back_verified(path, statement_cid, record_cid)
  }
}

/// The read-back bytes must re-verify against both addresses; a record that
/// fails is removed, never left half-landed.
fn read_back_verified(
  path: String,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  use contents <- system.then(read_back(path))
  case contents {
    Error(reason) ->
      remove_failed(path, "the attestation was written but " <> reason)
    Ok(contents) -> verify_landed(path, contents, statement_cid, record_cid)
  }
}

fn verify_landed(
  path: String,
  contents: BitArray,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  use verification <- system.then(verify_bytes(
    contents,
    statement_cid,
    record_cid,
  ))
  case verification {
    Ok(Nil) -> system.Done(Ok(Nil))
    Error(reason) -> remove_failed(path, "the written attestation " <> reason)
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
  system.Done(result.replace_error(
    contents,
    "could not be read back (range read failed)",
  ))
}

/// Every attestation in the store, verified on read. A stray name - a file
/// that does not parse as a CID, at either level - is not an attestation and
/// is skipped; a record whose bytes do not verify is `Corrupt`, named.
pub fn scan(store: Store) -> system.Effect(List(Read)) {
  use outcome <- system.then(system.read_directory(store.directory))
  case outcome {
    Error(_) -> system.Done([])
    Ok(names) -> scan_statement_names(store, names)
  }
}

fn scan_statement_names(
  store: Store,
  names: List(String),
) -> system.Effect(List(Read)) {
  use entries <- system.then(
    system.traverse(names, fn(name) {
      case v1.from_string(name) {
        Error(_) -> system.Done([])
        Ok(#(statement_cid, _)) -> scan_statement_dir(store, statement_cid)
      }
    }),
  )
  system.Done(list.flatten(entries))
}

fn scan_statement_dir(
  store: Store,
  statement_cid: v1.Cid,
) -> system.Effect(List(Read)) {
  let dir = filepath.join(store.directory, v1.to_string(statement_cid))
  use outcome <- system.then(system.read_directory(dir))
  case outcome {
    Error(_) -> system.Done([])
    Ok(names) -> scan_record_names(store, statement_cid, names)
  }
}

fn scan_record_names(
  store: Store,
  statement_cid: v1.Cid,
  names: List(String),
) -> system.Effect(List(Read)) {
  use entries <- system.then(
    system.traverse(names, fn(name) {
      case v1.from_string(name) {
        Error(_) -> system.Done([])
        Ok(#(record_cid, _)) -> read_verified(store, statement_cid, record_cid)
      }
    }),
  )
  system.Done(list.flatten(entries))
}

/// Read one record and verify it against both addresses: `Found` when the
/// bytes hash to their names, `Corrupt` - named - when they do not.
fn read_verified(
  store: Store,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
) -> system.Effect(List(Read)) {
  let path = path_for(store, statement_cid, record_cid)
  use info <- system.then(system.file_info(path))
  case info {
    Error(_) -> system.Done([corrupt(statement_cid, "could not be read")])
    Ok(_) -> read_and_verify(path, statement_cid, record_cid)
  }
}

fn read_and_verify(
  path: String,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
) -> system.Effect(List(Read)) {
  use contents <- system.then(read_back(path))
  case contents {
    Error(_) -> system.Done([corrupt(statement_cid, "could not be read")])
    Ok(bytes) -> {
      use verification <- system.then(verify_bytes(
        bytes,
        statement_cid,
        record_cid,
      ))
      let read = case verification {
        Ok(Nil) -> Found(statement_cid:, record_cid:, bytes:)
        Error(reason) -> corrupt(statement_cid, reason)
      }
      system.Done([read])
    }
  }
}

/// Verify envelope bytes against both addresses: the statement must hash to
/// `statement_cid`, and the signed bytes (envelope minus `sigs`,
/// re-canonicalised) must hash to `record_cid`.
fn verify_bytes(
  bytes: BitArray,
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  use record <- system.try(record_of(bytes))
  use statement_hash <- system.then(cbor.cid_of_canonical_bytes(
    record.statement,
  ))
  use statement_hash <- system.try(statement_hash)
  case v1.to_string(statement_hash) == v1.to_string(statement_cid) {
    False ->
      system.Done(Error(
        "the statement does not hash to the address it is filed under",
      ))
    True -> record_hash_check(bytes, record_cid)
  }
}

fn record_hash_check(
  bytes: BitArray,
  record_cid: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  use signed <- system.try(attestation_record.signed_bytes(bytes))
  use record_hash <- system.then(cbor.cid_of_canonical_bytes(signed))
  use record_hash <- system.try(record_hash)
  case v1.to_string(record_hash) == v1.to_string(record_cid) {
    False ->
      system.Done(Error(
        "the signed bytes do not hash to " <> v1.to_string(record_cid),
      ))
    True -> system.Done(Ok(Nil))
  }
}

fn corrupt(statement_cid: v1.Cid, detail: String) -> Read {
  Corrupt(
    "the attestation filed under "
    <> v1.to_string(statement_cid)
    <> " "
    <> detail,
  )
}

fn record_of(
  bytes: BitArray,
) -> Result(attestation_record.AttestationRecord, String) {
  case attestation_record.decode(bytes) {
    Error(reason) -> Error(reason)
    Ok(#(record, _)) -> Ok(record)
  }
}
