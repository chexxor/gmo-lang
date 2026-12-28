//// The license/v1 predicate's loam-layer contract (plan H1): the statement
//// constructor round-trips through canonical bytes, the predicate reader
//// reads the facts back, and it refuses a statement that is not a license
//// statement by name - a reader that read another predicate's bytes as a
//// license would answer one question with another's.

import gleam/option.{Some}
import gleam/string
import gleeunit/should
import loam/attestation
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

/// Compute the statement's CID using the workflow pattern.
fn statement_cid_of(statement: attestation.Statement) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(attestation.statement_cid(statement))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

pub fn a_test_statement_can_be_encoded_and_decoded_test() {
  let interface = cid(1)
  let module = cid(2)
  let statement = attestation.test_statement(interface, module, 1000)

  // Encode to canonical bytes
  let assert Ok(bytes) = attestation.canonical(statement)

  // Decode back
  let assert Ok(decoded) = attestation.decode(bytes)

  // Check the decoded statement
  assert decoded.predicate_type == "test/v1"
  assert decoded.subject.name == "interface"
  assert decoded.subject.digest.algorithm == "sha256"

  // The subject digest should match the interface CID
  assert decoded.subject.digest.value == v1.to_string(interface)
}

pub fn a_repro_statement_can_be_encoded_and_decoded_test() {
  let module = cid(1)
  let contract = cid(2)
  let host_decl = cid(3)
  let statement =
    attestation.repro_statement(
      module,
      contract,
      host_decl,
      "1.0.0",
      "beam",
      2000,
    )

  let assert Ok(bytes) = attestation.canonical(statement)
  let assert Ok(decoded) = attestation.decode(bytes)

  assert decoded.predicate_type == "repro/v1"
  assert decoded.subject.name == "module"
  assert decoded.subject.digest.value == v1.to_string(module)
}

pub fn an_ns_accept_statement_can_be_encoded_and_decoded_test() {
  let record = cid(1)
  let statement = attestation.ns_accept_statement(record, 5, Some(cid(2)), 3000)

  let assert Ok(bytes) = attestation.canonical(statement)
  let assert Ok(decoded) = attestation.decode(bytes)

  assert decoded.predicate_type == "ns-accept/v1"
  assert decoded.subject.name == "record"
  assert decoded.subject.digest.value == v1.to_string(record)
}

pub fn a_statement_cid_is_stable_test() {
  let interface = cid(1)
  let module = cid(2)
  let statement1 = attestation.test_statement(interface, module, 1000)
  let statement2 = attestation.test_statement(interface, module, 1000)

  // Two identical statements should have the same CID
  let cid1 = statement_cid_of(statement1)
  let cid2 = statement_cid_of(statement2)

  should.equal(cid1, cid2)
}

pub fn different_statements_have_different_cids_test() {
  let interface = cid(1)
  let module = cid(2)
  let statement1 = attestation.test_statement(interface, module, 1000)
  let statement2 = attestation.test_statement(interface, module, 2000)

  let cid1 = statement_cid_of(statement1)
  let cid2 = statement_cid_of(statement2)

  // Different timestamps should produce different CIDs
  should.not_equal(cid1, cid2)
}

pub fn a_digest_carries_the_algorithm_name_test() {
  let interface = cid(1)
  let statement = attestation.test_statement(interface, cid(2), 1000)

  // The digest should carry the algorithm name
  assert statement.subject.digest.algorithm == "sha256"
  assert statement.subject.digest.value == v1.to_string(interface)
}

fn license_fixture() -> attestation.Statement {
  attestation.license_statement(
    attestation.Subject(
      name: "module",
      digest: attestation.cid_to_digest(cid(1)),
    ),
    "MIT",
    attestation.license_declared,
  )
}

pub fn a_license_statement_round_trips_through_its_canonical_bytes_test() {
  let statement = license_fixture()
  let assert Ok(bytes) = attestation.canonical(statement)
  // The bytes are canonical, and they decode back to the statement they came
  // from: the address and the claim agree.
  should.equal(attestation.is_canonical(bytes), Ok(Nil))
  let assert Ok(decoded) = attestation.decode(bytes)
  should.equal(decoded.predicate_type, "license/v1")
  should.equal(decoded.subject.name, "module")
  should.equal(attestation.license_predicate(decoded), Ok(#("MIT", "declared")))
}

pub fn the_status_constants_are_the_two_stated_kinds_test() {
  // declared vs concluded: the publisher's own statement and the scanner's
  // conclusion. Which signers count is the trust policy's answer, never this
  // pair's.
  should.equal(attestation.license_declared, "declared")
  should.equal(attestation.license_concluded, "concluded")
}

pub fn the_predicate_reader_refuses_a_non_license_statement_by_name_test() {
  let statement =
    attestation.repro_statement(cid(1), cid(2), cid(1), "1", "javascript", 0)
  let assert Error(reason) = attestation.license_predicate(statement)
  should.be_true(string.contains(reason, "not a license/v1 statement"))
  // The refusal names the predicate type the statement actually carries.
  should.be_true(string.contains(reason, "repro/v1"))
}

pub fn a_concluded_license_round_trips_too_test() {
  let statement =
    attestation.license_statement(
      attestation.Subject(
        name: "record",
        digest: attestation.cid_to_digest(cid(7)),
      ),
      "Apache-2.0",
      attestation.license_concluded,
    )
  let assert Ok(bytes) = attestation.canonical(statement)
  let assert Ok(decoded) = attestation.decode(bytes)
  should.equal(
    attestation.license_predicate(decoded),
    Ok(#("Apache-2.0", "concluded")),
  )
  // The subject class travels with the statement: a record-CID subject is
  // the package-identity answer, and the digest still names the record.
  should.equal(decoded.subject.digest.value, v1.to_string(cid(7)))
}
