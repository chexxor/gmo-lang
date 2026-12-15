//// The cache is the witness (M2 chunk b, rollback protection).
////
//// Roadmap response §5.3: the cache file is part of the security model, not
//// just performance. It remembers, per name, the last record seen - its
//// seq, its CID, and the key that signed it - so a rollback (seq
//// regression), a fork (same seq, different CID), or a key swap after TOFU
//// is visible without re-fetching history. First contact is TOFU: the
//// resolver prints the fingerprint and pins it, like SSH.
////
//// The cache stores scalars, not the old record. The full token-mapping
//// check needs the old record's releases, and the resolver fetches the
//// last-seen record by CID and runs `ns.verify_transition` on it. What
//// this module adds is the cheap pre-check that catches rollback and fork
//// from memory alone, the fingerprint TOFU pins, and the per-name storage
//// the resolver reads and writes.

import filepath
import gleam/dynamic/decode
import gleam/json
import gleam/option.{type Option, None, Some}
import gleam/result
import loam/ns
import loam/os
import loam/system
import multiformats/cid/v1

/// What was last seen for a name: the seq and CID of the record, and the key
/// that signed it (the TOFU fingerprint).
pub type Seen {
  Seen(seq: Int, record_cid: v1.Cid, key: String)
}

/// The entry a record and its CID produce. The key is the record's active
/// signing key - the fingerprint TOFU pins on first contact.
pub fn entry(record: ns.Record, record_cid: v1.Cid) -> Seen {
  Seen(seq: record.seq, record_cid: record_cid, key: record.keys.active)
}

/// First contact is TOFU: there is nothing to compare against yet, so there
/// is nothing wrong. The resolver prints `fingerprint` and pins it.
pub fn is_first_contact(seen: Option(Seen)) -> Bool {
  case seen {
    None -> True
    Some(_) -> False
  }
}

/// The cheap pre-check from memory alone: rollback and fork. `None` means
/// "nothing wrong that memory can see" - the full token-mapping and chain
/// checks ride `ns.verify_transition` against the fetched old record. A key
/// change is NOT flagged here: legitimate rotation exists (the predecessor's
/// `keys.next` pre-commits to it), so a key change is a signal for the
/// resolver to escalate (`key_changed`), never a hard failure by itself.
pub fn seen_problem(
  seen: Option(Seen),
  record: ns.Record,
  record_cid: v1.Cid,
) -> Option(ns.Problem) {
  case seen {
    None -> None
    Some(s) ->
      case record.seq < s.seq {
        True -> Some(ns.SeqRegression)
        False ->
          case record.seq == s.seq, record_cid != s.record_cid {
            True, True -> Some(ns.Fork)
            _, _ -> None
          }
      }
  }
}

/// The TOFU fingerprint: the key that signed the pinned record. The resolver
/// prints it on first contact and compares it on every later one; a mismatch
/// escalates to the full key validation, which needs the old record.
pub fn fingerprint(seen: Seen) -> String {
  seen.key
}

/// The signal, not the failure: true when the record is signed by a key the
/// witness did not pin. The resolver escalates to `ns.verify_transition`'s
/// key rule against the old record before believing a rotation.
pub fn key_changed(seen: Seen, record: ns.Record) -> Bool {
  seen.key != record.keys.active
}

/// The witness store: one JSON file per name (the shape `loam/records.gleam`
/// uses) under a `names` directory in the platform data directory.
pub type Cache {
  Cache(directory: String)
}

/// The witness directory: `.../eyg/names`, beside the records.
pub fn open(dirs: os.Directories) -> Cache {
  Cache(filepath.join(filepath.join(dirs.data_dir, "eyg"), "names"))
}

/// The path a name's entry lives at. A name that could walk out of the
/// directory is refused at `put`, before any file is written.
pub fn path_for(cache: Cache, name: String) {
  filepath.join(cache.directory, name <> ".json")
}

/// Pin what was seen for a name. A name that could walk out of the directory
/// is refused here, with the record registry's own name rules.
pub fn put(
  cache: Cache,
  name: String,
  seen: Seen,
) -> system.Effect(Result(Nil, String)) {
  case ns.name_problem(name) {
    Some(reason) -> system.Done(Error(reason))
    None -> write_seen(cache, name, seen)
  }
}

fn write_seen(
  cache: Cache,
  name: String,
  seen: Seen,
) -> system.Effect(Result(Nil, String)) {
  let path = path_for(cache, name)
  use created <- system.then(system.create_directory(cache.directory))
  case created {
    Error(reason) ->
      system.Done(Error("the cache directory could not be created: " <> reason))
    Ok(Nil) -> write_file(path, encode_seen(seen))
  }
}

fn write_file(
  path: String,
  contents: String,
) -> system.Effect(Result(Nil, String)) {
  use written <- system.then(system.write_file(path, contents))
  written
  |> result.replace_error("the cache entry could not be written")
  |> result.map(fn(_) { Nil })
  |> system.Done
}

/// The last entry seen for a name, or `None` when there is none (first
/// contact) or the file is not readable as one. A corrupt witness file is a
/// miss, not a crash: the resolver falls back to TOFU and re-pins.
pub fn get(cache: Cache, name: String) -> system.Effect(Option(Seen)) {
  let path = path_for(cache, name)
  use contents <- system.then(system.read_file(path))
  case contents {
    Error(_) -> system.Done(None)
    Ok(text) -> system.Done(decode_seen(text))
  }
}

fn encode_seen(seen: Seen) -> String {
  json.to_string(
    json.object([
      #("seq", json.int(seen.seq)),
      #("record_cid", json.string(v1.to_string(seen.record_cid))),
      #("key", json.string(seen.key)),
    ]),
  )
}

type RawSeen {
  RawSeen(seq: Int, record_cid: String, key: String)
}

fn seen_decoder() {
  use seq <- decode.field("seq", decode.int)
  use record_cid <- decode.field("record_cid", decode.string)
  use key <- decode.field("key", decode.string)
  decode.success(RawSeen(seq:, record_cid:, key:))
}

fn decode_seen(text: String) -> Option(Seen) {
  case json.parse(text, seen_decoder()) {
    Ok(raw) ->
      case v1.from_string(raw.record_cid) {
        Ok(#(cid, _)) -> Some(Seen(seq: raw.seq, record_cid: cid, key: raw.key))
        Error(_) -> None
      }
    Error(_) -> None
  }
}
