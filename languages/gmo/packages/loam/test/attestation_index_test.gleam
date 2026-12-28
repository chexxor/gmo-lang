//// The attestation index's contract: `(subject, predicateType, issuer)`
//// over the attestation store - derived data, a rebuildable cache, and
//// never the only place a claim lives.
////
//// The load-bearing test is the plan's contract (e): an index rebuilt by
//// scanning the store EQUALS the index built from construction-time
//// knowledge of the same attestations. The built side uses what the test
//// constructed - the statement, the issuer key, the issuance time - not
//// `from_store`, so the equality is not circular: two routes to the same
//// index, and they meet.

import gleam/bit_array
import gleam/list
import gleam/order
import gleam/string
import gleeunit/should
import kryptos/eddsa
import loam/attestation
import loam/attestation_index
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

fn signed(
  public_key: eddsa.PublicKey,
  private_key: eddsa.PrivateKey,
) -> #(v1.Cid, v1.Cid, BitArray, attestation_record.AttestationRecord) {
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
  #(statement_cid, record_cid, envelope, record)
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

// ---------------------------------------------------------------------------
// contract (e): the rebuilt index equals the built index
// ---------------------------------------------------------------------------

pub fn an_index_rebuilt_from_the_store_equals_the_built_index_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(statement_cid, record_cid, envelope, record) =
    signed(public_key, private_key)
  let landed = land(sandbox.sandbox(), statement_cid, record_cid, envelope)
  // The rebuilt side: one scan of the store.
  let rebuild_workflow = {
    use rebuilt <- system.then(attestation_index.from_store(store()))
    system.Done(rebuilt)
  }
  let assert #(sandbox.Returned(Ok(rebuilt)), _) =
    sandbox.run(rebuild_workflow, landed)
  // The built side: construction-time knowledge of the same attestation -
  // the subject is the statement's subject digest value, the issuer the
  // record's hex key, the addresses the names the files were filed under.
  let statement = {
    let assert Ok(decoded) = attestation.decode(record.statement)
    decoded
  }
  let built =
    attestation_index.build([
      attestation_index.IndexEntry(
        subject: statement.subject.digest.value,
        predicate_type: statement.predicate_type,
        issuer: attestation_record.issuer_hex(record),
        statement_cid: v1.to_string(statement_cid),
        record_cid: v1.to_string(record_cid),
        issued: record.issued,
      ),
    ])
  should.equal(rebuilt, built)
}

pub fn two_issuers_index_together_under_one_subject_test() {
  let #(private_key_a, public_key_a) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(private_key_b, public_key_b) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(statement_cid, record_cid_a, envelope_a, _) =
    signed(public_key_a, private_key_a)
  let #(_, record_cid_b, envelope_b, _) = signed(public_key_b, private_key_b)
  let landed = land(sandbox.sandbox(), statement_cid, record_cid_a, envelope_a)
  let landed = land(landed, statement_cid, record_cid_b, envelope_b)
  let rebuild_workflow = {
    use rebuilt <- system.then(attestation_index.from_store(store()))
    system.Done(rebuilt)
  }
  let assert #(sandbox.Returned(Ok(rebuilt)), _) =
    sandbox.run(rebuild_workflow, landed)
  let subject = v1.to_string(cid(1))
  let entries = attestation_index.attestations(rebuilt, subject)
  should.equal(list.length(entries), 2)
  // Both issuers are named, and the group is in the index's order: same
  // predicate type, same issuance time, so the record CID decides.
  let record_cids = list.map(entries, fn(entry) { entry.record_cid })
  should.equal(record_cids, list.sort(record_cids, by: string_order))
}

fn string_order(a: String, b: String) -> order.Order {
  string.compare(a, b)
}

pub fn the_attestations_of_an_unknown_subject_are_empty_test() {
  let index = attestation_index.build([])
  should.equal(attestation_index.attestations(index, "no-such-cid"), [])
}

// ---------------------------------------------------------------------------
// determinism and the refusals
// ---------------------------------------------------------------------------

pub fn build_is_deterministic_regardless_of_input_order_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let entry = {
    let #(statement_cid, record_cid, _, record) =
      signed(public_key, private_key)
    let statement = {
      let assert Ok(decoded) = attestation.decode(record.statement)
      decoded
    }
    attestation_index.IndexEntry(
      subject: statement.subject.digest.value,
      predicate_type: statement.predicate_type,
      issuer: attestation_record.issuer_hex(record),
      statement_cid: v1.to_string(statement_cid),
      record_cid: v1.to_string(record_cid),
      issued: record.issued,
    )
  }
  let other =
    attestation_index.IndexEntry(
      subject: v1.to_string(cid(5)),
      predicate_type: "test/v1",
      issuer: "ab",
      statement_cid: v1.to_string(cid(6)),
      record_cid: v1.to_string(cid(7)),
      issued: 1,
    )
  should.equal(
    attestation_index.build([entry, other]),
    attestation_index.build([other, entry]),
  )
}

pub fn from_store_refuses_a_corrupt_record_by_name_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(statement_cid, record_cid, envelope, _) =
    signed(public_key, private_key)
  let landed = land(sandbox.sandbox(), statement_cid, record_cid, envelope)
  let doctored =
    sandbox.with_file_bits(
      landed,
      attestation_store.path_for(store(), statement_cid, record_cid),
      bit_array.from_string("doctored"),
    )
  let rebuild_workflow = {
    use rebuilt <- system.then(attestation_index.from_store(store()))
    system.Done(rebuilt)
  }
  let assert #(sandbox.Returned(Error(reason)), _) =
    sandbox.run(rebuild_workflow, doctored)
  should.be_true(string.contains(reason, "refuses"))
  should.be_true(string.contains(reason, v1.to_string(statement_cid)))
}
