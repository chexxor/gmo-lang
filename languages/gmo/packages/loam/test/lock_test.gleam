//// The lockfile: resolved root CIDs for direct entry points. Parse refuses
//// anything that is not `eyg/lock/1`; encode sorts by name; the merge driver
//// unions independent additions and conflicts only on same-name-different-CID.

import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import loam/lock
import multiformats/cid/v1

// Two module CIDs this suite can name: the modules `"hi"` and
// `"hi from dep"`, computed with `eyg cid` on 2026-12-15.
const cid_a = "baguqeeradgbxb3kyut2p2esfnbrbdurmj5nmatuxzf7ckbbjdixvcswvdrva"

const cid_b = "baguqeeraqjlqlvekqorbdg4ignhaymjeojwryijrw7jy2yrhtoidvbtejswa"

fn test_cid(text: String) -> v1.Cid {
  case v1.from_string(text) {
    Ok(#(cid, _)) -> cid
    Error(_) -> panic as { "the test CID is not a CID: " <> text }
  }
}

fn lock_with(entries: List(#(String, v1.Cid, String))) -> lock.Lockfile {
  lock.Lockfile(
    entries: dict.from_list(
      list.map(entries, fn(entry) {
        #(
          entry.0,
          lock.Entry(entry.0, entry.1, entry.2, iface: None, table: None),
        )
      }),
    ),
  )
}

fn entry_json(name: String, cid: String, record: String) -> String {
  "{ \"name\": \""
  <> name
  <> "\", \"cid\": \""
  <> cid
  <> "\", \"record\": \""
  <> record
  <> "\" }"
}

fn lock_json(entries: List(String)) -> String {
  "{ \"spec\": \"eyg/lock/1\", \"entries\": ["
  <> string.join(entries, ", ")
  <> "] }"
}

pub fn parse_encode_round_trip_test() {
  let file =
    lock_with([
      #("utils", test_cid(cid_b), "hub"),
      #("hello", test_cid(cid_a), "local"),
    ])
  file
  |> lock.encode()
  |> lock.parse()
  |> should.be_ok()
  |> should.equal(file)
}

pub fn encode_sorts_by_name_test() {
  // z first in the dict, a second: the encoded file must still be sorted,
  // because the merge driver's union is deterministic only on sorted arrays.
  let file =
    lock_with([
      #("zeta", test_cid(cid_a), "hub"),
      #("alpha", test_cid(cid_b), "local"),
    ])
  let encoded = lock.encode(file)
  let parts = string.split(encoded, "\"name\":\"")
  case parts {
    [_, first, second] -> {
      first |> string.starts_with("alpha") |> should.be_true()
      second |> string.starts_with("zeta") |> should.be_true()
    }
    _ -> panic as "the encoded lockfile must carry exactly two entries"
  }
}

pub fn get_test() {
  let file = lock_with([#("hello", test_cid(cid_a), "local")])
  lock.get(file, "hello") |> should.equal(Some(test_cid(cid_a)))
  lock.get(file, "utils") |> should.equal(None)
}

pub fn parse_rejects_an_unknown_spec_test() {
  "{ \"spec\": \"eyg/lock/2\", \"entries\": [] }"
  |> lock.parse()
  |> should.be_error()
}

pub fn parse_rejects_a_duplicate_name_test() {
  lock_json([
    entry_json("hello", cid_a, "local"),
    entry_json("hello", cid_a, "hub"),
  ])
  |> lock.parse()
  |> should.be_error()
}

pub fn parse_rejects_a_bad_cid_test() {
  lock_json([entry_json("hello", "notacid", "local")])
  |> lock.parse()
  |> should.be_error()
}

pub fn parse_rejects_a_bad_provenance_test() {
  lock_json([entry_json("hello", cid_a, "maybe")])
  |> lock.parse()
  |> should.be_error()
}

pub fn parse_rejects_a_name_that_could_walk_out_test() {
  lock_json([entry_json("../etc", cid_a, "local")])
  |> lock.parse()
  |> should.be_error()
}

pub fn merge_unions_independent_additions_test() {
  let ours = lock_with([#("hello", test_cid(cid_a), "local")])
  let theirs = lock_with([#("utils", test_cid(cid_b), "hub")])
  let merged = lock.merge(ours, theirs)
  should.be_ok(merged)
  case merged {
    Ok(file) -> {
      lock.get(file, "hello") |> should.equal(Some(test_cid(cid_a)))
      lock.get(file, "utils") |> should.equal(Some(test_cid(cid_b)))
    }
    Error(_) -> panic as "independent additions must merge"
  }
}

pub fn merge_keeps_one_entry_when_both_sides_pin_the_same_cid_test() {
  let ours = lock_with([#("hello", test_cid(cid_a), "local")])
  let theirs = lock_with([#("hello", test_cid(cid_a), "hub")])
  let merged = lock.merge(ours, theirs)
  case merged {
    Ok(file) -> {
      lock.get(file, "hello") |> should.equal(Some(test_cid(cid_a)))
      // One entry, not two: the dict keys by name.
      file.entries |> dict.size() |> should.equal(1)
    }
    Error(_) -> panic as "same name, same CID is not a conflict"
  }
}

pub fn merge_conflicts_on_same_name_different_cid_test() {
  let ours = lock_with([#("hello", test_cid(cid_a), "local")])
  let theirs = lock_with([#("hello", test_cid(cid_b), "hub")])
  lock.merge(ours, theirs)
  |> should.be_error()
  |> should.equal(
    "the lockfiles disagree about hello; resolve the pins by hand",
  )
}

pub fn merge_conflict_lists_every_name_test() {
  let ours =
    lock_with([
      #("hello", test_cid(cid_a), "local"),
      #("utils", test_cid(cid_b), "hub"),
    ])
  let theirs =
    lock_with([
      #("hello", test_cid(cid_b), "hub"),
      #("utils", test_cid(cid_a), "local"),
    ])
  case lock.merge(ours, theirs) {
    Error(reason) -> {
      reason |> string.contains("hello") |> should.be_true()
      reason |> string.contains("utils") |> should.be_true()
    }
    Ok(_) -> panic as "two disagreeing pins must conflict"
  }
}

fn entry_json_with_iface(
  name: String,
  cid: String,
  record: String,
  iface: String,
) -> String {
  "{ \"name\": \""
  <> name
  <> "\", \"cid\": \""
  <> cid
  <> "\", \"record\": \""
  <> record
  <> "\", \"iface\": \""
  <> iface
  <> "\" }"
}

pub fn the_iface_field_round_trips_test() {
  // A pin carrying its interface identity: encode writes the field, parse
  // reads it back, and the entry keeps the CID the interface names. This is
  // also the v1-reader guarantee in the other direction: a lockfile carrying
  // `iface` is a valid eyg/lock/1 document.
  let entry =
    lock.Entry(
      name: "hello",
      cid: test_cid(cid_a),
      record: "local",
      iface: Some(test_cid(cid_b)),
      table: None,
    )
  let file = lock.Lockfile(entries: dict.from_list([#("hello", entry)]))
  let text = lock.encode(file)
  string.contains(text, "\"iface\"") |> should.be_true()
  case lock.parse(text) {
    Error(reason) -> panic as { "the iface field must parse: " <> reason }
    Ok(parsed) ->
      case dict.get(parsed.entries, "hello") {
        Ok(locked_entry) ->
          locked_entry.iface |> should.equal(Some(test_cid(cid_b)))
        Error(Nil) -> panic as "the pin must survive"
      }
  }
}

pub fn a_pin_without_the_iface_field_carries_none_test() {
  // The v1 shape: no iface field at all. It parses, the entry carries None,
  // and encoding it writes no iface field - the extension is additive.
  let file = lock_json([entry_json("hello", cid_a, "local")])
  case lock.parse(file) {
    Error(reason) -> panic as { "the v1 shape must parse: " <> reason }
    Ok(parsed) -> {
      case dict.get(parsed.entries, "hello") {
        Ok(entry) -> entry.iface |> should.equal(None)
        Error(Nil) -> panic as "the pin must survive"
      }
      string.contains(lock.encode(parsed), "\"iface\"")
      |> should.be_false()
    }
  }
}

pub fn parse_rejects_a_bad_iface_cid_test() {
  // A typo in the interface identity is refused the way a typo in the pin's
  // own CID is refused - it must not silently drop the identity.
  lock_json([entry_json_with_iface("hello", cid_a, "local", "notacid")])
  |> lock.parse()
  |> should.be_error()
}
