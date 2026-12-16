//// The attestation index: `(subject, predicateType, issuer)` over the
//// attestation store - derived data, a cache, and never the only place a
//// claim lives.
////
//// The store (`loam/attestation_store`) is the evidence: the signed
//// envelopes, filed under their statements' digests, hash-verified on every
//// read. The index is what `attest show <cid>` and `attest verify <cid>`
//// query: every attestation whose statement's subject is the CID, grouped by
//// subject. It is derived from the store by one scan, and a scan rebuilds
//// it - if the index were the only place claims lived, a config loss would
//// be a silent evidence loss, so it is persisted nowhere: the scan IS the
//// index, and `build` over records the caller already holds equals it by
//// construction.
////
//// Multiple attestations coexist per subject: the grouping is a list, and
//// any API returning "the" attestation for a CID would be a bug (the
//// research response's own rule).

import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/string
import loam/attestation
import loam/attestation_record
import loam/attestation_store
import loam/system
import multiformats/cid/v1

/// One indexed attestation: what the store holds, addressed by the statement
/// and record CIDs, and labelled by the statement's subject, predicate type,
/// the issuer's hex key and the issuance time.
pub type IndexEntry {
  IndexEntry(
    /// The subject CID's string form - the statement's subject digest value.
    subject: String,
    predicate_type: String,
    /// The issuer's raw public key bytes, hex-encoded - the form the trust
    /// pins and the policy file use.
    issuer: String,
    statement_cid: String,
    record_cid: String,
    /// Unix seconds.
    issued: Int,
  )
}

/// The index: entries grouped by subject CID string, each group ordered
/// deterministically so two builds of the same store are equal.
pub type Index {
  Index(by_subject: dict.Dict(String, List(IndexEntry)))
}

pub fn empty() -> Index {
  Index(by_subject: dict.new())
}

/// Build the index from entries - a pure function. The groups are ordered by
/// predicate type, then record CID, then issuance time, so the build is
/// deterministic and `build` over any two collections holding the same
/// attestations produces equal indexes.
pub fn build(entries: List(IndexEntry)) -> Index {
  let grouped =
    list.fold(entries, dict.new(), fn(acc, entry) {
      let existing = case dict.get(acc, entry.subject) {
        Ok(found) -> found
        Error(Nil) -> []
      }
      dict.insert(acc, entry.subject, [entry, ..existing])
    })
  Index(
    by_subject: dict.map_values(grouped, fn(_subject, group) {
      list.sort(group, by: entry_order)
    }),
  )
}

fn entry_order(a: IndexEntry, b: IndexEntry) -> order.Order {
  case string_order(a.predicate_type, b.predicate_type) {
    order.Eq ->
      case string_order(a.record_cid, b.record_cid) {
        order.Eq -> int_order(a.issued, b.issued)
        other -> other
      }
    other -> other
  }
}

fn string_order(a: String, b: String) -> order.Order {
  string.compare(a, b)
}

fn int_order(a: Int, b: Int) -> order.Order {
  int.compare(a, b)
}

/// The attestations indexed for one subject CID's string form: every one of
/// them, in the index's deterministic order, or the empty list.
pub fn attestations(index: Index, subject: String) -> List(IndexEntry) {
  case dict.get(index.by_subject, subject) {
    Ok(entries) -> entries
    Error(Nil) -> []
  }
}

/// Derive one index entry from a found record's bytes: the record decodes,
/// the statement inside it decodes, and the subject, predicate type, issuer
/// and issuance time fall out. A record that does not decode is a refusal
/// that names the record CID.
pub fn entry_of(
  statement_cid: v1.Cid,
  record_cid: v1.Cid,
  bytes: BitArray,
) -> Result(IndexEntry, String) {
  use #(record, _) <- result.try(attestation_record.decode(bytes))
  use statement <- result.try(attestation.decode(record.statement))
  Ok(IndexEntry(
    subject: statement.subject.digest.value,
    predicate_type: statement.predicate_type,
    issuer: attestation_record.issuer_hex(record),
    statement_cid: v1.to_string(statement_cid),
    record_cid: v1.to_string(record_cid),
    issued: record.issued,
  ))
}

/// Rebuild the index by scanning the store. A corrupt record refuses the
/// rebuild by name: an index built over a poisoned store would claim what the
/// store cannot vouch for.
pub fn from_store(
  store: attestation_store.Store,
) -> system.Effect(Result(Index, String)) {
  use reads <- system.then(attestation_store.scan(store))
  case
    list.try_map(reads, fn(read) {
      case read {
        attestation_store.Found(statement_cid:, record_cid:, bytes:) ->
          entry_of(statement_cid, record_cid, bytes)
        attestation_store.Corrupt(reason) -> Error(reason)
      }
    })
  {
    Error(reason) -> system.Done(Error("the index refuses: " <> reason))
    Ok(entries) -> system.Done(Ok(build(entries)))
  }
}
