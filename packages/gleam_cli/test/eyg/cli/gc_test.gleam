//// H3 — `eyg gc`: the block store's collector, with the attestation
//// keep-policy.
////
//// The contract, pinned test by test:
////
//// (a) a block referenced by the lockfile survives the sweep;
//// (b) an orphan block is removed and the removal is reported;
//// (c) dry-run changes nothing and is the default posture;
//// (d) an attestation for a CID that left the closure is kept per the grace
////     policy (one cycle, 30 days) and named - and its block is kept with
////     it; past grace it is pruned and the block is sweepable again;
//// (e) each mark root has its own test: the lockfile, the record registry,
////     the release CIDs a name-record pins, and the kept attestations.
////
//// Plus the closure (a marked module's dependency survives), and the
//// evidence rules: corrupt attestations are kept unread, named, and exit 1;
//// an unknown digest algorithm is refused, not counted.

import eyg/cli/gc
import eyg/cli/helpers
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/ir/attachment
import eyg/ir/dag_json
import eyg/parser
import gleam/bit_array
import gleam/dict
import gleam/option.{None}
import gleam/string
import kryptos/eddsa
import loam/attestation
import loam/attestation_record
import loam/cbor
import loam/lock
import loam/ns
import loam/ns_record
import loam/os
import loam/records
import loam/sandbox
import loam/sandbox/fs
import loam/store
import loam/system
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin

const now_ms = 1_734_336_000_000

// The Unix seconds the sandbox clock corresponds to - attestation records
// carry issued in seconds, the grace math runs on them.
const now_seconds = 1_734_336_000

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn dirs() -> os.Directories {
  os.Directories(
    config_dir: "/project/.eyg/config",
    cache_dir: "/project/.eyg/cache",
    data_dir: "/project/.eyg/data",
  )
}

fn test_config() -> config.Config {
  config.Config(
    client: client.Client(origin: origin.https("hub.test"), mirrors: []),
    dirs: dirs(),
    styled: False,
    opt_in: config.off,
  )
}

fn should_contains(haystack: String, needle: String) {
  case string.contains(haystack, needle) {
    True -> Nil
    False -> panic as "expected the needle in the haystack"
  }
}

fn should_not_contains(haystack: String, needle: String) {
  case string.contains(haystack, needle) {
    True -> panic as "expected the needle NOT in the haystack"
    False -> Nil
  }
}

// ---------------------------------------------------------------------------
// fixtures
// ---------------------------------------------------------------------------

/// Parse `code` to a block, land it in the store under its own CID.
fn landed_block(
  code: String,
  sandbox: sandbox.Sandbox(a),
) -> #(v1.Cid, sandbox.Sandbox(a)) {
  let assert Ok(tree) = parser.all_from_string(code)
  let bytes = dag_json.to_block(tree)
  let workflow = {
    use calculated <- system.then(store.cid_of_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), sandbox) =
    workflow |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(Nil)), sandbox) =
    store.put(store.open(dirs()), calculated, bytes)
    |> sandbox.run(sandbox)
  #(calculated, sandbox)
}

/// A signed repro/v1 attestation whose subject is `subject`, with the record
/// issued at `issued_seconds`: the statement CID, the record CID, and the
/// envelope the store files it under.
fn signed_attestation(
  subject: v1.Cid,
  issued_seconds: Int,
  sandbox: sandbox.Sandbox(a),
) -> #(v1.Cid, v1.Cid, BitArray, sandbox.Sandbox(a)) {
  let statement =
    attestation.repro_statement(
      subject,
      cid(2),
      cid(1),
      "1",
      "javascript",
      issued_seconds,
    )
  let assert Ok(statement_bytes) = attestation.canonical(statement)
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record =
    attestation_record.AttestationRecord(
      statement: statement_bytes,
      issuer: eddsa.public_key_to_bytes(public_key),
      issued: issued_seconds,
    )
  let assert Ok(signature) = attestation_record.sign(record, private_key)
  let assert Ok(envelope) = attestation_record.envelope(record, [signature])
  let assert Ok(signed) = attestation_record.signed_bytes(envelope)
  let statement_workflow = {
    use statement_cid <- system.then(cbor.cid_of_canonical_bytes(
      record.statement,
    ))
    system.Done(statement_cid)
  }
  let assert #(sandbox.Returned(Ok(statement_cid)), sandbox) =
    statement_workflow |> sandbox.run(sandbox)
  let record_workflow = {
    use record_cid <- system.then(cbor.cid_of_canonical_bytes(signed))
    system.Done(record_cid)
  }
  let assert #(sandbox.Returned(Ok(record_cid)), sandbox) =
    record_workflow |> sandbox.run(sandbox)
  #(statement_cid, record_cid, envelope, sandbox)
}

fn att_path(statement: v1.Cid, record: v1.Cid) -> String {
  "/project/.eyg/data/eyg/attestations/"
  <> v1.to_string(statement)
  <> "/"
  <> v1.to_string(record)
}

/// A lockfile pinning one CID.
fn lockfile_with(locked: v1.Cid) -> String {
  lock.encode(
    lock.Lockfile(
      entries: dict.from_list([
        #(
          "math",
          lock.Entry(
            name: "math",
            cid: locked,
            record: "local",
            iface: None,
            table: None,
          ),
        ),
      ]),
    ),
  )
}

/// A record registry entry for one module CID.
fn record_with(
  name: String,
  module: v1.Cid,
  sandbox: sandbox.Sandbox(a),
) -> sandbox.Sandbox(a) {
  let assert #(sandbox.Returned(Ok(Nil)), sandbox) =
    records.put(
      records.open(dirs()),
      records.Record(name:, module:, trust: records.Unkeyed, added_at: now_ms),
    )
    |> sandbox.run(sandbox)
  sandbox
}

/// A stored name-record pinning one release CID: the envelope lands under
/// the name's chain directory. Marking decodes without verifying - the sweep
/// keeps more, never less.
fn landed_name_record(
  name: String,
  release_cid: v1.Cid,
  sandbox: sandbox.Sandbox(a),
) -> sandbox.Sandbox(a) {
  let #(private_key, _public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record =
    ns.Record(
      spec: ns.spec,
      name:,
      seq: 1,
      prev: None,
      issued: now_seconds,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: release_cid, accepts: [])),
      ]),
      latest: "1.0.0",
      keys: ns.Keys(active: "key", threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let workflow = {
    use record_cid <- system.then(ns_record.record_cid(record))
    system.Done(record_cid)
  }
  let assert #(sandbox.Returned(Ok(record_cid)), sandbox) =
    workflow |> sandbox.run(sandbox)
  let assert Ok(signature) = ns_record.sign(record, private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])
  sandbox
  |> sandbox.with_file_bits(
    "/project/.eyg/data/eyg/name-records/"
      <> name
      <> "/"
      <> v1.to_string(record_cid)
      <> ".cbor",
    envelope,
  )
}

/// The store facts after a run: does the block survive, and is it reported
/// swept or kept.
fn block_facts(
  checked: v1.Cid,
  sandbox: sandbox.Sandbox(a),
) -> #(Bool, sandbox.Sandbox(a)) {
  let workflow = {
    use present <- system.then(store.has(store.open(dirs()), checked))
    system.Done(Ok(present))
  }
  let assert #(sandbox.Returned(Ok(present)), sandbox) =
    workflow |> sandbox.run(sandbox)
  #(present, sandbox)
}

fn project() -> sandbox.Sandbox(Nil) {
  sandbox.sandbox()
  |> sandbox.with_cwd("/project")
  |> sandbox.with_now(now_ms)
}

// ---------------------------------------------------------------------------
// (a) + (b): the lockfile survives, the orphan is removed and reported
// ---------------------------------------------------------------------------

pub fn a_lockfile_referenced_block_survives_the_sweep_test() {
  let #(locked, base) = landed_block("\"locked\"", project())
  let #(orphan, base) = landed_block("\"orphan\"", base)
  let base =
    base |> sandbox.with_file("/project/eyg.lock", lockfile_with(locked))

  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config())
    |> sandbox.run(base)
  let assert [output] = swept.stdout
  should_contains(output, "gc: sweep over the block store")
  should_contains(output, "blocks: 1 kept, 1 swept")
  should_contains(output, "swept: " <> v1.to_string(orphan))

  // The lockfile's block survives; the orphan is gone from the store.
  let #(locked_present, swept) = block_facts(locked, swept)
  assert locked_present
  let #(orphan_present, _) = block_facts(orphan, swept)
  case orphan_present {
    True -> panic as "the orphan block survived the sweep"
    False -> Nil
  }
}

pub fn an_orphan_block_is_removed_and_the_removal_is_reported_test() {
  // (b) on its own: the orphan is named as swept, and with --sweep it is
  // gone - the report is not the only evidence.
  let #(orphan, base) = landed_block("\"orphan\"", project())
  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config())
    |> sandbox.run(base)
  let assert [output] = swept.stdout
  should_contains(output, "swept: " <> v1.to_string(orphan))
  should_contains(output, "removed: 1 block(s)")
  let #(present, _) = block_facts(orphan, swept)
  case present {
    True -> panic as "the orphan block survived the sweep"
    False -> Nil
  }
}

// §8.3.10: GC after manifest loss retains indexed (attachment-code)
// blocks - the sweep never evicts them by reachability.
pub fn gc_retains_attachment_code_blocks_test() {
  let base = project()
  let bytes = bit_array.from_string("the class table")
  let attachment_cid = helpers.attachment_cid(attachment.classes_code, bytes)
  let assert #(sandbox.Returned(Ok(Nil)), base) =
    store.put(store.open(dirs()), attachment_cid, bytes) |> sandbox.run(base)
  let #(orphan, base) = landed_block("\"orphan\"", base)
  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config()) |> sandbox.run(base)
  let #(attachment_present, swept) = block_facts(attachment_cid, swept)
  assert attachment_present
  let #(orphan_present, _) = block_facts(orphan, swept)
  case orphan_present {
    True -> panic as "the orphan block survived the sweep"
    False -> Nil
  }
}

// ---------------------------------------------------------------------------
// (c): dry-run is the default posture
// ---------------------------------------------------------------------------

pub fn dry_run_is_the_default_posture_test() {
  let #(orphan, base) = landed_block("\"orphan\"", project())
  let assert #(sandbox.Returned(Ok(0)), reported) =
    gc.execute(False, test_config())
    |> sandbox.run(base)
  let assert [output] = reported.stdout
  should_contains(output, "gc: dry-run over the block store")
  should_contains(output, "swept: " <> v1.to_string(orphan))
  should_contains(output, "dry-run: nothing was removed")
  // The report names what WOULD go; the block is still on disk.
  let #(present, _) = block_facts(orphan, reported)
  assert present
}

// ---------------------------------------------------------------------------
// (d): the grace policy
// ---------------------------------------------------------------------------

pub fn an_attestation_within_grace_is_kept_named_and_keeps_its_block_test() {
  // The subject block left the closure - nothing else marks it - and the
  // attestation is within the grace cycle: kept, named, and the block is
  // kept with it (a rollback re-verifies what it rolled back to).
  let #(orphan, base) = landed_block("\"orphan\"", project())
  let #(statement, record, envelope, base) =
    signed_attestation(orphan, now_seconds, base)
  let base =
    base |> sandbox.with_file_bits(att_path(statement, record), envelope)

  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config())
    |> sandbox.run(base)
  let assert [output] = swept.stdout
  should_contains(output, "attestations: 1 kept, 0 pruned")
  should_contains(output, "grace: 30 day(s) left")
  should_contains(output, "subject " <> v1.to_string(orphan))
  // The block is kept: the attestation marks it.
  should_contains(output, "blocks: 1 kept, 0 swept")
  let #(present, _) = block_facts(orphan, swept)
  assert present
}

pub fn an_attestation_past_grace_is_pruned_and_its_block_swept_test() {
  // One grace cycle has passed: the attestation is pruned, named, and its
  // block is sweepable again like any other orphan.
  let issued = now_seconds - 31 * 86_400
  let #(orphan, base) = landed_block("\"orphan\"", project())
  let #(statement, record, envelope, base) =
    signed_attestation(orphan, issued, base)
  let base =
    base |> sandbox.with_file_bits(att_path(statement, record), envelope)

  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config())
    |> sandbox.run(base)
  let assert [output] = swept.stdout
  should_contains(output, "attestations: 0 kept, 1 pruned")
  should_contains(output, "pruned: statement ")
  should_contains(output, "subject " <> v1.to_string(orphan))
  should_not_contains(output, "grace: 30 day(s) left")
  // The block is swept, and the envelope is gone from the store.
  should_contains(output, "swept: " <> v1.to_string(orphan))
  let #(present, swept) = block_facts(orphan, swept)
  case present {
    True -> panic as "the past-grace attestation's block survived"
    False -> Nil
  }
  case fs.read_bits(swept.file_system, att_path(statement, record)) {
    Error(_) -> Nil
    Ok(_) -> panic as "the pruned attestation is still on disk"
  }
}

// ---------------------------------------------------------------------------
// (e): each mark root has its own test
// ---------------------------------------------------------------------------

pub fn a_record_registry_module_survives_the_sweep_test() {
  // Mark root 2: the record registry. No lockfile, no attestations - the
  // record's module CID alone keeps the block.
  let #(module, base) = landed_block("\"module\"", project())
  let base = record_with("math", module, base)

  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config())
    |> sandbox.run(base)
  let assert [output] = swept.stdout
  should_contains(output, "mark roots: lockfile 0, records 1")
  should_contains(output, "blocks: 1 kept, 0 swept")
  let #(present, _) = block_facts(module, swept)
  assert present
}

pub fn a_name_record_release_cid_survives_the_sweep_test() {
  // Mark root 3: the release CIDs a stored name-record pins. No lockfile, no
  // registry entry - the pinned release CID alone keeps the block.
  let #(release, base) = landed_block("\"release\"", project())
  let base = landed_name_record("math", release, base)

  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config())
    |> sandbox.run(base)
  let assert [output] = swept.stdout
  should_contains(output, "name-record releases 1")
  should_contains(output, "blocks: 1 kept, 0 swept")
  let #(present, _) = block_facts(release, swept)
  assert present
}

pub fn a_kept_attestation_marks_its_subject_block_test() {
  // Mark root 4: the kept attestations. The subject block is an orphan of
  // the other three roots, and the attestation kept within grace marks it -
  // the closure is "my modules plus every attestation I've chosen to keep".
  let #(orphan, base) = landed_block("\"orphan\"", project())
  let #(statement, record, envelope, base) =
    signed_attestation(orphan, now_seconds, base)
  let base =
    base |> sandbox.with_file_bits(att_path(statement, record), envelope)

  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config())
    |> sandbox.run(base)
  let assert [output] = swept.stdout
  should_contains(
    output,
    "mark roots: lockfile 0, records 0, name-record releases 0, kept attestations 1",
  )
  let #(present, _) = block_facts(orphan, swept)
  assert present
}

// ---------------------------------------------------------------------------
// the closure and the evidence rules
// ---------------------------------------------------------------------------

pub fn the_closure_keeps_a_marked_modules_dependency_test() {
  // The lockfile pins the module; the module's block carries a Content
  // reference to the dependency; the dependency is marked transitively.
  let #(dep, base) = landed_block("\"dep\"", project())
  let #(module, base) = landed_block("#" <> v1.to_string(dep), base)
  let base =
    base |> sandbox.with_file("/project/eyg.lock", lockfile_with(module))

  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config())
    |> sandbox.run(base)
  let assert [output] = swept.stdout
  should_contains(output, "blocks: 2 kept, 0 swept")
  let #(dep_present, swept) = block_facts(dep, swept)
  assert dep_present
  let #(module_present, _) = block_facts(module, swept)
  assert module_present
}

pub fn a_corrupt_attestation_is_kept_unread_named_and_exits_one_test() {
  // Evidence gc cannot read is never removed: the bytes hash to neither
  // address, the scan refuses them, and gc names the refusal and exits 1 -
  // it does not silently collect over it.
  let base =
    project()
    |> sandbox.with_file_bits(
      att_path(cid(8), cid(9)),
      bit_array.from_string("not an attestation"),
    )
  let assert #(sandbox.Returned(Ok(1)), reported) =
    gc.execute(False, test_config())
    |> sandbox.run(base)
  let assert [output] = reported.stdout
  should_contains(output, "corrupt - kept unread, named")
  // The corrupt bytes are still on disk.
  case fs.read_bits(reported.file_system, att_path(cid(8), cid(9))) {
    Error(_) -> panic as "the corrupt attestation was removed"
    Ok(_) -> Nil
  }
}

pub fn an_unknown_digest_algorithm_attestation_is_refused_not_counted_test() {
  // H6's posture in the collector: the subject value is not a hash under a
  // known algorithm, so the attestation marks no block, is named as refused,
  // and the block it would have covered is swept like any orphan.
  let #(orphan, base) = landed_block("\"orphan\"", project())
  let statement =
    attestation.repro_statement(
      orphan,
      cid(2),
      cid(1),
      "1",
      "javascript",
      now_seconds,
    )
  let attestation.Statement(subject: _, predicate_type:, predicate:) = statement
  let statement =
    attestation.Statement(
      subject: attestation.Subject(
        name: "module",
        digest: attestation.Digest(
          algorithm: "sha512",
          value: v1.to_string(orphan),
        ),
      ),
      predicate_type:,
      predicate:,
    )
  let assert Ok(statement_bytes) = attestation.canonical(statement)
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record =
    attestation_record.AttestationRecord(
      statement: statement_bytes,
      issuer: eddsa.public_key_to_bytes(public_key),
      issued: now_seconds,
    )
  let assert Ok(signature) = attestation_record.sign(record, private_key)
  let assert Ok(envelope) = attestation_record.envelope(record, [signature])
  let assert Ok(signed) = attestation_record.signed_bytes(envelope)
  let statement_workflow = {
    use statement_cid <- system.then(cbor.cid_of_canonical_bytes(
      record.statement,
    ))
    system.Done(statement_cid)
  }
  let assert #(sandbox.Returned(Ok(statement_cid)), base) =
    statement_workflow |> sandbox.run(base)
  let record_workflow = {
    use record_cid <- system.then(cbor.cid_of_canonical_bytes(signed))
    system.Done(record_cid)
  }
  let assert #(sandbox.Returned(Ok(record_cid)), base) =
    record_workflow |> sandbox.run(base)
  let base =
    base
    |> sandbox.with_file_bits(att_path(statement_cid, record_cid), envelope)

  let assert #(sandbox.Returned(Ok(0)), swept) =
    gc.execute(True, test_config())
    |> sandbox.run(base)
  let assert [output] = swept.stdout
  should_contains(output, "unknown digest algorithm 'sha512'")
  should_contains(output, "refused, not counted")
  // The block the attestation would have covered is an orphan now.
  let #(present, _) = block_facts(orphan, swept)
  case present {
    True -> panic as "the refused attestation marked its block"
    False -> Nil
  }
}
// ---------------------------------------------------------------------------
// the command surface
