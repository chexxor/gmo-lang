//// Screenplay: a library team builds and shares a library of common
//// functions, and the world uses it.
////
//// The library is four functional namespaces published together:
//// currency, math, strings, collections. Each is a module - a record of
//// plain functions built from the language's own builtins - and the team
//// publishes all four under ONE anchor with ONE signing key. The acts, in
//// the order a library team actually lives them:
////
////   Act 1  The team publishes the four namespaces under one anchor. The
////          visit record proves every name went to the SAME origin, the
////          four chains land, and the signing key never reaches the wire.
////   Act 2  The team evolves the math library: a genesis and a transition
////          form the chain `ns.verify_transition` accepts, the releases are
////          append-only, and the successor chains onto the genesis CID. The
////          refusals that keep the chain honest are named, not silent: a
////          name that already exists, a token that forks.
////   Act 3  A consumer builds against the library: the four modules are
////          packed, added, and each namespace is imported and USED - the
////          app destructures the library record and applies a function, so
////          the test proves the library works, not merely that bytes moved.
////   Act 4  The lockfile round trip and the offline run: machine A locks,
////          the lockfile rides to machine B beside the bundle, and machine
////          B - network dead - evaluates the same library to the same CID,
////          twice over, from the store alone.
////
//// The two tracks are the two the design ships: the anchor/record track
//// carries the published, signed story (Acts 1-2); the bundle track
//// (pack/add/lock/eval) is the closed consumption loop a developer runs
//// (Acts 3-4). The sandbox refuses every network fetch, so a passing
//// bundle act is an offline run.

import eyg/cli/add
import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/internal/store as signatories
import eyg/cli/lock
import eyg/cli/pack
import eyg/cli/record
import eyg/cli/report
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
import loam/lock as lock_file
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

const library_anchor = "library.example"

// ---------------------------------------------------------------------------
// the library: four namespaces, each a record of plain functions
// ---------------------------------------------------------------------------

fn math_source() -> String {
  "{double: (x) -> { !int_multiply(x, 2) }, triple: (x) -> { !int_multiply(x, 3) }, sum: (a, b) -> { !int_add(a, b) }}"
}

fn strings_source() -> String {
  "{shout: (s) -> { !string_uppercase(s) }, size: (s) -> { !string_length(s) }, join: (a, b) -> { !string_append(a, b) }}"
}

fn currency_source() -> String {
  "{to_cents: (dollars, cents) -> { !int_add(!int_multiply(dollars, 100), cents) }, scale: (amount, rate) -> { !int_multiply(amount, rate) }}"
}

fn collections_source() -> String {
  "{total: (xs) -> { !list_fold(xs, 0, (a, b) -> { !int_add(a, b) }) }, count: (xs) -> { !list_fold(xs, 0, (a, _) -> { !int_add(a, 1) }) }}"
}

/// A second version of the math library, for the evolution act: the same
/// functions, plus one more.
fn math_v2_source() -> String {
  "{double: (x) -> { !int_multiply(x, 2) }, triple: (x) -> { !int_multiply(x, 3) }, sum: (a, b) -> { !int_add(a, b) }, quad: (x) -> { !int_multiply(x, 4) }}"
}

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

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn fresh_keypair() -> keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey) {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  keypair.Keypair(key_id: "library", private_key:, public_key:)
}

/// The key id the record tier derives from the public key - spelled out
/// here, as in record_test, so the tests name the pointer key independently
/// of the code that computes it.
fn keyid(kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey)) -> String {
  bit_array.base16_encode(crypto.hash(
    crypto.Sha256,
    eddsa.public_key_to_bytes(kp.public_key),
  ))
}

fn chain_dir(name: String) -> String {
  "/project/.eyg/data/eyg/name-records/" <> name
}

/// The team's project: the signatory `kp` in the store and a fixed clock.
fn project(
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> sandbox.Sandbox(Nil) {
  let base =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
  let signatory =
    signatories.Signatory(alias: "library", principal: cid(9), keypair: kp)
  let assert #(sandbox.Returned(Ok(Nil)), base) =
    signatories.save_signatory(signatory, dirs())
    |> sandbox.run(base)
  base
}

fn record_request(
  name: String,
  releases: List(#(String, String)),
  anchor: Option(String),
) -> record.Request {
  record.Request(
    name:,
    keys: ["library"],
    threshold: None,
    next: None,
    rotate: None,
    anchor:,
    token_env: Some("EYG_ANCHOR_TOKEN"),
    releases:,
    latest: None,
    gateways: [],
    domain: None,
    witness: None,
  )
}

/// The bytes a module written as this source hashes to, and the CID they
/// hash to - the same path `eyg add` lands, so the store's verification runs
/// on the real bytes.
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

// ---------------------------------------------------------------------------
// Act 1 - the team publishes four namespaces under one anchor
// ---------------------------------------------------------------------------

pub fn the_library_team_publishes_four_namespaces_under_one_anchor_test() {
  let kp = fresh_keypair()

  // The anchor: every write answered - POST the record bytes, PUT the
  // pointer - and every request recorded, newest first.
  let responder = fn(req: Request(BitArray), state: List(Request(BitArray))) -> #(
    Result(response.Response(BitArray), effect.FetchError),
    List(Request(BitArray)),
  ) {
    case req.method {
      http.Post -> #(
        Ok(response.Response(status: 201, headers: [], body: <<>>)),
        [req, ..state],
      )
      http.Put -> #(
        Ok(response.Response(status: 200, headers: [], body: <<>>)),
        [req, ..state],
      )
      _ -> #(Ok(response.Response(status: 404, headers: [], body: <<>>)), [
        req,
        ..state
      ])
    }
  }

  let sandbox =
    project(kp)
    |> sandbox.with_env("EYG_ANCHOR_TOKEN", "ceremony-token")
    |> sandbox.with_network(responder, [])

  // The team publishes each namespace, one release apiece, the release CID
  // the real module's. All four go to the SAME anchor.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      record_request(
        "currency",
        [#("1.0.0", v1.to_string(module_bytes(currency_source()).1))],
        Some("https://" <> library_anchor),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      record_request(
        "math",
        [#("1.0.0", v1.to_string(module_bytes(math_source()).1))],
        Some("https://" <> library_anchor),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      record_request(
        "strings",
        [#("1.0.0", v1.to_string(module_bytes(strings_source()).1))],
        Some("https://" <> library_anchor),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      record_request(
        "collections",
        [#("1.0.0", v1.to_string(module_bytes(collections_source()).1))],
        Some("https://" <> library_anchor),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The visit record: four pointer writes, four distinct names, ONE origin.
  let puts =
    list.filter(sandbox.network_state, fn(req) { req.method == http.Put })
  let assert 4 = list.length(puts)
  let hosts = list.map(puts, fn(req) { req.host })
  let assert [_, _, _, _] = hosts
  list.each(hosts, fn(host) {
    assert host == library_anchor
  })

  let paths = list.map(puts, fn(req) { req.path })
  assert list.contains(paths, "/_eyg/currency")
  assert list.contains(paths, "/_eyg/math")
  assert list.contains(paths, "/_eyg/strings")
  assert list.contains(paths, "/_eyg/collections")

  // The four chains land, each a genesis.
  let assert [currency_chain] = stored_records(sandbox, "currency")
  let assert [math_chain] = stored_records(sandbox, "math")
  let assert [strings_chain] = stored_records(sandbox, "strings")
  let assert [collections_chain] = stored_records(sandbox, "collections")
  assert 1 == currency_chain.1.seq
  assert 1 == math_chain.1.seq
  assert 1 == strings_chain.1.seq
  assert 1 == collections_chain.1.seq

  // The signing key never reaches the wire: the private key is in the
  // signatory store and nowhere in the output.
  let output = string.join(sandbox.stdout, "\n")
  let private_hex = bit_array.base16_encode(eddsa.to_bytes(kp.private_key))
  assert !string.contains(output, private_hex)
  // The pointer's key is the public key id.
  assert string.contains(output, keyid(kp))
}

// ---------------------------------------------------------------------------
// Act 2 - the math library evolves, and the chain rules hold it honest
// ---------------------------------------------------------------------------

pub fn the_team_evolves_the_math_library_with_chain_validation_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)

  let #(_math_v1_bytes, math_v1_cid) = module_bytes(math_source())
  let #(_math_v2_bytes, math_v2_cid) = module_bytes(math_v2_source())

  // The genesis, then the transition: the release map grows, the chain binds.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      record_request("math", [#("1.0.0", v1.to_string(math_v1_cid))], None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.publish(
      record_request("math", [#("2.0.0", v1.to_string(math_v2_cid))], None),
      test_config(),
    )
    |> sandbox.run(sandbox)

  // The two envelopes form exactly the chain `ns.verify_transition` accepts.
  let chain = stored_records(sandbox, "math")
  let assert [first, second] = chain
  let assert 1 = first.1.seq
  let assert 2 = second.1.seq
  let assert Ok(Nil) = ns.verify_first(first.1)
  let assert Ok(Nil) =
    ns.verify_transition(first.1, first.0, second.1, second.0)
  // Both envelopes verify against the team's key.
  let keys = [#(keyid(kp), kp.public_key)]
  let assert Ok(Nil) = ns_record.verify_envelope(first.2, keys)
  let assert Ok(Nil) = ns_record.verify_envelope(second.2, keys)
  // The releases are append-only: the successor carries both tokens.
  let assert Ok(entry) = dict.get(second.1.releases, "1.0.0")
  assert v1.to_string(math_v1_cid) == v1.to_string(entry.cid)
  let assert Ok(entry) = dict.get(second.1.releases, "2.0.0")
  assert v1.to_string(math_v2_cid) == v1.to_string(entry.cid)
  // The successor chains onto the genesis CID.
  let assert Some(prev_cid) = second.1.prev
  assert prev_cid == first.0
}

pub fn the_chain_rules_refuse_a_forged_history_test() {
  let kp = fresh_keypair()
  let sandbox = project(kp)
  let #(_v1_bytes, v1_cid) = module_bytes(math_source())
  let #(_v2_bytes, v2_cid) = module_bytes(math_v2_source())

  // A name that already exists: the second genesis is refused, by name.
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    record.init(
      record_request("math", [#("1.0.0", v1.to_string(v1_cid))], None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    record.init(
      record_request("math", [#("1.0.0", v1.to_string(v1_cid))], None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "already exists")

  // A token that forks: 1.0.0 already names v1_cid; asking it to name
  // v2_cid is the fork rule, refused before anything is signed.
  let assert #(sandbox.Returned(Error(fork_reason)), _) =
    record.publish(
      record_request("math", [#("1.0.0", v1.to_string(v2_cid))], None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(fork_reason, "1.0.0")
}

// ---------------------------------------------------------------------------
// Act 3 - the library is consumed, namespace by namespace
// ---------------------------------------------------------------------------

pub fn the_library_is_consumed_namespace_by_namespace_test() {
  // The developer's machine: the four library sources, the four bundles, the
  // four apps. One app per package - a script is a single expression, and a
  // name is imported per app.
  let machine =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/dev")
    |> sandbox.with_now(now)
    |> sandbox.with_files([
      #("/home/dev/lib/currency.eyg", currency_source()),
      #("/home/dev/lib/math.eyg", math_source()),
      #("/home/dev/lib/strings.eyg", strings_source()),
      #("/home/dev/lib/collections.eyg", collections_source()),
      #(
        "/home/dev/app/currency.eyg",
        "let {to_cents} = @currency\nto_cents(19, 99)",
      ),
      #("/home/dev/app/math.eyg", "let {double} = @math\ndouble(21)"),
      #("/home/dev/app/strings.eyg", "let {shout} = @strings\nshout(\"hello\")"),
      #(
        "/home/dev/app/collections.eyg",
        "let {total} = @collections\ntotal([10, 20, 30])",
      ),
    ])

  // Pack each module into its bundle.
  let assert #(sandbox.Returned(Ok(0)), machine) =
    pack.execute(
      source.File("lib/currency.eyg"),
      "/bundles/currency.eygpkg",
      helpers.config,
    )
    |> sandbox.run(machine)
  let assert #(sandbox.Returned(Ok(0)), machine) =
    pack.execute(
      source.File("lib/math.eyg"),
      "/bundles/math.eygpkg",
      helpers.config,
    )
    |> sandbox.run(machine)
  let assert #(sandbox.Returned(Ok(0)), machine) =
    pack.execute(
      source.File("lib/strings.eyg"),
      "/bundles/strings.eygpkg",
      helpers.config,
    )
    |> sandbox.run(machine)
  let assert #(sandbox.Returned(Ok(0)), machine) =
    pack.execute(
      source.File("lib/collections.eyg"),
      "/bundles/collections.eygpkg",
      helpers.config,
    )
    |> sandbox.run(machine)

  // Add each bundle under its name: the registry carries all four.
  let assert #(sandbox.Returned(Ok(0)), machine) =
    add.execute("/bundles/currency.eygpkg", Some("currency"), helpers.config)
    |> sandbox.run(machine)
  let assert #(sandbox.Returned(Ok(0)), machine) =
    add.execute("/bundles/math.eygpkg", Some("math"), helpers.config)
    |> sandbox.run(machine)
  let assert #(sandbox.Returned(Ok(0)), machine) =
    add.execute("/bundles/strings.eygpkg", Some("strings"), helpers.config)
    |> sandbox.run(machine)
  let assert #(sandbox.Returned(Ok(0)), machine) =
    add.execute(
      "/bundles/collections.eygpkg",
      Some("collections"),
      helpers.config,
    )
    |> sandbox.run(machine)

  // Use each: destructure the library record, apply a function. The values
  // are distinctive enough that a CID cannot masquerade as one.
  let assert #(sandbox.Returned(Ok(0)), machine) =
    eval.execute(source.File("app/currency.eyg"), helpers.config, report.Text)
    |> sandbox.run(machine)
  let assert #(sandbox.Returned(Ok(0)), machine) =
    eval.execute(source.File("app/math.eyg"), helpers.config, report.Text)
    |> sandbox.run(machine)
  let assert #(sandbox.Returned(Ok(0)), machine) =
    eval.execute(source.File("app/strings.eyg"), helpers.config, report.Text)
    |> sandbox.run(machine)
  let assert #(sandbox.Returned(Ok(0)), machine) =
    eval.execute(
      source.File("app/collections.eyg"),
      helpers.config,
      report.Text,
    )
    |> sandbox.run(machine)

  // The four eval outputs are the four newest lines; newest-first, they sit
  // at the head of stdout, in reverse emission order.
  let assert [collections_out, strings_out, math_out, currency_out] =
    list.take(machine.stdout, 4)
  assert string.contains(currency_out, "1999")
  assert string.contains(math_out, "42")
  assert string.contains(strings_out, "HELLO")
  assert string.contains(collections_out, "60")
}

// ---------------------------------------------------------------------------
// Act 4 - the lockfile round trip, and the offline run
// ---------------------------------------------------------------------------

pub fn the_locked_library_round_trips_and_runs_offline_test() {
  let #(_math_bytes, math_cid) = module_bytes(math_source())

  // Machine A: the library lands, the app is locked to the CID the record
  // resolved - the pin is what the bundle's root hashed to.
  let machine_a =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/alice")
    |> sandbox.with_now(now)
    |> sandbox.with_files([
      #("/home/alice/lib/math.eyg", math_source()),
      #("/home/alice/app/main.eyg", "let {double} = @math\ndouble(21)"),
    ])
  let assert #(sandbox.Returned(Ok(0)), machine_a) =
    pack.execute(
      source.File("lib/math.eyg"),
      "/home/alice/math.eygpkg",
      helpers.config,
    )
    |> sandbox.run(machine_a)
  let assert #(sandbox.Returned(Ok(0)), machine_a) =
    add.execute("/home/alice/math.eygpkg", Some("math"), helpers.config)
    |> sandbox.run(machine_a)
  let assert #(sandbox.Returned(Ok(0)), machine_a) =
    lock.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(machine_a)
  let assert Ok(lockfile) =
    fs.read(machine_a.file_system, "/home/alice/app/eyg.lock")

  // The round trip starts here: the pin is the root CID pack printed.
  let assert Ok(parsed) = lock_file.parse(lockfile)
  let assert Some(pinned) = lock_file.get(parsed, "math")
  assert v1.to_string(pinned) == v1.to_string(math_cid)

  // Machine B: the bundle and the lockfile ride beside the source. The
  // network is dead - the sandbox refuses every fetch - so this is the
  // offline run: the lock tier pins the CID, the store carries the bytes.
  let machine_b =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_now(now)
    |> sandbox.with_files([
      #("/home/bob/app/main.eyg", "let {double} = @math\ndouble(21)"),
      #("/home/bob/app/eyg.lock", lockfile),
    ])
    |> sandbox.with_file_bits("/home/bob/math.eygpkg", bundle_of(machine_a))
  let assert #(sandbox.Returned(Ok(0)), machine_b) =
    add.execute("/home/bob/math.eygpkg", Some("math"), helpers.config)
    |> sandbox.run(machine_b)

  // Two runs, both offline, both from the store: the second can only resolve
  // through the persistent store, because each run starts with an empty cache.
  let assert #(sandbox.Returned(Ok(0)), machine_b) =
    eval.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(machine_b)
  let assert #(sandbox.Returned(Ok(0)), machine_b) =
    eval.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(machine_b)

  let assert [second, first] = list.take(machine_b.stdout, 2)
  assert string.contains(first, "42")
  assert string.contains(second, "42")
}

/// The bundle bytes machine A packed, for the round trip to machine B.
fn bundle_of(machine: sandbox.Sandbox(a)) -> BitArray {
  let assert Ok(bytes) =
    fs.read_bits(machine.file_system, "/home/alice/math.eygpkg")
  bytes
}
