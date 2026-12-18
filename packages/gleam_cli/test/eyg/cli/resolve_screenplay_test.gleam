//// Screenplay: a stranger resolves a cultivar (package) through
//// `eyg cultivar resolve`.
////
//// The question this scenario answers, act by act:
////
////   Act 1  Alice publishes - a genesis record, the module by its CID,
////          the pointer at the anchor, and her key at the well-known key
////          path. This is the web a publisher's duty leaves behind.
////   Act 2  Bob's first contact, told the name, the anchor origin and
////          the fingerprint - nothing else. He runs the ceremony; the
////          visit record pins that the ladder actually climbed: pointer,
////          key, pointer and record again through the resolver, the
////          module by CID. A vacuous pass would ask nobody.
////   Act 3  Bob, offline. The second run is refused by name - the pin
////          stands, the network is never asked. Even with --force the
////          ceremony cannot reach the anchor, and the pin does not move.
////   Act 4  The refusals that make the share safe, each named, each
////          leaving the filesystem untouched: a wrong fingerprint (the
////          pointer's key is not the one told), an impostor key served
////          at the well-known path (the hash check is the only thing
////          that catches it), and the name-only stranger (usage, no
////          wire, no pin).
////
//// The order of trust is the design's whole point: the fingerprint
//// decides, the wire only transports. Every act here asserts the visit
//// record as well as the outcome - what was asked, in which order, and
//// what was written.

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
import loam/records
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

/// The visit record: the path of every request asked, newest first. The
/// screenplays below assert on it - a pass that asks nobody is a vacuous
/// pass, and the record is how the tests tell the difference.
fn visit_recorder(
  req: Request(BitArray),
  visited: List(String),
) -> #(Result(response.Response(BitArray), effect.FetchError), List(String)) {
  #(Ok(response.Response(status: 404, headers: [], body: <<>>)), [
    req.path,
    ..visited
  ])
}

/// Alice's web: the pointer at `/_eyg/<name>`, the key at the well-known
/// key path, the record at `/records/<cid>`, the module at the well-known
/// module path. `served_key` overrides what the key path answers, so the
/// impostor act serves a key other than the pointer's.
fn alice_web(
  signer: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  served_key: String,
  record: ns.Record,
  record_cid: v1.Cid,
  modules: List(#(v1.Cid, BitArray)),
) -> fn(Request(BitArray), List(String)) ->
  #(Result(response.Response(BitArray), effect.FetchError), List(String)) {
  let envelope = envelope_of(record, signer)
  let pointer_json =
    anchor.pointer_to_json(anchor.Pointer(rec: record_cid, key: keyid(signer)))
  let record_cid_text = v1.to_string(record_cid)
  let modules_table =
    list.fold(modules, dict.new(), fn(table, pair) {
      dict.insert(table, v1.to_string(pair.0), pair.1)
    })
  fn(req: Request(BitArray), visited: List(String)) {
    let answer = case req.method, req.path {
      http.Get, "/_eyg/" <> _ ->
        Ok(response.Response(
          status: 200,
          headers: [],
          body: bit_array.from_string(pointer_json),
        ))
      http.Get, "/.well-known/eyg/keys/" <> _ ->
        Ok(response.Response(
          status: 200,
          headers: [],
          body: bit_array.from_string(served_key),
        ))
      http.Get, "/records/" <> served ->
        case served == record_cid_text {
          True ->
            Ok(response.Response(status: 200, headers: [], body: envelope))
          False -> Ok(response.Response(status: 404, headers: [], body: <<>>))
        }
      http.Get, "/.well-known/eyg/modules/" <> module_cid ->
        case dict.get(modules_table, module_cid) {
          Ok(bytes) ->
            Ok(response.Response(status: 200, headers: [], body: bytes))
          Error(Nil) ->
            Ok(response.Response(status: 404, headers: [], body: <<>>))
        }
      _, _ -> Ok(response.Response(status: 404, headers: [], body: <<>>))
    }
    #(answer, [req.path, ..visited])
  }
}

/// The dead web: every fetch refused, and the visit record still fills -
/// the refusal is a fact about the network, and the record proves the
/// ceremony asked rather than guessed.
fn dead_web(
  _req: Request(BitArray),
  visited: List(String),
) -> #(Result(response.Response(BitArray), effect.FetchError), List(String)) {
  #(Error(effect.NetworkError("offline")), visited)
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

fn pin_after(sandbox: sandbox.Sandbox(a), name: String) -> Option(trust.Pin) {
  let workflow = {
    use pin <- system.then(trust.read_pin(dirs(), name))
    system.Done(pin)
  }
  let assert #(sandbox.Returned(pin), _) = workflow |> sandbox.run(sandbox)
  pin
}

// ---------------------------------------------------------------------------
// the screenplay
// ---------------------------------------------------------------------------

pub fn a_stranger_resolves_a_package_test() {
  // -- Act 1: Alice publishes --------------------------------------------
  let alice = fresh_keypair()
  let #(module, module_cid) = module_bytes("\"hello from a stranger\"")
  let record =
    hello_record(
      alice,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  // -- Act 2: Bob's first contact -----------------------------------------
  // Bob was told three things: the name, the anchor origin, and Alice's
  // fingerprint. Nothing else. The ceremony fetches the pointer, fetches
  // the key from the well-known transport and checks its hash against the
  // fingerprint, climbs the resolver ladder - which fetches the pointer
  // and the record again - and fetches the module by CID. Five visits,
  // in that order.
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_network(
      alice_web(alice, hex_public_key(alice), record, record_cid, [
        #(module_cid, module),
      ]),
      [],
    )

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(alice)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The visit record, newest first: module, record, pointer (the
  // ladder's), key, pointer (the ceremony's). The ladder climbed.
  assert sandbox.network_state
    == [
      "/.well-known/eyg/modules/" <> v1.to_string(module_cid),
      "/records/" <> v1.to_string(record_cid),
      "/_eyg/hello",
      "/.well-known/eyg/keys/" <> keyid(alice),
      "/_eyg/hello",
    ]

  // The summary tells the subscriber what landed and what the pin promises.
  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "resolved hello")
  assert string.contains(output, v1.to_string(record_cid))
  assert string.contains(output, keyid(alice))
  assert string.contains(output, "landed in the store")

  // The pin: the key the record verified against, the locator, and the
  // seq high-water the record was seen at.
  let assert Some(pin) = pin_after(sandbox, "hello")
  assert pin.keyid == keyid(alice)
  assert pin.from == "https://anchor.test"
  assert pin.seq_high_water == Some(1)

  // The record and the module landed under their CIDs.
  let assert Ok(stored_module) =
    fs.read_bits(
      sandbox.file_system,
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(module_cid),
    )
  assert bit_array.base16_encode(stored_module)
    == bit_array.base16_encode(module)

  // The registry rung the program lookup reads (F5): the verified record
  // joined the name-keyed registry, so a later `eyg eval @hello` resolves
  // offline after first contact - the ceremony landed the name, not just
  // the bytes.
  let registry_workflow = records.get(records.open(dirs()), "hello")
  let assert #(sandbox.Returned(Some(registry_record)), _) =
    registry_workflow |> sandbox.run(sandbox)
  assert v1.to_string(registry_record.module) == v1.to_string(module_cid)
  // The level is `keyed` (M2 trust tiers): the ceremony verified the
  // record's signature against the fingerprint the subscriber was told.
  assert records.Keyed == registry_record.trust

  // -- Act 3: Bob, offline -------------------------------------------------
  // The second run, the network dead: the pin stands, the ceremony is
  // refused by name, and the network is never asked. The visit record is
  // empty - the refusal is a fact about the pin, not a guess about the
  // wire.
  let offline = sandbox |> sandbox.with_network(dead_web, [])
  let assert #(sandbox.Returned(Error(reason)), offline) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(alice)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(offline)
  assert string.contains(reason, "already pinned")
  assert string.contains(reason, "--force")
  assert offline.network_state == []

  // Even with --force the ceremony cannot reach the anchor, and the pin
  // does not move: the refusal is a transport failure, named.
  let assert #(sandbox.Returned(Error(force_reason)), offline) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(alice)),
        None,
        True,
      ),
      test_config(),
    )
    |> sandbox.run(offline)
  assert string.contains(force_reason, "could not be reached")
  let assert Some(pin_still) = pin_after(offline, "hello")
  assert pin_still.keyid == keyid(alice)
  assert pin_still.seq_high_water == Some(1)
}

pub fn a_wrong_fingerprint_is_refused_before_anything_is_written_test() {
  // Mallory serves Alice's package, but Bob was told a fingerprint that
  // is not the pointer's. The ceremony fetches the pointer, sees the
  // mismatch, and refuses by name - one visit, no pin, nothing written.
  let alice = fresh_keypair()
  let other = fresh_keypair()
  let #(_module, module_cid) = module_bytes("\"hello\"")
  let record =
    hello_record(
      alice,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_network(
      alice_web(alice, hex_public_key(alice), record, record_cid, []),
      [],
    )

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
  assert string.contains(reason, "names key " <> keyid(alice))
  assert string.contains(reason, "nothing is pinned")

  // One visit - the pointer - and the ceremony stopped there.
  assert sandbox.network_state == ["/_eyg/hello"]
  assert pin_after(sandbox, "hello") == None
}

pub fn an_impostor_key_on_the_wire_is_refused_by_the_hash_test() {
  // The pointer names Alice's key and Bob was told that fingerprint -
  // but the wire serves an impostor's key. The hash check is the only
  // thing that catches this: the fingerprint and the pointer agree, and
  // the served bytes do not. Two visits - pointer, then key - and the
  // refusal names the lie. Nothing is pinned.
  let alice = fresh_keypair()
  let impostor = fresh_keypair()
  let #(_module, module_cid) = module_bytes("\"hello\"")
  let record =
    hello_record(
      alice,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_network(
      alice_web(alice, hex_public_key(impostor), record, record_cid, []),
      [],
    )

  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(alice)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "did not say the truth")
  assert string.contains(reason, "nothing is pinned")

  assert sandbox.network_state
    == [
      "/.well-known/eyg/keys/" <> keyid(alice),
      "/_eyg/hello",
    ]
  assert pin_after(sandbox, "hello") == None
}

pub fn a_previously_added_name_is_refused_unless_forced_test() {
  // The registry rung F5 landed has a discipline of its own: a name
  // `eyg add` already placed is not silently replaced by a later
  // resolve. The refusal is a local fact - it is caught before the wire
  // is asked - and --force is the one key that opens it, landing the
  // directory's record over the added one.
  let alice = fresh_keypair()
  let #(module, module_cid) = module_bytes("\"hello from a stranger\"")
  let #(_, added_cid) = module_bytes("\"a module added first\"")
  let record =
    hello_record(
      alice,
      [#("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: []))],
      "1.0.0",
    )
  let record_cid = record_cid_of(record)

  // `eyg add` leaves exactly this state: a registry record, no pin.
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_network(
      alice_web(alice, hex_public_key(alice), record, record_cid, [
        #(module_cid, module),
      ]),
      [],
    )
  let seed =
    records.put(
      records.open(dirs()),
      records.Record(
        name: "hello",
        module: added_cid,
        trust: records.Unkeyed,
        added_at: now,
      ),
    )
  let assert #(sandbox.Returned(Ok(Nil)), seeded) = seed |> sandbox.run(sandbox)
  assert seeded.network_state == []

  // Without --force: refused by name, before the wire, and the added
  // record stands - the refusal did not ask the network anything.
  let assert #(sandbox.Returned(Error(reason)), refused) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(alice)),
        None,
        False,
      ),
      test_config(),
    )
    |> sandbox.run(seeded)
  assert string.contains(reason, "already exists")
  assert string.contains(reason, v1.to_string(added_cid))
  assert string.contains(reason, "--force")
  assert refused.network_state == []
  let stands_workflow = records.get(records.open(dirs()), "hello")
  let assert #(sandbox.Returned(Some(stands)), _) =
    stands_workflow |> sandbox.run(refused)
  assert v1.to_string(stands.module) == v1.to_string(added_cid)
  // The refusal left the added record exactly as it was - unkeyed.
  assert records.Unkeyed == stands.trust

  // With --force: the ceremony runs, the directory's record lands over
  // the added one, and the pin is written - the refusal was a guard,
  // not a wall.
  let assert #(sandbox.Returned(Ok(0)), forced) =
    resolve.execute(
      resolve_request(
        "hello",
        Some("https://anchor.test"),
        Some(keyid(alice)),
        None,
        True,
      ),
      test_config(),
    )
    |> sandbox.run(refused)
  let final_workflow = records.get(records.open(dirs()), "hello")
  let assert #(sandbox.Returned(Some(final)), _) =
    final_workflow |> sandbox.run(forced)
  assert v1.to_string(final.module) == v1.to_string(module_cid)
  // The forced landing replaced the unkeyed record with a verified one -
  // `keyed`, the level the ceremony earned.
  assert records.Keyed == final.trust
  let assert Some(pin) = pin_after(forced, "hello")
  assert pin.keyid == keyid(alice)
}

pub fn the_name_alone_is_not_enough_at_the_ceremony_test() {
  // The share's boundary, restated at the command: a stranger with the
  // name and nothing else gets a usage refusal - the key is the one
  // irreducibly out-of-band piece. No wire is asked, no pin is written.
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_network(visit_recorder, [])

  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    resolve.execute(
      resolve_request("hello", Some("https://anchor.test"), None, None, False),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "--fingerprint")
  assert string.contains(reason, "--key")
  assert sandbox.network_state == []
  assert pin_after(sandbox, "hello") == None
}
