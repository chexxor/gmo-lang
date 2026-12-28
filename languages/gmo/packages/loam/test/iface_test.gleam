//// The interface block's contract (M2 chunk d, version B): canonical
//// bytes that ignore list order, a CID in the DAG-CBOR namespace, a
//// round trip, the shape rules, and the upgrade rule - set membership
//// over signed evidence, the operator's pick.

import gbor
import gleam/dict
import gleam/list
import gleam/string
import gleeunit/should
import loam/cbor
import loam/iface
import loam/sandbox
import loam/store
import loam/system
import multiformats/cid/v1
import multiformats/hashes

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn entry(iface: Int, attestation: Int) -> iface.AcceptEntry {
  iface.AcceptEntry(iface: cid(iface), attestation: cid(attestation))
}

fn block(accepts: List(iface.AcceptEntry), effects: List(String)) {
  iface.Iface(
    exports: dict.from_list([]),
    effects: effects,
    accepts: accepts,
    requires: [],
  )
}

fn run_cid(block: iface.Iface) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(iface.block_cid(block))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

pub fn the_canonical_form_is_deterministic_test() {
  let one = block([entry(1, 11)], ["Fetch", "Now"])
  let two = block([entry(1, 11)], ["Fetch", "Now"])
  let assert Ok(first) = iface.canonical(one)
  let assert Ok(second) = iface.canonical(two)
  should.be_true(first == second)
}

pub fn the_map_keys_are_sorted_by_their_encoded_bytes_test() {
  // Canonical CBOR orders map keys by their encoded bytes: accepts <
  // effects < exports < requires. The decoded order IS the canonical
  // order - a consumer walking the map sees it sorted.
  let assert Ok(bytes) = iface.canonical(block([], []))
  let assert Ok(value) = cbor.decode(bytes)
  let assert Ok(pairs) = cbor.as_map(value)
  let keys =
    list.map(pairs, fn(pair) {
      case pair.0 {
        gbor.CBString(key) -> key
        _ -> panic as "a map key is not a string"
      }
    })
  should.equal(keys, ["accepts", "effects", "exports", "requires"])
}

pub fn the_list_order_does_not_change_the_cid_test() {
  // Canonical CBOR does not sort arrays - the constructor does. Two blocks
  // listing the same effects and the same accepted interfaces in different
  // orders are the same block: one CID.
  let first = block([entry(1, 11), entry(2, 12)], ["Fetch", "Now"])
  let second = block([entry(2, 12), entry(1, 11)], ["Now", "Fetch"])
  should.equal(run_cid(first), run_cid(second))
}

pub fn the_block_cid_carries_the_dag_cbor_codec_test() {
  // The block CID is the DAG-CBOR hash of the canonical bytes (0x71), in
  // the namespace the record CID uses - and NOT the module store's codec:
  // the same bytes hash differently under each, which is why blocks of
  // different kinds never collide in one store.
  let releases = block([], ["Fetch"])
  let assert Ok(bytes) = iface.canonical(releases)
  let calculated = run_cid(releases)
  should.equal(calculated.content_type, cbor.dag_cbor_code)
  let workflow = {
    use module_cid <- system.then(store.cid_of_bytes(bytes))
    system.Done(module_cid)
  }
  let assert #(sandbox.Returned(Ok(module_cid)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.not_equal(v1.to_string(calculated), v1.to_string(module_cid))
}

pub fn the_block_round_trips_test() {
  // The canonical bytes decode back to the block, and the block's CID is
  // re-derived from the decoded bytes - the address names exactly these
  // bytes.
  let original = block([entry(1, 11), entry(2, 12)], ["Fetch", "Now"])
  let assert Ok(bytes) = iface.canonical(original)
  let assert Ok(decoded) = iface.decode(bytes)
  should.equal(decoded, original)
  let workflow = {
    use calculated <- system.then(cbor.cid_of_canonical_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(rederived)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.equal(rederived, run_cid(original))
}

pub fn a_block_missing_a_slot_is_not_the_format_test() {
  // The four slots are the format: a map without `requires` is not an
  // interface block, and decoding it is refused rather than defaulted.
  let pairs = [
    #(gbor.CBString("exports"), gbor.CBMap([])),
    #(gbor.CBString("effects"), gbor.CBArray([])),
    #(gbor.CBString("accepts"), gbor.CBArray([])),
  ]
  let assert Ok(map) = cbor.canonical_map(pairs)
  let assert Ok(bytes) = cbor.to_bit_array(map)
  let assert Error(reason) = iface.decode(bytes)
  should.be_true(string.contains(reason, "requires"))
}

pub fn check_refuses_an_interface_accepted_twice_test() {
  let duplicated = block([entry(1, 11), entry(1, 12)], [])
  let assert Error(reason) = iface.check(duplicated)
  should.be_true(string.contains(reason, "twice"))
}

pub fn check_refuses_a_duplicate_effect_label_test() {
  let duplicated = block([], ["Fetch", "Fetch"])
  let assert Error(reason) = iface.check(duplicated)
  should.be_true(string.contains(reason, "twice"))
}

pub fn a_clean_block_checks_test() {
  let clean = block([entry(1, 11), entry(2, 12)], ["Fetch", "Now"])
  let assert Ok(Nil) = iface.check(clean)
}

pub fn accepts_iface_is_set_membership_test() {
  let releases = block([entry(1, 11), entry(2, 12)], [])
  should.be_true(iface.accepts_iface(releases, cid(1)))
  should.be_true(iface.accepts_iface(releases, cid(2)))
  should.be_false(iface.accepts_iface(releases, cid(3)))
}

pub fn choose_proposes_the_newest_accepting_release_test() {
  // The middle release is the newest that accepts the pinned interface;
  // the newest release does not, and must not be proposed.
  let old =
    iface.Candidate(seq: 1, token: "1.0.0", block: block([entry(7, 71)], []))
  let middle =
    iface.Candidate(seq: 2, token: "1.1.0", block: block([entry(7, 71)], []))
  let newest = iface.Candidate(seq: 3, token: "2.0.0", block: block([], []))
  let assert Ok(chosen) = iface.choose([old, middle, newest], cid(7))
  should.equal(chosen.token, "1.1.0")
}

pub fn choose_with_no_accepting_release_answers_test() {
  let releases = [
    iface.Candidate(seq: 1, token: "1.0.0", block: block([], [])),
    iface.Candidate(seq: 2, token: "1.1.0", block: block([entry(8, 81)], [])),
  ]
  should.equal(iface.choose(releases, cid(7)), Error(iface.NoAcceptedRelease))
  should.equal(iface.choose([], cid(7)), Error(iface.NoAcceptedRelease))
}

pub fn choose_ties_on_seq_are_broken_by_the_token_test() {
  // Two candidates at one seq are a fork the chain refuses upstream; the
  // rule stays deterministic anyway: the smaller token is proposed.
  let first =
    iface.Candidate(seq: 4, token: "1.0.0", block: block([entry(7, 71)], []))
  let second =
    iface.Candidate(seq: 4, token: "1.1.0", block: block([entry(7, 71)], []))
  let assert Ok(chosen) = iface.choose([second, first], cid(7))
  should.equal(chosen.token, "1.0.0")
}
