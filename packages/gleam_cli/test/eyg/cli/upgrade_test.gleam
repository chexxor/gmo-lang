//// W1 — `eyg upgrade`: the update path, end to end in the sandbox.
////
//// The plan's contracts, one test each:
////
//// (a) an upgrade within `accepts` succeeds and the lock pin changes to the
////     new CID - here in the all-pins form, with the record's `latest`
////     winning the pick over a higher-token survivor, and the release's
////     block fetched from the hub and landed under its name;
//// (b) a release whose `accepts` excludes the interface is refused by name
////     (`no-accepting-release`), naming the interface and the old pin, and
////     the lockfile is untouched;
//// (c) a program with a type error against the new pin refuses the write:
////     the diagnostics are the check's own and the lockfile is unchanged;
//// (d) an offline upgrade from a store-carried release works: the anchor is
////     unreachable, the witness tier answers the record, the report says
////     `as of <issued>`, and no fetch is made;
//// (e) when `latest` is excluded by the filter, the pick falls to the
////     highest surviving token (string order - tokens are opaque until the
////     M3.5 decision lands);
////
//// plus the interface-identity shapes (the pin's own `iface`, the `--iface`
//// supply, and the refusals when neither is there or the supply is not a
//// CID) and the no-lockfile refusal.
////
//// Every test runs under the sandbox's refused-network default unless it
//// names a responder - contract (e) of the task.

import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/report
import eyg/cli/trust
import eyg/cli/upgrade
import eyg/ir/dag_json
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
import loam/lock
import loam/ns
import loam/ns_record
import loam/os
import loam/sandbox
import loam/sandbox/fs
import loam/store
import loam/system
import midas/effect
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin
import touch_grass/source
import untethered/keypair

const now = 1_734_336_000_000

// ---------------------------------------------------------------------------
// fixtures
// ---------------------------------------------------------------------------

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

/// The key id the record tier derives - spelled out here, as in trust_test,
/// so the tests name the record's `keys.active` independently of the code.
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

/// The bytes a module written as this source hashes to - the same path
/// `eyg add` lands, so the store's verification runs on the real bytes.
fn module_bytes(code: String) -> #(BitArray, v1.Cid) {
  let assert Ok(parsed) = source.parse(code, source.Inline)
  let bytes = dag_json.to_block(parsed)
  let workflow = {
    use calculated <- system.then(store.cid_of_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(calculation), _) =
    sandbox.run(workflow, sandbox.sandbox())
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

fn lock_with(
  name: String,
  cid: v1.Cid,
  iface: Option(v1.Cid),
) -> lock.Lockfile {
  lock.Lockfile(
    entries: dict.from_list([
      #(name, lock.Entry(name: name, cid: cid, record: "local", iface:)),
    ]),
  )
}

/// The project the tests drive: `/project/main.eyg` references `@hello`, the
/// lockfile pins `hello`, and the store carries the given blocks.
fn project(
  program: String,
  locked: lock.Lockfile,
  blocks: List(#(v1.Cid, BitArray)),
) -> sandbox.Sandbox(Nil) {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_files([
      #("/project/main.eyg", program),
      #("/project/eyg.lock", lock.encode(locked) <> "\n"),
    ])
  list.fold(blocks, sandbox, fn(sb, pair) {
    sandbox.with_file_bits(
      sb,
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(pair.0),
      pair.1,
    )
  })
}

/// The combined responder: the anchor's pointer and record bytes (the pin's
/// locator), and the hub's module endpoint (the client's origin). Anything
/// else is a 404. The state accumulates every request asked.
fn responder(
  pointer_key: String,
  record_cid: v1.Cid,
  signer: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  record: ns.Record,
  modules: List(#(v1.Cid, BitArray)),
) -> fn(Request(BitArray), List(Request(BitArray))) ->
  #(
    Result(response.Response(BitArray), effect.FetchError),
    List(Request(BitArray)),
  ) {
  let envelope = envelope_of(record, signer)
  let pointer_json =
    anchor.pointer_to_json(anchor.Pointer(rec: record_cid, key: pointer_key))
  let record_cid_text = v1.to_string(record_cid)
  let modules_table =
    list.fold(modules, dict.new(), fn(table, pair) {
      dict.insert(table, v1.to_string(pair.0), pair.1)
    })
  fn(req: Request(BitArray), state: List(Request(BitArray))) {
    case req.method, req.path {
      http.Get, "/_eyg/hello" -> #(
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
      http.Get, "/modules/" <> module_cid ->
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

/// The offline network: every fetch refused, exactly as a sandbox with no
/// network answers. In the offline test the witness tier must answer the
/// record, or the test has proved nothing.
fn refused(
  _req: Request(BitArray),
  _state: Nil,
) -> #(Result(response.Response(BitArray), effect.FetchError), Nil) {
  #(Error(effect.NetworkError("offline")), Nil)
}

fn upgrade_hello(
  name: Option(String),
  iface: Option(String),
) -> upgrade.Request {
  upgrade.Request(input: source.File("./main.eyg"), name:, iface:)
}

// ---------------------------------------------------------------------------
// (a) an upgrade within `accepts` moves the pin
// ---------------------------------------------------------------------------

pub fn an_upgrade_within_accepts_moves_the_pin_test() {
  let kp = fresh_keypair()
  let iface = cid(99)
  // The old pin is the Int module; the release it moves to is the String
  // module. The program is a bare `@hello`, which typechecks either way -
  // the contract here is the pin move, not the proof.
  let #(old_bytes, old_cid) = module_bytes("2")
  let #(new_bytes, new_cid) = module_bytes("\"text\"")

  // The record: `1.0.0` is the current pin, `1.5.0` is `latest` and accepts
  // the interface, `2.0.0` also accepts it. The pick must take `latest`
  // (1.5.0), not the highest token (2.0.0).
  let record =
    hello_record(
      kp,
      [
        #("1.0.0", ns.ReleaseEntry(cid: old_cid, accepts: [iface])),
        #("1.5.0", ns.ReleaseEntry(cid: new_cid, accepts: [iface])),
        #("2.0.0", ns.ReleaseEntry(cid: cid(200), accepts: [iface])),
      ],
      "1.5.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    project("@hello", lock_with("hello", old_cid, Some(iface)), [
      #(old_cid, old_bytes),
    ])
    |> sandbox.with_network(
      responder(keyid(kp), record_cid, kp, record, [#(new_cid, new_bytes)]),
      [],
    )

  // The ceremony: the trust pin, at the locator the upgrade re-resolves
  // through.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      trust.Request(
        name: "hello",
        public_key_text: hex_public_key(kp),
        from: "https://anchor.test",
        force: False,
        anchor_kind: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The upgrade, in the all-pins form: every lockfile pin is consulted.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    upgrade.execute(upgrade_hello(None, None), test_config(), report.Text)
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "upgraded hello 1.0.0 -> 1.5.0")
  assert string.contains(output, "record: " <> v1.to_string(record_cid))
  assert string.contains(output, "interface: " <> v1.to_string(iface))
  assert string.contains(output, keyid(kp))
  assert string.contains(output, "the default test/v1 issuer is the publisher")
  // The anchor answered: no witness-tier line.
  assert !string.contains(output, "the witness tier")

  // The lockfile moved to the new pin, and carried the interface identity
  // across - the consumer's interface identity is stable.
  let assert Ok(text) = fs.read(sandbox.file_system, "/project/eyg.lock")
  let assert Ok(locked) = lock.parse(text)
  let assert Ok(entry) = dict.get(locked.entries, "hello")
  assert v1.to_string(entry.cid) == v1.to_string(new_cid)
  let assert Some(iface_back) = entry.iface
  assert v1.to_string(iface_back) == v1.to_string(iface)

  // The fetched block landed under the CID the record named it by.
  let assert Ok(bytes) =
    fs.read_bits(
      sandbox.file_system,
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(new_cid),
    )
  assert bit_array.base16_encode(bytes) == bit_array.base16_encode(new_bytes)
}

// ---------------------------------------------------------------------------
// (b) a release whose `accepts` excludes the interface is refused, by name
// ---------------------------------------------------------------------------

pub fn a_release_whose_accepts_excludes_the_interface_is_refused_test() {
  let kp = fresh_keypair()
  let iface = cid(99)
  let #(old_bytes, old_cid) = module_bytes("2")
  let #(new_bytes, new_cid) = module_bytes("\"text\"")

  // The only new release accepts a DIFFERENT interface: the filter finds no
  // survivor, and the refusal is an answer - the client stays on its pin.
  let record =
    hello_record(
      kp,
      [
        #("1.0.0", ns.ReleaseEntry(cid: old_cid, accepts: [iface])),
        #("2.0.0", ns.ReleaseEntry(cid: new_cid, accepts: [])),
      ],
      "2.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    project("@hello", lock_with("hello", old_cid, Some(iface)), [
      #(old_cid, old_bytes),
    ])
    |> sandbox.with_network(
      responder(keyid(kp), record_cid, kp, record, [#(new_cid, new_bytes)]),
      [],
    )

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      trust.Request(
        name: "hello",
        public_key_text: hex_public_key(kp),
        from: "https://anchor.test",
        force: False,
        anchor_kind: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    upgrade.execute(
      upgrade_hello(Some("hello"), None),
      test_config(),
      report.Text,
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "no-accepting-release")
  assert string.contains(reason, v1.to_string(iface))
  assert string.contains(reason, v1.to_string(old_cid))

  // The lockfile is untouched: still the old pin, still the same identity.
  let assert Ok(text) = fs.read(sandbox.file_system, "/project/eyg.lock")
  let assert Ok(locked) = lock.parse(text)
  let assert Ok(entry) = dict.get(locked.entries, "hello")
  assert v1.to_string(entry.cid) == v1.to_string(old_cid)
}

// ---------------------------------------------------------------------------
// (c) a program with a type error against the new pin refuses the write
// ---------------------------------------------------------------------------

pub fn a_program_that_does_not_typecheck_against_the_new_pin_refuses_to_write_test() {
  let kp = fresh_keypair()
  let iface = cid(99)
  // The old pin is the Int module; the new release is the String module.
  // `!int_add(@hello, 1)` proves against Int and fails against String - the
  // prove step is the contract here.
  let #(old_bytes, old_cid) = module_bytes("2")
  let #(new_bytes, new_cid) = module_bytes("\"text\"")

  let record =
    hello_record(
      kp,
      [
        #("1.0.0", ns.ReleaseEntry(cid: old_cid, accepts: [iface])),
        #("2.0.0", ns.ReleaseEntry(cid: new_cid, accepts: [iface])),
      ],
      "2.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    project("!int_add(@hello, 1)", lock_with("hello", old_cid, Some(iface)), [
      #(old_cid, old_bytes),
    ])
    |> sandbox.with_network(
      responder(keyid(kp), record_cid, kp, record, [#(new_cid, new_bytes)]),
      [],
    )

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      trust.Request(
        name: "hello",
        public_key_text: hex_public_key(kp),
        from: "https://anchor.test",
        force: False,
        anchor_kind: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    upgrade.execute(
      upgrade_hello(Some("hello"), None),
      test_config(),
      report.Text,
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "type-error")
  assert string.contains(reason, "the lockfile is unchanged")

  // The lockfile is untouched: still the old pin. (The fetched block may sit
  // in the store - content-addressed and verified, it is harmless - but the
  // pin did not move.)
  let assert Ok(text) = fs.read(sandbox.file_system, "/project/eyg.lock")
  let assert Ok(locked) = lock.parse(text)
  let assert Ok(entry) = dict.get(locked.entries, "hello")
  assert v1.to_string(entry.cid) == v1.to_string(old_cid)
}

// ---------------------------------------------------------------------------
// (d) an offline upgrade from a store-carried release works
// ---------------------------------------------------------------------------

pub fn an_offline_upgrade_from_a_store_carried_release_works_test() {
  let kp = fresh_keypair()
  let iface = cid(99)
  let #(old_bytes, old_cid) = module_bytes("2")
  let #(new_bytes, new_cid) = module_bytes("\"text\"")

  let record =
    hello_record(
      kp,
      [
        #("1.0.0", ns.ReleaseEntry(cid: old_cid, accepts: [iface])),
        #("2.0.0", ns.ReleaseEntry(cid: new_cid, accepts: [iface])),
      ],
      "2.0.0",
    )
  let record_cid = record_cid_of(record)

  // Machine A: the ceremony, with the anchor serving the record. The new
  // release's block rides in the store from the start - the release the
  // upgrade lands is store-carried.
  let sandbox =
    project("@hello", lock_with("hello", old_cid, Some(iface)), [
      #(old_cid, old_bytes),
      #(new_cid, new_bytes),
    ])
    |> sandbox.with_network(
      responder(keyid(kp), record_cid, kp, record, []),
      [],
    )
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      trust.Request(
        name: "hello",
        public_key_text: hex_public_key(kp),
        from: "https://anchor.test",
        force: False,
        anchor_kind: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The first resolution is online: it lands the witness entry and the
  // record's canonical bytes - the evidence the offline upgrade runs on.
  // (`eyg trust` writes the pin alone; the landing is the resolver's.)
  let assert #(sandbox.Returned(Ok(_)), sandbox) =
    trust.resolve(test_config(), "hello") |> sandbox.run(sandbox)

  // The offline machine: the same file system, every fetch refused. The
  // record must answer from the witness tier, the block from the store.
  let offline = sandbox.with_network(sandbox, refused, Nil)
  let assert #(sandbox.Returned(Ok(0)), offline) =
    upgrade.execute(
      upgrade_hello(Some("hello"), None),
      test_config(),
      report.Text,
    )
    |> sandbox.run(offline)

  let output = string.join(offline.stdout, "\n")
  assert string.contains(output, "upgraded hello 1.0.0 -> 2.0.0")
  assert string.contains(output, "the witness tier")
  assert string.contains(output, "as of " <> int.to_string(now))

  let assert Ok(text) = fs.read(offline.file_system, "/project/eyg.lock")
  let assert Ok(locked) = lock.parse(text)
  let assert Ok(entry) = dict.get(locked.entries, "hello")
  assert v1.to_string(entry.cid) == v1.to_string(new_cid)
}

// ---------------------------------------------------------------------------
// (e) when `latest` is excluded, the pick falls to the highest survivor
// ---------------------------------------------------------------------------

pub fn the_pick_falls_to_the_highest_token_when_latest_is_excluded_test() {
  let kp = fresh_keypair()
  let iface = cid(99)
  let #(old_bytes, old_cid) = module_bytes("2")
  let #(new_a_bytes, new_a_cid) = module_bytes("\"alpha\"")
  let #(new_b_bytes, new_b_cid) = module_bytes("\"beta\"")

  // `latest` (3.0.0) does NOT accept the interface; 2.0.0 and 2.5.0 do. The
  // pick must be the highest surviving token, 2.5.0 - not `latest`, and not
  // 2.0.0. String order decides, tokens being opaque until M3.5.
  let record =
    hello_record(
      kp,
      [
        #("1.0.0", ns.ReleaseEntry(cid: old_cid, accepts: [iface])),
        #("2.0.0", ns.ReleaseEntry(cid: new_a_cid, accepts: [iface])),
        #("2.5.0", ns.ReleaseEntry(cid: new_b_cid, accepts: [iface])),
        #("3.0.0", ns.ReleaseEntry(cid: cid(300), accepts: [])),
      ],
      "3.0.0",
    )
  let record_cid = record_cid_of(record)

  let sandbox =
    project("@hello", lock_with("hello", old_cid, Some(iface)), [
      #(old_cid, old_bytes),
    ])
    |> sandbox.with_network(
      responder(keyid(kp), record_cid, kp, record, [
        #(new_a_cid, new_a_bytes),
        #(new_b_cid, new_b_bytes),
      ]),
      [],
    )

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      trust.Request(
        name: "hello",
        public_key_text: hex_public_key(kp),
        from: "https://anchor.test",
        force: False,
        anchor_kind: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    upgrade.execute(
      upgrade_hello(Some("hello"), None),
      test_config(),
      report.Text,
    )
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "upgraded hello 1.0.0 -> 2.5.0")

  let assert Ok(text) = fs.read(sandbox.file_system, "/project/eyg.lock")
  let assert Ok(locked) = lock.parse(text)
  let assert Ok(entry) = dict.get(locked.entries, "hello")
  assert v1.to_string(entry.cid) == v1.to_string(new_b_cid)
}

// ---------------------------------------------------------------------------
// the interface-identity shapes
// ---------------------------------------------------------------------------

pub fn the_iface_supply_shapes_test() {
  let iface = cid(99)
  let #(old_bytes, old_cid) = module_bytes("2")
  // A pin with no interface identity, and a program that needs none: the
  // refusals below happen before any record is consulted, so the fixture
  // needs no anchor and no network.
  let sandbox =
    project("@hello", lock_with("hello", old_cid, None), [#(old_cid, old_bytes)])

  // The pin carries no identity and nothing supplies one: the refusal names
  // the serializer gap and the --iface supply.
  let assert #(sandbox.Returned(Error(reason)), _) =
    upgrade.execute(
      upgrade_hello(Some("hello"), None),
      test_config(),
      report.Text,
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "interface identity")
  assert string.contains(reason, "--iface")

  // The supply is not a CID: named, not guessed.
  let assert #(sandbox.Returned(Error(reason)), _) =
    upgrade.execute(
      upgrade_hello(Some("hello"), Some("not a cid")),
      test_config(),
      report.Text,
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "is not a CID")

  // --iface names one pin's interface: over every pin it is meaningless.
  let assert #(sandbox.Returned(Error(reason)), _) =
    upgrade.execute(
      upgrade_hello(None, Some(v1.to_string(iface))),
      test_config(),
      report.Text,
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "--iface names one pin's interface")
}

pub fn the_iface_supply_upgrades_and_the_lockfile_carries_it_test() {
  let kp = fresh_keypair()
  let iface = cid(99)
  let #(old_bytes, old_cid) = module_bytes("2")
  let #(new_bytes, new_cid) = module_bytes("\"text\"")

  let record =
    hello_record(
      kp,
      [
        #("1.0.0", ns.ReleaseEntry(cid: old_cid, accepts: [iface])),
        #("2.0.0", ns.ReleaseEntry(cid: new_cid, accepts: [iface])),
      ],
      "2.0.0",
    )
  let record_cid = record_cid_of(record)

  // The pin carries no interface identity: `--iface` supplies it, the first
  // time and every time after - the lockfile carries it from then on.
  let sandbox =
    project("@hello", lock_with("hello", old_cid, None), [#(old_cid, old_bytes)])
    |> sandbox.with_network(
      responder(keyid(kp), record_cid, kp, record, [#(new_cid, new_bytes)]),
      [],
    )

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    trust.add(
      trust.Request(
        name: "hello",
        public_key_text: hex_public_key(kp),
        from: "https://anchor.test",
        force: False,
        anchor_kind: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    upgrade.execute(
      upgrade_hello(Some("hello"), Some(v1.to_string(iface))),
      test_config(),
      report.Text,
    )
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "upgraded hello 1.0.0 -> 2.0.0")
  assert string.contains(output, "interface: " <> v1.to_string(iface))

  // The written lockfile now carries the supplied identity: the next upgrade
  // needs no --iface.
  let assert Ok(text) = fs.read(sandbox.file_system, "/project/eyg.lock")
  let assert Ok(locked) = lock.parse(text)
  let assert Ok(entry) = dict.get(locked.entries, "hello")
  assert v1.to_string(entry.cid) == v1.to_string(new_cid)
  let assert Some(iface_back) = entry.iface
  assert v1.to_string(iface_back) == v1.to_string(iface)
}

// ---------------------------------------------------------------------------
// the no-lockfile refusal
// ---------------------------------------------------------------------------

pub fn an_upgrade_without_a_lockfile_is_a_refusal_test() {
  let #(old_bytes, old_cid) = module_bytes("2")
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_files([#("/project/main.eyg", "@hello")])
    |> sandbox.with_file_bits(
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(old_cid),
      old_bytes,
    )

  let assert #(sandbox.Returned(Error(reason)), _) =
    upgrade.execute(
      upgrade_hello(Some("hello"), None),
      test_config(),
      report.Text,
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "no lockfile beside the source")
  assert string.contains(reason, "eyg lock")
}
