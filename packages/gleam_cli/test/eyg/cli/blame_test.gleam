//// H2 — attribution over the supersession chain.
////
//// Two contracts, pinned here:
////
//// (a) a two-record chain blames to both authors: the chain is the records'
////     own (prev binds the predecessor, keys.active names the signer), and
////     the listing names every author the chain names;
//// (b) no block bytes change: attribution lives outside the content hash -
////     the bundle re-packed with a chain present is byte-identical.
////
//// Plus the stated limits: per-record authorship only, authorship metadata
//// is a hint not a signature, and the refusals (no chain, broken chain,
//// unverifiable signer).

import eyg/cli/args
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/internal/store
import eyg/cli/pack
import eyg/cli/record
import gleam/bit_array
import gleam/crypto
import gleam/dict
import gleam/option.{None, Some}
import gleam/string
import kryptos/eddsa
import loam/ns
import loam/ns_record
import loam/os
import loam/sandbox
import loam/sandbox/fs
import loam/system
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin
import touch_grass/source
import untethered/keypair

const now = 1_734_336_000_000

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

fn fresh_keypair() -> keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey) {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  keypair.Keypair(key_id: "test", private_key:, public_key:)
}

/// The key id the record tier derives from the public key: the same
/// derivation `eyg cultivar` makes, spelled out here so the tests can name the
/// record's `keys.active` - the authorship hint blame renders.
fn keyid(kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey)) -> String {
  bit_array.base16_encode(crypto.hash(
    crypto.Sha256,
    eddsa.public_key_to_bytes(kp.public_key),
  ))
}

fn chain_dir(name: String) -> String {
  "/project/.eyg/data/eyg/name-records/" <> name
}

/// A project with the signatories `keypairs` in the store and a fixed clock.
fn project_with_signatories(
  keypairs: List(#(String, keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey))),
) -> sandbox.Sandbox(Nil) {
  let base =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
  list_map_save_signatories(keypairs, dirs())
  |> run_all(base)
}

fn list_map_save_signatories(
  keypairs: List(#(String, keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey))),
  dirs: os.Directories,
) -> system.Effect(Result(Nil, String)) {
  case keypairs {
    [] -> system.Done(Ok(Nil))
    [pair, ..rest] -> {
      use saved <- system.then(store.save_signatory(
        store.Signatory(alias: pair.0, principal: cid(9), keypair: pair.1),
        dirs,
      ))
      use Nil <- system.try(saved)
      list_map_save_signatories(rest, dirs)
    }
  }
}

fn run_all(
  effect: system.Effect(Result(Nil, String)),
  sandbox: sandbox.Sandbox(a),
) -> sandbox.Sandbox(a) {
  let assert #(sandbox.Returned(Ok(Nil)), sandbox) =
    effect |> sandbox.run(sandbox)
  sandbox
}

/// The signed envelope of a record with the keypair `kp`.
fn envelope_of(
  record: ns.Record,
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> BitArray {
  let assert Ok(signature) = ns_record.sign(record, kp.private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])
  envelope
}

/// The CID of a record, computed the way the ceremony computes it.
fn cid_of(
  record: ns.Record,
  sandbox: sandbox.Sandbox(a),
) -> #(v1.Cid, sandbox.Sandbox(a)) {
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(record))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), sandbox) =
    workflow |> sandbox.run(sandbox)
  #(calculated, sandbox)
}

fn land(
  name: String,
  record_cid: v1.Cid,
  envelope: BitArray,
  sandbox: sandbox.Sandbox(a),
) -> sandbox.Sandbox(a) {
  sandbox
  |> sandbox.with_file_bits(
    chain_dir(name) <> "/" <> v1.to_string(record_cid) <> ".cbor",
    envelope,
  )
}

fn should_contains(haystack: String, needle: String) {
  case string.contains(haystack, needle) {
    True -> Nil
    False -> panic as "expected the needle in the haystack"
  }
}

// ---------------------------------------------------------------------------
// (a) the chain blames to its authors
// ---------------------------------------------------------------------------

pub fn a_two_record_chain_blames_to_both_authors_test() {
  let kp_a = fresh_keypair()
  let kp_b = fresh_keypair()
  let base =
    project_with_signatories([
      #("alice", kp_a),
      #("bob", kp_b),
    ])

  // Genesis: seq 1, signed by key A, pre-committing key B as the successor -
  // the transition rule a key change must satisfy.
  let genesis =
    ns.Record(
      spec: ns.spec,
      name: "math",
      seq: 1,
      prev: None,
      issued: now,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
      ]),
      latest: "1.0.0",
      keys: ns.Keys(active: keyid(kp_a), threshold: 1, next: Some(keyid(kp_b))),
      gateways: [],
      domain: None,
    )
  let #(genesis_cid, base) = cid_of(genesis, base)
  // Successor: seq 2, signed by key B, chaining onto the genesis CID.
  let successor =
    ns.Record(
      spec: ns.spec,
      name: "math",
      seq: 2,
      prev: Some(genesis_cid),
      issued: now,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
        #("2.0.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
      ]),
      latest: "2.0.0",
      keys: ns.Keys(active: keyid(kp_b), threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let #(successor_cid, base) = cid_of(successor, base)

  let base = land("math", genesis_cid, envelope_of(genesis, kp_a), base)
  let base = land("math", successor_cid, envelope_of(successor, kp_b), base)

  let assert #(sandbox.Returned(Ok(0)), blamed) =
    record.blame("math", test_config())
    |> sandbox.run(base)
  let assert [output] = blamed.stdout
  // The chain holds, and both authors are blamed: each record names its
  // signer, and the listing names both - never merged into one.
  should_contains(output, "chain: 2 record(s), verified")
  should_contains(output, "author: " <> keyid(kp_a))
  should_contains(output, "author: " <> keyid(kp_b))
  should_contains(output, v1.to_string(genesis_cid))
  should_contains(output, v1.to_string(successor_cid))
  // The limits are stated, not hidden: per-record authorship, and the
  // authorship metadata is a hint, not a signature.
  should_contains(output, "Blocks carry no")
  should_contains(output, "a hint, not a signature")
}

pub fn a_name_with_no_local_chain_is_refused_by_name_test() {
  let base = project_with_signatories([])
  let assert #(sandbox.Returned(Error(reason)), _) =
    record.blame("ghost", test_config())
    |> sandbox.run(base)
  should_contains(reason, "no local record for ghost")
}

pub fn a_record_whose_key_has_no_local_signatory_still_blames_test() {
  // The chain's claim stands even where the local store cannot check it: the
  // author is named, the signature fact is "unverifiable", and the exit is 0 -
  // an incomplete local check is not a broken attribution.
  let kp = fresh_keypair()
  let base = project_with_signatories([])
  let genesis =
    ns.Record(
      spec: ns.spec,
      name: "math",
      seq: 1,
      prev: None,
      issued: now,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
      ]),
      latest: "1.0.0",
      keys: ns.Keys(active: keyid(kp), threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let #(genesis_cid, base) = cid_of(genesis, base)
  let base = land("math", genesis_cid, envelope_of(genesis, kp), base)
  let assert #(sandbox.Returned(Ok(0)), blamed) =
    record.blame("math", test_config())
    |> sandbox.run(base)
  let assert [output] = blamed.stdout
  should_contains(output, "author: " <> keyid(kp))
  should_contains(output, "unverifiable (no local signatory)")
}

pub fn a_broken_chain_blames_with_the_problem_named_and_exits_one_test() {
  // A successor whose prev names the wrong predecessor. The envelopes hash
  // to their names (the chain reads), but the chain is structurally broken -
  // the listing says so and exits 1: a chain that does not hold does not
  // blame.
  let kp = fresh_keypair()
  let base = project_with_signatories([#("alice", kp)])
  let genesis =
    ns.Record(
      spec: ns.spec,
      name: "math",
      seq: 1,
      prev: None,
      issued: now,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
      ]),
      latest: "1.0.0",
      keys: ns.Keys(active: keyid(kp), threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let #(genesis_cid, base) = cid_of(genesis, base)
  // seq 2, but prev names a CID that is not the genesis: the chain rule
  // refuses the link, whatever order the records read in (the seqs differ).
  let successor =
    ns.Record(
      spec: ns.spec,
      name: "math",
      seq: 2,
      prev: Some(cid(99)),
      issued: now,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
        #("2.0.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
      ]),
      latest: "2.0.0",
      keys: ns.Keys(active: keyid(kp), threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let #(successor_cid, base) = cid_of(successor, base)
  let base = land("math", genesis_cid, envelope_of(genesis, kp), base)
  let base = land("math", successor_cid, envelope_of(successor, kp), base)
  let assert #(sandbox.Returned(Ok(1)), blamed) =
    record.blame("math", test_config())
    |> sandbox.run(base)
  let assert [output] = blamed.stdout
  should_contains(output, "chain: BROKEN")
  should_contains(output, "does not chain onto its predecessor")
}

// ---------------------------------------------------------------------------
// (b) attribution lives outside the content hash
// ---------------------------------------------------------------------------

pub fn attribution_does_not_change_block_bytes_test() {
  // The module packs to a bundle; a record chain attributing the module's
  // root lands beside it; the module packs again - byte-identical. The chain
  // is record bytes, and no block byte changed: attribution lives outside the
  // content hash.
  let kp = fresh_keypair()
  let base =
    project_with_signatories([#("alice", kp)])
    |> sandbox.with_files([#("/project/hello.eyg", "\"hello\"")])
  let assert #(sandbox.Returned(Ok(0)), packed) =
    pack.execute(source.File("hello.eyg"), "/out/before.eygpkg", test_config())
    |> sandbox.run(base)
  let assert [root_text] = packed.stdout
  let assert Ok(#(root, <<>>)) = v1.from_string(root_text)
  let assert Ok(before) = fs.read_bits(packed.file_system, "/out/before.eygpkg")

  // A record attributing the packed root.
  let genesis =
    ns.Record(
      spec: ns.spec,
      name: "math",
      seq: 1,
      prev: None,
      issued: now,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: root, accepts: [])),
      ]),
      latest: "1.0.0",
      keys: ns.Keys(active: keyid(kp), threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let #(genesis_cid, base) = cid_of(genesis, base)
  let base = land("math", genesis_cid, envelope_of(genesis, kp), base)

  // The same module packs again, with the chain present.
  let assert #(sandbox.Returned(Ok(0)), repacked) =
    pack.execute(source.File("hello.eyg"), "/out/after.eygpkg", test_config())
    |> sandbox.run(base)
  let assert [root_text_again] = repacked.stdout
  let assert Ok(#(root_again, <<>>)) = v1.from_string(root_text_again)
  assert root_again == root
  let assert Ok(after) = fs.read_bits(repacked.file_system, "/out/after.eygpkg")
  assert_bundle_bytes_equal(after, before)

  // And the chain blames its author without touching the bundle - run from
  // the sandbox that carries the chain, not from the one that also carries
  // the pack's stdout.
  let assert #(sandbox.Returned(Ok(0)), blamed) =
    record.blame("math", test_config())
    |> sandbox.run(base)
  let assert [output] = blamed.stdout
  should_contains(output, "author: " <> keyid(kp))
}

fn assert_bundle_bytes_equal(after: BitArray, before: BitArray) {
  case after == before {
    True -> Nil
    False -> panic as "the bundle bytes changed"
  }
}

// ---------------------------------------------------------------------------
// the command surface
// ---------------------------------------------------------------------------

pub fn blame_arguments_parse_test() {
  let #(parsed, _) = args.parse(["blame", "math"])
  let assert args.Blame(name: "math") = parsed
  let #(parsed, _) = args.parse(["blame"])
  let assert args.InvalidArguments(_) = parsed
  let #(parsed, _) = args.parse(["blame", "math", "extra"])
  let assert args.InvalidArguments(_) = parsed
}
