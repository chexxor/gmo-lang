//// Head-witness sidecars and the split-view rule (T18, mechanism only).
////
//// Response 10's missing infrastructure, in the shape the plan froze: a
//// witness supplies evidence OUTSIDE the trust set without becoming a name
//// authority. Three pieces, each with a test:
////
//// 1. **The OTS sidecar.** At publish/rotation the record CID's digest may
////    be submitted to a public OpenTimestamps calendar, and the `.ots`
////    proof kept as a referenced sidecar: it proves the record was NOT
////    back-dated - the one property a `seq` chain has no external evidence
////    for. Inclusion is a sidecar, NEVER a resolution requirement, and a
////    global log is a privacy surface - so nothing here fetches, verifies
////    against a calendar, or refuses a record for lacking a sidecar. The
////    sidecar binds a record CID to the digest the calendar stamps and the
////    proof bytes the publisher carries; verifying the proof itself needs
////    the OTS verifier (trigger: the first external verification need, or
////    the day a witness tool is chosen - the submission wire format is
////    unverified and the first real submission is operator-gated).
////
//// 2. **The split-view rule.** Two validly signed records for the same seq
////    is NOT a verification failure - it is evidence of a fork: persist
////    both, name them, refuse to use either until the user chooses (the
////    case transparency logs exist to make loud). The refusal already
////    exists (`ns.Fork` is Stale, hard, no fall-through); what this adds is
////    the persistence: the pair lands under `eyg/forks/<name>.json`, named,
////    so the choice the user has to make is made with both records on the
////    table. The resolver persists the pair at the moment it sees the fork.
////
//// 3. **The per-name seq high-water.** TUF's rule generalized: the trust
////    pin carries the highest seq seen for its name (`seq_high_water`,
////    optional - a v1 pin reads as None and resolves exactly as it did
////    before the field existed), and a record below it is a rollback
////    against the trust file, not against a cache. The cache is a hint
////    store - wiping the config dir must never break protection - so the
////    high-water rides the pin, which the user pinned deliberately.
////
//// What this module deliberately does NOT do: no calendar client, no
//// freshness oracle, no revocation service, no second lookup path, no
//// skip-verification flag (the plan names each as explicitly not built).
//// The store is the cache's own discipline: JSON files, corrupt files are
//// misses, the directory is created on write.

import filepath
import gleam/bit_array
import gleam/dynamic/decode
import gleam/json
import gleam/option.{type Option, None, Some}
import gleam/result
import loam/ns
import loam/ns_cache
import loam/os
import loam/system
import multiformats/cid/v1
import multiformats/hashes

// ---------------------------------------------------------------------------
// the OTS sidecar
// ---------------------------------------------------------------------------

/// One head-witness sidecar: the record it witnesses, the digest the
/// calendar stamps (the CID's SHA-256 multihash - the record CID IS that
/// hash in a CIDv1 wrapper, so the digest is derivable from the CID, never
/// stored twice under a different spelling), the `.ots` proof bytes as the
/// publisher carries them, where the proof came from, and when it was
/// attached.
pub type Sidecar {
  Sidecar(
    record_cid: v1.Cid,
    digest: BitArray,
    ots: BitArray,
    witness: String,
    attached_at: Int,
  )
}

/// The digest a calendar stamps for a record CID: the CID's SHA-256
/// multihash. The record CID is built directly over the canonical bytes
/// (ns_record.gleam), so this is the bytes the record was hashed with -
/// pure, from the CID the caller already holds. The multihash vocabulary
/// is SHA-256 alone today (`multiformats/hashes`' `Algorithm` has the one
/// constructor), so the match is exhaustive; the migration shape is the
/// attestation container's `{algorithm, value}` (trigger: the first
/// non-SHA-256 algorithm, the post-quantum migration).
pub fn digest_of(cid: v1.Cid) -> BitArray {
  case cid.content {
    hashes.Multihash(algorithm: hashes.Sha256, digest: digest) -> digest
  }
}

/// Build a sidecar for `record_cid` from attached proof bytes: the digest
/// is derived from the CID (never typed in - a digest that disagrees with
/// the CID is a sidecar for nothing), the witness label names where the
/// proof came from, `attached_at` is the caller's clock.
pub fn sidecar(
  record_cid: v1.Cid,
  ots: BitArray,
  witness: String,
  attached_at: Int,
) -> Sidecar {
  Sidecar(
    record_cid: record_cid,
    digest: digest_of(record_cid),
    ots: ots,
    witness: witness,
    attached_at: attached_at,
  )
}

/// The sidecar's binding to the record it witnesses: the sidecar names the
/// record's CID, carries the CID's own digest, and carries non-empty proof
/// bytes and a witness label. A sidecar for another record witnesses
/// nothing about this one; an empty proof proves nothing at all.
/// Proof-to-digest verification is NOT here (it needs the OTS verifier -
/// trigger named in the module header).
pub fn sidecar_problem(sidecar: Sidecar, record_cid: v1.Cid) -> Option(String) {
  case sidecar.record_cid == record_cid {
    False -> Some("the sidecar witnesses another record's CID")
    True ->
      case digest_of(record_cid) == sidecar.digest {
        False -> Some("the sidecar's digest is not the record CID's multihash")
        True ->
          case bit_array.byte_size(sidecar.ots) == 0 {
            True -> Some("the sidecar carries no proof bytes")
            False ->
              case sidecar.witness == "" {
                True -> Some("the sidecar names no witness")
                False -> None
              }
          }
      }
  }
}

// ---------------------------------------------------------------------------
// the split view
// ---------------------------------------------------------------------------

/// Two validly signed records for the same name at the same seq: a fork in
/// evidence, persisted as a named pair. Neither is refused as a verification
/// failure - the split view IS the report - and neither may be used until
/// the user chooses (the refusal rides `ns.Fork`, Stale, hard). The seq is
/// carried with the pair: it is the shape that split, and the reader who
/// chooses needs to know it.
pub type SplitView {
  SplitView(name: String, first: v1.Cid, second: v1.Cid, seq: Int)
}

/// The split view a fresh answer opens against what was seen: same seq,
/// different CID. Any other shape is not a split view - a lower seq is
/// rollback (`SeqRegression`), a higher seq is the chain moving. The seen
/// record is what the witness pinned; the fresh record is what the anchor
/// just served and the signature ladder just verified.
pub fn split_view(
  seen: ns_cache.Seen,
  record: ns.Record,
  record_cid: v1.Cid,
) -> Option(SplitView) {
  case seen.seq == record.seq, seen.record_cid != record_cid {
    True, True ->
      Some(SplitView(
        name: record.name,
        first: seen.record_cid,
        second: record_cid,
        seq: seen.seq,
      ))
    _, _ -> None
  }
}

// ---------------------------------------------------------------------------
// the seq high-water
// ---------------------------------------------------------------------------

/// The rollback rule against the trust file's high-water: a record whose
/// seq is below the pinned high-water is a rollback against what the pin
/// saw - the same family as `ns.SeqRegression` (Stale, hard, no fall
/// through), but caught even when the cache - the hint store - was wiped.
/// `None` is the v1 pin: no high-water recorded, nothing to roll back
/// against.
pub fn rollback_problem(
  high_water: Option(Int),
  seq: Int,
) -> Option(ns.Problem) {
  case high_water {
    None -> None
    Some(water) ->
      case seq < water {
        True -> Some(ns.SeqRegression)
        False -> None
      }
  }
}

// ---------------------------------------------------------------------------
// the store: sidecars and fork pairs, as JSON files
// ---------------------------------------------------------------------------

/// The witness directory: `.../eyg/witness`, beside the cache witness
/// (`.../eyg/names`) and the trust pins - evidence lives where the resolver
/// already writes.
pub type Store {
  Store(directory: String)
}

pub fn open(dirs: os.Directories) -> Store {
  Store(filepath.join(filepath.join(dirs.data_dir, "eyg"), "witness"))
}

/// The fork directory beside an evidence directory: `.../eyg/names` and
/// `.../eyg/witness` both fork into `.../eyg/forks`. The pure rule in one
/// place: the resolver derives it from the cache's directory, the store
/// from its own - no second path to get wrong.
pub fn forks_beside(directory: String) -> String {
  filepath.join(filepath.directory_name(directory), "forks")
}

/// The fork directory: `.../eyg/forks`, derived from a witness store's
/// parent. Fork pairs are evidence about names, the way sidecars are
/// evidence about records; both ride the same `eyg/` evidence root.
pub fn fork_directory(store: Store) -> String {
  forks_beside(store.directory)
}

pub fn sidecar_path(store: Store, name: String) -> String {
  filepath.join(store.directory, name <> ".json")
}

pub fn fork_path(directory: String, name: String) -> String {
  filepath.join(directory, name <> ".json")
}

/// Attach a sidecar for a name. A name that could walk out of the directory
/// is refused here, with the record registry's own name rules.
pub fn put_sidecar(
  store: Store,
  name: String,
  sidecar: Sidecar,
) -> system.Effect(Result(Nil, String)) {
  case ns.name_problem(name) {
    Some(reason) -> system.Done(Error(reason))
    None ->
      write_file(
        sidecar_path(store, name),
        store.directory,
        encode_sidecar(sidecar),
        "the sidecar could not be written",
      )
  }
}

/// The sidecar attached for a name, or `None` when there is none or the
/// file is not readable as one. A corrupt sidecar file is a miss, not a
/// crash: the record resolves exactly as it would without a witness.
pub fn read_sidecar(
  store: Store,
  name: String,
) -> system.Effect(Option(Sidecar)) {
  use contents <- system.then(system.read_file(sidecar_path(store, name)))
  case contents {
    Error(_) -> system.Done(None)
    Ok(text) ->
      system.Done(case json.parse(text, sidecar_decoder()) {
        Ok(raw) -> sidecar_from_raw(raw)
        Error(_) -> None
      })
  }
}

/// Persist a split-view pair under the fork directory, seq included.
pub fn put_split_view(
  directory: String,
  view: SplitView,
) -> system.Effect(Result(Nil, String)) {
  case ns.name_problem(view.name) {
    Some(reason) -> system.Done(Error(reason))
    None ->
      write_file(
        fork_path(directory, view.name),
        directory,
        encode_split_view(view),
        "the split-view pair could not be written",
      )
  }
}

/// The persisted split-view pair for a name, or `None`.
pub fn read_split_view(
  directory: String,
  name: String,
) -> system.Effect(Option(SplitView)) {
  use contents <- system.then(system.read_file(fork_path(directory, name)))
  case contents {
    Error(_) -> system.Done(None)
    Ok(text) ->
      system.Done(case json.parse(text, split_view_decoder()) {
        Ok(raw) -> split_view_from_raw(raw)
        Error(_) -> None
      })
  }
}

fn write_file(
  path: String,
  directory: String,
  contents: String,
  failure: String,
) -> system.Effect(Result(Nil, String)) {
  use created <- system.then(system.create_directory(directory))
  case created {
    Error(reason) ->
      system.Done(Error(
        "the witness directory could not be created: " <> reason,
      ))
    Ok(Nil) ->
      system.then(system.write_file(path, contents), fn(written) {
        written
        |> result.replace_error(failure)
        |> result.map(fn(_) { Nil })
        |> system.Done
      })
  }
}

fn encode_sidecar(sidecar: Sidecar) -> String {
  json.to_string(
    json.object([
      #("spec", json.string("eyg/witness/1")),
      #("record_cid", json.string(v1.to_string(sidecar.record_cid))),
      #("digest", json.string(base16(sidecar.digest))),
      #("ots", json.string(base64(sidecar.ots))),
      #("witness", json.string(sidecar.witness)),
      #("attached_at", json.int(sidecar.attached_at)),
    ]),
  )
}

type RawSidecar {
  RawSidecar(
    record_cid: String,
    digest: String,
    ots: String,
    witness: String,
    attached_at: Int,
  )
}

fn sidecar_decoder() {
  use record_cid <- decode.field("record_cid", decode.string)
  use digest <- decode.field("digest", decode.string)
  use ots <- decode.field("ots", decode.string)
  use witness <- decode.field("witness", decode.string)
  use attached_at <- decode.field("attached_at", decode.int)
  decode.success(RawSidecar(record_cid:, digest:, ots:, witness:, attached_at:))
}

fn sidecar_from_raw(raw: RawSidecar) -> Option(Sidecar) {
  case v1.from_string(raw.record_cid) {
    Error(_) -> None
    Ok(#(record_cid, _)) ->
      case base16_decode(raw.digest) {
        Error(Nil) -> None
        Ok(digest) ->
          case base64_decode(raw.ots) {
            Error(Nil) -> None
            Ok(ots) ->
              Some(Sidecar(
                record_cid: record_cid,
                digest: digest,
                ots: ots,
                witness: raw.witness,
                attached_at: raw.attached_at,
              ))
          }
      }
  }
}

fn encode_split_view(view: SplitView) -> String {
  json.to_string(
    json.object([
      #("spec", json.string("eyg/witness/1")),
      #("name", json.string(view.name)),
      #("first", json.string(v1.to_string(view.first))),
      #("second", json.string(v1.to_string(view.second))),
      #("seq", json.int(view.seq)),
    ]),
  )
}

type RawSplitView {
  RawSplitView(name: String, first: String, second: String, seq: Int)
}

fn split_view_decoder() {
  use name <- decode.field("name", decode.string)
  use first <- decode.field("first", decode.string)
  use second <- decode.field("second", decode.string)
  use seq <- decode.field("seq", decode.int)
  decode.success(RawSplitView(name:, first:, second:, seq:))
}

fn split_view_from_raw(raw: RawSplitView) -> Option(SplitView) {
  case v1.from_string(raw.first) {
    Error(_) -> None
    Ok(#(first, _)) ->
      case v1.from_string(raw.second) {
        Error(_) -> None
        Ok(#(second, _)) ->
          Some(SplitView(
            name: raw.name,
            first: first,
            second: second,
            seq: raw.seq,
          ))
      }
  }
}

fn base16(bytes: BitArray) -> String {
  bit_array.base16_encode(bytes)
}

fn base16_decode(text: String) -> Result(BitArray, Nil) {
  bit_array.base16_decode(text)
}

fn base64(bytes: BitArray) -> String {
  bit_array.base64_encode(bytes, False)
}

fn base64_decode(text: String) -> Result(BitArray, Nil) {
  bit_array.base64_decode(text)
}
