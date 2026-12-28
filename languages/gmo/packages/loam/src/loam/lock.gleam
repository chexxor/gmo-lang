//// The lockfile: resolved root CIDs for direct entry points (M1.75).
////
//// v1 records only what a project references directly (`@name`), never the
//// transitive closure: the closure follows from the CIDs, because a pinned
//// root's own references are content-addressed and verify themselves on
//// read. Each entry carries the provenance `record` field - which tier
//// vouched for the resolution: `"local"` (the local record registry) or
//// `"hub"` (pulled from the hub). M2 widens `record` to the signed record's
//// authority; the field exists from v1 so the format does not change when
//// that lands.
////
//// Each entry also carries an OPTIONAL `iface` field: the CID of the
//// interface block the pin's program was elaborated against. `eyg upgrade`
//// reads it - a release is an upgrade candidate only when its `accepts`
//// carries that CID - and writes it on a successful upgrade; the type
//// serializer that would compute it from a program has not landed, so
//// `eyg upgrade --iface` supplies it the first time. The field is an
//// additive extension under `eyg/lock/1`, the way the record format's
//// extension rule works: a v1 reader that knows nothing of `iface` parses
//// a lockfile carrying it, ignoring the field. A pin without the field is
//// not broken - it simply carries no interface identity yet.
////
//// Entries are sorted by name in the file (the merge driver relies on
//// sorted arrays + CID equality: conflicts are then nearly always two
//// independent additions). The format is JSON - the ecosystem's format;
//// records and bundles are JSON, and no TOML dependency exists in the
//// workspace. The spec tag `eyg/lock/1` freezes the shape.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import multiformats/cid/v1

pub const spec = "eyg/lock/1"

/// One pinned name. `record` is the provenance string: `"local"` or `"hub"`.
/// `iface` is the optional interface-block CID the pin's program was
/// elaborated against - the identity `eyg upgrade` filters releases by.
/// `table` is the optional CID of the `--classes` table that named a
/// `@packet:version` instance entry this pin resolves (§5.3): the pin records
/// the requested name (as `packet:version`), the resolved CID, and the
/// override table CID as one build input. Like `iface` it is an additive
/// extension under `eyg/lock/1`: a reader that knows nothing of `table` parses
/// a lockfile carrying it, ignoring the field.
pub type Entry {
  Entry(
    name: String,
    cid: v1.Cid,
    record: String,
    iface: Option(v1.Cid),
    table: Option(v1.Cid),
  )
}

pub type Lockfile {
  Lockfile(entries: Dict(String, Entry))
}

pub fn empty() -> Lockfile {
  Lockfile(entries: dict.new())
}

/// Parse the whole lockfile, or the reason it is not one: an unknown spec
/// tag, a duplicate name, a name that could not have come from a reference,
/// a CID that is not a CID, or a provenance string outside the v1 set. A
/// typo must not silently drop a pin.
pub fn parse(text: String) -> Result(Lockfile, String) {
  case json.parse(text, file_decoder()) {
    Error(_) -> Error("the lockfile is not a JSON object")
    Ok(#(raw_spec, raw_entries)) ->
      case raw_spec == spec {
        True -> validate_entries(raw_entries)
        False ->
          Error(
            "the lockfile spec '" <> raw_spec <> "' is not '" <> spec <> "'",
          )
      }
  }
}

fn validate_entries(raw: List(RawEntry)) -> Result(Lockfile, String) {
  case
    list.try_map(raw, fn(entry) {
      case
        invalid_name(entry.name),
        record_of(entry.record),
        parse_cid(entry.cid)
      {
        None, Ok(record), Ok(cid) ->
          case iface_of(entry.iface), table_cid_of(entry.table) {
            Ok(iface), Ok(table) ->
              Ok(Entry(entry.name, cid, record, iface: iface, table:))
            Error(reason), _ -> Error(reason)
            _, Error(reason) -> Error(reason)
          }
        Some(reason), _, _ -> Error(reason)
        _, Error(reason), _ -> Error(reason)
        _, _, Error(reason) -> Error(reason)
      }
    })
  {
    Error(reason) -> Error(reason)
    Ok(entries) ->
      case duplicate_name(entries, []) {
        Some(name) ->
          Error("the lockfile names the same package twice: " <> name)
        None ->
          Ok(
            Lockfile(
              entries: dict.from_list(
                list.map(entries, fn(entry) { #(entry.name, entry) }),
              ),
            ),
          )
      }
  }
}

fn duplicate_name(entries: List(Entry), seen: List(String)) -> Option(String) {
  case entries {
    [] -> None
    [entry, ..rest] ->
      case list.contains(seen, entry.name) {
        True -> Some(entry.name)
        False -> duplicate_name(rest, [entry.name, ..seen])
      }
  }
}

fn invalid_name(name: String) -> Option(String) {
  let has_separator = string.contains(name, "/") || string.contains(name, "\\")
  let has_parent = string.contains(name, "..")
  case name, has_separator, has_parent {
    "", _, _ -> Some("a locked name cannot be empty")
    _, True, _ ->
      Some("a locked name cannot contain a path separator: " <> name)
    _, _, True -> Some("a locked name cannot contain '..': " <> name)
    _, _, _ -> None
  }
}

fn record_of(text: String) -> Result(String, String) {
  case text {
    "local" | "hub" -> Ok(text)
    _ ->
      Error("the lockfile provenance '" <> text <> "' is not one of local, hub")
  }
}

fn parse_cid(text: String) -> Result(v1.Cid, String) {
  case v1.from_string(text) {
    Ok(#(cid, _)) -> Ok(cid)
    Error(_) -> Error("the lockfile CID is not a CID: " <> text)
  }
}

/// The optional `iface` field: absent is the ordinary pin without an
/// interface identity; a value that is not a CID is a typo, refused the way
/// the pin's own CID is refused.
fn iface_of(text: String) -> Result(Option(v1.Cid), String) {
  case text {
    "" -> Ok(None)
    _ ->
      case parse_cid(text) {
        Ok(cid) -> Ok(Some(cid))
        Error(reason) -> Error(reason)
      }
  }
}

/// The CID a name is pinned to, or `None` when the lockfile does not pin it.
pub fn get(lock: Lockfile, name: String) -> Option(v1.Cid) {
  case dict.get(lock.entries, name) {
    Ok(entry) -> Some(entry.cid)
    Error(Nil) -> None
  }
}

/// The CID a named instance entry (`@packet:version`) was pinned to at
/// `add`/lock time, or `None` when no such pin exists. The elaborate pass
/// resolves a named entry only through this pin — never through the hub.
pub fn get_version(
  lock: Lockfile,
  package: String,
  version: Int,
) -> Option(v1.Cid) {
  get(lock, package <> ":" <> int.to_string(version))
}

/// The class-table CID a named-instance pin was recorded under, or `None`
/// for ordinary pins and for pins written before `table` existed.
pub fn table_of(
  lock: Lockfile,
  package: String,
  version: Int,
) -> Option(v1.Cid) {
  case dict.get(lock.entries, package <> ":" <> int.to_string(version)) {
    Ok(entry) -> entry.table
    Error(Nil) -> None
  }
}

/// Encode: the spec tag, then the entries sorted by name. Sorted output is
/// what makes the merge driver's union deterministic.
pub fn encode(lock: Lockfile) -> String {
  let entries =
    lock.entries
    |> dict.to_list()
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
    |> list.map(fn(pair) {
      let entry = pair.1
      let iface_field = case entry.iface {
        Some(iface) -> [#("iface", json.string(v1.to_string(iface)))]
        None -> []
      }
      let table_field = case entry.table {
        Some(table) -> [#("table", json.string(v1.to_string(table)))]
        None -> []
      }
      json.object([
        #("name", json.string(entry.name)),
        #("cid", json.string(v1.to_string(entry.cid))),
        #("record", json.string(entry.record)),
        ..list.append(iface_field, table_field)
      ])
    })
  json.to_string(
    json.object([
      #("spec", json.string(spec)),
      #("entries", json.array(entries, fn(entry) { entry })),
    ]),
  )
}

/// The merge driver's core: the union of two lockfiles by name. A name both
/// sides pin to the same CID keeps one entry; a name both sides pin to
/// DIFFERENT CIDs is a conflict - the driver exits non-zero and the reader
/// resolves it by hand. v1 has no deletions and no updates, so the base is
/// not consulted; when M2 adds updates, this function grows a three-way form.
pub fn merge(ours: Lockfile, theirs: Lockfile) -> Result(Lockfile, String) {
  let conflicts =
    ours.entries
    |> dict.to_list()
    |> list.filter(fn(pair) {
      case dict.get(theirs.entries, pair.0) {
        Ok(their_entry) -> their_entry.cid != pair.1.cid
        Error(Nil) -> False
      }
    })
    |> list.map(fn(pair) { pair.0 })
  case conflicts {
    [] -> {
      let entries =
        dict.to_list(ours.entries)
        |> list.append(
          dict.to_list(theirs.entries)
          |> list.filter(fn(pair) {
            case dict.get(ours.entries, pair.0) {
              Error(Nil) -> True
              Ok(_) -> False
            }
          }),
        )
      Ok(Lockfile(entries: dict.from_list(entries)))
    }
    [name, ..rest] ->
      Error(
        "the lockfiles disagree about "
        <> name
        <> conflict_tail(rest)
        <> "; resolve the pins by hand",
      )
  }
}

fn conflict_tail(rest: List(String)) -> String {
  case rest {
    [] -> ""
    [name, ..rest] -> ", " <> name <> conflict_tail(rest)
  }
}

type RawEntry {
  RawEntry(
    name: String,
    cid: String,
    record: String,
    iface: String,
    table: String,
  )
}

/// The optional `table` field: same additive-extension rule as `iface`.
fn table_cid_of(text: String) -> Result(Option(v1.Cid), String) {
  case text {
    "" -> Ok(None)
    _ ->
      case parse_cid(text) {
        Ok(cid) -> Ok(Some(cid))
        Error(reason) -> Error(reason)
      }
  }
}

fn file_decoder() {
  use raw_spec <- decode.field("spec", decode.string)
  use raw_entries <- decode.field("entries", decode.list(entry_decoder()))
  decode.success(#(raw_spec, raw_entries))
}

fn entry_decoder() {
  use name <- decode.field("name", decode.string)
  use cid <- decode.field("cid", decode.string)
  use record <- decode.field("record", decode.string)
  // The optional `iface` field: an additive extension under eyg/lock/1, so
  // a lockfile written by `eyg upgrade` still parses for a v1 reader.
  use iface <- decode.optional_field("iface", "", decode.string)
  use table <- decode.optional_field("table", "", decode.string)
  decode.success(RawEntry(name:, cid:, record:, iface:, table:))
}
