//// `eyg add`: land a bundle, record it.
////
//// Add-time verification is inert, and the inertness is the point: parse the
//// container, verify every block by re-hashing it as it lands (`store.put`
//// verifies before the write and again after the read-back), write the
//// record. No module code runs - the checker's purity is the add-time
//// guarantee, and the top levels of an imported module stay unexecuted until
//// `eyg run` chooses to run them.
////
//// The record is the resolver's tier 0: `eyg run @<name>` resolves through it
//// before the hub. An unkeyed add never overwrites an existing record - a
//// record's trust is the tier that produced it, and updating one is M2's
//// signed-record ceremony, not this command's.
////
//// After the record lands, add prints what the package requires of a host -
//// derived by walking the blocks (research response 10, Change 1: the
//// requirement list is derivable, so no field is added to the IR) - and what
//// the local attestation store already carries for the landed CID (the
//// resolver surfacing attestations; trust is `eyg attest verify`'s answer,
//// not this report's).
//// The report grants nothing: it names the `!`-names split by the reachable
//// contract and the contract's address, so a reader can see what a grant
//// would have to cover before any grant is made. The name list is the
//// derived proof ((moduleCID, contractCID) -> names); the typed effect row
//// depends on the consumer's declarations, so it is printed separately,
//// labelled "declared effects (under your declarations)" - a statement,
//// not a derivation (research conformance sweep, finding 3).

import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/cli/internal/contract
import eyg/cli/internal/names
import eyg/cli/internal/requirements
import filepath
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import loam/attestation
import loam/attestation_record
import loam/attestation_store
import loam/os
import loam/records
import loam/store
import loam/system
import multiformats/cid/v1

pub fn execute(
  file: String,
  name: Option(String),
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  use bytes <- system.then(read_bundle(file))
  use bytes <- system.try(bytes)
  use container <- system.try(bundle.parse(bytes))
  use root <- system.try(single_root(container))
  // The contract resolves before anything lands: a `--contract` CID the
  // store does not carry is a refusal, and a refusal after the record is
  // written would leave the name recorded against a premise that never
  // resolved.
  use resolution <- system.then(resolve_contract(config))
  use resolution <- system.try(resolution)
  let #(requirements, gaps) = requirements.of_blocks(container.blocks)
  let content_store = store.open(config.dirs)
  use landed <- system.then(land_blocks(content_store, container.blocks))
  use Nil <- system.try(landed)
  // The descriptor and the attachment blocks land too, verified by hash
  // under their own codecs by `store.put`, then each attachment is
  // indexed by (for, cid) so lookup and GC see the association.
  use landed <- system.then(land_blocks(
    content_store,
    list.append(container.attachment_blocks, [container.descriptor]),
  ))
  use Nil <- system.try(landed)
  use indexed <- system.then(index_attachments(
    content_store,
    container.manifest.attachments,
  ))
  use Nil <- system.try(indexed)
  use name <- system.try(record_name(file, name))
  let registry = records.open(config.dirs)
  use existing <- system.then(records.get(registry, name))
  case existing {
    Some(_) ->
      system.Done(Error(
        "a record for `"
        <> name
        <> "` already exists; an unkeyed add never overwrites a record",
      ))
    None ->
      report_after_record(
        resolution,
        registry,
        config.dirs,
        name,
        root,
        list.length(container.blocks),
        requirements,
        gaps,
      )
  }
}

fn resolve_contract(
  config: config.Config,
) -> system.Effect(Result(contract.Resolution, String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  contract.resolve(cwd, config.opt_in.contract, store.open(config.dirs))
}

fn report_after_record(
  resolution: contract.Resolution,
  registry: records.Registry,
  dirs: os.Directories,
  name: String,
  root: v1.Cid,
  block_count: Int,
  requirements: requirements.Requirements,
  gaps: List(v1.Cid),
) -> system.Effect(Result(Int, String)) {
  use written <- system.then(record_it(registry, name, root))
  use Nil <- system.try(written)
  // One write: what landed, what the package requires of a host, and what
  // the local attestation store already vouches for. The report is derived,
  // not granted - printing it asks nothing of the host.
  use attestations <- system.then(attestations_line(dirs, root))
  use _out <- system.then(system.stdout(
    "Added "
    <> name
    <> " "
    <> v1.to_string(root)
    <> "\n"
    <> report_body(resolution, block_count, requirements, gaps)
    <> "\n"
    <> attestations,
  ))
  system.Done(Ok(0))
}

/// The attestations line: how many signed attestations the local store
/// already carries for the landed root CID. The resolver surfaces them here;
/// trust is `eyg attest verify`'s answer, not this report's.
fn attestations_line(
  dirs: os.Directories,
  root: v1.Cid,
) -> system.Effect(String) {
  let subject = v1.to_string(root)
  use reads <- system.then(attestation_store.scan(attestation_store.open(dirs)))
  let count = subject_attestation_count(reads, subject)
  system.Done(case count {
    0 -> "attestations in the local store: none"
    _ -> "attestations in the local store: " <> int.to_string(count) <> " found"
  })
}

fn subject_attestation_count(
  reads: List(attestation_store.Read),
  subject: String,
) -> Int {
  list.fold(reads, 0, fn(count, read) {
    case read {
      attestation_store.Found(statement_cid: _, record_cid: _, bytes:) ->
        case attestation_record.statement_of(bytes) {
          Ok(statement) ->
            case statement.subject.digest.value == subject {
              True ->
                // A digest naming an algorithm this toolchain does not know
                // is not an attestation for this subject: its value is not a
                // hash under a known algorithm, so counting it would claim a
                // fact the toolchain cannot verify. The refusal that names
                // the algorithm is `eyg attest show`/`verify`'s.
                case attestation.digest_is_known(statement.subject.digest) {
                  True -> count + 1
                  False -> count
                }
              False -> count
            }
          Error(_) -> count
        }
      attestation_store.Corrupt(_) -> count
    }
  })
}

/// What the package requires of a host: the `!`-names split by the reachable
/// contract (the derived proof), the contract's address, any block the walk
/// could not read, and - printed separately, not under the derivation header
/// - the effect row, labelled as a statement under the consumer's
/// declarations.
fn report_body(
  resolution: contract.Resolution,
  block_count: Int,
  requirements: requirements.Requirements,
  gaps: List(v1.Cid),
) -> String {
  let contract_names = case resolution {
    contract.Resolution(contract, _) ->
      list.map(contract.entries, fn(entry) { entry.name })
    contract.Default -> contract.default_names()
  }
  let #(in_contract, host_needed) =
    list.partition(requirements.builtins, fn(name) {
      list.contains(contract_names, name)
    })
  let contract_line = case resolution {
    contract.Resolution(contract, cid) ->
      case v1.to_string(cid) == contract.path {
        // The CID form: the store carried it, so its path IS its address.
        True -> "  contract: " <> v1.to_string(cid) <> " (the store)"
        False ->
          "  contract: " <> v1.to_string(cid) <> " (" <> contract.path <> ")"
      }
    contract.Default ->
      "  contract: none reachable - the checker's default table"
  }
  let gap_line = case gaps {
    [] -> ""
    _ ->
      "  note: "
      <> int.to_string(list.length(gaps))
      <> plural(list.length(gaps), " block")
      <> " are not IR modules ("
      <> string.join(list.map(gaps, fn(cid) { v1.to_string(cid) }), ", ")
      <> "); their requirements are unknown"
  }
  // The effect row is NOT nested under the derivation header: the derivation
  // claim ((moduleCID, contractCID) -> names) is a proof about names, while
  // the typed effect row depends on the consumer's declarations. Printing it
  // separately, under its own label, keeps the report a proof about names and
  // a statement about effects (research conformance sweep, finding 3).
  string.join(
    list.filter(
      [
        "requires (derived from "
          <> int.to_string(block_count)
          <> plural(block_count, " block")
          <> "):",
        "  builtins: " <> named_list(in_contract),
        "  host grants needed: " <> named_list(host_needed),
        contract_line,
        gap_line,
        "declared effects (under your declarations): "
          <> labels_or_none(requirements.effects),
      ],
      fn(line) { line != "" },
    ),
    "\n",
  )
}

fn named_list(names: List(String)) -> String {
  case names {
    [] -> "none"
    _ -> string.join(list.map(names, fn(name) { "!" <> name }), ", ")
  }
}

fn plural(count: Int, singular: String) -> String {
  case count {
    1 -> singular
    _ -> singular <> "s"
  }
}

fn labels_or_none(labels: List(String)) -> String {
  case labels {
    [] -> "none"
    _ -> string.join(labels, ", ")
  }
}

/// The bundle file's bytes: its size first, then that many bytes. A bundle is
/// binary, and it is read whole - the container parser applies its own caps.
fn read_bundle(file: String) -> system.Effect(Result(BitArray, String)) {
  use info <- system.then(system.file_info(file))
  case info {
    Error(_) ->
      system.Done(Error("the bundle file could not be read: " <> file))
    Ok(metadata) ->
      case metadata.size {
        0 -> system.Done(Error("the bundle file is empty"))
        size -> read_whole(file, size)
      }
  }
}

fn read_whole(
  file: String,
  size: Int,
) -> system.Effect(Result(BitArray, String)) {
  use contents <- system.then(system.read_file_range(file, 0, size))
  contents
  |> result.map_error(fn(_) { "the bundle file could not be read: " <> file })
  |> system.Done
}

/// One root per package: the record maps a name to one module CID, and a
/// bundle that states several roots states more than this toolchain can
/// record. (The bundle format allows several roots; the record does not.)
fn single_root(container: bundle.Container) -> Result(v1.Cid, String) {
  case container.manifest.roots {
    [root] -> Ok(root)
    [] -> Error("the bundle states no roots")
    _ ->
      Error(
        "this toolchain records one root per cultivar; this bundle states several",
      )
  }
}

/// Every block lands under its CID before the record names it: a record that
/// pointed at a block that never landed would resolve to a miss.
fn land_blocks(
  content_store: store.Store,
  blocks: List(#(v1.Cid, BitArray)),
) -> system.Effect(Result(Nil, String)) {
  case blocks {
    [] -> system.Done(Ok(Nil))
    [block, ..rest] -> land_one(content_store, block, rest)
  }
}

fn index_attachments(
  content_store: store.Store,
  attachments: List(bundle.Attachment),
) -> system.Effect(Result(Nil, String)) {
  case attachments {
    [] -> system.Done(Ok(Nil))
    [attachment, ..rest] -> {
      use outcome <- system.then(store.index_add(
        content_store,
        attachment.for,
        attachment.tag,
        attachment.cid,
      ))
      case outcome {
        Error(reason) -> system.Done(Error(reason))
        Ok(_) -> index_attachments(content_store, rest)
      }
    }
  }
}

fn land_one(
  content_store: store.Store,
  block: #(v1.Cid, BitArray),
  rest: List(#(v1.Cid, BitArray)),
) -> system.Effect(Result(Nil, String)) {
  use outcome <- system.then(store.put(content_store, block.0, block.1))
  case outcome {
    Error(reason) -> system.Done(Error(reason))
    Ok(Nil) -> land_blocks(content_store, rest)
  }
}

fn record_name(file: String, name: Option(String)) -> Result(String, String) {
  case name {
    Some(name) -> valid_name(name)
    None -> {
      let stem = stem_of(file)
      case valid_name(stem) {
        Ok(name) -> Ok(name)
        Error(_) ->
          Error(
            "the bundle file name `"
            <> stem
            <> "` is not usable as a cultivar name; give one with --as <name>",
          )
      }
    }
  }
}

fn stem_of(file: String) -> String {
  let base = filepath.base_name(file)
  case string.ends_with(base, ".eygpkg") {
    True ->
      string.slice(base, 0, string.length(base) - string.length(".eygpkg"))
    False -> base
  }
}

/// The surface name rule - a name the `@` grammar can spell - so the refusal
/// names the name, not the file system, and lands here rather than on a
/// consumer's machine (UAT findings F12/F30).
fn valid_name(name: String) -> Result(String, String) {
  case names.surface_problem(name) {
    Some(reason) -> Error(reason)
    None -> Ok(name)
  }
}

fn record_it(
  registry: records.Registry,
  name: String,
  root: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  use now <- system.then(system.now())
  use written <- system.then(records.put(
    registry,
    records.Record(name:, module: root, trust: records.Unkeyed, added_at: now),
  ))
  use Nil <- system.try(written)
  system.Done(Ok(Nil))
}
