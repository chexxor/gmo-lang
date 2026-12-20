//// Anchor precedence and the conflict refusal (T15): the pure rule between
//// the two discovery tracks. DNS TXT > well-known; two kinds disagreeing
//// is a refusal that shows both, never a tie to break; the gateway list is
//// never here - resolution 7 made it carriage, not evidence.

import gleam/option.{None, Some}
import gleeunit/should
import loam/anchor
import loam/precedence
import multiformats/cid/v1
import multiformats/hashes

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn pointer(rec_n: Int, key: String) -> anchor.Pointer {
  anchor.Pointer(rec: cid(rec_n), key: key)
}

pub fn agreement_prefers_the_dns_binding_test() {
  // The two tracks agree on the binding: the DNS answer is the answer, by
  // precedence - the agreement is what makes it safe to prefer it.
  let binding = pointer(1, "key-a")
  should.equal(
    precedence.decide(Some(binding), Some(binding)),
    precedence.Verdict(pointer: binding, kind: precedence.DnsTxt),
  )
}

pub fn disagreement_refuses_and_shows_both_test() {
  // Two kinds naming different bindings for one name: the refusal, with
  // every distinct binding shown - DNS first, the display order the rule
  // names. Nothing wins; the refusal is the answer.
  let dns = pointer(1, "key-a")
  let well_known = pointer(2, "key-b")
  let verdict = precedence.decide(Some(dns), Some(well_known))
  should.equal(verdict, precedence.Conflict(bindings: [dns, well_known]))
  should.equal(precedence.conflict_lines(verdict), [
    "dns-txt: " <> anchor.pointer_to_json(dns),
    "well-known: " <> anchor.pointer_to_json(well_known),
  ])
}

pub fn a_key_only_difference_is_a_conflict_test() {
  // The same CID under two keys is two bindings: the pointer is {rec, key},
  // and agreement is structural over both fields.
  let dns = pointer(1, "key-a")
  let well_known = pointer(1, "key-b")
  should.equal(
    precedence.decide(Some(dns), Some(well_known)),
    precedence.Conflict(bindings: [dns, well_known]),
  )
}

pub fn the_dns_track_alone_answers_test() {
  let dns = pointer(1, "key-a")
  should.equal(
    precedence.decide(Some(dns), None),
    precedence.Verdict(pointer: dns, kind: precedence.DnsTxt),
  )
}

pub fn the_well_known_track_alone_answers_test() {
  let well_known = pointer(1, "key-a")
  should.equal(
    precedence.decide(None, Some(well_known)),
    precedence.Verdict(pointer: well_known, kind: precedence.WellKnown),
  )
}

pub fn neither_track_leaves_the_name_undiscovered_test() {
  // No track answered: nothing to prefer, nothing to refuse - the ladder
  // moves to the next tier.
  should.equal(precedence.decide(None, None), precedence.Undiscovered)
  should.equal(precedence.conflict_lines(precedence.Undiscovered), [])
}
