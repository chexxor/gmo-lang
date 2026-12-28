//// Attestation container (M2 chunk e): in-toto statement shape with
//// per-CID subjects and record-CID subjects as separate statement classes.
////
//// The research response settled the keying: per-CID for content claims
//// (test/v1, repro/v1, scan/v1), record CID as a third subject class for
//// transition claims (ns-accept/v1). The in-toto statement shape is adopted
//// rather than a bespoke split envelope, so the hub's claim and the
//// publisher's claim are separate predicates in separate statements.
////
//// Three rules from the response, enforced structurally:
////
//// 1. **One statement never carries both a content and a record subject.**
////    Two subjects means neither check can be enforced independently.
////
//// 2. **Digest carries the algorithm name.** `{algorithm: "sha256", value:
////    "<hex>"}` rather than a bare hash, so SHA-256 → post-quantum is a
////    migration of one field, not re-signing the world.
////
//// 3. **Issuer displayed with a requires-third-party-issuer policy option.**
////    The default (publisher self-attestation for test/v1) is usable, not
////    authoritative.
////
//// The statement is encoded as DAG-CBOR and content-addressed by its CID.
//// The CID is what `AcceptEntry` carries: an accepts entry without its
//// attestation cannot be written, which is what makes "carries a test
//// attestation" structural.

import gbor
import gleam/option.{type Option}
import gleam/result
import loam/cbor
import loam/system
import multiformats/cid/v1

/// The digest: algorithm name and hex-encoded hash value.
pub type Digest {
  Digest(algorithm: String, value: String)
}

/// The only digest algorithm this toolchain produces and verifies. The
/// digest carries its algorithm name so that a move to a post-quantum
/// algorithm is a migration of one field on the producers that know it, not
/// a re-signing of the world: post-quantum agility is the reason the field
/// exists. A reader that meets a digest naming another algorithm refuses it
/// by name - it never compares the value as if it were hashed with a known
/// algorithm.
pub const known_digest_algorithm = "sha256"

/// Whether the digest names an algorithm this toolchain knows. The refusal
/// of an unknown one is the reader's job and it names the algorithm; this
/// is the only fact the readers ask.
pub fn digest_is_known(digest: Digest) -> Bool {
  digest.algorithm == known_digest_algorithm
}

/// The subject: a name (for display) and a digest. The name is not
/// load-bearing for verification - the digest is the identity - but it makes
/// the statement readable.
pub type Subject {
  Subject(name: String, digest: Digest)
}

/// The statement: subject, predicate type, and predicate. The predicate is
/// an opaque CBOR term whose shape is determined by the predicate type.
pub type Statement {
  Statement(
    /// The subject(s) this statement is about. Exactly one subject: a
    /// statement never carries both a content and a record subject.
    subject: Subject,
    /// The predicate type: `test/v1`, `repro/v1`, `scan/v1`, `ns-accept/v1`.
    predicate_type: String,
    /// The predicate: an opaque CBOR term whose shape is determined by
    /// `predicate_type`.
    predicate: gbor.CBOR,
  )
}

/// The test/v1 predicate: the publisher claims they re-elaborated dependents
/// against the prior interface and tested them.
pub type TestPredicate {
  TestPredicate(
    /// The interface CID this attestation is for.
    interface: v1.Cid,
    /// The module CID that was tested.
    module: v1.Cid,
    /// Timestamp of the test (Unix seconds).
    timestamp: Int,
  )
}

/// The repro/v1 predicate: the publisher claims the module bytes are
/// reproducible from the source, pinned to the contract CID, host declaration,
/// analysis version, and backend.
pub type ReproPredicate {
  ReproPredicate(
    /// The module CID.
    module: v1.Cid,
    /// The contract CID this was checked against.
    contract: v1.Cid,
    /// The host declaration CID.
    host_declaration: v1.Cid,
    /// The analysis version string.
    analysis_version: String,
    /// The backend string (e.g. "beam", "javascript").
    backend: String,
    /// Timestamp of the reproduction (Unix seconds).
    timestamp: Int,
  )
}

/// The ns-accept/v1 predicate: the hub claims it accepted this namespace
/// transition at the claimed seq and time.
pub type NsAcceptPredicate {
  NsAcceptPredicate(
    /// The record CID this attestation is for.
    record: v1.Cid,
    /// The seq the hub accepted at.
    seq: Int,
    /// The previous record CID (None for the first record).
    prev: Option(v1.Cid),
    /// Timestamp of the acceptance (Unix seconds).
    timestamp: Int,
  )
}

/// The statement's canonical bytes: the three slots as a DAG-CBOR map, keys
/// sorted by their encoded bytes. The subject is a map with `name` and
/// `digest` (which is itself a map with `algorithm` and `value`).
pub fn canonical(statement: Statement) -> Result(BitArray, String) {
  use subject <- result.try(subject_to_cbor(statement.subject))
  use predicate <- result.try(predicate_to_cbor(statement.predicate))
  let pairs = [
    #(gbor.CBString("predicateType"), gbor.CBString(statement.predicate_type)),
    #(gbor.CBString("predicate"), predicate),
    #(gbor.CBString("subject"), subject),
  ]
  use map <- result.try(cbor.canonical_map(pairs))
  cbor.to_bit_array(map)
}

/// The statement's CID: the SHA-256 of its canonical bytes in a v1 CID with
/// the DAG-CBOR multicodec - the same construction the record CID uses.
pub fn statement_cid(
  statement: Statement,
) -> system.Effect(Result(v1.Cid, String)) {
  case canonical(statement) {
    Error(reason) -> system.Done(Error(reason))
    Ok(bytes) -> cbor.cid_of_canonical_bytes(bytes)
  }
}

/// Encode a subject to CBOR.
fn subject_to_cbor(subject: Subject) -> Result(gbor.CBOR, String) {
  use digest <- result.try(digest_to_cbor(subject.digest))
  cbor.canonical_map([
    #(gbor.CBString("digest"), digest),
    #(gbor.CBString("name"), gbor.CBString(subject.name)),
  ])
}

/// Encode a digest to CBOR.
fn digest_to_cbor(digest: Digest) -> Result(gbor.CBOR, String) {
  cbor.canonical_map([
    #(gbor.CBString("algorithm"), gbor.CBString(digest.algorithm)),
    #(gbor.CBString("value"), gbor.CBString(digest.value)),
  ])
}

/// Encode a predicate to CBOR. The predicate is already a CBOR term, so this
/// is a pass-through; the shape is determined by the predicate type.
fn predicate_to_cbor(predicate: gbor.CBOR) -> Result(gbor.CBOR, String) {
  Ok(predicate)
}

/// Decode a statement from canonical bytes.
pub fn decode(bytes: BitArray) -> Result(Statement, String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
  use subject <- result.try(subject_from_map(map))
  use predicate_type <- result.try(predicate_type_from_map(map))
  use predicate <- result.try(predicate_from_map(map))
  Ok(Statement(
    subject: subject,
    predicate_type: predicate_type,
    predicate: predicate,
  ))
}

/// The bytes are exactly what the statement they decode to re-canonicalises
/// to: the canonical form of a statement, and only that. Bytes that decode
/// but are not canonical name two answers for one statement - the bytes they
/// carry and the bytes the encoder writes - and every address derived from
/// one disagrees with the other.
pub fn is_canonical(bytes: BitArray) -> Result(Nil, String) {
  use statement <- result.try(decode(bytes))
  use canonical <- result.try(canonical(statement))
  case canonical == bytes {
    True -> Ok(Nil)
    False ->
      Error(
        "the bytes are not the canonical encoding of the statement they decode to",
      )
  }
}

/// Decode a subject from a map.
fn subject_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(Subject, String) {
  use value <- result.try(cbor.field(map, "subject"))
  use pairs <- result.try(cbor.as_map_value(value))
  use name <- result.try(string_field(pairs, "name"))
  use digest <- result.try(digest_from_map(pairs))
  Ok(Subject(name: name, digest: digest))
}

/// Decode a digest from a map.
fn digest_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(Digest, String) {
  use value <- result.try(cbor.field(map, "digest"))
  use pairs <- result.try(cbor.as_map_value(value))
  use algorithm <- result.try(string_field(pairs, "algorithm"))
  use value_str <- result.try(string_field(pairs, "value"))
  Ok(Digest(algorithm: algorithm, value: value_str))
}

/// Decode the predicate type from a map.
fn predicate_type_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(String, String) {
  use value <- result.try(cbor.field(map, "predicateType"))
  case value {
    gbor.CBString(s) -> Ok(s)
    _ -> Error("the predicateType is not a string")
  }
}

/// Decode the predicate from a map.
fn predicate_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(gbor.CBOR, String) {
  cbor.field(map, "predicate")
}

/// Decode a string field from a map.
fn string_field(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(String, String) {
  use value <- result.try(cbor.field(map, name))
  case value {
    gbor.CBString(s) -> Ok(s)
    _ -> Error("the field " <> name <> " is not a string")
  }
}

/// Encode a CID to a digest.
pub fn cid_to_digest(cid: v1.Cid) -> Digest {
  Digest(algorithm: known_digest_algorithm, value: v1.to_string(cid))
}

/// Create a test/v1 statement.
pub fn test_statement(
  interface: v1.Cid,
  module: v1.Cid,
  timestamp: Int,
) -> Statement {
  Statement(
    subject: Subject(name: "interface", digest: cid_to_digest(interface)),
    predicate_type: "test/v1",
    predicate: gbor.CBMap([
      #(gbor.CBString("interface"), cbor.cid_to_cbor(interface)),
      #(gbor.CBString("module"), cbor.cid_to_cbor(module)),
      #(gbor.CBString("timestamp"), gbor.CBInt(timestamp)),
    ]),
  )
}

/// Create a repro/v1 statement.
pub fn repro_statement(
  module: v1.Cid,
  contract: v1.Cid,
  host_declaration: v1.Cid,
  analysis_version: String,
  backend: String,
  timestamp: Int,
) -> Statement {
  Statement(
    subject: Subject(name: "module", digest: cid_to_digest(module)),
    predicate_type: "repro/v1",
    predicate: gbor.CBMap([
      #(gbor.CBString("analysisVersion"), gbor.CBString(analysis_version)),
      #(gbor.CBString("backend"), gbor.CBString(backend)),
      #(gbor.CBString("contract"), cbor.cid_to_cbor(contract)),
      #(gbor.CBString("hostDeclaration"), cbor.cid_to_cbor(host_declaration)),
      #(gbor.CBString("module"), cbor.cid_to_cbor(module)),
      #(gbor.CBString("timestamp"), gbor.CBInt(timestamp)),
    ]),
  )
}

/// Create an ns-accept/v1 statement.
pub fn ns_accept_statement(
  record: v1.Cid,
  seq: Int,
  prev: Option(v1.Cid),
  timestamp: Int,
) -> Statement {
  Statement(
    subject: Subject(name: "record", digest: cid_to_digest(record)),
    predicate_type: "ns-accept/v1",
    predicate: gbor.CBMap([
      #(gbor.CBString("prev"), cbor.option_cid_to_cbor(prev)),
      #(gbor.CBString("record"), cbor.cid_to_cbor(record)),
      #(gbor.CBString("seq"), gbor.CBInt(seq)),
      #(gbor.CBString("timestamp"), gbor.CBInt(timestamp)),
    ]),
  )
}

// ---------------------------------------------------------------------------
// license/v1
// ---------------------------------------------------------------------------

/// The license/v1 predicate's two status values: what kind of claim it is.
/// "declared" is the publisher's own statement about its package; "concluded"
/// is what a scanner concluded about bytes. Which signers count is the trust
/// policy's answer (`eyg attest verify`'s issuer rules), never this field's.
pub const license_declared = "declared"

pub const license_concluded = "concluded"

/// Create a license/v1 statement: `{license, status}` about one subject CID.
/// The subject decides which identity question the statement answers - a
/// module or block CID answers the byte-identity question ("is my copy
/// covered?"), a record CID answers the package-identity question ("is
/// `@foo/bar` MIT?", reached by resolving the name to its record). Blocks
/// carry no license field: the license is provenance, not storage, and the
/// obligations attach to the address a statement names - two packages sharing
/// a block each carry their own statements, and no reader merges them.
pub fn license_statement(
  subject: Subject,
  license: String,
  status: String,
) -> Statement {
  Statement(
    subject: subject,
    predicate_type: "license/v1",
    predicate: gbor.CBMap([
      #(gbor.CBString("license"), gbor.CBString(license)),
      #(gbor.CBString("status"), gbor.CBString(status)),
    ]),
  )
}

/// The license/v1 predicate's facts: the SPDX identifier and the status. A
/// statement that is not a license/v1 statement refuses by name: the facts
/// belong to the predicate type, and a reader that read them anyway would
/// answer one question with another predicate's bytes.
pub fn license_predicate(
  statement: Statement,
) -> Result(#(String, String), String) {
  case statement.predicate_type {
    "license/v1" ->
      case cbor.as_map(statement.predicate) {
        Error(_) -> Error("the license/v1 predicate is not a map")
        Ok(pairs) ->
          case cbor.string_field(pairs, "license") {
            Error(reason) -> Error(reason)
            Ok(license) ->
              case cbor.string_field(pairs, "status") {
                Error(reason) -> Error(reason)
                Ok(status) -> Ok(#(license, status))
              }
          }
      }
    other -> Error("the statement is not a license/v1 statement: " <> other)
  }
}
