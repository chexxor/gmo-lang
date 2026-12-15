import gleam/option.{Some}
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
