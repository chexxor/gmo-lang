//// Local package records: the resolver's tier 0.
////
//// A record names a package and the module CID it resolves to, with the trust
//// the content arrived under. `eyg add` writes them; `eyg run`/`check`/`eval`
//// resolve names through them before the hub. The format is deliberately the
//// plain JSON a store block already is - M2 replaces it with signed
//// namespace records (DAG-CBOR) anchored in git and DNS, and this file is the
//// interim form that keeps `eyg add` usable until then.

import filepath
import gleam/dynamic/decode
import gleam/json
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import loam/os
import loam/system
import multiformats/cid/v1

pub type Registry {
  Registry(directory: String)
}

/// The trust a record carries - the tier that produced it, never its
/// contents (roadmap ruling §7). `Unkeyed`: CIDs verified, provenance is the
/// channel the record arrived on (`eyg add`). `Keyed`: a key was recorded for
/// this name and signatures verified against it - the level both `eyg resolve`
/// (verified against the told fingerprint) and `eyg trust` (the pin ceremony)
/// promote to. `Named`: bound to a globally resolvable name - held behind a
/// trigger: it lands with the standing anchors (chunks c/g), when a name
/// resolves without a told fingerprint. A promotion never demotes: a record
/// already above `unkeyed` stands.
pub type Trust {
  Unkeyed
  Keyed
  Named
}

pub type Record {
  Record(name: String, module: v1.Cid, trust: Trust, added_at: Int)
}

/// The registry under the platform data directory: `.../eyg/records`.
pub fn open(dirs: os.Directories) -> Registry {
  Registry(filepath.join(filepath.join(dirs.data_dir, "eyg"), "records"))
}

/// The path a record's JSON lives at. A name that could walk out of the
/// registry directory is refused here, before any file is written.
pub fn path_for(registry: Registry, name: String) {
  filepath.join(registry.directory, name <> ".json")
}

fn invalid_name(name: String) -> Option(String) {
  let has_separator = string.contains(name, "/") || string.contains(name, "\\")
  let has_parent = string.contains(name, "..")
  case name, has_separator, has_parent {
    "", _, _ -> Some("a package name cannot be empty")
    _, True, _ ->
      Some("a package name cannot contain a path separator: " <> name)
    _, _, True -> Some("a package name cannot contain '..': " <> name)
    _, _, _ -> None
  }
}

pub fn put(
  registry: Registry,
  record: Record,
) -> system.Effect(Result(Nil, String)) {
  case invalid_name(record.name) {
    Some(reason) -> system.Done(Error(reason))
    None -> write_record(registry, record)
  }
}

fn write_record(
  registry: Registry,
  record: Record,
) -> system.Effect(Result(Nil, String)) {
  let path = path_for(registry, record.name)
  use created <- system.then(system.create_directory(registry.directory))
  case created {
    Error(reason) ->
      system.Done(Error(
        "the records directory could not be created: " <> reason,
      ))
    Ok(Nil) -> write_file(path, encode(record))
  }
}

fn write_file(
  path: String,
  contents: String,
) -> system.Effect(Result(Nil, String)) {
  use written <- system.then(system.write_file(path, contents))
  written
  |> result.replace_error("the record could not be written")
  |> result.map(fn(_) { Nil })
  |> system.Done
}

/// The record a name resolves to, or `None` when there is no record (or the
/// record file is not readable as one). A miss here means the name is not
/// local; the resolver goes on to the hub.
pub fn get(registry: Registry, name: String) -> system.Effect(Option(Record)) {
  let path = path_for(registry, name)
  use contents <- system.then(system.read_file(path))
  case contents {
    Error(_) -> system.Done(None)
    Ok(text) -> system.Done(decode_record(text))
  }
}

/// Every readable record in the registry. A file that does not decode is
/// skipped, not fatal: one bad record must not hide the rest.
pub fn all(registry: Registry) -> system.Effect(List(Record)) {
  use outcome <- system.then(system.read_directory(registry.directory))
  case outcome {
    Error(_) -> system.Done([])
    Ok(paths) -> read_all_records(registry, paths)
  }
}

fn read_all_records(
  registry: Registry,
  paths: List(String),
) -> system.Effect(List(Record)) {
  use records <- system.then(
    system.traverse(paths, fn(name) {
      case string.ends_with(name, ".json") {
        True -> read_record_file(filepath.join(registry.directory, name))
        False -> system.Done(None)
      }
    }),
  )
  system.Done(list_filter_map(records))
}

fn read_record_file(path: String) -> system.Effect(Option(Record)) {
  use contents <- system.then(system.read_file(path))
  system.Done(case contents {
    Ok(text) -> decode_record(text)
    Error(_) -> None
  })
}

fn list_filter_map(maybes: List(Option(Record))) -> List(Record) {
  case maybes {
    [] -> []
    [Some(record), ..rest] -> [record, ..list_filter_map(rest)]
    [None, ..rest] -> list_filter_map(rest)
  }
}

fn decode_record(text: String) -> Option(Record) {
  case json.parse(text, record_decoder()) {
    Ok(raw) ->
      case invalid_name(raw.name), trust_of(raw.trust) {
        None, Ok(trust) ->
          case parse_module(raw.module) {
            Ok(module) -> Some(Record(raw.name, module, trust, raw.added_at))
            Error(_) -> None
          }
        _, _ -> None
      }
    Error(_) -> None
  }
}

type Raw {
  Raw(name: String, module: String, trust: String, added_at: Int)
}

fn record_decoder() {
  use name <- decode.field("name", decode.string)
  use module <- decode.field("module", decode.string)
  use trust <- decode.field("trust", decode.string)
  use added_at <- decode.field("added_at", decode.int)
  decode.success(Raw(name:, module:, trust:, added_at:))
}

fn trust_of(text: String) {
  case text {
    "unkeyed" -> Ok(Unkeyed)
    "keyed" -> Ok(Keyed)
    "named" -> Ok(Named)
    other -> Error("unknown trust level: " <> other)
  }
}

fn parse_module(text: String) {
  case v1.from_string(text) {
    Ok(#(module, _)) -> Ok(module)
    Error(_) -> Error("the record's module is not a CID: " <> text)
  }
}

fn encode(record: Record) -> String {
  json.to_string(
    json.object([
      #("spec", json.string("eyg/pkg/1")),
      #("name", json.string(record.name)),
      #("module", json.string(v1.to_string(record.module))),
      #("trust", json.string(encode_trust(record.trust))),
      #("added_at", json.int(record.added_at)),
    ]),
  )
}

fn encode_trust(trust: Trust) -> String {
  case trust {
    Unkeyed -> "unkeyed"
    Keyed -> "keyed"
    Named -> "named"
  }
}
