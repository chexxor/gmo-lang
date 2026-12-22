//// `eyg cultivar resolve`: the first-contact ceremony.
////
//// A stranger was told three things: a name, an anchor origin, and the
//// publisher's fingerprint (or the key itself). This module turns those
//// into a verified, pinned, usable package. The order of trust is the
//// design's whole point: the fingerprint decides, the wire only
//// transports. A key fetched from the anchor is believed only when it
//// hashes to the fingerprint the subscriber was told out of band; a key
//// supplied directly is believed only when it hashes to the key the
//// pointer names. Every fetch happens before every write, so a refusal
//// leaves the filesystem untouched - and nothing is ever pinned silently.

import eyg/cli/internal/config
import eyg/cli/internal/keyids
import eyg/cli/trust
import gleam/bit_array
import gleam/dict
import gleam/int
import gleam/option.{type Option, None, Some}
import kryptos/eddsa
import loam/anchor
import loam/ns
import loam/ns_cache
import loam/os
import loam/record_store
import loam/records
import loam/resolver
import loam/store
import loam/system
import loam/well_known
import multiformats/cid/v1
import ogre/operation
import ogre/origin

/// One `eyg cultivar resolve` invocation: the name, the anchor origin, and
/// the key material in one of the two forms - the fingerprint told out of
/// band, or the key itself. The anchor is optional here and required in
/// effect: the ceremony names the missing flag rather than guessing one.
pub type Request {
  Request(
    name: String,
    anchor: Option(String),
    fingerprint: Option(String),
    public_key_text: Option(String),
    force: Bool,
  )
}

pub fn execute(
  request: Request,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  case ns.name_problem(request.name) {
    Some(reason) -> system.Done(Error(reason))
    None ->
      case request.anchor {
        None ->
          system.Done(Error(
            "resolve needs a directory: --directory <origin> is where the pointer and the record live\n"
            <> "recommended: a directory you serve the repository from, e.g. https://directory.example.org\n"
            <> "--directory is a trust decision and is never taken from the config file; "
            <> "save the hub origin instead with `eyg config set origin https://eyg.run`",
          ))
        Some(anchor_text) ->
          case origin.from_string(anchor_text) {
            Error(_) ->
              system.Done(Error(
                "the locator '"
                <> anchor_text
                <> "' is not an origin: a directory is something like https://directory.example.org",
              ))
            Ok(site) ->
              case request.fingerprint, request.public_key_text {
                None, None ->
                  system.Done(Error(
                    "resolve needs the key, one way or another: --fingerprint <fp> for the out-of-band form, --key <pubkey> to supply the key directly\n"
                    <> "recommended: --fingerprint <sha256 of the publisher public key>, told to you out of band\n"
                    <> "the key is a trust decision and is never taken from the config file",
                  ))
                Some(_), Some(_) ->
                  system.Done(Error(
                    "--fingerprint and --key are alternatives; give one or the other",
                  ))
                fingerprint, public_key_text ->
                  resolve_ceremony(
                    dirs,
                    site,
                    request.name,
                    fingerprint,
                    public_key_text,
                    request.force,
                  )
              }
          }
      }
  }
}

/// The ceremony behind the flags: refuse an overwrite of an existing pin
/// or local record without `--force`, exactly as the trust ceremony does,
/// then first contact.
fn resolve_ceremony(
  dirs: os.Directories,
  site: origin.Origin,
  name: String,
  fingerprint: Option(String),
  public_key_text: Option(String),
  force: Bool,
) -> system.Effect(Result(Int, String)) {
  use existing <- system.then(trust.read_pin(dirs, name))
  use existing_record <- system.then(records.get(records.open(dirs), name))
  case existing, force {
    Some(pin), False ->
      system.Done(Error(
        "`"
        <> name
        <> "` is already pinned to key "
        <> pin.keyid
        <> "; resolve will not overwrite a pin - pass --force to overwrite it",
      ))
    _, _ ->
      case existing_record, force {
        Some(record), False ->
          system.Done(Error(
            "a local record for `"
            <> name
            <> "` already exists (module "
            <> v1.to_string(record.module)
            <> ", landed by `eyg add` or an earlier resolve); resolve will not replace it - pass --force to land the directory's record",
          ))
        _, _ -> first_contact(dirs, site, name, fingerprint, public_key_text)
      }
  }
}

/// The five steps, in order: the pointer, the key, the ladder, the module,
/// then the writes. Every fetch precedes every write, so a refusal leaves
/// the filesystem untouched and nothing pinned.
fn first_contact(
  dirs: os.Directories,
  site: origin.Origin,
  name: String,
  fingerprint: Option(String),
  public_key_text: Option(String),
) -> system.Effect(Result(Int, String)) {
  use pointer_result <- system.then(fetch_pointer(site, name))
  case pointer_result {
    Error(reason) -> system.Done(Error(reason))
    Ok(pointer) -> {
      use key_result <- system.then(obtain_key(
        site,
        name,
        pointer,
        fingerprint,
        public_key_text,
      ))
      case key_result {
        Error(reason) -> system.Done(Error(reason))
        Ok(#(keyid, public_key)) ->
          resolved_ceremony(dirs, site, name, keyid, public_key)
      }
    }
  }
}

/// The ladder and the landing: verify the record against the key the
/// subscriber chose, fetch the module bytes by CID, then write record,
/// pin and store.
fn resolved_ceremony(
  dirs: os.Directories,
  site: origin.Origin,
  name: String,
  keyid: String,
  public_key: eddsa.PublicKey,
) -> system.Effect(Result(Int, String)) {
  // One source of verification truth: the ladder re-fetches the pointer
  // and the record, and verifies the record's signatures against the key
  // the subscriber chose. The fetches above established the key; this is
  // where the record is believed.
  use outcome <- system.then(
    resolver.lookup(
      [resolver.HttpsAnchor(site)],
      name,
      record_store.open(dirs),
      ns_cache.open(dirs),
      [#(keyid, public_key)],
    ),
  )
  case outcome {
    Error(class) -> system.Done(Error(trust.class_text(class)))
    Ok(resolved) -> {
      use module_result <- system.then(fetch_module(site, resolved.record))
      case module_result {
        Error(reason) -> system.Done(Error(reason))
        Ok(#(module_cid, module_bytes)) -> {
          use landed <- system.then(trust.land_resolved(dirs, name, resolved))
          use _landed <- system.try(landed)
          use pinned <- system.then(write_first_contact_pin(
            dirs,
            name,
            keyid,
            public_key,
            site,
            resolved.record.seq,
          ))
          use _pinned <- system.try(pinned)
          // The registry rung the program lookup reads (F5): the verified
          // record joins the name-keyed registry, so `eyg eval @name`
          // resolves offline after the ceremony. The level is `Keyed`
          // (M2 trust tiers, decision C): the ceremony just verified the
          // record's signature against the fingerprint the subscriber was
          // told. The ladder still reads `module`, never `trust`.
          use now <- system.then(system.now())
          use recorded <- system.then(records.put(
            records.open(dirs),
            records.Record(
              name:,
              module: module_cid,
              trust: records.Keyed,
              added_at: now,
            ),
          ))
          use _recorded <- system.try(recorded)
          use stored <- system.then(store.put(
            store.open(dirs),
            module_cid,
            module_bytes,
          ))
          use _stored <- system.try(stored)
          use _printed <- system.then(
            system.stdout(first_contact_summary(
              name,
              resolved,
              keyid,
              module_cid,
              resolved.record.latest,
            )),
          )
          system.Done(Ok(0))
        }
      }
    }
  }
}

/// The pointer: what the anchor says the name resolves to. Fetched
/// directly so the key can be chosen and checked before the ladder runs;
/// the ladder fetches it again as part of its own verification.
fn fetch_pointer(
  site: origin.Origin,
  name: String,
) -> system.Effect(Result(anchor.Pointer, String)) {
  let request =
    operation.get(anchor.pointer_path(name))
    |> operation.to_request(site)
  use result <- system.then(system.fetch(request))
  case result {
    Error(_) ->
      system.Done(Error(
        "the directory could not be reached: a transport failure, and the ceremony has nothing to check the key against",
      ))
    Ok(response) ->
      case response.status {
        200 ->
          case anchor.pointer_from_bits(response.body) {
            Ok(pointer) -> system.Done(Ok(pointer))
            Error(reason) ->
              system.Done(Error(
                "the directory's pointer for `"
                <> name
                <> "` is not readable: "
                <> reason,
              ))
          }
        status ->
          system.Done(Error(
            "the directory answered "
            <> int.to_string(status)
            <> " for the pointer of `"
            <> name
            <> "`",
          ))
      }
  }
}

/// The key, in the form the subscriber chose, believed only when it hashes
/// to what they were told. The fingerprint form fetches the key from the
/// well-known key transport and checks the hash; the direct form checks
/// the supplied key against the pointer's keyid. Either way the output is
/// the pair the ladder verifies with.
fn obtain_key(
  site: origin.Origin,
  name: String,
  pointer: anchor.Pointer,
  fingerprint: Option(String),
  public_key_text: Option(String),
) -> system.Effect(Result(#(String, eddsa.PublicKey), String)) {
  case fingerprint {
    Some(told) ->
      case pointer.key == told {
        False ->
          system.Done(Error(
            "the pointer for `"
            <> name
            <> "` names key "
            <> pointer.key
            <> ", not the fingerprint you were told ("
            <> told
            <> "); nothing is pinned - key ids are uppercase hex and are compared case-sensitively, so a lowercase spelling is a mismatch",
          ))
        True -> {
          use fetched <- system.then(fetch_key(site, pointer.key))
          case fetched {
            Error(reason) -> system.Done(Error(reason))
            Ok(text) ->
              case trust.parse_public_key(text) {
                Error(reason) -> system.Done(Error(reason))
                Ok(key) ->
                  case keyids.of_public_key(key) == told {
                    False ->
                      system.Done(Error(
                        "the key served at the directory hashes to "
                        <> keyids.of_public_key(key)
                        <> ", not the fingerprint you were told ("
                        <> told
                        <> "); the wire did not say the truth - nothing is pinned - key ids are uppercase hex and are compared case-sensitively, so a lowercase spelling is a mismatch",
                      ))
                    True -> system.Done(Ok(#(told, key)))
                  }
              }
          }
        }
      }
    None ->
      case public_key_text {
        Some(text) ->
          case trust.parse_public_key(text) {
            Error(reason) -> system.Done(Error(reason))
            Ok(key) ->
              case keyids.of_public_key(key) == pointer.key {
                False ->
                  system.Done(Error(
                    "the key you supplied hashes to "
                    <> keyids.of_public_key(key)
                    <> ", but the pointer for `"
                    <> name
                    <> "` names "
                    <> pointer.key
                    <> "; nothing is pinned",
                  ))
                True -> system.Done(Ok(#(pointer.key, key)))
              }
          }
        None ->
          // Unreachable: execute() refused the missing form.
          system.Done(Error("resolve needs the key: --fingerprint or --key"))
      }
  }
}

/// The key transport: the publisher serves the public key at the well-known
/// key path under the anchor origin. The bytes are text - the same shapes
/// the trust ceremony accepts: PEM, or the hex of the raw key.
fn fetch_key(
  site: origin.Origin,
  key_id: String,
) -> system.Effect(Result(String, String)) {
  let request =
    operation.get(well_known.key_path(key_id))
    |> operation.to_request(site)
  use result <- system.then(system.fetch(request))
  case result {
    Error(_) ->
      system.Done(Error(
        "the key could not be fetched from the directory: serve it at "
        <> well_known.key_path(key_id)
        <> ", or supply it with --key",
      ))
    Ok(response) ->
      case response.status {
        200 ->
          case bit_array.to_string(response.body) {
            Ok(text) -> system.Done(Ok(text))
            Error(_) ->
              system.Done(Error(
                "the key served at the directory is not readable text",
              ))
          }
        status ->
          system.Done(Error(
            "the directory answered "
            <> int.to_string(status)
            <> " for the key "
            <> key_id
            <> "; serve it at "
            <> well_known.key_path(key_id)
            <> ", or supply it with --key",
          ))
      }
  }
}

/// The module: the latest release's bytes, fetched by CID and checked
/// against it. The bytes are believed by their hash, not by their home -
/// the same rule the ladder applies to the record.
fn fetch_module(
  site: origin.Origin,
  record: ns.Record,
) -> system.Effect(Result(#(v1.Cid, BitArray), String)) {
  case dict.get(record.releases, record.latest) {
    Error(Nil) ->
      system.Done(Error(
        "the record names latest "
        <> record.latest
        <> " but carries no release entry for it",
      ))
    Ok(entry) -> {
      let request =
        operation.get(well_known.module_path(entry.cid))
        |> operation.to_request(site)
      use result <- system.then(system.fetch(request))
      case result {
        Error(_) ->
          system.Done(Error(
            "the module could not be fetched: the record is believed, but the bytes at "
            <> well_known.module_path(entry.cid)
            <> " did not answer",
          ))
        Ok(response) -> {
          case response.status {
            200 -> {
              use calculated <- system.then(store.cid_of_bytes(response.body))
              case calculated {
                Error(reason) -> system.Done(Error(reason))
                Ok(calculated_cid) -> {
                  let served =
                    v1.to_string(calculated_cid) == v1.to_string(entry.cid)
                  case served {
                    True -> system.Done(Ok(#(entry.cid, response.body)))
                    False ->
                      system.Done(Error(
                        "the directory served bytes that are not "
                        <> v1.to_string(entry.cid),
                      ))
                  }
                }
              }
            }
            status ->
              system.Done(Error(
                "the directory answered "
                <> int.to_string(status)
                <> " for the module "
                <> v1.to_string(entry.cid),
              ))
          }
        }
      }
    }
  }
}

/// The pin the first contact writes: the key the record verified against,
/// the locator it was seen at, and the seq it saw - the high-water that
/// makes every later record below it a rollback refusal.
fn write_first_contact_pin(
  dirs: os.Directories,
  name: String,
  keyid: String,
  public_key: eddsa.PublicKey,
  site: origin.Origin,
  seq: Int,
) -> system.Effect(Result(Nil, String)) {
  use now <- system.then(system.now())
  trust.write_pin(
    dirs,
    trust.Pin(
      name:,
      keyid:,
      public_key:,
      from: origin.to_string(site),
      pinned_at: now,
      anchor_kind: None,
      seq_high_water: Some(seq),
    ),
  )
}

/// What the ceremony prints: the name, the record and its seq, the key,
/// the module, and the promise the pin makes.
fn first_contact_summary(
  name: String,
  resolved: resolver.Outcome,
  keyid: String,
  module_cid: v1.Cid,
  latest: String,
) -> String {
  "resolved "
  <> name
  <> " from "
  <> source_text(resolved.source)
  <> "\n  record: "
  <> v1.to_string(resolved.cid)
  <> " (seq "
  <> int.to_string(resolved.record.seq)
  <> ")\n  key: "
  <> keyid
  <> "\n  module: "
  <> v1.to_string(module_cid)
  <> " ("
  <> latest
  <> ") - landed in the store\n  pinned: when the directory loses the record bytes, a later resolve answers through the witness tier\n"
}

fn source_text(source: resolver.Source) -> String {
  case source {
    resolver.FromAnchor -> "the directory"
    resolver.FromWitness -> "the witness tier"
  }
}
