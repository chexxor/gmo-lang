//// P1 — the publisher ceremony, end to end.
////
//// Four contracts, four groups of tests:
////
//// (a) genesis + one transition produce a chain `ns.verify_transition`
////     accepts, and the stored envelope is exactly the bytes the record
////     rules cover;
//// (b) a tampered record refuses - a token fork before signing, a fork in
////     the stored chain, and the seq regression the record rules reject;
//// (c) a consumer resolves the name through the anchor after publish;
//// (d) keys never leave the signatory store.

import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/internal/store
import eyg/cli/record
import gleam/bit_array
import gleam/crypto
import gleam/dict
import gleam/http
import gleam/http/request.{type Request}
import gleam/http/response
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import kryptos/eddsa
import loam/anchor
import loam/ns
import loam/ns_cache
import loam/ns_record
import loam/os
import loam/record_store
import loam/resolver
import loam/sandbox
import loam/sandbox/fs
import loam/system
import loam/witness
import midas/effect
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin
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
  keypair.Keypair(key_id: "alice", private_key:, public_key:)
}

/// The key id the record tier derives from the public key: the same
/// derivation `eyg cultivar` makes, spelled out here so the tests can name
/// the record's `keys.active` and the directory's pointer key.
fn keyid(kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey)) -> String {
  bit_array.base16_encode(crypto.hash(
    crypto.Sha256,
    eddsa.public_key_to_bytes(kp.public_key),
  ))
}

fn chain_dir(name: String) -> String {
  "/project/.eyg/data/eyg/name-records/" <> name
}

fn block_dir() -> String {
  "/project/.eyg/data/eyg/record-blocks"
}

/// A project with the signatory `kp` in the store and a fixed clock.
fn project(
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> sandbox.Sandbox(Nil) {
  let base =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
  let signatory =
    store.Signatory(alias: "alice", principal: cid(9), keypair: kp)
  let assert #(sandbox.Returned(Ok(Nil)), base) =
    store.save_signatory(signatory, dirs())
    |> sandbox.run(base)
  base
}

fn init_request(
  name: String,
  releases: List(#(String, String)),
) -> record.Request {
  record.Request(
    name:,
    keys: ["alice"],
    threshold: None,
    next: None,
    rotate: None,
    anchor: None,
    token_env: None,
    releases:,
    latest: None,
    gateways: [],
    domain: None,
    witness: None,
  )
}

fn anchored_request(
  name: String,
  releases: List(#(String, String)),
  anchor: String,
) -> record.Request {
  record.Request(
    name:,
    keys: ["alice"],
    threshold: None,
    next: None,
    rotate: None,
    anchor: Some(anchor),
    token_env: Some("EYG_ANCHOR_TOKEN"),
    releases:,
    latest: None,
    gateways: [],
    domain: None,
    witness: None,
  )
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

/// The signed envelope of a record with the keypair `kp`.
fn envelope_of(
  record: ns.Record,
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> BitArray {
  let assert Ok(signature) = ns_record.sign(record, kp.private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])
  envelope
}

/// The stored envelopes for a name, decoded, in seq order - the CID each
/// file name claims, the record inside, and the bytes themselves.
fn stored_records(
  sandbox: sandbox.Sandbox(a),
  name: String,
) -> List(#(v1.Cid, ns.Record, BitArray)) {
  let assert Ok(files) = fs.read_directory(sandbox.file_system, chain_dir(name))
  list.map(files, fn(file) {
    let assert Ok(bytes) =
      fs.read_bits(sandbox.file_system, chain_dir(name) <> "/" <> file)
    let assert Ok(#(record, _)) = ns_record.decode(bytes)
    let assert Ok(#(claimed, _)) = v1.from_string(string.drop_end(file, 5))
    #(claimed, record, bytes)
  })
  |> list.sort(fn(a, b) { int.compare(a.1.seq, b.1.seq) })
}

fn genesis_record(
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> ns.Record {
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
}

// ---------------------------------------------------------------------------
// (a) the chain the record rules accept
// ---------------------------------------------------------------------------

pub fn genesis_and_a_transition_form_a_chain_the_record_rules_accept_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.publish(
      init_request("math", [#("2.0.0", v1.to_string(cid(2)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The two envelopes are on disk, and the chain they form is exactly the
  // chain `ns.verify_transition` accepts: the genesis passes the
  // first-record rule, the successor passes every transition rule.
  let chain = stored_records(sandbox, "math")
  let assert [first, second] = chain
  let assert 1 = first.1.seq
  let assert 2 = second.1.seq
  let assert Ok(Nil) = ns.verify_first(first.1)
  let assert Ok(Nil) =
    ns.verify_transition(first.1, first.0, second.1, second.0)
  // Both envelopes verify against the store's key - the signature rules the
  // anchor will run on resolution pass here first.
  let keys = [#(keyid(kp), kp.public_key)]
  let assert Ok(Nil) = ns_record.verify_envelope(first.2, keys)
  let assert Ok(Nil) = ns_record.verify_envelope(second.2, keys)
  // The releases are what the ceremony was asked for, append-only.
  let assert Ok(entry) = dict.get(second.1.releases, "1.0.0")
  assert v1.to_string(cid(1)) == v1.to_string(entry.cid)
  let assert Ok(entry) = dict.get(second.1.releases, "2.0.0")
  assert v1.to_string(cid(2)) == v1.to_string(entry.cid)
  // The successor chains onto the genesis CID.
  let assert Some(prev_cid) = second.1.prev
  assert prev_cid == first.0
}

/// F12/F30: the surface rule. A hyphen cannot be written as `@name`, so the
/// refusal lands on the publisher's machine, not a consumer's. The rule is
/// the lexer's, not tighter: a leading underscore is referenceable
/// (`@_pkg` parses), so genesis succeeds for it.
pub fn init_refuses_a_name_the_language_cannot_spell_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Error(reason)), _) =
    record.init(
      init_request("my-pkg", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "not a name the language can spell")
  let assert #(sandbox.Returned(Ok(0)), _) =
    record.init(
      init_request("_pkg", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
}

pub fn the_stored_genesis_is_exactly_the_signed_record_the_rules_cover_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let envelope = envelope_of(genesis, kp)
  let assert Ok(canonical) = ns_record.canonical(genesis)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  // The envelope stored under the CID is the envelope the signatures cover,
  // byte for byte - nothing is re-encoded on the way to the store.
  let path = chain_dir("math") <> "/" <> v1.to_string(genesis_cid) <> ".cbor"
  let assert Ok(stored) = fs.read_bits(sandbox.file_system, path)
  assert bit_array.base16_encode(stored) == bit_array.base16_encode(envelope)
  // The canonical block lands under the record CID, the form the resolver's
  // store holds.
  let assert Ok(block) =
    fs.read_bits(
      sandbox.file_system,
      block_dir() <> "/" <> v1.to_string(genesis_cid),
    )
  assert bit_array.base16_encode(block) == bit_array.base16_encode(canonical)
}

pub fn without_an_anchor_the_ceremony_prints_the_bytes_location_and_the_writes_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  // No --anchor: the record is signed and stored, and the output names where
  // the exact bytes live and the two writes that place them - bytes first,
  // pointer last - so an anchor the tool cannot reach can still be written.
  let output = string.join(sandbox.stdout, "\n")
  let assert True = string.contains(output, "not placed")
  let assert True = string.contains(output, chain_dir("math") <> "/")
  let assert True = string.contains(output, ".cbor")
  let assert True = string.contains(output, "/records/")
  let assert True = string.contains(output, "/_eyg/math")
  let assert True = string.contains(output, "\"rec\"")
  let assert True = string.contains(output, "\"key\"")
  // The pointer's key is the record's active key id - public, never private.
  let assert True = string.contains(output, keyid(kp))
  let private_hex = bit_array.base16_encode(eddsa.to_bytes(kp.private_key))
  let assert False = string.contains(output, private_hex)
}

pub fn a_record_for_a_name_that_already_exists_refuses_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Error(reason)), _) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True = string.contains(reason, "already exists")
}

// ---------------------------------------------------------------------------
// (b) tampered records refuse
// ---------------------------------------------------------------------------

pub fn a_release_that_forks_an_existing_token_refuses_before_signing_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  // The token 1.0.0 already names cid(1); asking it to name cid(2) is the
  // fork rule, refused at the command line before anything is signed.
  let assert #(sandbox.Returned(Error(reason)), _) =
    record.publish(
      init_request("math", [#("1.0.0", v1.to_string(cid(2)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True = string.contains(reason, "1.0.0")
  let assert True = string.contains(reason, "fork")
}

pub fn a_tampered_stored_envelope_refuses_the_publish_naming_the_token_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  // The tampered successor: seq 2, chained onto the genesis, signed by the
  // real key - but the token 1.0.0 names a different CID than the genesis
  // carried. Every signature check passes; only the chain rules see it.
  let fork =
    ns.Record(
      spec: ns.spec,
      name: "math",
      seq: 2,
      prev: Some(genesis_cid),
      issued: now + 1000,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: cid(9), accepts: [])),
        #("2.0.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
      ]),
      latest: "2.0.0",
      keys: ns.Keys(active: keyid(kp), threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let #(fork_cid, sandbox) = cid_of(fork, sandbox)
  let sandbox =
    sandbox.with_file_bits(
      sandbox,
      chain_dir("math") <> "/" <> v1.to_string(fork_cid) <> ".cbor",
      envelope_of(fork, kp),
    )
  // Publish refuses: the chain check runs before anything is signed, and
  // names the forked token.
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    record.publish(
      init_request("math", [#("3.0.0", v1.to_string(cid(3)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True = string.contains(reason, "1.0.0")
  let assert True = string.contains(reason, "fork")
  // Show renders the break instead of a clean chain, and exits non-zero.
  let assert #(sandbox.Returned(Ok(1)), sandbox) =
    record.show("math", test_config())
    |> sandbox.run(sandbox)
  let output = string.join(sandbox.stdout, "\n")
  let assert True = string.contains(output, "BROKEN")
  let assert True = string.contains(output, "1.0.0")
}

pub fn an_envelope_that_does_not_hash_to_its_name_refuses_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  // A file named after a CID whose bytes are someone else's envelope: the
  // received-bytes rule refuses it before it enters a chain.
  let other =
    ns.Record(
      spec: ns.spec,
      name: "other",
      seq: 1,
      prev: None,
      issued: now,
      expires: None,
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: cid(3), accepts: [])),
      ]),
      latest: "1.0.0",
      keys: ns.Keys(active: keyid(kp), threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let sandbox =
    sandbox.with_file_bits(
      sandbox,
      // Named after a CID the bytes do not hash to.
      chain_dir("math") <> "/" <> v1.to_string(cid(77)) <> ".cbor",
      envelope_of(other, kp),
    )
  let assert #(sandbox.Returned(Error(reason)), _) =
    record.publish(
      init_request("math", [#("2.0.0", v1.to_string(cid(2)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True = string.contains(reason, "tampered")
  let assert True = string.contains(reason, v1.to_string(cid(77)))
}

pub fn the_record_rules_reject_a_seq_regression_test() {
  // The stored chain is read in seq order, so a regression in a chain the
  // tool wrote is unreachable by construction - the rule itself is pinned
  // here, the way `ns.verify_transition` states it: a record whose seq went
  // backwards against its predecessor is rollback, never a transition.
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let newer =
    ns.Record(
      spec: ns.spec,
      name: "math",
      seq: 5,
      prev: Some(cid(1)),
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
  let older = ns.Record(..newer, seq: 3, prev: None)
  let #(newer_cid, sandbox) = cid_of(newer, sandbox)
  let #(older_cid, _) = cid_of(older, sandbox)
  let assert Error(ns.SeqRegression) =
    ns.verify_transition(newer, newer_cid, older, older_cid)
}

// ---------------------------------------------------------------------------
// (c) the consumer resolves through the anchor after publish
// ---------------------------------------------------------------------------

pub fn a_consumer_resolves_the_name_through_the_anchor_after_publish_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let envelope = envelope_of(genesis, kp)
  let keyid_text = keyid(kp)
  let pointer_json =
    anchor.pointer_to_json(anchor.Pointer(rec: genesis_cid, key: keyid_text))
  let genesis_cid_text = v1.to_string(genesis_cid)

  // The anchor: the pointer at /_eyg/math, the record bytes at
  // /records/<cid>, and every write answered with 201.
  let responder = fn(req: Request(BitArray), state: List(Request(BitArray))) -> #(
    Result(response.Response(BitArray), effect.FetchError),
    List(Request(BitArray)),
  ) {
    case req.method, req.path {
      http.Get, "/_eyg/math" -> #(
        Ok(response.Response(
          status: 200,
          headers: [],
          body: bit_array.from_string(pointer_json),
        )),
        [req, ..state],
      )
      http.Get, "/records/" <> served ->
        case served == genesis_cid_text {
          True -> #(
            Ok(response.Response(status: 200, headers: [], body: envelope)),
            [req, ..state],
          )
          False -> #(
            Ok(response.Response(status: 404, headers: [], body: <<>>)),
            [req, ..state],
          )
        }
      http.Post, _ -> #(
        Ok(response.Response(status: 201, headers: [], body: <<>>)),
        [req, ..state],
      )
      http.Put, _ -> #(
        Ok(response.Response(status: 200, headers: [], body: <<>>)),
        [req, ..state],
      )
      _, _ -> #(Ok(response.Response(status: 404, headers: [], body: <<>>)), [
        req,
        ..state
      ])
    }
  }

  let sandbox =
    sandbox
    |> sandbox.with_env("EYG_ANCHOR_TOKEN", "ceremony-token")
    |> sandbox.with_network(responder, [])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      anchored_request(
        "math",
        [#("1.0.0", v1.to_string(cid(1)))],
        "https://anchor.test",
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The ceremony placed the record: POST the envelope bytes first, PUT the
  // pointer last - the anchor's write order - each with the bearer token.
  let requests = list.reverse(sandbox.network_state)
  let assert [post, put] = requests
  let assert http.Post = post.method
  assert "/records/" <> genesis_cid_text == post.path
  assert bit_array.base16_encode(post.body) == bit_array.base16_encode(envelope)
  let assert [pair] = post.headers
  let assert "authorization" = pair.0
  let assert "Bearer ceremony-token" = pair.1
  let assert http.Put = put.method
  let assert "/_eyg/math" = put.path
  assert bit_array.base16_encode(put.body)
    == bit_array.base16_encode(bit_array.from_string(pointer_json))

  // The consumer: the resolver ladder, the keys the client trusts, and the
  // anchor that now serves the name. First contact, live answer, the record
  // the ceremony signed.
  let lookup =
    resolver.lookup(
      [resolver.HttpsAnchor(origin.https("anchor.test"))],
      "math",
      record_store.open(dirs()),
      ns_cache.open(dirs()),
      [#(keyid_text, kp.public_key)],
    )
  let assert #(sandbox.Returned(Ok(outcome)), _) =
    lookup |> sandbox.run(sandbox)
  let assert "math" = outcome.record.name
  assert genesis_cid_text == v1.to_string(outcome.cid)
  let assert resolver.FromAnchor = outcome.source
  let assert True = outcome.first_contact
}

// ---------------------------------------------------------------------------
// (d) keys never leave the signatory store
// ---------------------------------------------------------------------------

fn files_under(sandbox: sandbox.Sandbox(a), dir: String) -> List(String) {
  case fs.read_directory(sandbox.file_system, dir) {
    Ok(files) -> list.map(files, fn(file) { dir <> "/" <> file })
    Error(_) -> []
  }
}

pub fn keys_never_leave_the_signatory_store_test() {
  let kp = fresh_keypair()
  let private_bytes = eddsa.to_bytes(kp.private_key)
  let private_hex = bit_array.base16_encode(private_bytes)
  let private_b64 = bit_array.base64_encode(private_bytes, True)
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.publish(
      init_request("math", [#("2.0.0", v1.to_string(cid(2)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.show("math", test_config())
    |> sandbox.run(sandbox)

  // Nothing the ceremony printed carries key material.
  let output = string.join(sandbox.stdout, "\n")
  let assert False = string.contains(output, private_hex)
  let assert False = string.contains(output, private_b64)

  // Nothing under the data directory - the publisher's chain, the resolver's
  // blocks - carries key material either.
  let data_dirs = [chain_dir("math"), block_dir()]
  let files =
    data_dirs
    |> list.map(fn(dir) { files_under(sandbox, dir) })
    |> list.flatten
  let assert True = list.length(files) >= 3
  let leaks =
    list.filter(files, fn(file) {
      case fs.read_bits(sandbox.file_system, file) {
        Ok(bytes) ->
          string.contains(bit_array.base16_encode(bytes), private_hex)
          || string.contains(bit_array.base64_encode(bytes, True), private_b64)
        Error(_) -> False
      }
    })
  let assert [] = leaks

  // The signatory store round-trips: the key is where it lives, and only
  // there.
  let read = store.read_signatory("alice", dirs())
  let assert #(sandbox.Returned(Ok(signatory)), _) =
    read |> sandbox.run(sandbox)
  let assert "alice" = signatory.alias
  let genesis = genesis_record(kp)
  let assert Ok(signature) =
    ns_record.sign(genesis, signatory.keypair.private_key)
  let assert True =
    ns_record.verify(signatory.keypair.public_key, genesis, signature)
}

// ---------------------------------------------------------------------------
// (e) the carriage ladder at publish time (T14, roadmap resolutions 7/12a)
// ---------------------------------------------------------------------------

/// A request for `name` carrying the given gateway list.
fn gateway_request(
  name: String,
  releases: List(#(String, String)),
  gateways: List(String),
) -> record.Request {
  record.Request(
    name:,
    keys: ["alice"],
    threshold: None,
    next: None,
    rotate: None,
    anchor: None,
    token_env: None,
    releases:,
    latest: None,
    gateways:,
    domain: None,
    witness: None,
  )
}

/// The probe responder: every GET answers 200 - the gateway is alive. The
/// requests are recorded, so a test can name what was probed.
fn probe_responder(
  req: Request(BitArray),
  state: List(Request(BitArray)),
) -> #(
  Result(response.Response(BitArray), effect.FetchError),
  List(Request(BitArray)),
) {
  #(Ok(response.new(200) |> response.set_body(<<>>)), [req, ..state])
}

/// The dead responder: every fetch is a network failure.
fn dead_responder(
  _req: Request(BitArray),
  state: List(Request(BitArray)),
) -> #(
  Result(response.Response(BitArray), effect.FetchError),
  List(Request(BitArray)),
) {
  #(Error(effect.NetworkError("the gateway is down")), state)
}

pub fn init_with_gateways_publishes_an_ns2_record_test() {
  // A non-empty ladder publishes the record as `eyg/ns/2`, the list rides
  // the signed bytes, and the ceremony says so.
  let kp = fresh_keypair()
  let sandbox = project(kp) |> sandbox.with_network(probe_responder, [])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      gateway_request("math", [#("1.0.0", v1.to_string(cid(1)))], [
        "https://gw.test",
      ]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [genesis] = stored_records(sandbox, "math")
  assert genesis.1.spec == ns.spec_ns2
  assert genesis.1.gateways == ["https://gw.test"]
  assert ns.record_problem(genesis.1) == None
  // The probe went to the gateway's root, once.
  let assert [probe] = list.reverse(sandbox.network_state)
  assert probe.path == "/"
  let output = string.join(sandbox.stdout, "\n")
  let assert True = string.contains(output, "gateways:")
  let assert True = string.contains(output, "https://gw.test")
}

pub fn an_empty_gateway_list_publishes_ns1_test() {
  // No ladder, no bump: ns/1 bytes are exactly what they have always been.
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [genesis] = stored_records(sandbox, "math")
  assert genesis.1.spec == ns.spec
  assert genesis.1.gateways == []
}

pub fn a_non_https_gateway_is_refused_at_publish_test() {
  // The syntactic check: the carriage ladder fetches over https only, and
  // the refusal lands before anything is signed - nothing is stored.
  let kp = fresh_keypair()
  let sandbox = project(kp) |> sandbox.with_network(probe_responder, [])
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    record.init(
      gateway_request("math", [#("1.0.0", v1.to_string(cid(1)))], [
        "http://gw.test",
      ]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True = string.contains(reason, "not https")
  assert files_under(sandbox, chain_dir("math")) == []
}

pub fn an_unparseable_gateway_is_refused_at_publish_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp) |> sandbox.with_network(probe_responder, [])
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    record.init(
      gateway_request("math", [#("1.0.0", v1.to_string(cid(1)))], [
        "not an origin",
      ]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True = string.contains(reason, "is not an origin")
  assert files_under(sandbox, chain_dir("math")) == []
}

pub fn an_unreachable_gateway_is_refused_at_publish_test() {
  // The probe fetch: a gateway that does not answer is not signed over.
  let kp = fresh_keypair()
  let sandbox = project(kp) |> sandbox.with_network(dead_responder, [])
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    record.init(
      gateway_request("math", [#("1.0.0", v1.to_string(cid(1)))], [
        "https://gw.test",
      ]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True = string.contains(reason, "did not answer the probe fetch")
  assert files_under(sandbox, chain_dir("math")) == []
}

pub fn every_entry_is_validated_before_signing_test() {
  // A bad second entry refuses the whole publish: one probe (the first
  // entry), then the refusal - no signature over a confused list.
  let kp = fresh_keypair()
  let sandbox = project(kp) |> sandbox.with_network(probe_responder, [])
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    record.init(
      gateway_request("math", [#("1.0.0", v1.to_string(cid(1)))], [
        "https://gw.test",
        "http://bad.test",
      ]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True = string.contains(reason, "not https")
  let assert [probe] = list.reverse(sandbox.network_state)
  assert probe.path == "/"
  assert files_under(sandbox, chain_dir("math")) == []
}

pub fn a_gateway_change_is_a_new_record_test() {
  // The ladder is mutable across records, never within them: extending the
  // chain with a new gateway list is a new signed record, and the chain
  // rules accept the change (a gateway is not an append-only field).
  let kp = fresh_keypair()
  let sandbox = project(kp) |> sandbox.with_network(probe_responder, [])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      gateway_request("math", [#("1.0.0", v1.to_string(cid(1)))], [
        "https://gw-a.test",
      ]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.publish(
      gateway_request("math", [], ["https://gw-a.test", "https://gw-b.test"]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [genesis, extended] = stored_records(sandbox, "math")
  assert extended.1.spec == ns.spec_ns2
  assert extended.1.gateways == ["https://gw-a.test", "https://gw-b.test"]
  assert extended.1.seq == 2
  // The chain accepts the gateway change like any other record change.
  let assert Ok(Nil) =
    ns.verify_transition(genesis.1, genesis.0, extended.1, extended.0)
}

// ---------------------------------------------------------------------------
// (f) the domain field at publish time (T16, spec/ns_format.md ns/2 `domain`)
// ---------------------------------------------------------------------------

/// A request for `name` carrying the given domain binding.
fn domain_request(
  name: String,
  releases: List(#(String, String)),
  domain: Option(String),
) -> record.Request {
  record.Request(
    name:,
    keys: ["alice"],
    threshold: None,
    next: None,
    rotate: None,
    anchor: None,
    token_env: None,
    releases:,
    latest: None,
    gateways: [],
    domain:,
    witness: None,
  )
}

pub fn init_with_a_domain_publishes_an_ns2_record_test() {
  // The domain field is an ns/2 field: a record with one publishes as
  // `eyg/ns/2`, the field rides the signed bytes, and the ceremony says so.
  // No probe fetch: the domain is validated for shape only - the
  // bidirectional proof's enforcement is gated on the M1.5 merge.
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      domain_request(
        "math",
        [#("1.0.0", v1.to_string(cid(1)))],
        Some("example.com"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [genesis] = stored_records(sandbox, "math")
  assert genesis.1.spec == ns.spec_ns2
  assert genesis.1.gateways == []
  assert genesis.1.domain == Some("example.com")
  assert ns.record_problem(genesis.1) == None
  let output = string.join(sandbox.stdout, "\n")
  let assert True = string.contains(output, "domain: example.com")
}

pub fn a_domain_is_normalised_before_signing_test() {
  // DNS names are case-insensitive and the root dot is noise: the signed
  // record carries the normalised form the resolver compares against.
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      domain_request(
        "math",
        [#("1.0.0", v1.to_string(cid(1)))],
        Some("Example.COM."),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [genesis] = stored_records(sandbox, "math")
  assert genesis.1.domain == Some("example.com")
}

pub fn a_malformed_domain_is_refused_at_publish_test() {
  // The shape check lands before anything is signed: a bad edit does not
  // land, and nothing is stored.
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    record.init(
      domain_request(
        "math",
        [#("1.0.0", v1.to_string(cid(1)))],
        Some("example.com/path"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True = string.contains(reason, "a domain must be a DNS hostname")
  assert files_under(sandbox, chain_dir("math")) == []
}

pub fn a_domain_change_is_a_new_record_test() {
  // A `domain` change is a record change under the churn rule: the
  // successor carries the new domain, and the chain accepts it like any
  // other record change.
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      domain_request(
        "math",
        [#("1.0.0", v1.to_string(cid(1)))],
        Some("example.com"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.publish(
      domain_request("math", [], Some("other.example")),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [genesis, extended] = stored_records(sandbox, "math")
  assert extended.1.spec == ns.spec_ns2
  assert extended.1.domain == Some("other.example")
  assert extended.1.seq == 2
  let assert Ok(Nil) =
    ns.verify_transition(genesis.1, genesis.0, extended.1, extended.0)
}

// ---------------------------------------------------------------------------
// (e) the head-witness sidecar (T18): --witness carries a proof file that
//     is read before anything is signed and attached after the record
//     lands - evidence outside the trust set, never a resolution
//     requirement, and never verified here (the OTS verifier is the named
//     trigger in loam/witness.gleam; the bytes below are fake on purpose).
// ---------------------------------------------------------------------------

pub fn a_witness_file_lands_a_sidecar_bound_to_the_record_cid_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  // The proof: fake OTS bytes. The sidecar binds the record CID to the
  // bytes the publisher carries; verifying them against a calendar is not
  // part of this mechanism.
  let proof = <<0, 1, 2, 3, 240, 159, 146, 150>>
  let sandbox = sandbox |> sandbox.with_file_bits("/project/alice.ots", proof)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      record.Request(
        ..init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
        witness: Some("/project/alice.ots"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The summary names the witness file.
  let output = string.join(sandbox.stdout, "\n")
  let assert True = string.contains(output, "witness: /project/alice.ots")

  // The sidecar landed under the evidence root, bound to the record CID
  // this ceremony signed: the digest is the CID's own multihash, the proof
  // the file's bytes, the label the file's path, the clock the ceremony's.
  let assert Ok(sidecar_text) =
    fs.read(sandbox.file_system, "/project/.eyg/data/eyg/witness/math.json")
  let assert True =
    string.contains(
      sidecar_text,
      "\"record_cid\":\"" <> v1.to_string(genesis_cid) <> "\"",
    )
  let assert True =
    string.contains(
      sidecar_text,
      "\"digest\":\""
        <> bit_array.base16_encode(witness.digest_of(genesis_cid))
        <> "\"",
    )
  let assert True =
    string.contains(
      sidecar_text,
      "\"ots\":\"" <> bit_array.base64_encode(proof, False) <> "\"",
    )
  let assert True =
    string.contains(sidecar_text, "\"witness\":\"/project/alice.ots\"")
  let assert True =
    string.contains(sidecar_text, "\"attached_at\":" <> int.to_string(now))
}

pub fn an_unreadable_witness_file_refuses_before_anything_is_signed_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  // The path names a file that does not exist: the read happens before
  // anything is signed, so the ceremony refuses and nothing lands - the
  // same rule as the gateway and domain ladders.
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    record.init(
      record.Request(
        ..init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
        witness: Some("/project/missing.ots"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert True =
    string.contains(reason, "the witness file could not be read")
  // Nothing landed: no chain, no record block, no sidecar.
  assert files_under(sandbox, chain_dir("math")) == []
  assert files_under(sandbox, block_dir()) == []
  assert files_under(sandbox, "/project/.eyg/data/eyg/witness") == []
}

pub fn a_publish_with_a_witness_attaches_the_sidecar_to_the_new_cid_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  // The genesis landed with no sidecar: the witness directory does not
  // exist - inclusion is never a resolution requirement, and a record is a
  // record with or without an external witness.
  assert files_under(sandbox, "/project/.eyg/data/eyg/witness") == []

  // The rotation carries the proof: the sidecar re-lands, bound to the new
  // record's CID - the seq that rotated, not the one before it.
  let proof = <<9, 8, 7, 6>>
  let sandbox = sandbox |> sandbox.with_file_bits("/project/alice.ots", proof)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.publish(
      record.Request(
        ..init_request("math", [#("2.0.0", v1.to_string(cid(2)))]),
        witness: Some("/project/alice.ots"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert [genesis, second] = stored_records(sandbox, "math")
  let assert Ok(sidecar_text) =
    fs.read(sandbox.file_system, "/project/.eyg/data/eyg/witness/math.json")
  let assert True =
    string.contains(
      sidecar_text,
      "\"record_cid\":\"" <> v1.to_string(second.0) <> "\"",
    )
  let assert False =
    string.contains(
      sidecar_text,
      "\"record_cid\":\"" <> v1.to_string(genesis.0) <> "\"",
    )
  let assert True =
    string.contains(
      sidecar_text,
      "\"ots\":\"" <> bit_array.base64_encode(proof, False) <> "\"",
    )
}

// ---------------------------------------------------------------------------
// (e) the multi-sign ceremony: threshold genesis, successor announcement,
//     dual-signed rotation
// ---------------------------------------------------------------------------

fn two_signatories(
  alice: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  bob: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> sandbox.Sandbox(Nil) {
  let base = project(alice)
  let assert #(sandbox.Returned(Ok(Nil)), base) =
    store.save_signatory(
      store.Signatory(alias: "bob", principal: cid(10), keypair: bob),
      dirs(),
    )
    |> sandbox.run(base)
  base
}

pub fn threshold_two_genesis_verifies_against_both_keys_test() {
  let alice = fresh_keypair()
  let #(bob_private, bob_public) = eddsa.generate_key_pair(eddsa.Ed25519)
  let bob =
    keypair.Keypair(
      key_id: "bob",
      private_key: bob_private,
      public_key: bob_public,
    )
  let sandbox = two_signatories(alice, bob)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      record.Request(
        ..init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
        keys: ["alice", "bob"],
        threshold: Some(2),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let chain = stored_records(sandbox, "math")
  let assert [genesis] = chain
  let assert 2 = genesis.1.keys.threshold
  let assert Ok(Nil) =
    ns_record.verify_envelope(genesis.2, [
      #(keyid(alice), alice.public_key),
      #(keyid(bob), bob.public_key),
    ])
}

pub fn threshold_above_signer_count_refuses_test() {
  let sandbox = project(fresh_keypair())
  let assert #(sandbox.Returned(Error(_reason)), _sandbox) =
    record.init(
      record.Request(
        ..init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
        keys: ["alice"],
        threshold: Some(2),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
}

pub fn successor_announcement_then_dual_signed_rotation_test() {
  let alice = fresh_keypair()
  let #(bob_private, bob_public) = eddsa.generate_key_pair(eddsa.Ed25519)
  let bob =
    keypair.Keypair(
      key_id: "bob",
      private_key: bob_private,
      public_key: bob_public,
    )
  let sandbox = two_signatories(alice, bob)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      init_request("math", [#("1.0.0", v1.to_string(cid(1)))]),
      test_config(),
    )
    |> sandbox.run(sandbox)
  // Announce the successor without rotating: active stays alice's key.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.publish(
      record.Request(
        ..init_request("math", [#("2.0.0", v1.to_string(cid(2)))]),
        next: Some(keyid(bob)),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  // Rotate: both keys sign, active becomes bob's key.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.publish(
      record.Request(
        ..init_request("math", [#("3.0.0", v1.to_string(cid(3)))]),
        keys: ["alice", "bob"],
        rotate: Some("bob"),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let chain = stored_records(sandbox, "math")
  let assert [_, announced, rotated] = chain
  let assert Some(bob_key) = announced.1.keys.next
  let assert True = bob_key == keyid(bob)
  let assert True = rotated.1.keys.active == keyid(bob)
  let assert Ok(Nil) =
    ns.verify_transition(announced.1, announced.0, rotated.1, rotated.0)
  let assert Ok(Nil) =
    ns_record.verify_envelope(rotated.2, [
      #(keyid(alice), alice.public_key),
      #(keyid(bob), bob.public_key),
    ])
}
