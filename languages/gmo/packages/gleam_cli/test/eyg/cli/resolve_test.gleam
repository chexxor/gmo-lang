//// The first-contact ceremony, one contract per test:
////
//// (a) the fingerprint form resolves: the key is fetched from the
////     well-known key transport, its hash is checked against the
////     fingerprint AND the pointer, the record verifies, and pin +
////     record + module land;
//// (b) the direct-key form works as the alternative;
//// (c) a wrong fingerprint is a named refusal and pins nothing;
//// (d) a served key that hashes elsewhere is a named refusal and pins
////     nothing - the wire did not say the truth;
//// (e) no key material, both forms at once, a missing anchor, a bad
////     anchor and a bad name are each a named refusal;
//// (f) an existing pin is never overwritten without --force, and is with.
////
//// Every fetch precedes every write, so the refusals below leave the
//// filesystem untouched - the tests assert that by reading the trust
//// directory back.

import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/resolve
import eyg/cli/trust
import eyg/ir/dag_json
import gleam/bit_array
import gleam/crypto
import gleam/dict
import gleam/http
import gleam/http/request.{type Request}
import gleam/http/response
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import kryptos/eddsa
import loam/anchor
import loam/ns
import loam/ns_record
import loam/os
import loam/sandbox
import loam/sandbox/fs
import loam/store
import loam/system
import midas/effect
import multiformats/cid/v1
import ogre/origin
import touch_grass/source
import untethered/keypair

const now = 1_734_336_000_000

// ---------------------------------------------------------------------------
// fixtures
// ---------------------------------------------------------------------------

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

/// The key id the record tier derives - spelled out here, as in
/// trust_test, so the tests name the fingerprint independently of the
/// code that computes it.
fn keyid(kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey)) -> String {
  bit_array.base16_encode(crypto.hash(
    crypto.Sha256,
    eddsa.public_key_to_bytes(kp.public_key),
  ))
}

fn hex_public_key(
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> String {
  bit_array.base16_encode(eddsa.public_key_to_bytes(kp.public_key))
}

/// The bytes a module written as this source hashes to.
fn module_bytes(code: String) -> #(BitArray, v1.Cid) {
  let assert Ok(parsed) = source.parse(code, source.Inline)
  let bytes = dag_json.to_block(parsed)
  let workflow = {
    use calculated <- system.then(store.cid_of_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(calculation), _) =
    workflow |> sandbox.run(sandbox.sandbox())
  let assert Ok(cid) = calculation
  #(bytes, cid)
}

fn record_cid_of(record: ns.Record) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(record))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    workflow |> sandbox.run(sandbox.sandbox())
  calculated
}

/// The canonical bytes the record store carries.
fn canonical_of(record: ns.Record) -> BitArray {
  let assert Ok(canonical) = ns_record.canonical(record)
  canonical
}

fn envelope_of(
  record: ns.Record,
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> BitArray {
  let assert Ok(signature) = ns_record.sign(record, kp.private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])
  envelope
}

/// A record for `hello` over the given releases: one name, one key, no
/// predecessor, issued at `now`.
fn hello_record(
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  releases: List(#(String, ns.ReleaseEntry)),
  latest: String,
) -> ns.Record {
  ns.Record(
    spec: ns.spec,
    name: "hello",
    seq: 1,
    prev: None,
    issued: now,
    expires: None,
    releases: dict.from_list(releases),
    latest:,
    keys: ns.Keys(active: keyid(kp), threshold: 1, next: None),
    gateways: [],
    domain: None,
  )
}

/// The directory the tests drive: an empty project, the network answering
/// the ceremony's four fetches.
fn project() -> sandbox.Sandbox(Nil) {
  sandbox.sandbox()
  |> sandbox.with_cwd("/project")
  |> sandbox.with_now(now)
}

/// The fixture web: the pointer at `/_eyg/<name>` (what the ceremony and
/// the ladder both fetch), the key at the well-known key path, the record
/// bytes at `/records/<cid>`, and the module at the well-known module
/// path. The state accumulates every request asked, so a test can prove
/// the ladder climbed.
fn responder(
  _name: String,
  signer: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  record: ns.Record,
  record_cid: v1.Cid,
  modules: List(#(v1.Cid, BitArray)),
) -> fn(Request(BitArray), List(Request(BitArray))) ->
  #(
    Result(response.Response(BitArray), effect.FetchError),
    List(Request(BitArray)),
  ) {
  let envelope = envelope_of(record, signer)
  let pointer_json =
    anchor.pointer_to_json(anchor.Pointer(rec: record_cid, key: keyid(signer)))
  let record_cid_text = v1.to_string(record_cid)
  let served_key = hex_public_key(signer)
  let modules_table =
    list.fold(modules, dict.new(), fn(table, pair) {
      dict.insert(table, v1.to_string(pair.0), pair.1)
    })
  fn(req: Request(BitArray), state: List(Request(BitArray))) {
    case req.method, req.path {
      http.Get, "/_eyg/" <> _ -> #(
        Ok(response.Response(
          status: 200,
          headers: [],
          body: bit_array.from_string(pointer_json),
        )),
        [req, ..state],
      )
      http.Get, "/.well-known/eyg/keys/" <> served_key_id ->
        case served_key_id == keyid(signer) {
          True -> #(
            Ok(response.Response(
              status: 200,
              headers: [],
              body: bit_array.from_string(served_key),
            )),
            [req, ..state],
          )
          False -> #(
            Ok(response.Response(status: 404, headers: [], body: <<>>)),
            [req, ..state],
          )
        }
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
      http.Get, "/.well-known/eyg/modules/" <> module_cid ->
        case dict.get(modules_table, module_cid) {
          Ok(bytes) -> #(
            Ok(response.Response(status: 200, headers: [], body: bytes)),
            [req, ..state],
          )
          Error(Nil) -> #(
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

fn resolve_request(
  name: String,
  anchor: Option(String),
  fingerprint: Option(String),
  key: Option(String),
  force: Bool,
) -> resolve.Request {
  resolve.Request(name:, anchor:, fingerprint:, public_key_text: key, force:)
}

/// The pin the ceremony writes, read back through the trust module.
fn pin_after(sandbox: sandbox.Sandbox(a), name: String) -> Option(trust.Pin) {
  let workflow = {
    use pin <- system.then(trust.read_pin(dirs(), name))
    system.Done(pin)
  }
  let assert #(sandbox.Returned(pin), _) = workflow |> sandbox.run(sandbox)
  pin
}

// ---------------------------------------------------------------------------
// (a) the fingerprint form resolves and lands pin, record and module
// ---------------------------------------------------------------------------

pub fn the_fingerprint_form_resolves_and_lands_everything_test() {
  let kp = fresh_keypair()
  let #(module, module_cid) = module_bytes("\"hello\"")

  let record =
    hello_record(
      kp,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    project()
    |> sandbox.with_network(
      responder("hello", kp, record, record_cid, [#(module_cid, module)]),
      [],
    )

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(kp)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The summary tells the subscriber what landed and what the pin promises.
  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "resolved hello")
  assert string.contains(output, v1.to_string(record_cid))
  assert string.contains(output, keyid(kp))
  assert string.contains(output, v1.to_string(module_cid))
  assert string.contains(output, "landed in the store")

  // The pin: the key the record verified against, the locator, and the
  // seq high-water the record was seen at.
  let assert Some(pin) = pin_after(sandbox, "hello")
  assert pin.keyid == keyid(kp)
  assert pin.from == "https://anchor.test"
  assert pin.seq_high_water == Some(1)

  // The record landed under its CID, the module under its own.
  let assert Ok(record_bytes) =
    fs.read_bits(
      sandbox.file_system,
      "/project/.eyg/data/eyg/record-blocks/" <> v1.to_string(record_cid),
    )
  assert bit_array.base16_encode(record_bytes)
    == bit_array.base16_encode(canonical_of(record))
  let assert Ok(stored_module) =
    fs.read_bits(
      sandbox.file_system,
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(module_cid),
    )
  assert bit_array.base16_encode(stored_module)
    == bit_array.base16_encode(module)
}

// ---------------------------------------------------------------------------
// (b) the direct-key form works as the alternative
// ---------------------------------------------------------------------------

pub fn the_direct_key_form_resolves_test() {
  let kp = fresh_keypair()
  let #(module, module_cid) = module_bytes("\"hello\"")

  let record =
    hello_record(
      kp,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    project()
    |> sandbox.with_network(
      responder("hello", kp, record, record_cid, [#(module_cid, module)]),
      [],
    )

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        None,
        Some(hex_public_key(kp)),
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert Some(pin) = pin_after(sandbox, "hello")
  assert pin.keyid == keyid(kp)
  assert pin.seq_high_water == Some(1)
}

// ---------------------------------------------------------------------------
// (c) a wrong fingerprint is a named refusal and pins nothing
// ---------------------------------------------------------------------------

pub fn a_wrong_fingerprint_is_a_named_refusal_and_pins_nothing_test() {
  let kp = fresh_keypair()
  let other = fresh_keypair()
  let #(module, module_cid) = module_bytes("\"hello\"")

  let record =
    hello_record(
      kp,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    project()
    |> sandbox.with_network(
      responder("hello", kp, record, record_cid, [#(module_cid, module)]),
      [],
    )

  // The subscriber was told a fingerprint that is not the pointer's.
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(other)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "names key " <> keyid(kp))
  assert string.contains(reason, "nothing is pinned")

  // Nothing landed: no pin, no record, no module.
  assert pin_after(sandbox, "hello") == None
  let assert Error(_) =
    fs.read_bits(
      sandbox.file_system,
      "/project/.eyg/data/eyg/record-blocks/" <> v1.to_string(record_cid),
    )
  let assert Error(_) =
    fs.read_bits(
      sandbox.file_system,
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(module_cid),
    )
}

// ---------------------------------------------------------------------------
// (d) a served key that hashes elsewhere is a named refusal
// ---------------------------------------------------------------------------

pub fn a_served_key_that_hashes_elsewhere_is_a_named_refusal_test() {
  let kp = fresh_keypair()
  let impostor = fresh_keypair()
  let #(_module, module_cid) = module_bytes("\"hello\"")

  let record =
    hello_record(
      kp,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  // The pointer names kp's key and the subscriber was told that
  // fingerprint - but the wire serves the impostor's key, which hashes
  // elsewhere. The hash check is the only thing that catches this.
  let sandbox =
    project()
    |> sandbox.with_network(
      responder_impostor_key(kp, impostor, record, record_cid),
      [],
    )

  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(kp)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "did not say the truth")
  assert string.contains(reason, "nothing is pinned")
  assert pin_after(sandbox, "hello") == None
}

/// The fixture web whose key endpoint serves a key other than the one the
/// pointer names.
fn responder_impostor_key(
  signer: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  impostor: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  record: ns.Record,
  record_cid: v1.Cid,
) -> fn(Request(BitArray), List(Request(BitArray))) ->
  #(
    Result(response.Response(BitArray), effect.FetchError),
    List(Request(BitArray)),
  ) {
  let envelope = envelope_of(record, signer)
  let pointer_json =
    anchor.pointer_to_json(anchor.Pointer(rec: record_cid, key: keyid(signer)))
  let impostor_key = hex_public_key(impostor)
  fn(req: Request(BitArray), state: List(Request(BitArray))) {
    case req.method, req.path {
      http.Get, "/_eyg/" <> _ -> #(
        Ok(response.Response(
          status: 200,
          headers: [],
          body: bit_array.from_string(pointer_json),
        )),
        [req, ..state],
      )
      http.Get, "/.well-known/eyg/keys/" <> _ -> #(
        Ok(response.Response(
          status: 200,
          headers: [],
          body: bit_array.from_string(impostor_key),
        )),
        [req, ..state],
      )
      http.Get, "/records/" <> _ -> #(
        Ok(response.Response(status: 200, headers: [], body: envelope)),
        [req, ..state],
      )
      _, _ -> #(Ok(response.Response(status: 404, headers: [], body: <<>>)), [
        req,
        ..state
      ])
    }
  }
}

// ---------------------------------------------------------------------------
// (e) the usage refusals: each named, each pinning nothing
// ---------------------------------------------------------------------------

pub fn a_name_without_key_material_is_a_usage_refusal_test() {
  let sandbox = project()
  let assert #(sandbox.Returned(Error(reason)), _) =
    resolve.execute(
      resolve_request("hello", Some("https://anchor.test"), None, None, False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "--fingerprint")
  assert string.contains(reason, "--key")
  assert string.contains(reason, "never taken from the config file")
  assert pin_after(sandbox, "hello") == None
}

pub fn both_key_forms_at_once_is_a_refusal_test() {
  let kp = fresh_keypair()
  let sandbox = project()
  let assert #(sandbox.Returned(Error(reason)), _) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(kp)),
        Some(hex_public_key(kp)),
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "alternatives")
  assert pin_after(sandbox, "hello") == None
}

pub fn a_missing_directory_is_a_refusal_test() {
  let kp = fresh_keypair()
  let sandbox = project()
  let assert #(sandbox.Returned(Error(reason)), _) =
    resolve.execute(
      resolve_request("hello", None, Some(keyid(kp)), None, False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "--directory")
  assert string.contains(reason, "eyg config set origin https://eyg.run")
  assert pin_after(sandbox, "hello") == None
}

pub fn a_bad_anchor_is_a_refusal_test() {
  let kp = fresh_keypair()
  let sandbox = project()
  let assert #(sandbox.Returned(Error(reason)), _) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("not an origin"),
        Some(keyid(kp)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "is not an origin")
  assert pin_after(sandbox, "hello") == None
}

pub fn a_bad_name_is_a_refusal_test() {
  let kp = fresh_keypair()
  let sandbox = project()
  let assert #(sandbox.Returned(Error(reason)), _) =
    resolve.execute(
      resolve_request(
        "a/b",
        Some("https://anchor.test"),
        Some(keyid(kp)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "path separator")
  assert pin_after(sandbox, "hello") == None
}

// ---------------------------------------------------------------------------
// (f) an existing pin is never overwritten without --force
// ---------------------------------------------------------------------------

pub fn an_existing_pin_is_not_overwritten_without_force_test() {
  let kp = fresh_keypair()
  let other = fresh_keypair()
  let #(module, module_cid) = module_bytes("\"hello\"")

  let record =
    hello_record(
      kp,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    project()
    |> sandbox.with_network(
      responder("hello", kp, record, record_cid, [#(module_cid, module)]),
      [],
    )

  // A pin already exists, placed by hand: the ceremony refuses.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      trust.Request(
        name: "hello",
        public_key_text: hex_public_key(other),
        from: "https://other.test",
        force: False,
        anchor_kind: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(kp)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "already pinned")
  assert string.contains(reason, "--force")

  // The old pin stands: still the other key, still the other locator.
  let assert Some(pin) = pin_after(sandbox, "hello")
  assert pin.keyid == keyid(other)
  assert pin.from == "https://other.test"
}

pub fn force_overwrites_the_pin_test() {
  let kp = fresh_keypair()
  let other = fresh_keypair()
  let #(module, module_cid) = module_bytes("\"hello\"")

  let record =
    hello_record(
      kp,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    project()
    |> sandbox.with_network(
      responder("hello", kp, record, record_cid, [#(module_cid, module)]),
      [],
    )

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      trust.Request(
        name: "hello",
        public_key_text: hex_public_key(other),
        from: "https://other.test",
        force: False,
        anchor_kind: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(kp)),
        None,
        True,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The pin moved to the resolved key and locator.
  let assert Some(pin) = pin_after(sandbox, "hello")
  assert pin.keyid == keyid(kp)
  assert pin.from == "https://anchor.test"
  assert pin.seq_high_water == Some(1)
}
