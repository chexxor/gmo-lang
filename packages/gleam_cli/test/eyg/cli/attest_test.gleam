//// P3 — `eyg attest`: the attestation ecosystem tooling, end to end in the
//// sandbox.
////
//// The plan's contracts, one test each:
////
//// (a) a signed attestation for a CID is found by `attest show`;
//// (b) a max-age-expired attestation is reported expired, not silently
////     trusted;
//// (c) an attestation signed by an unconfigured issuer is reported, never
////     enforced-as-true;
//// (d) tampered statement bytes refuse (`attest add` never lands them);
//// (e) the index equivalence is pinned at the loam layer
////     (`attestation_index_test`).
////
//// Plus the policy surface (a named file, a default path, a missing file
//// that trusts no issuer, a broken file that refuses), the predicate
//// catalogue pin, the sign/add commands, and the argument parsing.
////
//// Well-formed documents throughout: the recorded malformed-input decoder
//// hang (`notes/dag-json-recursive-decoder-hang.md`) is not this suite's to
//// trigger.

import eyg/cli/args
import eyg/cli/attest
import eyg/cli/internal/client
import eyg/cli/internal/config
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import kryptos/eddsa
import loam/attestation
import loam/attestation_record
import loam/attestation_store
import loam/cbor
import loam/os
import loam/sandbox
import loam/sandbox/fs
import loam/system
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin

const now = 1_734_336_000_000

// The issuance time the fixture records, in Unix seconds - the sandbox clock
// is set around it so max-age verdicts are exact.
const issued = 1_734_336_000

// ---------------------------------------------------------------------------
// fixtures
// ---------------------------------------------------------------------------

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

fn statement_bytes() -> BitArray {
  let statement =
    attestation.repro_statement(
      cid(1),
      cid(2),
      cid(1),
      "1",
      "javascript",
      issued,
    )
  let assert Ok(bytes) = attestation.canonical(statement)
  bytes
}

/// The fixture statement's subject digest, with its algorithm name replaced:
/// the value still names cid(1), the algorithm is whatever the test asks for.
/// The predicate is borrowed from the statement producer - gbor is not a
/// direct dependency of this package, so the predicate is not rebuilt here.
fn statement_with_algorithm(algorithm: String) -> BitArray {
  let attestation.Statement(subject: _, predicate_type:, predicate:) =
    attestation.repro_statement(
      cid(1),
      cid(2),
      cid(1),
      "1",
      "javascript",
      issued,
    )
  let statement =
    attestation.Statement(
      subject: attestation.Subject(
        name: "module",
        digest: attestation.Digest(
          algorithm: algorithm,
          value: v1.to_string(cid(1)),
        ),
      ),
      predicate_type: predicate_type,
      predicate: predicate,
    )
  let assert Ok(bytes) = attestation.canonical(statement)
  bytes
}

/// A signed envelope for the fixture statement, with its two addresses and
/// the issuer's hex key: the record's issuer is the key the signature was
/// made with, and the hex is the form the policy file uses.
fn signed() -> #(
  v1.Cid,
  v1.Cid,
  BitArray,
  attestation_record.AttestationRecord,
  String,
) {
  signed_envelope_for(statement_bytes())
}

/// The signing machinery over any statement bytes: a fresh key, the record,
/// the envelope, and the two addresses the store files them under.
fn signed_envelope_for(
  statement: BitArray,
) -> #(v1.Cid, v1.Cid, BitArray, attestation_record.AttestationRecord, String) {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record =
    attestation_record.AttestationRecord(
      statement: statement,
      issuer: eddsa.public_key_to_bytes(public_key),
      issued:,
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
  let assert #(sandbox.Returned(Ok(statement_cid)), _) =
    sandbox.run(statement_workflow, sandbox.sandbox())
  let record_workflow = {
    use record_cid <- system.then(cbor.cid_of_canonical_bytes(signed))
    system.Done(record_cid)
  }
  let assert #(sandbox.Returned(Ok(record_cid)), _) =
    sandbox.run(record_workflow, sandbox.sandbox())
  #(
    statement_cid,
    record_cid,
    envelope,
    record,
    attestation_record.issuer_hex(record),
  )
}

/// A signed license/v1 statement under one subject CID: the subject's name
/// is the class ("module", "block" or "record" - the identity question the
/// spec says each answers), the digest names the subject CID, and the
/// predicate carries the SPDX identifier and the status.
fn signed_license_under(
  subject_name: String,
  subject: v1.Cid,
  license: String,
  status: String,
) -> #(v1.Cid, v1.Cid, BitArray, attestation_record.AttestationRecord, String) {
  let statement =
    attestation.license_statement(
      attestation.Subject(
        name: subject_name,
        digest: attestation.cid_to_digest(subject),
      ),
      license,
      status,
    )
  let assert Ok(bytes) = attestation.canonical(statement)
  signed_envelope_for(bytes)
}

/// The store path an envelope lands under.
fn store_path(statement_cid: v1.Cid, record_cid: v1.Cid) -> String {
  "/project/.eyg/data/eyg/attestations/"
  <> v1.to_string(statement_cid)
  <> "/"
  <> v1.to_string(record_cid)
}

/// The project with one signed attestation landed under its addresses.
fn project_with(
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
  envelope: BitArray,
) -> sandbox.Sandbox(Nil) {
  sandbox.sandbox()
  |> sandbox.with_cwd("/project")
  |> sandbox.with_now(now)
  |> sandbox.with_file_bits(store_path(statement_cid, record_cid), envelope)
}

fn policy_text(
  issuer_hex: String,
  trusted: Bool,
  max_age: Option(Int),
) -> String {
  let max_age_field = case max_age {
    None -> ""
    Some(age) -> ", \"maxAge\": " <> int.to_string(age)
  }
  "{\"issuers\": [{\"key\": \""
  <> issuer_hex
  <> "\", \"trusted\": "
  <> bool_to_string(trusted)
  <> max_age_field
  <> "}]}"
}

fn bool_to_string(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}

// ---------------------------------------------------------------------------
// (a) a signed attestation for a CID is found by `attest show`
// ---------------------------------------------------------------------------

pub fn a_signed_attestation_for_a_cid_is_found_by_attest_show_test() {
  let #(statement_cid, record_cid, envelope, record, issuer_hex) = signed()
  let sandbox = project_with(statement_cid, record_cid, envelope)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.show(v1.to_string(cid(1)), test_config())
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "attestations for " <> v1.to_string(cid(1)))
  // The facts: the predicate, the issuance, the issuer, the record address,
  // and the signature fact.
  should_contains(output, "repro/v1")
  should_contains(output, "issued " <> int.to_string(issued))
  should_contains(output, issuer_hex)
  should_contains(output, "record " <> v1.to_string(record_cid))
  should_contains(output, "signature: valid")
  // The issuer hex the listing shows IS the key the record names.
  should_contains(output, attestation_record.issuer_hex(record))
  should.be_true(statement_cid != record_cid)
}

fn should_contains(haystack: String, needle: String) {
  case string.contains(haystack, needle) {
    True -> Nil
    False ->
      // The message is a literal: the test name names the needle.
      case needle {
        _ -> panic as "expected the needle in the haystack"
      }
  }
}

pub fn show_of_a_cid_with_no_attestations_says_so_test() {
  let sandbox = sandbox.sandbox() |> sandbox.with_cwd("/project")
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.show(v1.to_string(cid(42)), test_config())
    |> sandbox.run(sandbox)
  let assert [line] = sandbox.stdout
  should_contains(line, "no attestations are filed under")
  // H1: the license question is answered even for the subject with no
  // attestations at all - none declared means none assumed.
  should_contains(line, "license: none declared - none assumed")
}

fn should_not_contains(haystack: String, needle: String) {
  case string.contains(haystack, needle) {
    True ->
      // The message is a literal: the test name names the needle.
      case needle {
        _ -> panic as "expected the needle NOT in the haystack"
      }
    False -> Nil
  }
}

pub fn a_declared_license_for_a_cid_renders_test() {
  // H1 contract (a): a declared license for a CID renders - the predicate,
  // the SPDX identifier and the status, in the listing.
  let #(statement_cid, record_cid, envelope, _, _) =
    signed_license_under("module", cid(1), "MIT", attestation.license_declared)
  let sandbox = project_with(statement_cid, record_cid, envelope)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.show(v1.to_string(cid(1)), test_config())
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "license/v1")
  should_contains(output, "license: MIT (declared)")
}

pub fn two_packages_sharing_a_block_do_not_merge_attributions_test() {
  // H1 contract (b): two roots each carry their own license claim, and the
  // shared block carries none. The store dedups blocks; the attributions
  // stay separate because each claim names one subject CID - no listing
  // merges them, and the shared block is reported unlicensed, never assumed
  // to carry either root's claim.
  let mit =
    signed_license_under("module", cid(1), "MIT", attestation.license_declared)
  let apache =
    signed_license_under(
      "module",
      cid(2),
      "Apache-2.0",
      attestation.license_concluded,
    )
  let #(mit_statement, mit_record, mit_envelope, _, _) = mit
  let #(apache_statement, apache_record, apache_envelope, _, _) = apache
  // Each show runs from the same base sandbox, so each listing's stdout is
  // its own.
  let base =
    project_with(mit_statement, mit_record, mit_envelope)
    |> sandbox.with_file_bits(
      store_path(apache_statement, apache_record),
      apache_envelope,
    )
  // Root 1 shows its own claim and never the other's.
  let assert #(sandbox.Returned(Ok(0)), first) =
    attest.show(v1.to_string(cid(1)), test_config())
    |> sandbox.run(base)
  let assert [output] = first.stdout
  should_contains(output, "license: MIT (declared)")
  should_not_contains(output, "Apache-2.0")
  // Root 2 shows its own claim and never the first's.
  let assert #(sandbox.Returned(Ok(0)), second) =
    attest.show(v1.to_string(cid(2)), test_config())
    |> sandbox.run(base)
  let assert [output] = second.stdout
  should_contains(output, "license: Apache-2.0 (concluded)")
  should_not_contains(output, "MIT")
  // The shared block itself carries no claim: unlicensed, never assumed.
  let assert #(sandbox.Returned(Ok(0)), third) =
    attest.show(v1.to_string(cid(3)), test_config())
    |> sandbox.run(base)
  let assert [line] = third.stdout
  should_contains(line, "no attestations are filed under")
  should_contains(line, "license: none declared - none assumed")
}

pub fn two_license_claims_under_one_cid_both_render_test() {
  // The sharper form of the no-merge rule: two claims under the SAME CID
  // both render, each with its own status - a listing never collapses them
  // into one answer.
  let mit =
    signed_license_under("module", cid(1), "MIT", attestation.license_declared)
  let apache =
    signed_license_under(
      "module",
      cid(1),
      "Apache-2.0",
      attestation.license_concluded,
    )
  let #(mit_statement, mit_record, mit_envelope, _, _) = mit
  let #(apache_statement, apache_record, apache_envelope, _, _) = apache
  let sandbox =
    project_with(mit_statement, mit_record, mit_envelope)
    |> sandbox.with_file_bits(
      store_path(apache_statement, apache_record),
      apache_envelope,
    )
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.show(v1.to_string(cid(1)), test_config())
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "license: MIT (declared)")
  should_contains(output, "license: Apache-2.0 (concluded)")
}

pub fn a_subject_with_a_non_license_attestation_is_still_reported_unlicensed_test() {
  // H1 contract (c): the fixture's repro/v1 statement under cid(1) lists,
  // and the license question is still answered - none declared, none
  // assumed. A toolchain that has an attestation is not a toolchain that
  // has a license.
  let #(statement_cid, record_cid, envelope, _, _) = signed()
  let sandbox = project_with(statement_cid, record_cid, envelope)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.show(v1.to_string(cid(1)), test_config())
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "repro/v1")
  should_contains(output, "license: none declared - none assumed")
}

pub fn a_license_under_a_record_cid_answers_the_package_identity_question_test() {
  // The purl-vs-CID duality: a license/v1 statement whose subject is the
  // RECORD cid answers "is @foo/bar MIT?" - the listing reaches it by
  // resolving the name to its record and showing that CID. The statement
  // shape is the same as the byte-identity form; the subject class is the
  // difference.
  let #(statement_cid, record_cid, envelope, _, _) =
    signed_license_under("record", cid(9), "MIT", attestation.license_declared)
  let sandbox = project_with(statement_cid, record_cid, envelope)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.show(v1.to_string(cid(9)), test_config())
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "license: MIT (declared)")
  should_not_contains(output, "none assumed")
}

// ---------------------------------------------------------------------------
// the trust verdicts
// ---------------------------------------------------------------------------

pub fn a_trusted_attestation_verifies_and_exits_zero_test() {
  let #(statement_cid, record_cid, envelope, _, issuer_hex) = signed()
  let sandbox =
    project_with(statement_cid, record_cid, envelope)
    |> sandbox.with_file(
      "/project/.eyg/config/eyg/attest-policy.json",
      policy_text(issuer_hex, True, None),
    )
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.verify(
      attest.VerifyRequest(cid: v1.to_string(cid(1)), policy: None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "attestations for")
  should_contains(output, "trusted")
}

pub fn a_max_age_expired_attestation_is_reported_expired_not_silently_trusted_test() {
  let #(statement_cid, record_cid, envelope, _, issuer_hex) = signed()
  // The policy trusts the issuer with a max age of 100 seconds; the clock is
  // set 1000 seconds past issuance. The verdict is "expired - not trusted",
  // the exit is non-zero: nothing is silently trusted.
  let sandbox =
    project_with(statement_cid, record_cid, envelope)
    |> sandbox.with_now({ issued + 1000 } * 1000)
    |> sandbox.with_file(
      "/project/.eyg/config/eyg/attest-policy.json",
      policy_text(issuer_hex, True, Some(100)),
    )
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    attest.verify(
      attest.VerifyRequest(cid: v1.to_string(cid(1)), policy: None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "attestations for")
  should_contains(output, "expired - not trusted")
  should_contains(reason, "no attestation")
}

pub fn an_attestation_from_an_unconfigured_issuer_is_reported_never_trusted_test() {
  let #(statement_cid, record_cid, envelope, _, _) = signed()
  // No policy file at all: the issuer is not in any policy, so the verdict
  // is "issuer not in policy - not trusted" - REPORTED, never enforced as
  // true, and the exit is non-zero.
  let sandbox = project_with(statement_cid, record_cid, envelope)
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    attest.verify(
      attest.VerifyRequest(cid: v1.to_string(cid(1)), policy: None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "attestations for")
  should_contains(output, "issuer not in policy - not trusted")
  should_contains(reason, "no attestation")
}

pub fn an_explicitly_untrusted_issuer_is_not_trusted_either_test() {
  let #(statement_cid, record_cid, envelope, _, issuer_hex) = signed()
  let sandbox =
    project_with(statement_cid, record_cid, envelope)
    |> sandbox.with_file(
      "/project/.eyg/config/eyg/attest-policy.json",
      policy_text(issuer_hex, False, None),
    )
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    attest.verify(
      attest.VerifyRequest(cid: v1.to_string(cid(1)), policy: None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "not trusted")
  should_contains(reason, "no attestation")
}

pub fn an_attestation_with_an_unknown_digest_algorithm_is_refused_by_name_test() {
  // H6: the value matches the subject, the signature is valid, and the
  // issuer is trusted - and still the attestation is not trusted, because
  // the digest names an algorithm this toolchain does not know. The reader
  // refuses it by name; it never compares the value as if it were hashed
  // with a known algorithm. The refusal comes before the trust facts: the
  // policy trusts the issuer and the verdict is still the algorithm's.
  let #(statement_cid, record_cid, envelope, _, issuer_hex) =
    signed_envelope_for(statement_with_algorithm("sha512"))
  let sandbox =
    project_with(statement_cid, record_cid, envelope)
    |> sandbox.with_file(
      "/project/.eyg/config/eyg/attest-policy.json",
      policy_text(issuer_hex, True, None),
    )
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    attest.verify(
      attest.VerifyRequest(cid: v1.to_string(cid(1)), policy: None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "attestations for")
  should_contains(output, "unknown digest algorithm 'sha512' - not trusted")
  should_contains(reason, "no attestation")
}

pub fn attest_show_refuses_an_unknown_digest_algorithm_by_name_test() {
  // H6: the listing names the refusal. The statement is not counted as an
  // attestation for the subject - a note names the algorithm and says it is
  // refused, not counted. A listing that dropped it silently would hide a
  // claim the operator is entitled to see named.
  let #(statement_cid, record_cid, envelope, _, _) =
    signed_envelope_for(statement_with_algorithm("sha512"))
  let sandbox = project_with(statement_cid, record_cid, envelope)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.show(v1.to_string(cid(1)), test_config())
    |> sandbox.run(sandbox)
  let assert [output] = sandbox.stdout
  should_contains(output, "attestations for")
  should_contains(output, "digest algorithm 'sha512'")
  should_contains(output, "refused, not counted")
}

pub fn a_policy_named_by_flag_is_the_one_read_test() {
  let #(statement_cid, record_cid, envelope, _, issuer_hex) = signed()
  // The policy lives away from the default path; only --policy names it. The
  // default path holds a DIFFERENT issuer, so reading the wrong file would
  // flip the verdict.
  let sandbox =
    project_with(statement_cid, record_cid, envelope)
    |> sandbox.with_file(
      "/project/.eyg/config/eyg/attest-policy.json",
      policy_text("deadbeef", True, None),
    )
    |> sandbox.with_file(
      "/project/custom-policy.json",
      policy_text(issuer_hex, True, None),
    )
  let assert #(sandbox.Returned(Ok(0)), _) =
    attest.verify(
      attest.VerifyRequest(
        cid: v1.to_string(cid(1)),
        policy: Some("/project/custom-policy.json"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
}

pub fn a_missing_policy_file_refuses_by_name_test() {
  let #(statement_cid, record_cid, envelope, _, _) = signed()
  let sandbox = project_with(statement_cid, record_cid, envelope)
  let assert #(sandbox.Returned(Error(reason)), _) =
    attest.verify(
      attest.VerifyRequest(
        cid: v1.to_string(cid(1)),
        policy: Some("/project/nope.json"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  should_contains(reason, "/project/nope.json")
}

pub fn a_malformed_policy_file_refuses_by_name_test() {
  let #(statement_cid, record_cid, envelope, _, _) = signed()
  let sandbox =
    project_with(statement_cid, record_cid, envelope)
    |> sandbox.with_file(
      "/project/bad-policy.json",
      "{\"issuers\": \"not an array\"}",
    )
  let assert #(sandbox.Returned(Error(reason)), _) =
    attest.verify(
      attest.VerifyRequest(
        cid: v1.to_string(cid(1)),
        policy: Some("/project/bad-policy.json"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  should_contains(reason, "/project/bad-policy.json")
  should_contains(reason, "not a policy")
}

// ---------------------------------------------------------------------------
// (d) tampered statement bytes refuse
// ---------------------------------------------------------------------------

pub fn tampered_statement_bytes_refuse_to_land_test() {
  // The signature covers the record; the envelope carries the signature but
  // a record whose statement is another statement's bytes. The signature no
  // longer covers what it signs, and `attest add` refuses before anything
  // lands.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record =
    attestation_record.AttestationRecord(
      statement: statement_bytes(),
      issuer: eddsa.public_key_to_bytes(public_key),
      issued:,
    )
  let assert Ok(signature) = attestation_record.sign(record, private_key)
  let other = attestation.ns_accept_statement(cid(9), 1, None, issued)
  let assert Ok(other_bytes) = attestation.canonical(other)
  let tampered_record =
    attestation_record.AttestationRecord(
      statement: other_bytes,
      issuer: eddsa.public_key_to_bytes(public_key),
      issued:,
    )
  let assert Ok(tampered) =
    attestation_record.envelope(tampered_record, [signature])
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_file_bits("/project/tampered.eygattest", tampered)
  let assert #(sandbox.Returned(Error(reason)), _) =
    attest.add("/project/tampered.eygattest", test_config())
    |> sandbox.run(sandbox)
  should_contains(reason, "does not verify")
  // Nothing landed under either address.
  let assert #(sandbox.Returned(reads), _) =
    sandbox.run(attestation_store.scan(attestation_store.open(dirs())), sandbox)
  should.equal(reads, [])
}

// ---------------------------------------------------------------------------
// add and sign, end to end
// ---------------------------------------------------------------------------

pub fn attest_add_lands_a_signed_envelope_test() {
  let #(statement_cid, record_cid, envelope, _, _) = signed()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_file_bits("/project/signed.eygattest", envelope)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.add("/project/signed.eygattest", test_config())
    |> sandbox.run(sandbox)
  let assert [line] = sandbox.stdout
  should_contains(line, "landed attestation " <> v1.to_string(record_cid))
  should_contains(line, "under statement " <> v1.to_string(statement_cid))
  // It is in the store, under both addresses.
  let assert #(sandbox.Returned(reads), _) =
    sandbox.run(attestation_store.scan(attestation_store.open(dirs())), sandbox)
  let assert [attestation_store.Found(found_statement, found_record, bytes)] =
    reads
  should.equal(v1.to_string(found_statement), v1.to_string(statement_cid))
  should.equal(v1.to_string(found_record), v1.to_string(record_cid))
  should.equal(bytes, envelope)
}

pub fn attest_sign_writes_a_verifying_envelope_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let assert Ok(pem) = eddsa.to_pem(private_key)
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_file_bits("/project/statement.cbor", statement_bytes())
    |> sandbox.with_file("/project/key.pem", pem)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    attest.sign(attest.SignRequest(
      statement: "/project/statement.cbor",
      key: "/project/key.pem",
      out: "/project/out/record.cbor",
    ))
    |> sandbox.run(sandbox)
  // The stdout answer is the record's CID - the address the store files it
  // under.
  let assert [record_line] = sandbox.stdout
  let assert Ok(envelope) =
    fs.read_bits(sandbox.file_system, "/project/out/record.cbor")
  // The envelope verifies, and the record names the signing key.
  should.equal(attestation_record.verify(envelope), Ok(Nil))
  let assert Ok(#(record, _)) = attestation_record.decode(envelope)
  should.equal(record.issuer, eddsa.public_key_to_bytes(public_key))
  should.equal(record.issued, issued)
  let assert Ok(statement) = attestation_record.statement_of(envelope)
  let assert Ok(canonical) = attestation.canonical(statement)
  should.equal(canonical, statement_bytes())
  // And the printed address IS the CID the signed bytes hash to.
  let assert Ok(signed) = attestation_record.signed_bytes(envelope)
  let hash_workflow = {
    use calculated <- system.then(cbor.cid_of_canonical_bytes(signed))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(hash_workflow, sandbox)
  should.equal(v1.to_string(calculated), record_line)
}

pub fn attest_sign_refuses_a_file_that_is_not_a_statement_test() {
  // The canonicality rule itself is pinned at the statement layer
  // (`attestation_record_test` - the non-canonical bytes it needs are raw
  // CBOR); this pins that sign refuses a file that is not a statement at
  // all, before any key is read.
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_file("/project/not-a-statement.cbor", "{a: 1}")
  let assert #(sandbox.Returned(Error(reason)), _) =
    attest.sign(attest.SignRequest(
      statement: "/project/not-a-statement.cbor",
      key: "/project/key.pem",
      out: "/project/out/record.cbor",
    ))
    |> sandbox.run(sandbox)
  should_contains(reason, "the statement file")
}

// ---------------------------------------------------------------------------
// the predicate catalogue and the argument parsing
// ---------------------------------------------------------------------------

pub fn the_predicate_catalogue_pins_the_shipped_predicates_test() {
  should.equal(attest.predicate_catalogue, ["license/v1", "repro/v1", "test/v1"])
}

pub fn attest_arguments_parse_test() {
  let #(parsed, _) = args.parse(["attest", "show", "some-cid"])
  let assert args.AttestShow(cid: "some-cid") = parsed
  let #(parsed, _) = args.parse(["attest", "verify", "some-cid"])
  let assert args.AttestVerify(cid: "some-cid", policy: None) = parsed
  let #(parsed, _) =
    args.parse([
      "attest",
      "verify",
      "some-cid",
      "--policy",
      "/p.json",
    ])
  let assert args.AttestVerify(cid: "some-cid", policy: Some("/p.json")) =
    parsed
  let #(parsed, _) = args.parse(["attest", "add", "/f.eygattest"])
  let assert args.AttestAdd(file: "/f.eygattest") = parsed
  let #(parsed, _) =
    args.parse([
      "attest",
      "sign",
      "/stmt",
      "--key",
      "/k.pem",
      "--out",
      "/out",
    ])
  let assert args.AttestSign(statement: "/stmt", key: "/k.pem", out: "/out") =
    parsed
  // The flags may sit in either order.
  let #(parsed, _) =
    args.parse([
      "attest",
      "sign",
      "/stmt",
      "--out",
      "/out",
      "--key",
      "/k.pem",
    ])
  let assert args.AttestSign(statement: "/stmt", key: "/k.pem", out: "/out") =
    parsed
  // The refusals.
  let #(parsed, _) = args.parse(["attest"])
  let assert args.InvalidArguments(_) = parsed
  let #(parsed, _) = args.parse(["attest", "bogus"])
  let assert args.InvalidArguments(_) = parsed
  let #(parsed, _) = args.parse(["attest", "show"])
  let assert args.InvalidArguments(_) = parsed
  let #(parsed, _) = args.parse(["attest", "verify", "some-cid", "--policy"])
  let assert args.InvalidArguments(_) = parsed
  let #(parsed, _) = args.parse(["attest", "sign", "/stmt", "--key", "/k.pem"])
  let assert args.InvalidArguments(_) = parsed
  let #(parsed, _) =
    args.parse([
      "attest",
      "sign",
      "/stmt",
      "--key",
      "/k.pem",
      "--out",
      "/out",
      "--extra",
    ])
  let assert args.InvalidArguments(_) = parsed
}
