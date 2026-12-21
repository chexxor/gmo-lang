//// W2 — `eyg trust`: the known_hosts of the record tier, end to end.
////
//// Contracts, one test each:
////
//// (a) trust pins a key, and signed records verify through it;
//// (b) a record signed by a different key refuses naming the mismatch and
////     does NOT fall through to the hub (or to any other anchor);
//// (c) re-trust over a pinned key requires the explicit overwrite;
//// (d) the pin survives offline - it is config, not network state;
//// (e) a record inside a `.eygpkg` stays `unkeyed` until confirmed against
////     a configured anchor;
//// (f) the pin stores the `--from` locator, and resolution uses it;
//// (g) `--export`/`--import` round-trips a pin set with no hand-editing;
//// (h) the anchor kind (roadmap resolution 10) is recorded where the
////     ceremony sees it, additive on read, refused outside the vocabulary.
////
//// TOFU on first use is rejected outright, and an unkeyed record never
//// silently upgrades: both are asserted below.

import eyg/cli/add
import eyg/cli/internal/bundle
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/trust
import eyg/ir/cid
import gleam/bit_array
import gleam/crypto
import gleam/dict
import gleam/http
import gleam/http/request.{type Request}
import gleam/http/response
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import kryptos/eddsa
import loam/anchor
import loam/dns_anchor
import loam/ns
import loam/ns_errors
import loam/ns_record
import loam/os
import loam/records
import loam/resolver
import loam/sandbox
import loam/sandbox/fs
import loam/system
import midas/continuation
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
  keypair.Keypair(key_id: "test", private_key:, public_key:)
}

/// The key id the record tier derives - the same derivation
/// `eyg/cli/internal/keyids` makes, spelled out here so the tests name the
/// record's `keys.active`, the anchor's pointer key and the pin's keyid
/// independently of the code they test.
fn keyid(kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey)) -> String {
  bit_array.base16_encode(crypto.hash(
    crypto.Sha256,
    eddsa.public_key_to_bytes(kp.public_key),
  ))
}

/// The public key as a human carries it into `eyg trust`: the hex of the raw
/// ed25519 public key bytes.
fn hex_public_key(
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> String {
  bit_array.base16_encode(eddsa.public_key_to_bytes(kp.public_key))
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

fn envelope_of(
  record: ns.Record,
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> BitArray {
  let assert Ok(signature) = ns_record.sign(record, kp.private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])
  envelope
}

fn add_request(
  name: String,
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  from: String,
  force: Bool,
) -> trust.Request {
  trust.Request(
    name:,
    public_key_text: hex_public_key(kp),
    from:,
    force:,
    anchor_kind: None,
  )
}

/// The anchor that serves one record: the pointer at /_eyg/math, the record
/// bytes at /records/<cid>, nothing else. `pointer_key` names the key the
/// pointer vouches for, `signer` is the key that signed the envelope.
fn anchor_responder(
  pointer_key: String,
  record_cid: v1.Cid,
  signer: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  record: ns.Record,
) -> fn(Request(BitArray), List(Request(BitArray))) ->
  #(
    Result(response.Response(BitArray), effect.FetchError),
    List(Request(BitArray)),
  ) {
  let envelope = envelope_of(record, signer)
  let pointer_json =
    anchor.pointer_to_json(anchor.Pointer(rec: record_cid, key: pointer_key))
  let record_cid_text = v1.to_string(record_cid)
  fn(req: Request(BitArray), state: List(Request(BitArray))) {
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
        case served == record_cid_text {
          True -> #(
            Ok(response.Response(status: 200, headers: [], body: envelope)),
            [req, ..state],
          )
          False -> #(
            Ok(response.Response(status: 404, headers: [], body: <<>>)),
            [req, ..state],
          )
        }
      _, _ -> #(Ok(response.Response(status: 404, headers: [], body: <<>>)), [
        req,
        ..state
      ])
    }
  }
}

/// Every host a sandbox asked. (b) and (f) assert against this: the pin's
/// locator is the only anchor asked, and the hub is never asked at all.
fn hosts_asked(
  sandbox: sandbox.Sandbox(List(Request(BitArray))),
) -> List(String) {
  list.map(sandbox.network_state, fn(req: Request(BitArray)) { req.host })
}

fn offline_sandbox() -> sandbox.Sandbox(Nil) {
  sandbox.sandbox() |> sandbox.with_cwd("/project") |> sandbox.with_now(now)
}

// ---------------------------------------------------------------------------
// (a) trust pins a key, and signed records verify through it
// ---------------------------------------------------------------------------

pub fn trust_pins_a_key_and_signed_records_verify_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  // Before the ceremony: the name refuses. TOFU on first use is rejected
  // outright - a name with no pin does not resolve.
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  assert string.contains(reason, "TOFU")

  // The anchor's state: the genesis record, signed by kp.
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let sandbox =
    sandbox
    |> sandbox.with_network(
      anchor_responder(keyid(kp), genesis_cid, kp, genesis),
      [],
    )

  // The ceremony: pin the key at the locator.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "trusted math")
  assert string.contains(output, keyid(kp))
  assert string.contains(output, "https://anchor.test")

  // The resolution: the pin is the only key, the locator the only anchor.
  let assert #(sandbox.Returned(Ok(resolved)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  assert "math" == resolved.record.name
  assert v1.to_string(genesis_cid) == v1.to_string(resolved.cid)
  let assert resolver.FromAnchor = resolved.source

  // The caller's duties landed: the witness entry under the names
  // directory, and the record's canonical bytes under its CID.
  let assert Ok(names) =
    fs.read_directory(sandbox.file_system, "/project/.eyg/data/eyg/names")
  assert list.contains(names, "math.json")
  let assert Ok(canonical) = ns_record.canonical(genesis)
  let assert Ok(block) =
    fs.read_bits(
      sandbox.file_system,
      "/project/.eyg/data/eyg/record-blocks/" <> v1.to_string(genesis_cid),
    )
  assert bit_array.base16_encode(block) == bit_array.base16_encode(canonical)
}

// ---------------------------------------------------------------------------
// (b) a different key refuses by name, and never falls through
// ---------------------------------------------------------------------------

pub fn a_record_signed_by_a_different_key_refuses_by_name_and_never_falls_through_test() {
  let kp = fresh_keypair()
  let other = fresh_keypair()
  let sandbox = offline_sandbox()

  // The pin: kp's key.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The anchor serves a record signed by a different key: same name, same
  // shape, another signer - and the pointer names that other key.
  let genesis = genesis_record(kp)
  let fork =
    ns.Record(
      ..genesis,
      keys: ns.Keys(active: keyid(other), threshold: 1, next: None),
      gateways: [],
      domain: None,
    )
  let #(fork_cid, sandbox) = cid_of(fork, sandbox)
  let sandbox =
    sandbox
    |> sandbox.with_network(
      anchor_responder(keyid(other), fork_cid, other, fork),
      [],
    )

  // The refusal names the mismatch - the record, the pinned key, and the
  // stop: not through another anchor, not through the hub.
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  assert string.contains(reason, "key mismatch")
  assert string.contains(reason, keyid(kp))
  assert string.contains(reason, "not through the hub")

  // The resolver asked the one anchor the pin names - and nothing else. No
  // fall-through to the hub, no second anchor, no witness tier.
  let asked = hosts_asked(sandbox)
  let assert [] = list.filter(asked, fn(host) { host != "anchor.test" })
  assert asked != []
}

// ---------------------------------------------------------------------------
// (c) re-trust over a pinned key requires the explicit overwrite
// ---------------------------------------------------------------------------

pub fn re_trust_over_a_pinned_key_requires_force_test() {
  let kp = fresh_keypair()
  let other = fresh_keypair()
  let sandbox = offline_sandbox()

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // A second key over the same name, without --force: refused, naming the
  // pinned key. A pin is an overwrite target, never a silent one.
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    trust.add(
      add_request("math", other, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "already pinned")
  assert string.contains(reason, keyid(kp))
  assert string.contains(reason, "--force")

  // With --force naming the overwrite: the pin moves to the new key.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", other, "https://anchor.test", True),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // Proof the pin moved: an anchor still serving the ORIGINAL key now
  // refuses with a key mismatch - the pin names `other`, not kp.
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let sandbox =
    sandbox
    |> sandbox.with_network(
      anchor_responder(keyid(kp), genesis_cid, kp, genesis),
      [],
    )
  let assert #(sandbox.Returned(Error(reason)), _) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  assert string.contains(reason, "key mismatch")
}

// ---------------------------------------------------------------------------
// (d) the pin survives offline: config, not network state
// ---------------------------------------------------------------------------

pub fn pins_survive_offline_test() {
  let kp = fresh_keypair()
  // A sandbox with NO network responder at all: every effect below is a
  // file read or write. If any of them reached for the network, the sandbox
  // would have no answer for it.
  let sandbox = offline_sandbox()

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The pin is a file under the config directory, and it carries the key,
  // the locator and the time it was pinned.
  let assert Ok(text) =
    fs.read(sandbox.file_system, "/project/.eyg/config/eyg/trust/math.json")
  assert string.contains(text, keyid(kp))
  assert string.contains(text, "https://anchor.test")
  assert string.contains(text, "eyg/trust/1")

  // Listing reads the config directory - offline, and it names the pin.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.list(test_config()) |> sandbox.run(sandbox)
  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "math")
  assert string.contains(output, keyid(kp))

  // The export is one file, and it is the whole set.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.export(test_config(), "/pins.json") |> sandbox.run(sandbox)
  let assert Ok(exported) = fs.read(sandbox.file_system, "/pins.json")
  assert string.contains(exported, "eyg/trust-set/1")

  // A fresh machine imports the same file: one pin landed, under its own
  // config directory, with no network anywhere in sight.
  let fresh_config =
    config.Config(
      ..test_config(),
      dirs: os.Directories(
        config_dir: "/other/.eyg/config",
        cache_dir: "/other/.eyg/cache",
        data_dir: "/other/.eyg/data",
      ),
    )
  let assert #(sandbox.Returned(Ok(1)), sandbox) =
    trust.import_pins(fresh_config, "/pins.json", False)
    |> sandbox.run(sandbox)
  let assert Ok(_) =
    fs.read_bits(sandbox.file_system, "/other/.eyg/config/eyg/trust/math.json")
}

// ---------------------------------------------------------------------------
// (e) a record inside a bundle stays unkeyed
// ---------------------------------------------------------------------------

fn bundle_cid(bytes: BitArray) -> v1.Cid {
  cid.from_block(bytes, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(x) { x })
}

pub fn a_record_inside_a_bundle_stays_unkeyed_test() {
  // The bundle: one root block, no dependencies - a name that arrived
  // through a `.eygpkg`, not through a ceremony.
  let root = bundle_cid(bit_array.from_string("the root module"))
  let assert Ok(bytes) =
    bundle.build([root], [#(root, bit_array.from_string("the root module"), [])])
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
    |> sandbox.with_now(1234)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)

  // The record landed, and it is unkeyed: trust comes from the tier that
  // produced the record, never from the bundle's contents.
  let workflow = records.get(records.open(dirs()), "hello")
  let assert #(sandbox.Returned(Some(record)), _) =
    workflow |> sandbox.run(landed)
  assert v1.to_string(record.module) == v1.to_string(root)
  assert records.Unkeyed == record.trust

  // And no pin was born from it: the trust directory holds no key for the
  // name - the ceremony is the only way a pin comes to exist.
  let pins = case
    fs.read_directory(landed.file_system, "/project/.eyg/config/eyg/trust")
  {
    Error(_) -> []
    Ok(files) ->
      list.filter(files, fn(file) { string.ends_with(file, ".json") })
  }
  assert [] == pins
}

// ---------------------------------------------------------------------------
// (f) the pin stores the locator, and resolution uses it
// ---------------------------------------------------------------------------

pub fn the_ceremony_promotes_an_existing_record_to_keyed_test() {
  // M2 trust tiers, decision C: a record that arrived by `eyg add` stays
  // unkeyed until a ceremony confirms it. The pin lands first; then the
  // local record rises to `keyed` - same module, same landing time - and
  // the summary says so.
  let kp = fresh_keypair()
  let root = bundle_cid(bit_array.from_string("the root module"))
  let assert Ok(bytes) =
    bundle.build([root], [#(root, bit_array.from_string("the root module"), [])])
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
    |> sandbox.with_now(1234)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Ok(0)), trusted) =
    trust.add(
      add_request("hello", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(landed)
  let output = string.join(trusted.stdout, "\n")
  assert string.contains(output, "rose to keyed")

  let workflow = records.get(records.open(dirs()), "hello")
  let assert #(sandbox.Returned(Some(record)), _) =
    workflow |> sandbox.run(trusted)
  assert v1.to_string(record.module) == v1.to_string(root)
  assert records.Keyed == record.trust
}

pub fn the_ceremony_invents_no_record_test() {
  // A pin for a name with no local record: the pin lands, the registry
  // stays as it was - the ceremony pins a key, it does not invent a
  // record, and the summary says nothing about one.
  let kp = fresh_keypair()
  let sandbox = sandbox.sandbox() |> sandbox.with_now(1234)
  let assert #(sandbox.Returned(Ok(0)), trusted) =
    trust.add(
      add_request("nowhere", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let output = string.join(trusted.stdout, "\n")
  assert !string.contains(output, "rose to keyed")
  let workflow = records.get(records.open(dirs()), "nowhere")
  let assert #(sandbox.Returned(None), _) = workflow |> sandbox.run(trusted)
}

pub fn a_promotion_never_demotes_a_higher_level_test() {
  // A record already above `unkeyed` stands: the promotion writes `keyed`
  // only where the record is unkeyed, the landing time is untouched, and
  // the summary stays silent.
  let kp = fresh_keypair()
  let seeded =
    records.Record(
      name: "hello",
      module: cid(7),
      trust: records.Keyed,
      added_at: 99,
    )
  let seed = records.put(records.open(dirs()), seeded)
  let assert #(sandbox.Returned(Ok(Nil)), seeded_sandbox) =
    seed |> sandbox.run(sandbox.sandbox())
  let assert #(sandbox.Returned(Ok(0)), trusted) =
    trust.add(
      add_request("hello", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(seeded_sandbox)
  let output = string.join(trusted.stdout, "\n")
  assert !string.contains(output, "rose to keyed")
  let workflow = records.get(records.open(dirs()), "hello")
  let assert #(sandbox.Returned(Some(record)), _) =
    workflow |> sandbox.run(trusted)
  assert records.Keyed == record.trust
  assert record.added_at == 99
}

pub fn the_pin_stores_the_locator_and_resolution_uses_it_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The pin file stores the locator alongside the key: a hash alone is not
  // enough, the update path re-resolves through the locator.
  let assert Ok(text) =
    fs.read(sandbox.file_system, "/project/.eyg/config/eyg/trust/math.json")
  assert string.contains(text, "\"from\":\"https://anchor.test\"")

  // The anchor serves the record the pin's key signed.
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let sandbox =
    sandbox
    |> sandbox.with_network(
      anchor_responder(keyid(kp), genesis_cid, kp, genesis),
      [],
    )
  let assert #(sandbox.Returned(Ok(_)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)

  // Resolution asked the stored locator - and nothing else.
  let asked = hosts_asked(sandbox)
  let assert [] = list.filter(asked, fn(host) { host != "anchor.test" })
  assert asked != []
}

// ---------------------------------------------------------------------------
// (g) export/import round-trips a pin set, no hand-editing
// ---------------------------------------------------------------------------

pub fn export_import_round_trips_a_pin_set_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  // Machine A: the ceremony, then the export.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.export(test_config(), "/pins.json") |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(exported)), sandbox) =
    system.read_file("/pins.json") |> sandbox.run(sandbox)

  // The genesis the anchor will serve, computed on machine A.
  let genesis = genesis_record(kp)
  let #(genesis_cid, _) = cid_of(genesis, sandbox)
  let responder = anchor_responder(keyid(kp), genesis_cid, kp, genesis)

  // Machine B: a fresh config that has never seen the key. The exported
  // file lands as-is - no hand-editing - and the imported pin resolves the
  // name through the stored locator, end to end.
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_file_bits("/pins.json", bit_array.from_string(exported))
    |> sandbox.with_network(responder, [])
  let assert #(sandbox.Returned(Ok(1)), sandbox) =
    trust.import_pins(test_config(), "/pins.json", False)
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(resolved)), _) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  assert "math" == resolved.record.name
  assert v1.to_string(genesis_cid) == v1.to_string(resolved.cid)
}

// ---------------------------------------------------------------------------
// (h) the anchor kind on the pin (roadmap resolution 10): recorded where the
// ceremony sees it, additive on read, refused outside the vocabulary
// ---------------------------------------------------------------------------

fn kind_request(
  name: String,
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  from: String,
  anchor_kind: Option(String),
) -> trust.Request {
  trust.Request(
    name:,
    public_key_text: hex_public_key(kp),
    from:,
    force: False,
    anchor_kind:,
  )
}

pub fn the_ceremony_records_the_anchor_kind_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      kind_request("math", kp, "https://anchor.test", Some("well-known")),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The pin file carries the kind beside the key and the locator.
  let assert Ok(text) =
    fs.read(sandbox.file_system, "/project/.eyg/config/eyg/trust/math.json")
  assert string.contains(text, "\"anchor_kind\":\"well-known\"")

  // The ceremony says it, and the list names it.
  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "directory: well-known")
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.list(test_config()) |> sandbox.run(sandbox)
  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "directory well-known")
}

pub fn a_v1_pin_records_no_kind_and_lists_exactly_as_before_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // No kind named: no field. The v1 pin stays a v1 pin on disk.
  let assert Ok(text) =
    fs.read(sandbox.file_system, "/project/.eyg/config/eyg/trust/math.json")
  assert !string.contains(text, "anchor_kind")
  // The summary names no directory kind. (The locator itself is
  // "anchor.test" - the assertion is on the `directory:` line, not the word.)
  let output = string.join(sandbox.stdout, "\n")
  assert !string.contains(output, "directory:")

  // And it still resolves through its locator, end to end.
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let sandbox =
    sandbox
    |> sandbox.with_network(
      anchor_responder(keyid(kp), genesis_cid, kp, genesis),
      [],
    )
  let assert #(sandbox.Returned(Ok(_)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  let asked = hosts_asked(sandbox)
  let assert [] = list.filter(asked, fn(host) { host != "anchor.test" })
}

pub fn a_kind_outside_the_vocabulary_refuses_and_writes_nothing_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  let assert #(sandbox.Returned(Error(reason)), _sandbox) =
    trust.add(
      kind_request("math", kp, "https://anchor.test", Some("bogus")),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "not one of dns-txt, well-known, git")

  // The refusal wrote no pin: the name is unpinned, not pinned wrong.
  let assert Error(_) =
    fs.read(sandbox.file_system, "/project/.eyg/config/eyg/trust/math.json")
}

pub fn the_unspecified_spelling_is_refused_at_the_ceremony_test() {
  // "unspecified" is the ABSENCE of a kind - a v1 pin's spelling on read.
  // A ceremony that names it is refused: omit the flag instead.
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  let assert #(sandbox.Returned(Error(reason)), _sandbox) =
    trust.add(
      kind_request("math", kp, "https://anchor.test", Some("unspecified")),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "absence of a kind")
}

pub fn export_import_carries_the_kind_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      kind_request("math", kp, "https://anchor.test", Some("git")),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.export(test_config(), "/pins.json") |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(exported)), sandbox) =
    system.read_file("/pins.json") |> sandbox.run(sandbox)
  assert string.contains(exported, "\"anchor_kind\":\"git\"")

  // A fresh machine imports the set: the kind lands with it.
  let fresh_config =
    config.Config(
      ..test_config(),
      dirs: os.Directories(
        config_dir: "/other/.eyg/config",
        cache_dir: "/other/.eyg/cache",
        data_dir: "/other/.eyg/data",
      ),
    )
  let assert #(sandbox.Returned(Ok(1)), sandbox) =
    trust.import_pins(fresh_config, "/pins.json", False)
    |> sandbox.run(sandbox)
  let assert Ok(text) =
    fs.read(sandbox.file_system, "/other/.eyg/config/eyg/trust/math.json")
  assert string.contains(text, "\"anchor_kind\":\"git\"")
}

pub fn the_unspecified_spelling_reads_as_no_kind_test() {
  // The reader's leniency: a pin set that spells the kind "unspecified"
  // imports as pins with no kind recorded - the v1 reading - and resolves
  // through its locator as always.
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      kind_request("math", kp, "https://anchor.test", Some("well-known")),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.export(test_config(), "/pins.json") |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(exported)), sandbox) =
    system.read_file("/pins.json") |> sandbox.run(sandbox)
  let downgraded =
    string.replace(
      in: exported,
      each: "\"anchor_kind\":\"well-known\"",
      with: "\"anchor_kind\":\"unspecified\"",
    )

  let genesis = genesis_record(kp)
  let #(genesis_cid, _) = cid_of(genesis, sandbox)
  let responder = anchor_responder(keyid(kp), genesis_cid, kp, genesis)

  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_file_bits("/pins.json", bit_array.from_string(downgraded))
    |> sandbox.with_network(responder, [])
  let fresh_config =
    config.Config(
      ..test_config(),
      dirs: os.Directories(
        config_dir: "/project/.eyg/config",
        cache_dir: "/project/.eyg/cache",
        data_dir: "/project/.eyg/data",
      ),
    )
  let assert #(sandbox.Returned(Ok(1)), sandbox) =
    trust.import_pins(fresh_config, "/pins.json", False)
    |> sandbox.run(sandbox)

  // The imported pin records no kind...
  let assert Ok(text) =
    fs.read(sandbox.file_system, "/project/.eyg/config/eyg/trust/math.json")
  assert !string.contains(text, "anchor_kind")

  // ...and still resolves through its locator, end to end.
  let assert #(sandbox.Returned(Ok(_)), _sandbox) =
    trust.resolve(fresh_config, "math") |> sandbox.run(sandbox)
}

// ---------------------------------------------------------------------------
// (i) the seq high-water rides the pin (T18): a v1 pin carries none, the
//     resolver raises it lazily where it sees records, and a rollback is
//     caught against the trust file - not against the cache, the hint store
//     that wiping the config dir must never break protection of.
// ---------------------------------------------------------------------------

pub fn a_v1_pin_carries_no_high_water_and_resolution_raises_it_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  // The ceremony: pin the key. The pin file is a v1 pin: no high-water.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert Ok(pin_text) =
    fs.read(sandbox.file_system, "/project/.eyg/config/eyg/trust/math.json")
  assert !string.contains(pin_text, "seq_high_water")

  // The anchor serves the genesis record, seq 1.
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let sandbox =
    sandbox
    |> sandbox.with_network(
      anchor_responder(keyid(kp), genesis_cid, kp, genesis),
      [],
    )

  // Resolution succeeds exactly as it did before the field existed...
  let assert #(sandbox.Returned(Ok(resolved)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  let assert 1 = resolved.record.seq

  // ...and the lazy collection raises the pin's high-water to the seq the
  // resolver saw: the pin file now carries it. The protection lives in the
  // config the user pinned deliberately, not in the cache.
  let assert Ok(pin_text) =
    fs.read(sandbox.file_system, "/project/.eyg/config/eyg/trust/math.json")
  assert string.contains(pin_text, "\"seq_high_water\":1")
}

pub fn the_high_water_rides_the_export_and_a_rollback_below_it_refuses_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()

  // Pin, then resolve a genesis and a transition: the high-water collects
  // to the seq the resolver last saw - 2.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let transition =
    ns.Record(
      ..genesis,
      seq: 2,
      prev: Some(genesis_cid),
      releases: dict.from_list([
        #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
        #("2.0.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
      ]),
      latest: "2.0.0",
    )
  let #(transition_cid, sandbox) = cid_of(transition, sandbox)
  let sandbox =
    sandbox
    |> sandbox.with_network(
      anchor_responder(keyid(kp), genesis_cid, kp, genesis),
      [],
    )
  let assert #(sandbox.Returned(Ok(_)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  let sandbox =
    sandbox
    |> sandbox.with_network(
      anchor_responder(keyid(kp), transition_cid, kp, transition),
      [],
    )
  let assert #(sandbox.Returned(Ok(_)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)

  // The export carries the water with the rest of the pin.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.export(test_config(), "/pins.json") |> sandbox.run(sandbox)
  let assert Ok(exported) = fs.read(sandbox.file_system, "/pins.json")
  assert string.contains(exported, "\"seq_high_water\":2")

  // A fresh machine imports the set - the water rides in - and the anchor
  // now serves the genesis record again, seq 1: below the pinned water.
  // This config has no cache at all, so the refusal can only be the trust
  // file's: a rollback against what the pin saw, named with both seqs.
  let fresh_sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_file_bits("/pins.json", bit_array.from_string(exported))
    |> sandbox.with_network(
      anchor_responder(keyid(kp), genesis_cid, kp, genesis),
      [],
    )
  let assert #(sandbox.Returned(Ok(1)), fresh_sandbox) =
    trust.import_pins(test_config(), "/pins.json", False)
    |> sandbox.run(fresh_sandbox)
  let assert #(sandbox.Returned(Error(reason)), _) =
    trust.resolve(test_config(), "math") |> sandbox.run(fresh_sandbox)
  assert string.contains(reason, "is at seq 1")
  assert string.contains(reason, "below the pinned high-water 2")
  assert string.contains(reason, "rollback against the trust file")
}

pub fn stale_rollback_refusal_names_the_condition_test() {
  // F39: the resolver's stale refusal names the condition that fired, not
  // just the family - seen seq and offered seq, both.
  let text =
    trust.class_text(
      ns_errors.Stale(Some(ns_errors.Rollback(seen: 2, offered: 1))),
    )
  assert string.contains(text, "seen seq 2")
  assert string.contains(text, "offered seq 1")
  assert string.contains(text, "rollback against what was seen before")
  // The class alone keeps the documented family wording.
  assert trust.class_text(ns_errors.Stale(None))
    == "the record is stale: expired, rolled back, or forked against what was seen before"
  // Every named condition renders, and none falls back to the family line.
  assert string.contains(
    trust.class_text(ns_errors.Stale(Some(ns_errors.Expired))),
    "expiry has passed",
  )
  assert string.contains(
    trust.class_text(ns_errors.Stale(Some(ns_errors.Fork))),
    "two records at the same seq",
  )
  assert string.contains(
    trust.class_text(ns_errors.Stale(Some(ns_errors.TokenFork))),
    "different CID than before",
  )
  assert string.contains(
    trust.class_text(ns_errors.Stale(Some(ns_errors.BrokenChain))),
    "does not name the predecessor",
  )
}

pub fn pin_contradicting_local_record_refuses_test() {
  let kp = fresh_keypair()
  let #(other_private, other_public) = eddsa.generate_key_pair(eddsa.Ed25519)
  let other =
    keypair.Keypair(
      key_id: "mallory",
      private_key: other_private,
      public_key: other_public,
    )
  let sandbox = offline_sandbox()
  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let sandbox =
    sandbox
    |> sandbox.with_file_bits(
      "/project/.eyg/data/eyg/name-records/math/"
        <> v1.to_string(genesis_cid)
        <> ".cbor",
      envelope_of(genesis, kp),
    )
  // Pinning a key the local record does not name refuses, naming the
  // record's active key; pinning the active key still works.
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    trust.add(
      add_request("math", other, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, keyid(kp))
  let assert #(sandbox.Returned(Ok(0)), _sandbox) =
    trust.add(
      add_request("math", kp, "https://anchor.test", False),
      test_config(),
    )
    |> sandbox.run(sandbox)
}

// ---------------------------------------------------------------------------
// the pin's anchor kind picks the ladder track on re-resolution
// ---------------------------------------------------------------------------

fn doh_txt_value(pointer_json: String) -> String {
  let escaped = string.replace(in: pointer_json, each: "\\", with: "\\\\")
  string.replace(in: escaped, each: "\"", with: "\\\"")
  |> fn(escaped) { "\"" <> escaped <> "\"" }
}

fn doh_body(txt: String) -> BitArray {
  bit_array.from_string(
    json.to_string(
      json.object([
        #("Status", json.int(0)),
        #(
          "Answer",
          json.array(
            from: [
              json.object([
                #("name", json.string("_eyg.math.")),
                #("type", json.int(16)),
                #("TTL", json.int(300)),
                #("data", json.string(txt)),
              ]),
            ],
            of: fn(x) { x },
          ),
        ),
      ]),
    ),
  )
}

pub fn a_dns_txt_pin_resolves_pointer_over_doh_and_bytes_over_the_mirrors_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      kind_request("math", kp, "https://doh.test", Some("dns-txt")),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let pointer_json =
    anchor.pointer_to_json(anchor.Pointer(rec: genesis_cid, key: keyid(kp)))
  let envelope = envelope_of(genesis, kp)
  let record_cid_text = v1.to_string(genesis_cid)
  let responder = fn(req: Request(BitArray), state: List(Request(BitArray))) {
    case req.host, req.method, req.path {
      "doh.test", http.Get, _ ->
        case string.contains(req.path, dns_anchor.query_path("math")) {
          True -> #(
            Ok(response.Response(
              status: 200,
              headers: [],
              body: doh_body(doh_txt_value(pointer_json)),
            )),
            [req, ..state],
          )
          False -> #(
            Ok(response.Response(status: 404, headers: [], body: <<>>)),
            [req, ..state],
          )
        }
      "hub.test", http.Get, "/records/" <> served ->
        case served == record_cid_text {
          True -> #(
            Ok(response.Response(status: 200, headers: [], body: envelope)),
            [req, ..state],
          )
          False -> #(
            Ok(response.Response(status: 404, headers: [], body: <<>>)),
            [req, ..state],
          )
        }
      _, _, _ -> #(Ok(response.Response(status: 404, headers: [], body: <<>>)), [
        req,
        ..state
      ])
    }
  }
  let sandbox = sandbox |> sandbox.with_network(responder, [])
  let assert #(sandbox.Returned(Ok(resolved)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  assert "math" == resolved.record.name
  assert v1.to_string(genesis_cid) == v1.to_string(resolved.cid)
  // The pointer came from DoH first; the bytes came from the configured
  // origin as a byte mirror only - the hub never serves a pointer.
  let asked = hosts_asked(sandbox)
  let assert ["doh.test", ..] = list.reverse(asked)
  assert list.contains(asked, "hub.test")
}

pub fn a_well_known_pin_resolves_from_the_well_known_prefix_test() {
  let kp = fresh_keypair()
  let sandbox = offline_sandbox()
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      kind_request("math", kp, "https://well.test", Some("well-known")),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let genesis = genesis_record(kp)
  let #(genesis_cid, sandbox) = cid_of(genesis, sandbox)
  let pointer_json =
    anchor.pointer_to_json(anchor.Pointer(rec: genesis_cid, key: keyid(kp)))
  let envelope = envelope_of(genesis, kp)
  let record_cid_text = v1.to_string(genesis_cid)
  let responder = fn(req: Request(BitArray), state: List(Request(BitArray))) {
    case req.host, req.method, req.path {
      "well.test", http.Get, "/.well-known/eyg/math" -> #(
        Ok(response.Response(
          status: 200,
          headers: [#("content-type", "application/json")],
          body: bit_array.from_string(pointer_json),
        )),
        [req, ..state],
      )
      "well.test", http.Get, "/.well-known/eyg/records/" <> served ->
        case served == record_cid_text {
          True -> #(
            Ok(response.Response(status: 200, headers: [], body: envelope)),
            [req, ..state],
          )
          False -> #(
            Ok(response.Response(status: 404, headers: [], body: <<>>)),
            [req, ..state],
          )
        }
      _, _, _ -> #(Ok(response.Response(status: 404, headers: [], body: <<>>)), [
        req,
        ..state
      ])
    }
  }
  let sandbox = sandbox |> sandbox.with_network(responder, [])
  let assert #(sandbox.Returned(Ok(resolved)), sandbox) =
    trust.resolve(test_config(), "math") |> sandbox.run(sandbox)
  assert "math" == resolved.record.name
  assert v1.to_string(genesis_cid) == v1.to_string(resolved.cid)
  let asked = hosts_asked(sandbox)
  let assert [] = list.filter(asked, fn(host) { host != "well.test" })
}
