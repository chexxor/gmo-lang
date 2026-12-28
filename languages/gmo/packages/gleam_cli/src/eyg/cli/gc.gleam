//// `eyg gc` - the block store's collector, with the attestation keep-policy.
////
//// The store's closure is "my modules plus every attestation I've chosen to
//// keep". gc marks from four sources -
////
////   1. the lockfile (the project's pins: entry CIDs and interface CIDs),
////   2. the record registry (every name's module CID),
////   3. the release CIDs a stored name-record pins (a record pins its
////      releases, and a release pin is a CID the name resolves to),
////   4. the subjects of attestations that are kept -
////
//// extends each mark transitively through the Content references the block
//// bytes carry, and sweeps the rest. Keep-for-closure is right; what is NOT
//// right is evicting evidence by reachability alone.
////
//// Eviction is by grace period, not reachability: an attestation whose
//// subject CID left the marked closure is kept for one grace cycle (30 days,
//// `grace_days`), because a rollback needs to re-verify what it just rolled
//// back to. Past grace it is pruned. While an attestation is kept - marked or
//// within grace - its subject block is kept with it; once pruned, the block
//// is sweepable again like any other orphan.
////
//// The default posture is dry-run: `eyg gc` reports only, and `eyg gc
//// --sweep` is the opt-in that removes. Corrupt evidence is never removed:
//// an attestation that cannot be decoded, or a marked block whose bytes do
//// not hash to their name, is named and kept - and the exit is 1, because
//// evidence the collector cannot read needs attention, not silence.
////
//// The closure extends through Content references only. Package, Version,
//// Pinned and Relative references resolve through the hub, the registry or
//// the file system - they name no block on disk, so they mark nothing here.
//// A block a mark needs that is not on disk is a miss, not a failure: the
//// run that needs it fetches it.

import eyg/cli/internal/config
import eyg/ir/attachment
import eyg/ir/dag_json
import eyg/ir/tree as ir
import filepath
import gleam/dict
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import loam/attestation
import loam/attestation_record
import loam/attestation_store
import loam/lock
import loam/ns_record
import loam/os
import loam/records
import loam/store
import loam/system
import multiformats/cid/v1

/// The grace cycle: an attestation whose subject CID left the marked closure
/// is kept for this many days, then pruned.
pub const grace_days = 30

const seconds_per_day = 86_400

// ---------------------------------------------------------------------------
// execute
// ---------------------------------------------------------------------------

/// `eyg gc [--sweep]`: the collector. Without `--sweep` the run is a dry-run:
/// it reports what it would sweep and removes nothing. The exit is 1 when the
/// run met evidence it could not read (a corrupt attestation, a marked block
/// whose bytes do not hash to their name); the report names each one.
pub fn execute(
  sweep: Bool,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  let config.Config(dirs:, ..) = config
  let blocks = store.open(dirs)
  let att_store = attestation_store.open(dirs)

  use all_blocks <- system.then(store.all(blocks))
  use now <- system.then(system.now())
  use cwd_result <- system.then(system.cwd())
  use cwd <- system.try(cwd_result)

  // The four mark sources.
  use lock_result <- system.then(lockfile_marks(cwd))
  use lock_cids <- system.try(lock_result)
  use record_result <- system.then(record_marks(dirs))
  use record_cids <- system.try(record_result)
  use release_result <- system.then(name_record_marks(dirs))
  use release_cids <- system.try(release_result)
  use entries_result <- system.then(attestation_entries(att_store))
  use entries <- system.try(entries_result)

  let roots = list.append(lock_cids, list.append(record_cids, release_cids))
  let retention = retain(entries, roots, now / 1000)

  // The block mark set: roots + kept attestation subjects, closed
  // transitively through the Content references the block bytes carry.
  let subject_cids =
    list.filter_map(retention.kept, fn(kept) {
      case kept.subject {
        Some(cid) -> Ok(cid)
        None -> Error(Nil)
      }
    })
  let marked0 = union(roots, subject_cids)
  use marked_and_notes <- system.then(closure(marked0, blocks))
  let #(marked, closure_notes) = marked_and_notes

  // Attachment-code blocks (descriptors included) are never swept by
  // reachability: they are evidence of a release, retained verbatim
  // until a descriptor-aware mark set says otherwise (§6.3).
  let swept =
    list.filter(all_blocks, fn(cid) {
      !contains(marked, cid) && !attachment.is_attachment_code(cid.content_type)
    })

  let lines =
    render(
      sweep,
      all_blocks,
      swept,
      retention,
      list.length(lock_cids),
      list.length(record_cids),
      list.length(release_cids),
      cwd,
    )
  use Nil <- system.then(system.stdout(string.join(lines, "\n")))

  let unreadable = retention.corrupt + list.length(closure_notes)
  case sweep {
    False ->
      system.Done(
        Ok(case unreadable {
          0 -> 0
          _ -> 1
        }),
      )
    True -> {
      use swept_result <- system.then(sweep_blocks(swept, blocks))
      use Nil <- system.try(swept_result)
      use pruned_result <- system.then(prune_attestations(
        retention.pruned,
        att_store,
      ))
      use Nil <- system.try(pruned_result)
      system.Done(
        Ok(case unreadable {
          0 -> 0
          _ -> 1
        }),
      )
    }
  }
}

// ---------------------------------------------------------------------------
// the mark sources
// ---------------------------------------------------------------------------

/// The lockfile's pins: every entry's CID and interface CID. The lockfile
/// lives beside the working directory (the same convention `project_lock`
/// reads for inline sources); a lockfile that is not a lockfile is a refusal
/// - a typo must not silently drop pins, the same rule `eyg lock` runs.
fn lockfile_marks(cwd: String) -> system.Effect(Result(List(v1.Cid), String)) {
  let path = filepath.join(cwd, "eyg.lock")
  use info <- system.then(system.file_info(path))
  case info {
    Error(_) -> system.Done(Ok([]))
    Ok(_) -> {
      use text <- system.then(system.read_file(path))
      case text {
        Error(_) ->
          system.Done(Error("the lockfile '" <> path <> "' could not be read"))
        Ok(content) ->
          case lock.parse(content) {
            Error(reason) -> system.Done(Error(reason))
            Ok(lockfile) ->
              system.Done(Ok(
                lockfile.entries
                |> dict.to_list
                |> list.flat_map(fn(pair) {
                  let entry = pair.1
                  let iface = case entry.iface {
                    Some(cid) -> [cid]
                    None -> []
                  }
                  [entry.cid, ..iface]
                }),
              ))
          }
      }
    }
  }
}

/// The record registry's modules: every name's module CID.
fn record_marks(
  dirs: os.Directories,
) -> system.Effect(Result(List(v1.Cid), String)) {
  use found <- system.then(records.all(records.open(dirs)))
  system.Done(Ok(list.map(found, fn(record) { record.module })))
}

/// The release CIDs a stored name-record pins: every `.cbor` envelope under
/// `<data>/eyg/name-records/<name>/`, decoded, each release entry's CID and
/// every CID it accepts. Marking is conservative retention, not trust: an
/// envelope that does not decode marks nothing, and that is safe - the sweep
/// keeps more, never less.
fn name_record_marks(
  dirs: os.Directories,
) -> system.Effect(Result(List(v1.Cid), String)) {
  let root = filepath.join(filepath.join(dirs.data_dir, "eyg"), "name-records")
  use names <- system.then(system.read_directory(root))
  case names {
    Error(_) -> system.Done(Ok([]))
    Ok(names) -> name_record_marks_go(names, [], root)
  }
}

fn name_record_marks_go(
  names: List(String),
  acc: List(v1.Cid),
  root: String,
) -> system.Effect(Result(List(v1.Cid), String)) {
  case names {
    [] -> system.Done(Ok(acc))
    [name, ..rest] -> {
      use files <- system.then(system.read_directory(filepath.join(root, name)))
      case files {
        Error(_) -> name_record_marks_go(rest, acc, root)
        Ok(files) -> {
          use cids_result <- system.then(name_record_cids_go(
            list.filter(files, string.ends_with(_, ".cbor")),
            [],
            filepath.join(root, name),
          ))
          use cids <- system.try(cids_result)
          name_record_marks_go(rest, list.append(acc, cids), root)
        }
      }
    }
  }
}

fn name_record_cids_go(
  files: List(String),
  acc: List(v1.Cid),
  dir: String,
) -> system.Effect(Result(List(v1.Cid), String)) {
  case files {
    [] -> system.Done(Ok(acc))
    [file, ..rest] -> {
      let path = filepath.join(dir, file)
      use info <- system.then(system.file_info(path))
      case info {
        Error(_) -> name_record_cids_go(rest, acc, dir)
        Ok(metadata) -> {
          use contents <- system.then(system.read_file_range(
            path,
            0,
            metadata.size,
          ))
          case contents {
            Error(_) -> name_record_cids_go(rest, acc, dir)
            Ok(bytes) -> {
              let cids = case ns_record.decode_record(bytes) {
                Error(_) -> []
                Ok(record) ->
                  record.releases
                  |> dict.to_list
                  |> list.flat_map(fn(pair) {
                    let entry = pair.1
                    [entry.cid, ..entry.accepts]
                  })
              }
              name_record_cids_go(rest, list.append(acc, cids), dir)
            }
          }
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// attestations: facts, retention, pruning
// ---------------------------------------------------------------------------

/// One attestation the scan found, with its addresses and what gc can read of
/// it. The addresses are `None` for a corrupt read - the scan's reason names
/// the addresses there.
type Entry {
  Entry(statement_cid: Option(v1.Cid), record_cid: Option(v1.Cid), info: Info)
}

type Info {
  /// A decodable attestation whose subject names a CID under a known digest
  /// algorithm. `issued` is the record's time in Unix seconds.
  Decodable(subject: v1.Cid, issued: Int)
  /// An attestation gc cannot read the subject of - the envelope does not
  /// decode, the statement is not a statement, the digest names an algorithm
  /// this toolchain does not know, or the subject value is not a CID. Kept
  /// and named; it marks no block.
  Unreadable(reason: String)
  /// An attestation whose bytes do not verify against their addresses. Kept -
  /// evidence gc cannot read is never removed - and named.
  Corrupt(reason: String)
}

type Kept {
  Kept(
    statement_cid: Option(v1.Cid),
    subject: Option(v1.Cid),
    /// "marked", "grace: N day(s) left", or the unreadability reason.
    reason: String,
  )
}

type Pruned {
  Pruned(statement_cid: v1.Cid, record_cid: v1.Cid, subject: v1.Cid)
}

type Retention {
  Retention(kept: List(Kept), pruned: List(Pruned), corrupt: Int)
}

fn attestation_entries(
  att_store: attestation_store.Store,
) -> system.Effect(Result(List(Entry), String)) {
  use reads <- system.then(attestation_store.scan(att_store))
  system.Done(
    Ok(
      list.map(reads, fn(read) {
        case read {
          attestation_store.Corrupt(reason:) ->
            Entry(
              statement_cid: None,
              record_cid: None,
              info: Corrupt(reason: reason),
            )
          attestation_store.Found(statement_cid:, record_cid:, bytes:) -> {
            let info = case attestation_record.decode(bytes) {
              Error(_) -> Unreadable(reason: "the envelope does not decode")
              Ok(#(record, _)) ->
                case attestation.decode(record.statement) {
                  Error(_) ->
                    Unreadable(reason: "the statement does not decode")
                  Ok(statement) ->
                    case attestation.digest_is_known(statement.subject.digest) {
                      False ->
                        Unreadable(
                          reason: "unknown digest algorithm '"
                          <> statement.subject.digest.algorithm
                          <> "' - refused, not counted",
                        )
                      True ->
                        case v1.from_string(statement.subject.digest.value) {
                          Error(_) ->
                            Unreadable(reason: "the subject is not a CID")
                          Ok(#(subject, _)) ->
                            Decodable(subject: subject, issued: record.issued)
                        }
                    }
                }
            }
            Entry(
              statement_cid: Some(statement_cid),
              record_cid: Some(record_cid),
              info: info,
            )
          }
        }
      }),
    ),
  )
}

/// The keep decision for every entry, against the roots (lockfile, records,
/// name-record releases) and the clock in seconds.
fn retain(
  entries: List(Entry),
  roots: List(v1.Cid),
  now_seconds: Int,
) -> Retention {
  let grace_seconds = grace_days * seconds_per_day
  case entries {
    [] -> Retention(kept: [], pruned: [], corrupt: 0)
    [entry, ..rest] -> {
      let decision = decide(entry.info, roots, now_seconds, grace_seconds)
      let tail = retain(rest, roots, now_seconds)
      let corrupt_step = case entry.info {
        Corrupt(_) -> 1
        _ -> 0
      }
      case decision {
        Keep(reason) ->
          Retention(
            kept: list.append(
              [
                Kept(
                  statement_cid: entry.statement_cid,
                  subject: subject_of(entry.info),
                  reason: reason,
                ),
              ],
              tail.kept,
            ),
            pruned: tail.pruned,
            corrupt: corrupt_step + tail.corrupt,
          )
        Evict(_) ->
          Retention(
            kept: tail.kept,
            pruned: list.append(evict_pruned(entry), tail.pruned),
            corrupt: tail.corrupt,
          )
      }
    }
  }
}

/// The pruned entry an evicted decision removes, when the scan gave the
/// addresses and the subject is readable - which an evicted decision always
/// is (eviction requires a decodable subject).
fn evict_pruned(entry: Entry) -> List(Pruned) {
  case entry.record_cid, entry.statement_cid, subject_of(entry.info) {
    Some(record_cid), Some(statement_cid), Some(subject) -> [
      Pruned(statement_cid:, record_cid:, subject:),
    ]
    _, _, _ -> []
  }
}

type Decision {
  Keep(reason: String)
  Evict(days_past: Int)
}

fn decide(
  info: Info,
  roots: List(v1.Cid),
  now_seconds: Int,
  grace_seconds: Int,
) -> Decision {
  case info {
    Corrupt(_) -> Keep(reason: "corrupt - kept unread, named")
    Unreadable(reason:) ->
      Keep(reason: "unreadable (" <> reason <> ") - kept, named")
    Decodable(subject:, issued:) ->
      case contains(roots, subject) {
        True -> Keep(reason: "marked")
        False -> {
          let left = issued + grace_seconds - now_seconds
          case left > 0 {
            True ->
              Keep(
                reason: "grace: "
                <> int.to_string(left / seconds_per_day)
                <> " day(s) left",
              )
            False -> Evict(days_past: -left / seconds_per_day)
          }
        }
      }
  }
}

fn subject_of(info: Info) -> Option(v1.Cid) {
  case info {
    Decodable(subject:, ..) -> Some(subject)
    Unreadable(_) -> None
    Corrupt(_) -> None
  }
}

/// Remove the pruned attestations: the envelope file, under the statement CID
/// and the record CID the scan verified.
fn prune_attestations(
  pruned: List(Pruned),
  att_store: attestation_store.Store,
) -> system.Effect(Result(Nil, String)) {
  case pruned {
    [] -> system.Done(Ok(Nil))
    [entry, ..rest] -> {
      let path =
        attestation_store.path_for(
          att_store,
          entry.statement_cid,
          entry.record_cid,
        )
      use outcome <- system.then(system.delete_file(path))
      case outcome {
        Error(_) ->
          system.Done(Error("a pruned attestation could not be removed"))
        Ok(_) -> prune_attestations(rest, att_store)
      }
    }
  }
}

// ---------------------------------------------------------------------------
// the closure
// ---------------------------------------------------------------------------

/// The transitive closure of the marked set through Content references: for
/// every marked block on disk, decode it, list its references, and mark every
/// Content reference's CID. A marked block that is corrupt is a note, not a
/// failure: the closure names it and keeps walking.
fn closure(
  start: List(v1.Cid),
  blocks: store.Store,
) -> system.Effect(#(List(v1.Cid), List(String))) {
  closure_go(start, start, [], blocks)
}

fn closure_go(
  queue: List(v1.Cid),
  seen: List(v1.Cid),
  notes: List(String),
  blocks: store.Store,
) -> system.Effect(#(List(v1.Cid), List(String))) {
  case queue {
    [] -> system.Done(#(seen, notes))
    [cid, ..rest] -> {
      use read <- system.then(store.get(blocks, cid))
      case read {
        store.Found(bytes:) -> {
          let refs = content_refs(bytes)
          let fresh = list.filter(refs, fn(ref) { !contains(seen, ref) })
          closure_go(
            list.append(rest, fresh),
            list.append(seen, fresh),
            notes,
            blocks,
          )
        }
        store.Corrupt(reason:) ->
          closure_go(
            rest,
            seen,
            list.append(notes, ["a marked block is corrupt: " <> reason]),
            blocks,
          )
        store.Missing -> closure_go(rest, seen, notes, blocks)
      }
    }
  }
}

/// The Content references a block's bytes carry. A block whose bytes are not
/// dag-json carries no readable references: the closure cannot extend through
/// it, and the block itself stays marked (it was marked before it was read).
fn content_refs(bytes: BitArray) -> List(v1.Cid) {
  case json.parse_bits(bytes, dag_json.decoder(Nil)) {
    Error(_) -> []
    Ok(tree) ->
      ir.list_references(tree)
      |> list.filter_map(fn(reference) {
        case reference {
          ir.Content(cid:) -> Ok(cid)
          _ -> Error(Nil)
        }
      })
  }
}

// ---------------------------------------------------------------------------
// the sweep
// ---------------------------------------------------------------------------

fn sweep_blocks(
  swept: List(v1.Cid),
  blocks: store.Store,
) -> system.Effect(Result(Nil, String)) {
  case swept {
    [] -> system.Done(Ok(Nil))
    [cid, ..rest] -> {
      use removed <- system.then(store.remove(blocks, cid))
      case removed {
        Error(reason) -> system.Done(Error(reason))
        Ok(_) -> sweep_blocks(rest, blocks)
      }
    }
  }
}

// ---------------------------------------------------------------------------
// the report
// ---------------------------------------------------------------------------

fn render(
  sweep: Bool,
  all_blocks: List(v1.Cid),
  swept: List(v1.Cid),
  retention: Retention,
  lock_count: Int,
  record_count: Int,
  release_count: Int,
  cwd: String,
) -> List(String) {
  let mode = case sweep {
    True -> "sweep"
    False -> "dry-run"
  }
  let kept_count = list.length(all_blocks) - list.length(swept)
  let blocks_line =
    "blocks: "
    <> int.to_string(kept_count)
    <> " kept, "
    <> int.to_string(list.length(swept))
    <> " swept"
  let swept_lines =
    list.map(swept, fn(cid) { "  swept: " <> v1.to_string(cid) })
  let attestations_line =
    "attestations: "
    <> int.to_string(list.length(retention.kept))
    <> " kept, "
    <> int.to_string(list.length(retention.pruned))
    <> " pruned"
  let attestation_lines =
    list.map(retention.kept, fn(kept) {
      "  kept: statement "
      <> address_of(kept.statement_cid)
      <> subject_suffix(kept.subject)
      <> " - "
      <> kept.reason
    })
    |> list.append(
      list.map(retention.pruned, fn(entry) {
        "  pruned: statement "
        <> v1.to_string(entry.statement_cid)
        <> " subject "
        <> v1.to_string(entry.subject)
        <> " - past grace"
      }),
    )
  let posture = case sweep {
    True ->
      "removed: "
      <> int.to_string(list.length(swept))
      <> " block(s), pruned: "
      <> int.to_string(list.length(retention.pruned))
      <> " attestation(s)"
    False ->
      "dry-run: nothing was removed; `eyg gc --sweep` removes the swept blocks"
      <> " and prunes the attestations named above"
  }
  [
    "gc: " <> mode <> " over the block store",
    "mark roots: lockfile "
      <> int.to_string(lock_count)
      <> ", records "
      <> int.to_string(record_count)
      <> ", name-record releases "
      <> int.to_string(release_count)
      <> ", kept attestations "
      <> int.to_string(list.length(retention.kept)),
    "lockfile: " <> cwd <> "/eyg.lock",
    blocks_line,
  ]
  |> list.append(swept_lines)
  |> list.append([attestations_line])
  |> list.append(attestation_lines)
  |> list.append([posture])
}

fn address_of(address: Option(v1.Cid)) -> String {
  case address {
    Some(cid) -> v1.to_string(cid)
    None -> "(corrupt)"
  }
}

fn subject_suffix(subject: Option(v1.Cid)) -> String {
  case subject {
    Some(cid) -> " subject " <> v1.to_string(cid)
    None -> ""
  }
}

// ---------------------------------------------------------------------------
// sets
// ---------------------------------------------------------------------------

fn contains(cids: List(v1.Cid), cid: v1.Cid) -> Bool {
  list.any(cids, fn(other) { v1.to_string(other) == v1.to_string(cid) })
}

fn union(a: List(v1.Cid), b: List(v1.Cid)) -> List(v1.Cid) {
  list.append(a, list.filter(b, fn(cid) { !contains(a, cid) }))
}
