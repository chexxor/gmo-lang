//// The attestation store's contract, run in the sandbox file system: an
//// envelope lands only under addresses its own bytes verify against, twice
//// over (before the write and on the read-back), and a record that does not
//// verify is corruption, named - never folded into a miss.
////
//// The layout is the structural claim of P3: envelopes live at
//// `attestations/<statement CID>/<record CID>`, so an attestation lands
//// UNDER the digest its statement's bytes hash to, and two issuers signing
//// the same statement coexist as two record files in one directory.

import filepath
import gleam/bit_array
import gleam/list
import gleam/string
import gleeunit/should
import kryptos/eddsa
import loam/attestation
import loam/attestation_record
import loam/attestation_store
import loam/cbor
import loam/os
import loam/sandbox
import loam/system
import multiformats/cid/v1
import multiformats/hashes

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn dirs() -> os.Directories {
  os.Directories(
    config_dir: "/eyg/config",
    cache_dir: "/eyg/cache",
    data_dir: "/eyg/data",
  )
}

fn store() -> attestation_store.Store {
  attestation_store.open(dirs())
}

fn statement_bytes() -> BitArray {
  let statement =
    attestation.repro_statement(
      cid(1),
      cid(2),
      cid(1),
      "1",
      "javascript",
      1_734_336_000,
    )
  let assert Ok(bytes) = attestation.canonical(statement)
  bytes
}

fn record_with(
  public_key: eddsa.PublicKey,
) -> attestation_record.AttestationRecord {
  attestation_record.AttestationRecord(
    statement: statement_bytes(),
    issuer: eddsa.public_key_to_bytes(public_key),
    issued: 1_734_336_000,
  )
}

/// A signed envelope and the two addresses it lands under, computed the way
/// the tooling computes them: the statement CID is the CID of the statement's
/// canonical bytes, the record CID the CID of the signed bytes.
fn signed(
  public_key: eddsa.PublicKey,
  private_key: eddsa.PrivateKey,
) -> #(v1.Cid, v1.Cid, BitArray) {
  let record = record_with(public_key)
  let assert Ok(signature) = attestation_record.sign(record, private_key)
  let assert Ok(envelope) = attestation_record.envelope(record, [signature])
  let assert Ok(signed) = attestation_record.signed_bytes(envelope)
  let statement_workflow = {
    use statement_cid <- system.then(cbor.cid_of_canonical_bytes(
      record.statement,
    ))
    system.Done(statement_cid)
  }
  let assert #(sandbox.Returned(Ok(statement_cid)), _) =
    sandbox.run(statement_workflow, sandbox.sandbox())
  let record_workflow = {
    use record_cid <- system.then(cbor.cid_of_canonical_bytes(signed))
    system.Done(record_cid)
  }
  let assert #(sandbox.Returned(Ok(record_cid)), _) =
    sandbox.run(record_workflow, sandbox.sandbox())
  #(statement_cid, record_cid, envelope)
}

fn land(
  sandbox: sandbox.Sandbox(a),
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
  envelope: BitArray,
) -> sandbox.Sandbox(a) {
  let workflow = {
    use landed <- system.then(attestation_store.put(
      store(),
      statement_cid,
      record_cid,
      envelope,
    ))
    system.Done(landed)
  }
  let assert #(sandbox.Returned(Ok(Nil)), next) = sandbox.run(workflow, sandbox)
  next
}

fn scan_of(
  sandbox: sandbox.Sandbox(a),
) -> #(List(attestation_store.Read), sandbox.Sandbox(a)) {
  let assert #(sandbox.Returned(reads), next) =
    sandbox.run(attestation_store.scan(store()), sandbox)
  #(reads, next)
}

fn scan() -> List(attestation_store.Read) {
  let #(reads, _) = scan_of(sandbox.sandbox())
  reads
}

// ---------------------------------------------------------------------------
// put and scan
// ---------------------------------------------------------------------------

pub fn a_signed_attestation_lands_under_its_statement_and_record_addresses_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(statement_cid, record_cid, envelope) = signed(public_key, private_key)
  let landed = land(sandbox.sandbox(), statement_cid, record_cid, envelope)
  let #(reads, _) = scan_of(landed)
  should.equal(list.length(reads), 1)
  let assert [attestation_store.Found(found_statement, found_record, bytes)] =
    reads
  should.equal(v1.to_string(found_statement), v1.to_string(statement_cid))
  should.equal(v1.to_string(found_record), v1.to_string(record_cid))
  should.equal(bytes, envelope)
}

pub fn a_missing_store_scans_to_nothing_test() {
  should.equal(scan(), [])
}

// ---------------------------------------------------------------------------
// the double verification of put
// ---------------------------------------------------------------------------

pub fn put_refuses_a_statement_that_does_not_hash_to_its_directory_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(statement_cid, record_cid, envelope) = signed(public_key, private_key)
  let workflow = {
    use outcome <- system.then(attestation_store.put(
      store(),
      cid(9),
      record_cid,
      envelope,
    ))
    system.Done(outcome)
  }
  let assert #(sandbox.Returned(Error(reason)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(string.contains(reason, "does not hash to the address"))
  should.be_true(string.contains(reason, v1.to_string(statement_cid)))
}

pub fn put_refuses_bytes_that_do_not_hash_to_the_record_cid_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(statement_cid, _, envelope) = signed(public_key, private_key)
  let workflow = {
    use outcome <- system.then(attestation_store.put(
      store(),
      statement_cid,
      cid(8),
      envelope,
    ))
    system.Done(outcome)
  }
  let assert #(sandbox.Returned(Error(reason)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(string.contains(reason, "do not hash to"))
}

// ---------------------------------------------------------------------------
// two issuers, one statement
// ---------------------------------------------------------------------------

pub fn two_issuers_coexist_under_one_statement_test() {
  let #(private_key_a, public_key_a) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(private_key_b, public_key_b) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(statement_cid, record_cid_a, envelope_a) =
    signed(public_key_a, private_key_a)
  let #(_, record_cid_b, envelope_b) = signed(public_key_b, private_key_b)
  // Both land under the SAME statement address - the directory states the
  // ingest rule, and two issuers are two files in it.
  let landed = land(sandbox.sandbox(), statement_cid, record_cid_a, envelope_a)
  let landed = land(landed, statement_cid, record_cid_b, envelope_b)
  let #(reads, _) = scan_of(landed)
  should.equal(list.length(reads), 2)
}

// ---------------------------------------------------------------------------
// corruption is reported, never folded into a miss
// ---------------------------------------------------------------------------

pub fn scan_reports_a_record_that_does_not_hash_to_its_names_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(statement_cid, record_cid, envelope) = signed(public_key, private_key)
  let landed = land(sandbox.sandbox(), statement_cid, record_cid, envelope)
  // Doctor the file past the store's own verification.
  let doctored =
    sandbox.with_file_bits(
      landed,
      attestation_store.path_for(store(), statement_cid, record_cid),
      bit_array.from_string("doctored"),
    )
  let assert #(sandbox.Returned(reads), _) =
    sandbox.run(attestation_store.scan(store()), doctored)
  should.equal(list.length(reads), 1)
  let assert [attestation_store.Corrupt(reason)] = reads
  should.be_true(string.contains(reason, v1.to_string(statement_cid)))
}

pub fn a_stray_name_at_the_store_root_is_skipped_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(filepath.join(store().directory, "not-a-cid"), "stray")
  let assert #(sandbox.Returned(reads), _) =
    sandbox.run(attestation_store.scan(store()), sandbox)
  should.equal(reads, [])
}
