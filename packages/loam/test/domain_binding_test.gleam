import gleam/dict
import gleam/option.{type Option, None, Some}
import gleeunit/should
import loam/anchor
import loam/domain_binding
import loam/ns
import multiformats/cid/v1
import multiformats/hashes

// The bidirectional domain binding (T16): one test per direction of the
// proof, plus the vacuous pass. The rule the tests pin, from spec/ns_format
// .md (ns/2 `domain`) and the roadmap's rough-cases layer: DNS names the
// key AND the signed record names the domain; a record claiming a domain
// it cannot be found at is not a valid record. One direction is a claim
// anyone can make; two directions is a proof.

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

/// A record with one release, active key `key-a`, and a domain of the
/// caller's choosing.
fn record_with(domain: Option(String)) -> ns.Record {
  ns.Record(
    spec: ns.spec_ns2,
    name: "math",
    seq: 1,
    prev: None,
    issued: 1000,
    expires: None,
    releases: dict.from_list([
      #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
    ]),
    latest: "1.0.0",
    keys: ns.Keys(active: "key-a", threshold: 1, next: None),
    gateways: [],
    domain: domain,
  )
}

fn binding(rec: v1.Cid, key: String) -> anchor.Pointer {
  anchor.Pointer(rec: rec, key: key)
}

pub fn a_record_naming_no_domain_has_nothing_to_bind_test() {
  // The field is optional until the domain tier exists (decision 11a): a
  // record without one passes vacuously - there is no claim to meet.
  assert domain_binding.check(
      record_with(None),
      cid(1),
      binding(cid(1), "key-a"),
    )
    == Ok(Nil)
}

pub fn the_two_directions_together_are_the_proof_test() {
  // The record names the domain (its signed field) and the domain names
  // the key: the binding names this record's CID and the record's active
  // key. One direction was a claim; the second direction is the proof.
  let record = record_with(Some("example.com"))
  assert domain_binding.check(record, cid(1), binding(cid(1), "key-a"))
    == Ok(Nil)
}

pub fn a_binding_naming_the_announced_successor_is_the_proof_test() {
  // During an overlap rotation the domain's binding may name the
  // successor the record pre-committed to through `keys.next` - the same
  // live-key rule the anchor ladder's step 5 uses.
  let record =
    ns.Record(
      ..record_with(Some("example.com")),
      keys: ns.Keys(active: "key-a", threshold: 1, next: Some("key-b")),
    )
  assert domain_binding.check(record, cid(1), binding(cid(1), "key-b"))
    == Ok(Nil)
}

pub fn a_binding_naming_another_record_is_not_the_proof_test() {
  // The domain's authority points at a different record: the record's
  // claim is false - "a record claiming a domain it cannot be found at is
  // not a valid record".
  let record = record_with(Some("example.com"))
  assert domain_binding.check(record, cid(1), binding(cid(2), "key-a"))
    == Error(ns.DomainNotBound(
      "the domain's binding names record "
      <> v1.to_string(cid(2))
      <> ", not "
      <> v1.to_string(cid(1)),
    ))
}

pub fn a_binding_naming_a_stranger_key_is_not_the_proof_test() {
  // The domain names a key the record does not vouch for: not the active
  // key, not the announced successor. This is the handle-alias attack in
  // one line - an authority failure, hard, no fall-through.
  let record = record_with(Some("example.com"))
  assert domain_binding.check(record, cid(1), binding(cid(1), "key-x"))
    == Error(ns.DomainNotBound(
      "the domain's binding names key key-x, which the record does not "
      <> "vouch for: not its active key, nor its announced successor",
    ))
}

pub fn a_stranger_key_is_not_excused_by_an_announced_successor_test() {
  // The successor is announced, but the binding names a third key: the
  // record vouches for exactly two keys during a rotation, not three.
  let record =
    ns.Record(
      ..record_with(Some("example.com")),
      keys: ns.Keys(active: "key-a", threshold: 1, next: Some("key-b")),
    )
  assert domain_binding.check(record, cid(1), binding(cid(1), "key-c"))
    == Error(ns.DomainNotBound(
      "the domain's binding names key key-c, which the record does not "
      <> "vouch for: not its active key, nor its announced successor",
    ))
}

pub fn a_malformed_domain_is_refused_by_the_proof_test() {
  // `ns.record_problem` refuses a malformed domain on every record; the
  // proof names it too, so a caller that reaches `check` with one cannot
  // pass by accident.
  let record = record_with(Some("example.com/path"))
  assert domain_binding.check(record, cid(1), binding(cid(1), "key-a"))
    == Error(ns.BadDomain("a domain must be a DNS hostname: example.com/path"))
}

pub fn named_domain_is_the_resolver_hook_test() {
  // The hook the gated enforcement wiring will use: a record with
  // `Some(domain)` is the one whose domain's pointer the resolver must
  // fetch and hand to `check`.
  assert domain_binding.named_domain(record_with(Some("example.com")))
    == Some("example.com")
  assert domain_binding.named_domain(record_with(None)) == None
}
