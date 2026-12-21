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
import loam/records
import loam/resolver
import loam/system
import loam/witness
import multiformats/cid/v1
import ogre/origin
import simplifile

/// One trust pin: the name, the key the record tier signs with (the id the
/// record carries and the public material it verifies against), the locator
/// the key was seen at, when it was pinned, and - since the anchor-kind
/// reservation (roadmap resolution 10, `spec/lock_format.md`) - the kind of
/// anchor the locator belongs to. `None` is the v1 pin: no kind recorded,
/// resolving exactly as it did before the field existed. Nothing migrates
/// implicitly; the kind is recorded where the ceremony sees it.
///
/// `seq_high_water` (T18, roadmap resolution 10) is the second additive
/// field: the highest seq seen for this name, collected lazily where the
/// resolver already sees it. A record below it is a rollback against the
/// trust file - caught even when the cache, the hint store, was wiped.
/// `None` is the v1 pin: nothing collected, nothing to roll back against.
pub type Pin {
  Pin(
    name: String,
    keyid: String,
    public_key: eddsa.PublicKey,
    from: String,
    pinned_at: Int,
    anchor_kind: Option(AnchorKind),
    seq_high_water: Option(Int),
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
        "the directory kind '"
        <> text
        <> "' is not one of dns-txt, well-known, git",
      )
  }
}

/// One `eyg trust <name> <pubkey> --from <origin> [--directory <kind>]`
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

/// `eyg trust <name> <pubkey> --from <origin> [--directory <kind>] [--force]`:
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
            <> "' is not an origin: a directory is something like https://directory.example.org",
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
                      use bound <- system.then(check_pin_against_local_record(
                        dirs,
                        request.name,
                        keyid,
                      ))
                      use Nil <- system.try(bound)
                      use now <- system.then(system.now())
                      let pin =
                        Pin(
                          name: request.name,
                          keyid:,
                          public_key:,
                          from: request.from,
                          pinned_at: now,
                          anchor_kind:,
                          // The ceremony pins a key, not a seq: the
                          // high-water is collected lazily where the
                          // resolver sees records (resolution 10), and a
                          // fresh pin has seen none.
                          seq_high_water: None,
                        )
                      use written <- system.then(write_pin(dirs, pin))
                      use Nil <- system.try(written)
                      // Promotion (M2 trust tiers, decision C): the pin
                      // records the key; a local record for this name
                      // rises to `keyed` - confirmed against the anchor
                      // this ceremony named. Nothing is invented: no
                      // record, no promotion.
                      use promoted <- system.then(promote_record(
                        dirs,
                        request.name,
                      ))
                      use rose <- system.try(promoted)
                      use Nil <- system.then(
                        system.stdout(add_summary(request, keyid, now, rose)),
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

/// A pin must not contradict a record already held locally: when the
/// local chain's head names an active or announced-next key, pinning any
/// other key would make resolution refuse against the operator's own
/// record, so the ceremony refuses here and says which key the record
/// names. With no local record the pin is an out-of-band first contact
/// and is allowed - the locator is stored metadata, not a proof, and
/// this check binds only what is already on disk.
fn check_pin_against_local_record(
  dirs: os.Directories,
  name: String,
  keyid: String,
) -> system.Effect(Result(Nil, String)) {
  let dir =
    filepath.join(filepath.join(dirs.data_dir, "eyg"), "name-records")
    |> filepath.join(name)
  system.then(system.read_directory(dir), fn(files) {
    case files {
      Error(simplifile.Enoent) -> system.Done(Ok(Nil))
      Error(_) -> system.Done(Ok(Nil))
      Ok(files) ->
        check_local_envelopes(
          dir,
          list.filter(files, string.ends_with(_, ".cbor")),
          None,
          keyid,
          name,
        )
    }
  })
}

fn check_local_envelopes(
  dir: String,
  files: List(String),
  head: Option(ns.Record),
  keyid: String,
  name: String,
) -> system.Effect(Result(Nil, String)) {
  case files {
    [] ->
      case head {
        None -> system.Done(Ok(Nil))
        Some(record) ->
          case
            keyid == record.keys.active
            || case record.keys.next {
              Some(next) -> next == keyid
              None -> False
            }
          {
            True -> system.Done(Ok(Nil))
            False ->
              system.Done(Error(
                "the local record for `"
                <> name
                <> "` names active key "
                <> record.keys.active
                <> " and no announced successor for "
                <> keyid
                <> "; pinning that key would contradict the record - pin the active or announced key, or rotate first",
              ))
          }
      }
    [file, ..rest] -> {
      use bytes <- system.then(system.read_file_range(
        filepath.join(dir, file),
        0,
        1_000_000,
      ))
      case bytes {
        Error(_) -> check_local_envelopes(dir, rest, head, keyid, name)
        Ok(bytes) ->
          case ns_record.decode(bytes) {
            Error(_) -> check_local_envelopes(dir, rest, head, keyid, name)
            Ok(#(record, _)) ->
              check_local_envelopes(
                dir,
                rest,
                case head {
                  None -> Some(record)
                  Some(current) ->
                    case record.seq > current.seq {
                      True -> Some(record)
                      False -> head
                    }
                },
                keyid,
                name,
              )
          }
      }
    }
  }
}

/// Raising an existing local record to `keyed` after the pin landed. No
/// record, no promotion; a record already above `unkeyed` stands - a
/// promotion never demotes. A registry write that fails is reported as what
/// happened: the key is pinned, the record did not rise.
fn promote_record(
  dirs: os.Directories,
  name: String,
) -> system.Effect(Result(Bool, String)) {
  use existing <- system.then(records.get(records.open(dirs), name))
  case existing {
    None -> system.Done(Ok(False))
    Some(record) ->
      case record.trust {
        records.Unkeyed -> {
          use written <- system.then(records.put(
            records.open(dirs),
            records.Record(
              name: record.name,
              module: record.module,
              trust: records.Keyed,
              added_at: record.added_at,
            ),
          ))
          case written {
            Ok(Nil) -> system.Done(Ok(True))
            Error(reason) ->
              system.Done(Error(
                "the key is pinned, but the local record for `"
                <> name
                <> "` could not be promoted: "
                <> reason,
              ))
          }
        }
        records.Keyed | records.Named -> system.Done(Ok(False))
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
        "the directory kind 'unspecified' is the absence of a kind: omit --directory for a pin that records none",
      )
    Some(kind) ->
      kind_from_wire(kind)
      |> result.map(fn(kind) { Some(kind) })
  }
}

fn add_summary(
  request: Request,
  keyid: String,
  pinned_at: Int,
  promoted: Bool,
) -> String {
  let anchor_line = case request.anchor_kind {
    None -> ""
    Some(kind) -> "\n  directory: " <> kind
  }
  let promotion_line = case promoted {
    True -> "\n  record: the local record for this name rose to keyed"
    False -> ""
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
  <> promotion_line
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
            <> high_water_suffix(pin.seq_high_water)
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
    Some(kind) -> "  directory " <> kind_to_wire(kind)
  }
}

/// The list names the high-water when the pin collected one; a v1 pin lists
/// exactly as it did before the field existed.
fn high_water_suffix(high_water: Option(Int)) -> String {
  case high_water {
    None -> ""
    Some(water) -> "  seq >= " <> int.to_string(water)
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
  json.object(list.append(
    [
      #("spec", json.string("eyg/trust/1")),
      #("name", json.string(pin.name)),
      #("keyid", json.string(pin.keyid)),
      #("public_key", json.string(encode_public_key(pin.public_key))),
      #("from", json.string(pin.from)),
      #("pinned_at", json.int(pin.pinned_at)),
    ],
    list.append(
      case pin.anchor_kind {
        Some(kind) -> [#("anchor_kind", json.string(kind_to_wire(kind)))]
        None -> []
      },
      case pin.seq_high_water {
        Some(water) -> [#("seq_high_water", json.int(water))]
        None -> []
      },
    ),
  ))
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
              // The pin's recorded kind picks the track the ladder
              // climbs: a dns-txt pin asks DoH for the pointer and takes
              // the configured origins as byte mirrors only (the DNS
              // track never serves record bytes); a well-known pin asks
              // `/.well-known/eyg/`; a git pin or a v1 pin without a
              // kind asks the HTTPS anchor as before.
              let anchors = case pin.anchor_kind {
                Some(DnsTxt) -> [
                  resolver.DohAnchor(site),
                  resolver.HttpsAnchor(config.client.origin),
                  ..list.map(config.client.mirrors, resolver.HttpsAnchor)
                ]
                Some(WellKnown) -> [resolver.WellKnownAnchor(site)]
                _ -> [resolver.HttpsAnchor(site)]
              }
              use outcome <- system.then(
                resolver.lookup(
                  anchors,
                  name,
                  record_store.open(dirs),
                  ns_cache.open(dirs),
                  [#(pin.keyid, pin.public_key)],
                ),
              )
              case outcome {
                Ok(resolved) ->
                  // The trust file's own witness (T18): a record below the
                  // pinned high-water is a rollback against what the pin
                  // saw - caught even when the cache, the hint store, was
                  // wiped. Hard, named, no fall-through: the same family as
                  // the cache's seq regression.
                  case
                    witness.rollback_problem(
                      pin.seq_high_water,
                      resolved.record.seq,
                    )
                  {
                    Some(_) ->
                      system.Done(
                        Error(rollback_text(
                          name,
                          pin.from,
                          pin.seq_high_water,
                          resolved.record.seq,
                        )),
                      )
                    None -> {
                      use landed <- system.then(land_resolved(
                        dirs,
                        name,
                        resolved,
                      ))
                      use landed_record <- system.try(landed)
                      // Lazy collection (resolution 10): the high-water is
                      // raised where the resolver already sees records.
                      use raised <- system.then(raise_high_water(
                        dirs,
                        pin,
                        resolved.record.seq,
                      ))
                      use Nil <- system.try(raised)
                      system.Done(Ok(landed_record))
                    }
                  }
                Error(ns_errors.KeyMismatch) ->
                  system.Done(Error(
                    "key mismatch: the record at "
                    <> pin.from
                    <> " for `"
                    <> name
                    <> "` names a key other than the pinned "
                    <> pin.keyid
                    <> "; the name is not resolved anywhere else - not through another directory, not through the hub",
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
pub fn land_resolved(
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

/// Lazy collection (roadmap resolution 10): the high-water is raised where
/// the resolver already sees records, never silently and never retroactively
/// - a pin that has seen seq 7 carries 7, a pin that has seen none carries
/// None and resolves as it always did. A write failure refuses like any
/// other witness write: the protection degrades loudly, not silently.
fn raise_high_water(
  dirs: os.Directories,
  pin: Pin,
  seq: Int,
) -> system.Effect(Result(Nil, String)) {
  case pin.seq_high_water {
    Some(water) if water >= seq -> system.Done(Ok(Nil))
    _ -> {
      let raised = Pin(..pin, seq_high_water: Some(seq))
      use written <- system.then(write_pin(dirs, raised))
      system.try(written, fn(_) { system.Done(Ok(Nil)) })
    }
  }
}

/// The rollback refusal, naming both seqs and the locator the answer came
/// from: the trust file saw further than the anchor is serving, and the
/// name resolves nowhere else until the user re-pins.
fn rollback_text(
  name: String,
  from: String,
  high_water: Option(Int),
  seq: Int,
) -> String {
  case high_water {
    Some(water) ->
      "the record at "
      <> from
      <> " for `"
      <> name
      <> "` is at seq "
      <> int.to_string(seq)
      <> ", below the pinned high-water "
      <> int.to_string(water)
      <> ": a rollback against the trust file - the name resolves nowhere else until you re-pin"
    None -> "the record is a rollback against the pinned high-water"
  }
}

/// What a ladder class says, in the words the CLI speaks. The resolve
/// ceremony names its refusals with the same words as the trust ceremony:
/// one refusal family, one spelling.
pub fn class_text(class: ns_errors.Class) -> String {
  case class {
    ns_errors.Transient ->
      "the directory could not be reached: a transport failure, and there is no other tier to fall to here"
    ns_errors.Absent -> "the directory carries no record for this name"
    ns_errors.Unauthorized ->
      "the directory's record did not verify: a signature, a name, or a threshold it did not meet"
    ns_errors.KeyMismatch ->
      "key mismatch: the directory's record names a key other than the pinned one"
    ns_errors.Stale(detail) ->
      case detail {
        Some(ns_errors.Rollback(seen, offered)) ->
          "the record is a rollback against what was seen before: seen seq "
          <> int.to_string(seen)
          <> ", offered seq "
          <> int.to_string(offered)
          <> " - the name resolves nowhere else until you re-pin"
        Some(ns_errors.Expired) ->
          "the record is stale: its expiry has passed against what was seen before"
        Some(ns_errors.Fork) ->
          "the record is stale: two records at the same seq are a fork - use of either is refused until you choose"
        Some(ns_errors.TokenFork) ->
          "the record is stale: a version token names a different CID than before - releases are append-only"
        Some(ns_errors.BrokenChain) ->
          "the record is stale: the prev link does not name the predecessor - a broken chain against what was seen before"
        None ->
          "the record is stale: expired, rolled back, or forked against what was seen before"
      }
    ns_errors.Corrupt ->
      "Corrupt: the directory's bytes are not a sound record for this name - the record does not parse, its CID, signature, or chain does not verify, or its pointer names a key outside the active/next set"
  }
}

// ---------------------------------------------------------------------------
// the key, as a human carries it and as the pin stores it
// ---------------------------------------------------------------------------

/// The public key as a human carries it: PEM (SPKI), or the hex of the raw
/// ed25519 public key bytes. Both arrive at the same key, and both must be
/// ed25519 - the record tier signs with ed25519, and a pin for another curve
/// vouches for nothing a record can carry.
pub fn parse_public_key(text: String) -> Result(eddsa.PublicKey, String) {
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

/// The pin a name carries, if the trust file holds one. The resolve
/// ceremony reads it to refuse an overwrite without `--force`.
pub fn read_pin(
  dirs: os.Directories,
  name: String,
) -> system.Effect(Option(Pin)) {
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

/// Write the pin for `pin`, creating the trust directory if needed. The
/// resolve ceremony writes the first-contact pin through here; the pin
/// format is the trust file's alone.
pub fn write_pin(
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
    json.object(list.append(
      [
        #("spec", json.string("eyg/trust/1")),
        #("name", json.string(pin.name)),
        #("keyid", json.string(pin.keyid)),
        #("public_key", json.string(encode_public_key(pin.public_key))),
        #("from", json.string(pin.from)),
        #("pinned_at", json.int(pin.pinned_at)),
      ],
      list.append(
        case pin.anchor_kind {
          Some(kind) -> [#("anchor_kind", json.string(kind_to_wire(kind)))]
          None -> []
        },
        case pin.seq_high_water {
          Some(water) -> [#("seq_high_water", json.int(water))]
          None -> []
        },
      ),
    )),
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
    seq_high_water: Option(Int),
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
  // The high-water is the second additive field: absent on a v1 pin.
  // 0 is the sentinel, and no record carries seq 0 (genesis is seq 1), so
  // the sentinel never stands for a real high-water.
  use seq_high_water <- decode.optional_field("seq_high_water", 0, decode.int)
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
      seq_high_water: case seq_high_water {
        0 -> None
        water -> Some(water)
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
                    seq_high_water: raw.seq_high_water,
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
