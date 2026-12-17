//// `eyg trust`: the known_hosts of the record tier (plan W2).
////
//// A trust pin is config, not content: `<config_dir>/eyg/trust/<name>.json`
//// names the key a name's records must be signed by, and the locator the key
//// was seen at - the anchor the update path re-resolves through (W1's consult
//// step 2). The pin survives offline because it is a file, never network
//// state.
////
//// Three rules shape everything below:
////
//// - **The ceremony is explicit**: TOFU on first use is rejected outright -
////   it is the "unkeyed silently upgrades" failure with a good first
////   impression. A name with no pin does not resolve; it refuses.
//// - **A pin is an overwrite target, never a silent one**: `eyg trust` over
////   an existing pin refuses unless `--force` names the overwrite, and an
////   imported set that collides refuses whole.
//// - **Trust comes from the tier that produced the record, not from its
////   contents**: a record that arrived inside a `.eygpkg` stays `unkeyed`
////   until confirmed against an anchor you configured. Nothing here creates a
////   pin from a bundle; only the ceremony does.
////
//// The resolution path (`resolve`) is the record tier's: the pin is the only
//// key a name's record is verified against, the pin's locator is the only
//// anchor asked, and a key mismatch is a named, terminal refusal - it never
//// falls through to another anchor, and never to the hub.

import eyg/cli/internal/config
import eyg/cli/internal/keyids
import filepath
import gleam/bit_array
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import kryptos/eddsa
import loam/ns
import loam/ns_cache
import loam/ns_errors
import loam/ns_record
import loam/os
import loam/record_store
import loam/resolver
import loam/system
import multiformats/cid/v1
import ogre/origin

/// One trust pin: the name, the key the record tier signs with (the id the
/// record carries and the public material it verifies against), the locator
/// the key was seen at, when it was pinned, and - since the anchor-kind
/// reservation (roadmap resolution 10, `spec/lock_format.md`) - the kind of
/// anchor the locator belongs to. `None` is the v1 pin: no kind recorded,
/// resolving exactly as it did before the field existed. Nothing migrates
/// implicitly; the kind is recorded where the ceremony sees it.
pub type Pin {
  Pin(
    name: String,
    keyid: String,
    public_key: eddsa.PublicKey,
    from: String,
    pinned_at: Int,
    anchor_kind: Option(AnchorKind),
  )
}

/// The anchor kind a pin's locator belongs to - the vocabulary
/// `spec/lock_format.md` reserves for the vouching anchor, minus
/// "lockfile", which is a source, not an anchor.
pub type AnchorKind {
  DnsTxt
  WellKnown
  Git
}

pub fn kind_to_wire(kind: AnchorKind) -> String {
  case kind {
    DnsTxt -> "dns-txt"
    WellKnown -> "well-known"
    Git -> "git"
  }
}

/// The wire form, refused by name: a kind outside the vocabulary names no
/// anchor this tier climbs, and the ceremony says so instead of pinning a
/// locator whose kind cannot be recorded.
pub fn kind_from_wire(text: String) -> Result(AnchorKind, String) {
  case text {
    "dns-txt" -> Ok(DnsTxt)
    "well-known" -> Ok(WellKnown)
    "git" -> Ok(Git)
    _ ->
      Error(
        "the anchor kind '"
        <> text
        <> "' is not one of dns-txt, well-known, git",
      )
  }
}

/// One `eyg trust <name> <pubkey> --from <origin> [--anchor <kind>]`
/// invocation. `public_key_text` is the key as a human carries it: PEM, or
/// the hex of the raw ed25519 public key bytes. `anchor_kind` is the kind
/// text as typed - validated in `add`, never before.
pub type Request {
  Request(
    name: String,
    public_key_text: String,
    from: String,
    force: Bool,
    anchor_kind: Option(String),
  )
}

/// What a successful resolution produced: the record, its CID, and where the
/// answer came from. The witness entry and the record's canonical bytes have
/// been landed by the time this is returned - the resolver's own contract for
/// what follows a resolution.
pub type Resolved {
  Resolved(record: ns.Record, cid: v1.Cid, source: resolver.Source)
}

// ---------------------------------------------------------------------------
// the ceremony
// ---------------------------------------------------------------------------

/// `eyg trust <name> <pubkey> --from <origin> [--anchor <kind>] [--force]`:
/// pin the key. The locator is stored alongside the key because the update
/// path re-resolves through it; a pubkey hash alone is not enough. The
/// anchor kind, when named, is recorded beside them (resolution 10): the
/// vouching path becomes auditable end to end. An existing pin refuses
/// unless `--force` names the overwrite.
pub fn add(
  request: Request,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  case ns.name_problem(request.name) {
    Some(reason) -> system.Done(Error(reason))
    None ->
      case origin.from_string(request.from) {
        Error(_) ->
          system.Done(Error(
            "the locator '"
            <> request.from
            <> "' is not an origin: an anchor is something like https://anchor.example.org",
          ))
        Ok(_) ->
          case anchor_kind_of_input(request.anchor_kind) {
            Error(reason) -> system.Done(Error(reason))
            Ok(anchor_kind) ->
              case parse_public_key(request.public_key_text) {
                Error(reason) -> system.Done(Error(reason))
                Ok(public_key) -> {
                  let keyid = keyids.of_public_key(public_key)
                  use existing <- system.then(read_pin(dirs, request.name))
                  case existing, request.force {
                    Some(pin), False ->
                      system.Done(Error(
                        "`"
                        <> request.name
                        <> "` is already pinned to key "
                        <> pin.keyid
                        <> "; re-trusting over a pinned key is an explicit act - pass --force to overwrite it",
                      ))
                    _, _ -> {
                      use now <- system.then(system.now())
                      let pin =
                        Pin(
                          name: request.name,
                          keyid:,
                          public_key:,
                          from: request.from,
                          pinned_at: now,
                          anchor_kind:,
                        )
                      use written <- system.then(write_pin(dirs, pin))
                      use Nil <- system.try(written)
                      use Nil <- system.then(
                        system.stdout(add_summary(request, keyid, now)),
                      )
                      system.Done(Ok(0))
                    }
                  }
                }
              }
          }
      }
  }
}

/// The kind as the ceremony receives it: absent, or one of the three the
/// vocabulary carries. "unspecified" is refused here - it is the ABSENCE
/// of a kind, and a ceremony that names it means something else; the reader
/// side (`anchor_kind_of`) takes it as absence, the v1 pin's spelling.
fn anchor_kind_of_input(
  text: Option(String),
) -> Result(Option(AnchorKind), String) {
  case text {
    None -> Ok(None)
    Some("unspecified") ->
      Error(
        "the anchor kind 'unspecified' is the absence of a kind: omit --anchor for a pin that records none",
      )
    Some(kind) ->
      kind_from_wire(kind)
      |> result.map(fn(kind) { Some(kind) })
  }
}

fn add_summary(request: Request, keyid: String, pinned_at: Int) -> String {
  let anchor_line = case request.anchor_kind {
    None -> ""
    Some(kind) -> "\n  anchor: " <> kind
  }
  "trusted "
  <> request.name
  <> "\n  key: "
  <> keyid
  <> "\n  from: "
  <> request.from
  <> anchor_line
  <> "\n  pinned: "
  <> int.to_string(pinned_at)
  <> "\n"
}

/// `eyg trust list`: every pin, by name.
pub fn list(config: config.Config) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  use pins <- system.then(read_all_pins(dirs))
  use Nil <- system.then(system.stdout(list_summary(pins)))
  system.Done(Ok(0))
}

fn list_summary(pins: List(Pin)) -> String {
  case pins {
    [] ->
      "no trusted keys yet; `eyg trust <name> <pubkey> --from <origin>` pins one\n"
    _ ->
      string.join(
        list.sort(pins, fn(a, b) { string.compare(a.name, b.name) })
          |> list.map(fn(pin) {
            pin.name
            <> "  key "
            <> pin.keyid
            <> "  from "
            <> pin.from
            <> anchor_suffix(pin.anchor_kind)
            <> "  (pinned "
            <> int.to_string(pin.pinned_at)
            <> ")"
          }),
        "\n",
      )
      <> "\n"
  }
}

/// The list names the kind when the pin records one; a v1 pin lists
/// exactly as it did before the field existed.
fn anchor_suffix(kind: Option(AnchorKind)) -> String {
  case kind {
    None -> ""
    Some(kind) -> "  anchor " <> kind_to_wire(kind)
  }
}

// ---------------------------------------------------------------------------
// export / import: a pin set is config a team shares, not files anyone
// hand-edits
// ---------------------------------------------------------------------------

/// `eyg trust --export <file>`: the whole pin set, as one JSON document.
pub fn export(
  config: config.Config,
  file: String,
) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  use pins <- system.then(read_all_pins(dirs))
  use written <- system.then(system.write_file(file, export_document(pins)))
  case written {
    Error(_) -> system.Done(Error("the pin set could not be written: " <> file))
    Ok(_) -> {
      use Nil <- system.then(system.stdout(
        "exported "
        <> int.to_string(list.length(pins))
        <> " trust pin(s) to "
        <> file
        <> "\n",
      ))
      system.Done(Ok(0))
    }
  }
}

/// `eyg trust --import <file> [--force]`: land a pin set. The whole set is
/// pre-checked before anything is written: a name already pinned, without
/// `--force`, refuses the import whole - re-trusting over a pin is the
/// explicit act it is, in the ceremony and in the file.
pub fn import_pins(
  config: config.Config,
  file: String,
  force: Bool,
) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  use contents <- system.then(system.read_file(file))
  case contents {
    Error(_) -> system.Done(Error("the pin set could not be read: " <> file))
    Ok(text) ->
      case decode_pin_set(text) {
        Error(reason) -> system.Done(Error(reason))
        Ok(pins) -> land_imported(dirs, pins, force)
      }
  }
}

fn land_imported(
  dirs: os.Directories,
  pins: List(Pin),
  force: Bool,
) -> system.Effect(Result(Int, String)) {
  let names = list.map(pins, fn(pin) { pin.name })
  use existing <- system.then(
    system.traverse(names, fn(name) { read_pin(dirs, name) }),
  )
  let collisions =
    some_values(
      list.map(list.zip(names, existing), fn(pair) {
        case pair.1 {
          Some(pin) -> Some(pair.0 <> " (pinned to " <> pin.keyid <> ")")
          None -> None
        }
      }),
    )
  case collisions, force {
    [], _ -> land_pins(dirs, pins)
    [_, ..], False ->
      system.Done(Error(
        "already trusted: "
        <> string.join(collisions, ", ")
        <> "; pass --force to overwrite them",
      ))
    [_, ..], True -> land_pins(dirs, pins)
  }
}

/// Land the imported pins, one write each, counting what landed. The whole
/// set has been pre-checked before this runs: nothing here collides, or the
/// caller named the overwrite with `--force`.
fn land_pins(
  dirs: os.Directories,
  pins: List(Pin),
) -> system.Effect(Result(Int, String)) {
  case pins {
    [] -> system.Done(Ok(0))
    [pin, ..rest] -> {
      use written <- system.then(write_pin(dirs, pin))
      use Nil <- system.try(written)
      use counted <- system.then(land_pins(dirs, rest))
      use count <- system.try(counted)
      system.Done(Ok(count + 1))
    }
  }
}

fn export_document(pins: List(Pin)) -> String {
  json.to_string(
    json.object([
      #("spec", json.string("eyg/trust-set/1")),
      #("pins", json.array(pins, pin_json)),
    ]),
  )
}

fn pin_json(pin: Pin) -> json.Json {
  json.object(
    list.append(
      [
        #("spec", json.string("eyg/trust/1")),
        #("name", json.string(pin.name)),
        #("keyid", json.string(pin.keyid)),
        #("public_key", json.string(encode_public_key(pin.public_key))),
        #("from", json.string(pin.from)),
        #("pinned_at", json.int(pin.pinned_at)),
      ],
      case pin.anchor_kind {
        Some(kind) -> [#("anchor_kind", json.string(kind_to_wire(kind)))]
        None -> []
      },
    ),
  )
}

// ---------------------------------------------------------------------------
// the resolution path: the pin is the only key, the locator the only anchor,
// and a mismatch is terminal
// ---------------------------------------------------------------------------

/// Resolve a name through the record tier: the pin supplies the key and the
/// anchor, the resolver verifies the record's signatures against the pin, and
/// the outcome lands (the record's canonical bytes under its CID, the witness
/// entry beside them). A name with no pin refuses - TOFU is not a thing here.
/// A record signed by a different key refuses by name and stops: it never
/// falls through to another anchor, and never to the hub.
pub fn resolve(
  config: config.Config,
  name: String,
) -> system.Effect(Result(Resolved, String)) {
  let config.Config(dirs:, ..) = config
  case ns.name_problem(name) {
    Some(reason) -> system.Done(Error(reason))
    None -> {
      use pin <- system.then(read_pin(dirs, name))
      case pin {
        None ->
          system.Done(Error(
            "no trusted key for `"
            <> name
            <> "`: `eyg trust "
            <> name
            <> " <pubkey> --from <origin>` pins one first - TOFU on first use is rejected outright",
          ))
        Some(pin) ->
          case origin.from_string(pin.from) {
            Error(_) ->
              system.Done(Error(
                "the pin for `"
                <> name
                <> "` was placed at '"
                <> pin.from
                <> "', which is not an origin; re-pin with --from <origin>",
              ))
            Ok(site) -> {
              use outcome <- system.then(
                resolver.lookup(
                  [resolver.HttpsAnchor(site)],
                  name,
                  record_store.open(dirs),
                  ns_cache.open(dirs),
                  [#(pin.keyid, pin.public_key)],
                ),
              )
              case outcome {
                Ok(resolved) -> land_resolved(dirs, name, resolved)
                Error(ns_errors.KeyMismatch) ->
                  system.Done(Error(
                    "key mismatch: the record at "
                    <> pin.from
                    <> " for `"
                    <> name
                    <> "` names a key other than the pinned "
                    <> pin.keyid
                    <> "; the name is not resolved anywhere else - not through another anchor, not through the hub",
                  ))
                Error(class) -> system.Done(Error(class_text(class)))
              }
            }
          }
      }
    }
  }
}

/// The caller's duties after a successful lookup: the record's canonical
/// bytes land under its CID (the store verifies them on the way in), and the
/// witness entry pins what was seen - the resolver's own contract for what
/// follows a resolution.
fn land_resolved(
  dirs: os.Directories,
  name: String,
  resolved: resolver.Outcome,
) -> system.Effect(Result(Resolved, String)) {
  use canonical <- system.try(ns_record.canonical(resolved.record))
  use landed <- system.then(record_store.put(
    record_store.open(dirs),
    resolved.cid,
    canonical,
  ))
  use Nil <- system.try(landed)
  use pinned <- system.then(ns_cache.put(
    ns_cache.open(dirs),
    name,
    ns_cache.entry(resolved.record, resolved.cid),
  ))
  use Nil <- system.try(pinned)
  system.Done(
    Ok(Resolved(
      record: resolved.record,
      cid: resolved.cid,
      source: resolved.source,
    )),
  )
}

fn class_text(class: ns_errors.Class) -> String {
  case class {
    ns_errors.Transient ->
      "the anchor could not be reached: a transport failure, and there is no other tier to fall to here"
    ns_errors.Absent -> "the anchor carries no record for this name"
    ns_errors.Unauthorized ->
      "the anchor's record did not verify: a signature, a name, or a threshold it did not meet"
    ns_errors.KeyMismatch ->
      "key mismatch: the anchor's record names a key other than the pinned one"
    ns_errors.Stale ->
      "the record is stale: expired, rolled back, or forked against what was seen before"
    ns_errors.Corrupt ->
      "the anchor's bytes are not a sound record for this name"
  }
}

// ---------------------------------------------------------------------------
// the key, as a human carries it and as the pin stores it
// ---------------------------------------------------------------------------

/// The public key as a human carries it: PEM (SPKI), or the hex of the raw
/// ed25519 public key bytes. Both arrive at the same key, and both must be
/// ed25519 - the record tier signs with ed25519, and a pin for another curve
/// vouches for nothing a record can carry.
fn parse_public_key(text: String) -> Result(eddsa.PublicKey, String) {
  case string.starts_with(text, "-----BEGIN") {
    True ->
      case eddsa.public_key_from_pem(text) {
        Ok(key) -> require_ed25519(key)
        Error(Nil) -> Error("the key is not a readable PEM public key")
      }
    False ->
      case bit_array.base16_decode(text) {
        Error(Nil) ->
          Error(
            "the key is neither PEM (-----BEGIN...) nor the hex of the raw public key bytes",
          )
        Ok(bytes) ->
          case eddsa.public_key_from_bytes(eddsa.Ed25519, bytes) {
            Ok(key) -> require_ed25519(key)
            Error(Nil) ->
              Error(
                "the hex is not an ed25519 public key: it must be the 32 raw bytes of the public point",
              )
          }
      }
  }
}

fn require_ed25519(key: eddsa.PublicKey) -> Result(eddsa.PublicKey, String) {
  case eddsa.public_key_curve(key) == eddsa.Ed25519 {
    True -> Ok(key)
    False ->
      Error("the record tier signs with ed25519; this key is not ed25519")
  }
}

/// The pin stores the key as the hex of its raw bytes: total to encode,
/// total to decode, and the keyid re-derived from it on every read so a pin
/// whose key and id disagree is not a pin.
fn encode_public_key(public_key: eddsa.PublicKey) -> String {
  bit_array.base16_encode(eddsa.public_key_to_bytes(public_key))
}

// ---------------------------------------------------------------------------
// the pin store: config_dir/eyg/trust/<name>.json
// ---------------------------------------------------------------------------

fn trust_dir(dirs: os.Directories) -> String {
  filepath.join(filepath.join(dirs.config_dir, "eyg"), "trust")
}

fn pin_path(dirs: os.Directories, name: String) -> String {
  filepath.join(trust_dir(dirs), name <> ".json")
}

fn read_pin(dirs: os.Directories, name: String) -> system.Effect(Option(Pin)) {
  use contents <- system.then(system.read_file(pin_path(dirs, name)))
  system.Done(case contents {
    Ok(text) -> decode_pin(text, Some(name))
    Error(_) -> None
  })
}

fn read_all_pins(dirs: os.Directories) -> system.Effect(List(Pin)) {
  use outcome <- system.then(system.read_directory(trust_dir(dirs)))
  case outcome {
    Error(_) -> system.Done([])
    Ok(files) ->
      system.then(
        system.traverse(files, fn(file) {
          case string.ends_with(file, ".json") {
            True -> {
              let name = string.slice(file, 0, string.length(file) - 5)
              read_pin(dirs, name)
            }
            False -> system.Done(None)
          }
        }),
        fn(maybes) { system.Done(some_values(maybes)) },
      )
  }
}

fn write_pin(
  dirs: os.Directories,
  pin: Pin,
) -> system.Effect(Result(Nil, String)) {
  let path = pin_path(dirs, pin.name)
  use created <- system.then(system.create_directory(trust_dir(dirs)))
  case created {
    Error(reason) ->
      system.Done(Error("the trust directory could not be created: " <> reason))
    Ok(Nil) ->
      system.then(system.write_file(path, encode_pin(pin)), fn(written) {
        written
        |> result.replace_error("the trust pin could not be written")
        |> result.map(fn(_) { Nil })
        |> system.Done
      })
  }
}

fn encode_pin(pin: Pin) -> String {
  json.to_string(
    json.object(
      list.append(
        [
          #("spec", json.string("eyg/trust/1")),
          #("name", json.string(pin.name)),
          #("keyid", json.string(pin.keyid)),
          #("public_key", json.string(encode_public_key(pin.public_key))),
          #("from", json.string(pin.from)),
          #("pinned_at", json.int(pin.pinned_at)),
        ],
        case pin.anchor_kind {
          Some(kind) -> [#("anchor_kind", json.string(kind_to_wire(kind)))]
          None -> []
        },
      ),
    ),
  )
}

fn some_values(maybes: List(Option(a))) -> List(a) {
  case maybes {
    [] -> []
    [Some(value), ..rest] -> [value, ..some_values(rest)]
    [None, ..rest] -> some_values(rest)
  }
}

type RawPin {
  RawPin(
    name: String,
    keyid: String,
    public_key: String,
    from: String,
    pinned_at: Int,
    anchor_kind: Option(String),
  )
}

fn pin_decoder() {
  use name <- decode.field("name", decode.string)
  use keyid <- decode.field("keyid", decode.string)
  use public_key <- decode.field("public_key", decode.string)
  use from <- decode.field("from", decode.string)
  use pinned_at <- decode.field("pinned_at", decode.int)
  // The anchor kind is the additive field: absent on a v1 pin, or spelled
  // "unspecified" - both read as no kind recorded.
  use anchor_kind <- decode.optional_field("anchor_kind", "", decode.string)
  decode.success(
    RawPin(
      name:,
      keyid:,
      public_key:,
      from:,
      pinned_at:,
      anchor_kind: case anchor_kind {
        "" -> None
        _ -> Some(anchor_kind)
      },
    ),
  )
}

/// A pin file decodes to `None` when it is not a pin: the name refuses, the
/// key does not parse, the keyid does not match the key, or - reading a file
/// under a name - the file's own name is a different name. A corrupt pin is
/// an absent pin: the resolution path refuses with "no trusted key", which is
/// the fail-closed direction, never a silent acceptance.
fn decode_pin(text: String, expected: Option(String)) -> Option(Pin) {
  case json.parse(text, pin_decoder()) {
    Error(_) -> None
    Ok(raw) ->
      case ns.name_problem(raw.name) {
        Some(_) -> None
        None ->
          case expected {
            Some(expected) ->
              case raw.name == expected {
                False -> None
                True -> pin_of(raw)
              }
            None -> pin_of(raw)
          }
      }
  }
}

fn pin_of(raw: RawPin) -> Option(Pin) {
  case bit_array.base16_decode(raw.public_key) {
    Error(Nil) -> None
    Ok(bytes) ->
      case eddsa.public_key_from_bytes(eddsa.Ed25519, bytes) {
        Error(Nil) -> None
        Ok(public_key) ->
          case keyids.of_public_key(public_key) == raw.keyid {
            False -> None
            True ->
              case anchor_kind_of(raw.anchor_kind) {
                Error(_) -> None
                Ok(anchor_kind) ->
                  Some(Pin(
                    name: raw.name,
                    keyid: raw.keyid,
                    public_key:,
                    from: raw.from,
                    pinned_at: raw.pinned_at,
                    anchor_kind:,
                  ))
              }
          }
      }
  }
}

/// The kind as the reader receives it: absent, or explicitly
/// "unspecified" - the v1 pin reads as a pin with no kind recorded - or one
/// of the three the vocabulary carries. A kind outside the vocabulary is
/// not a pin: the file refuses, in the fail-closed direction the decoder's
/// rule names.
fn anchor_kind_of(text: Option(String)) -> Result(Option(AnchorKind), String) {
  case text {
    None -> Ok(None)
    Some("unspecified") -> Ok(None)
    Some(kind) ->
      kind_from_wire(kind)
      |> result.map(fn(kind) { Some(kind) })
  }
}

type RawPinSet {
  RawPinSet(spec: String, pins: List(RawPin))
}

fn pin_set_decoder() {
  use spec <- decode.field("spec", decode.string)
  use pins <- decode.field("pins", decode.list(pin_decoder()))
  decode.success(RawPinSet(spec:, pins:))
}

fn decode_pin_set(text: String) -> Result(List(Pin), String) {
  case json.parse(text, pin_set_decoder()) {
    Error(_) ->
      Error(
        "the file is not a trust pin set: expected {\"spec\": \"eyg/trust-set/1\", \"pins\": [...]}",
      )
    Ok(set) ->
      case set.spec == "eyg/trust-set/1" {
        False ->
          Error("the file is not a trust pin set: unknown spec " <> set.spec)
        True -> pins_of(set.pins)
      }
  }
}

fn pins_of(raws: List(RawPin)) -> Result(List(Pin), String) {
  case raws {
    [] -> Ok([])
    [raw, ..rest] ->
      case pins_of(rest) {
        Error(reason) -> Error(reason)
        Ok(pins) ->
          case ns.name_problem(raw.name) {
            Some(reason) -> Error(reason)
            None ->
              case pin_of(raw) {
                None ->
                  Error(
                    "the pin for `"
                    <> raw.name
                    <> "` is not a valid pin: the key must parse and its keyid must match",
                  )
                Some(pin) -> Ok([pin, ..pins])
              }
          }
      }
  }
}
