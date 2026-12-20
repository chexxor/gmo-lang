// The runnable examples of guides/use/packages.md, run.
//
// The guide's ```sh fences are the package-manager command surface: cid,
// bundle, add, add --contract, lock, lock --verify, fetch, cultivar resolve
// and check --offline. Every block is accounted for here: each one runs
// through the real command module in the loam sandbox and its documented
// behaviour is asserted, or it is an explicit skip with a reason (the git
// configuration line). A guide that gains a block this test does not know
// fails the suite, and so does an entry no block matches.
//
// The scenarios are the guide's own story, on the sandbox file system:
//
//   - Alice packs `hello.eyg` (with its local import `greeting.eyg`);
//   - the bundle bytes travel (the test threads them; the chat channel in
//     real life - usecase_test pins the same crossing);
//   - Bob adds the bundle, evaluates `@hello` from app/main.eyg, locks,
//     verifies the lock, and checks offline. The sandbox refuses every
//     network fetch, so a passing run is an offline run: the record and
//     the store are the whole resolution.
//
// The pins are literal CIDs and strings, not re-derived values: the guide
// claims the CID is "the same number" on every machine that runs the same
// loader over the same bytes, and a literal pin is what turns that claim
// into a failure when it drifts. The fetch example runs against the
// published fixture's network (published_fixture), which serves the
// standard package's module block at /modules/<cid>.

import eyg/cli/add
import eyg/cli/check
import eyg/cli/cid
import eyg/cli/eval
import eyg/cli/fetch
import eyg/cli/helpers
import eyg/cli/hub_fixture
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/lock
import eyg/cli/pack
import eyg/cli/published_fixture
import eyg/cli/report
import eyg/cli/resolve
import eyg/ir/cid as ir_cid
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
import midas/continuation
import midas/effect
import multiformats/cid/v1
import ogre/origin
import simplifile
import touch_grass/source
import untethered/keypair

type Kind {
  /// `eyg cid <file>` on Alice's machine.
  Cid
  /// `eyg bundle --entry <file> --out <bundle>` on Alice's machine.
  Pack
  /// `eyg add <bundle> --as hello` on Bob's machine.
  Add
  /// `eyg add <bundle> --as hello --contract <path>` on Bob's machine, the
  /// report checked whole.
  AddContract
  /// `eyg eval app/main.eyg` after the add.
  Evaluate
  /// `eyg lock app/main.eyg` after the add.
  Lock
  /// `eyg lock --verify app/main.eyg` after the add and the lock.
  LockVerify
  /// `eyg check --offline app/main.eyg` after the add.
  CheckOffline
  /// `eyg fetch <standard-cid>` through the fixture's network.
  Fetch
  /// `eyg cultivar resolve hello --directory ... --fingerprint <fp>` through a
  /// fixture web that serves the pointer, the key, the record and the module.
  Resolve
}

type Expect {
  /// exit 0; the first line of stdout equals this.
  Success(line: String)
  /// exit 0; the first line of stdout starts with this. For a command whose
  /// output is the whole of a large module (fetch prints the block's JSON):
  /// the prefix pins the opening of the encoding, the exit code pins the run.
  SuccessPrefix(prefix: String)
  /// exit 0; the whole stdout equals these lines. For the add report: the
  /// report is the documented behaviour, so every line is pinned, and the
  /// single-write rule (one stdout write) is pinned with it - a second write
  /// would insert a separator the pin does not carry.
  SuccessLines(lines: List(String))
}

type Case {
  Case(key: String, skip: Option(String), kind: Kind, expect: Expect)
}

pub fn package_cli_guide_examples_test() {
  let failures = case published_fixture.packages() {
    Error(reason) -> ["the published fixture failed: " <> reason]
    Ok(fixture) ->
      list.append(
        check_guide(
          "../../guides/use/packages.md",
          package_cases(fixture),
          fixture,
        ),
        check_eyg_fences("../../guides/use/packages.md"),
      )
  }
  // Each failure names the guide, so the first one is actionable.
  assert failures == []
}

// ---------------------------------------------------------------------------
// The table. Keys are the guide's block text, normalised before comparison.
// ---------------------------------------------------------------------------

/// The root CID of the guide's friend package (`hello.eyg` importing
/// `greeting.eyg`). Literal on purpose - see the header.
const hello_root_cid =
  "baguqeerao2bxcf3tjyh4pgpwalqmmyon3ruzl4d3juuj3azbdpq2j4j3jita"

/// The real fixture contract the `--contract <path>` scenario reads. The
/// guide's fence names the reader's own contract file; the scenario runs the
/// same mechanism over this file, because the contract is read through the
/// host's filesystem (simplifile - the contract is the host's declaration),
/// so the path must exist where the suite runs. The path is relative to the
/// package root, as in contract_test.
const fixture_contract = "test/fixtures/ffi/reentrant_contract.json"

/// The contract's address: the CID its bytes hash to, computed with the
/// toolchain's own addressing (dag-json codec, sha256-32) - never by hand.
fn fixture_contract_cid() -> v1.Cid {
  let assert Ok(bytes) = simplifile.read_bits(from: fixture_contract)
  ir_cid.from_block(bytes, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(x) { x })
}

/// The config the `--contract <path>` scenario runs with: the override is
/// the fixture's path, so the report must name the fixture's address.
fn contract_config() -> config.Config {
  config.Config(
    ..helpers.config,
    opt_in: config.OptIn(
      ..helpers.config.opt_in,
      contract: Some(fixture_contract),
    ),
  )
}

fn package_cases(_fixture: published_fixture.Fixture) -> List(Case) {
  let root = hello_root_cid
  let standard = v1.to_string(hub_fixture.standard().cid)
  [
    Case(key: "eyg cid hello.eyg", skip: None, kind: Cid, expect: Success(root)),
    Case(
      key: "eyg bundle --entry hello.eyg --out hello.eygpkg",
      skip: None,
      kind: Pack,
      expect: Success(root),
    ),
    Case(
      key: "eyg add hello.eygpkg --as hello",
      skip: None,
      kind: Add,
      expect: Success("Added hello " <> root),
    ),
    // The whole report, pinned line by line: the guide documents what add
    // prints after the record, so the pin is the report. The fixture
    // contract declares `list_fold`; the friend package needs no builtin
    // and performs no effect, so the split is empty on both sides and the
    // contract line names the fixture's address and path. The effect row is
    // a separate line after the derived section: the derivation claim is a
    // proof about names, the effect row a statement under the declarations.
    // The last line is the resolver's attestation surfacing: what the local
    // store already carries for the landed CID (trust is `eyg attest
    // verify`'s answer, never this report's).
    Case(
      key: "eyg add hello.eygpkg --as hello --contract ./contracts/hello.json",
      skip: None,
      kind: AddContract,
      expect: SuccessLines([
        "Added hello " <> root,
        "requires (derived from 2 blocks):",
        "  builtins: none",
        "  host grants needed: none",
        "  contract: "
          <> v1.to_string(fixture_contract_cid())
          <> " ("
          <> fixture_contract
          <> ")",
        "declared effects (under your declarations): none",
        "attestations in the local store: none",
      ]),
    ),
    Case(
      key: "eyg eval app/main.eyg",
      skip: None,
      kind: Evaluate,
      expect: Success("\"Hello from my friend\""),
    ),
    Case(
      key: "eyg lock app/main.eyg",
      skip: None,
      kind: Lock,
      expect: Success("Locked 1 cultivar in /home/bob/app/eyg.lock"),
    ),
    Case(
      key: "eyg lock --verify app/main.eyg",
      skip: None,
      kind: LockVerify,
      expect: Success("The lockfile at /home/bob/app/eyg.lock is current"),
    ),
    Case(
      key: "git config merge.eyg-lock.driver 'eyg lock --merge %O %A %B'",
      skip: Some(
        "git configuration, not an eyg example - the driver's contract is pinned by lock's merge tests",
      ),
      kind: Lock,
      expect: Success(""),
    ),
    Case(
      key: "eyg fetch " <> standard,
      skip: None,
      kind: Fetch,
      // fetch prints the whole module block as compact JSON; the pin is the
      // opening of the standard package's encoding, not the whole line.
      expect: SuccessPrefix("{\"0\":\"l\",\"l\":\"equal\""),
    ),
    Case(
      key: "eyg check --offline app/main.eyg",
      skip: None,
      kind: CheckOffline,
      expect: Success("String"),
    ),
    // The first-contact ceremony: the guide's fence names the reader's own
    // fingerprint; the scenario runs the same ceremony over a fixture key,
    // and the pin is the ceremony's summary line - the name and the source
    // it resolved from. The visit order, the hash checks and the refusals
    // are pinned by resolve_screenplay_test; here the fence runs for real.
    Case(
      key: "eyg cultivar resolve hello --directory https://directory.test --fingerprint <keyid>",
      skip: None,
      kind: Resolve,
      expect: Success("resolved hello from the directory"),
    ),
  ]
}

// ---------------------------------------------------------------------------
// The scenarios.
// ---------------------------------------------------------------------------

/// Alice's machine: the friend's package, one module and its local import.
fn hello_files() -> List(#(String, String)) {
  [
    #(
      "/home/alice/hello.eyg",
      "let greeting = import \"./greeting.eyg\"\ngreeting",
    ),
    #("/home/alice/greeting.eyg", "\"Hello from my friend\""),
  ]
}

fn alice() -> sandbox.Sandbox(_) {
  sandbox.sandbox()
  |> sandbox.with_files(hello_files())
  |> sandbox.with_cwd("/home/alice")
}

/// Pack on Alice's machine and hand back the bundle bytes - what travels
/// over the chat channel.
fn bundle_bytes() -> BitArray {
  let sandbox = alice()
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    pack.execute(
      source.File("hello.eyg"),
      "/home/alice/hello.eygpkg",
      helpers.config,
    )
    |> sandbox.run(sandbox)
  let assert Ok(bundle) =
    fs.read_bits(sandbox.file_system, "/home/alice/hello.eygpkg")
  bundle
}

/// Bob's machine: the bundle and an app that imports the package by name.
fn bob(bundle: BitArray) -> sandbox.Sandbox(_) {
  sandbox.sandbox()
  |> sandbox.with_cwd("/home/bob")
  |> sandbox.with_file_bits("/home/bob/hello.eygpkg", bundle)
  |> sandbox.with_files([#("/home/bob/app/main.eyg", "@hello")])
}

/// Bob's machine after the add: the record and the store are landed, so
/// every later scenario resolves `@hello` without a network.
fn bob_after_add() -> sandbox.Sandbox(_) {
  let bob = bob(bundle_bytes())
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/hello.eygpkg", Some("hello"), helpers.config)
    |> sandbox.run(bob)
  bob
}

fn bob_after_lock() -> sandbox.Sandbox(_) {
  let bob = bob_after_add()
  let assert #(sandbox.Returned(Ok(0)), bob) =
    lock.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(bob)
  bob
}

// ---------------------------------------------------------------------------
// The resolve scenario: Alice's web and Bob's first contact.
// ---------------------------------------------------------------------------

const resolve_now = 1_734_336_000_000

fn resolve_dirs() -> os.Directories {
  os.Directories(
    config_dir: "/project/.eyg/config",
    cache_dir: "/project/.eyg/cache",
    data_dir: "/project/.eyg/data",
  )
}

fn resolve_config() -> config.Config {
  config.Config(
    client: client.Client(origin: origin.https("hub.test"), mirrors: []),
    dirs: resolve_dirs(),
    styled: False,
    opt_in: config.off,
  )
}

fn resolve_keypair() -> keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey) {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  keypair.Keypair(key_id: "guide", private_key:, public_key:)
}

/// The key id the record tier derives - the hex SHA-256 of the public key
/// bytes, spelled out here as in resolve_screenplay_test.
fn resolve_keyid(
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> String {
  bit_array.base16_encode(crypto.hash(
    crypto.Sha256,
    eddsa.public_key_to_bytes(kp.public_key),
  ))
}

fn resolve_hex_public_key(
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> String {
  bit_array.base16_encode(eddsa.public_key_to_bytes(kp.public_key))
}

/// The bytes a module written as this source hashes to, and the CID they
/// hash to.
fn resolve_module_bytes(code: String) -> #(BitArray, v1.Cid) {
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

fn resolve_record_cid(record: ns.Record) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(record))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    workflow |> sandbox.run(sandbox.sandbox())
  calculated
}

fn resolve_envelope(
  record: ns.Record,
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
) -> BitArray {
  let assert Ok(signature) = ns_record.sign(record, kp.private_key)
  let assert Ok(envelope) = ns_record.envelope(record, [signature])
  envelope
}

/// A genesis record for `hello` over one release: seq 1, no predecessor,
/// issued at `resolve_now`.
fn resolve_record(
  kp: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  module_cid: v1.Cid,
) -> ns.Record {
  ns.Record(
    spec: ns.spec,
    name: "hello",
    seq: 1,
    prev: None,
    issued: resolve_now,
    expires: None,
    releases: dict.from_list([
      #("1.0.0", ns.ReleaseEntry(cid: module_cid, accepts: [])),
    ]),
    latest: "1.0.0",
    keys: ns.Keys(active: resolve_keyid(kp), threshold: 1, next: None),
    gateways: [],
    domain: None,
  )
}

/// Alice's web for the ceremony: the pointer at `/_eyg/<name>`, the key at
/// the well-known key path, the record at the anchor's record path, the
/// module at the well-known module path - the four paths the resolve
/// ceremony fetches, and nothing else.
fn resolve_web(
  signer: keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey),
  record: ns.Record,
  record_cid: v1.Cid,
  module_cid: v1.Cid,
  module: BitArray,
) -> fn(Request(BitArray), Nil) ->
  #(Result(response.Response(BitArray), effect.FetchError), Nil) {
  let envelope = resolve_envelope(record, signer)
  let pointer_json =
    anchor.pointer_to_json(anchor.Pointer(
      rec: record_cid,
      key: resolve_keyid(signer),
    ))
  let record_cid_text = v1.to_string(record_cid)
  let module_cid_text = v1.to_string(module_cid)
  fn(req: Request(BitArray), _acc: Nil) {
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
          body: bit_array.from_string(resolve_hex_public_key(signer)),
        ))
      http.Get, "/records/" <> served ->
        case served == record_cid_text {
          True ->
            Ok(response.Response(status: 200, headers: [], body: envelope))
          False -> Ok(response.Response(status: 404, headers: [], body: <<>>))
        }
      http.Get, "/.well-known/eyg/modules/" <> served ->
        case served == module_cid_text {
          True -> Ok(response.Response(status: 200, headers: [], body: module))
          False -> Ok(response.Response(status: 404, headers: [], body: <<>>))
        }
      _, _ -> Ok(response.Response(status: 404, headers: [], body: <<>>))
    }
    #(answer, Nil)
  }
}

// ---------------------------------------------------------------------------
// Running one case.
// ---------------------------------------------------------------------------

fn run_case(
  fixture: published_fixture.Fixture,
  case_entry: Case,
) -> Option(String) {
  let sandbox = case case_entry.kind {
    Cid -> {
      let sandbox = alice()
      let assert #(sandbox.Returned(Ok(0)), sandbox) =
        cid.execute(source.File("hello.eyg")) |> sandbox.run(sandbox)
      sandbox
    }
    Pack -> {
      let sandbox = alice()
      let assert #(sandbox.Returned(Ok(0)), sandbox) =
        pack.execute(
          source.File("hello.eyg"),
          "/home/alice/hello.eygpkg",
          helpers.config,
        )
        |> sandbox.run(sandbox)
      sandbox
    }
    Add -> {
      let bob = bob(bundle_bytes())
      let assert #(sandbox.Returned(Ok(0)), bob) =
        add.execute("/home/bob/hello.eygpkg", Some("hello"), helpers.config)
        |> sandbox.run(bob)
      bob
    }
    AddContract -> {
      let bob = bob(bundle_bytes())
      let assert #(sandbox.Returned(Ok(0)), bob) =
        add.execute("/home/bob/hello.eygpkg", Some("hello"), contract_config())
        |> sandbox.run(bob)
      bob
    }
    Evaluate -> {
      let bob = bob_after_add()
      let assert #(sandbox.Returned(Ok(0)), bob) =
        eval.execute(source.File("app/main.eyg"), helpers.config, report.Text)
        |> sandbox.run(bob)
      bob
    }
    Lock -> {
      let bob = bob_after_add()
      let assert #(sandbox.Returned(Ok(0)), bob) =
        lock.execute(source.File("app/main.eyg"), helpers.config, report.Text)
        |> sandbox.run(bob)
      bob
    }
    LockVerify -> {
      let bob = bob_after_lock()
      let assert #(sandbox.Returned(Ok(0)), bob) =
        lock.verify(source.File("app/main.eyg"), helpers.config, report.Text)
        |> sandbox.run(bob)
      bob
    }
    CheckOffline -> {
      let bob = bob_after_add()
      let assert #(sandbox.Returned(Ok(0)), bob) =
        check.execute(
          source.File("app/main.eyg"),
          helpers.config,
          report.Text,
          True,
        )
        |> sandbox.run(bob)
      bob
    }
    Fetch -> {
      let sandbox =
        sandbox.sandbox()
        |> sandbox.with_network(
          fn(request, _acc) {
            let #(answer, _log) =
              published_fixture.network(fixture, request, [])
            #(answer, Nil)
          },
          Nil,
        )
      let assert #(sandbox.Returned(Ok(0)), sandbox) =
        fetch.execute(v1.to_string(hub_fixture.standard().cid), helpers.config)
        |> sandbox.run(sandbox)
      sandbox
    }
    Resolve -> {
      let kp = resolve_keypair()
      let #(module, module_cid) =
        resolve_module_bytes("\"hello from a stranger\"")
      let record = resolve_record(kp, module_cid)
      let record_cid = resolve_record_cid(record)
      let sandbox =
        sandbox.sandbox()
        |> sandbox.with_cwd("/project")
        |> sandbox.with_now(resolve_now)
        |> sandbox.with_network(
          resolve_web(kp, record, record_cid, module_cid, module),
          Nil,
        )
      let assert #(sandbox.Returned(Ok(0)), sandbox) =
        resolve.execute(
          resolve.Request(
            name: "hello",
            anchor: Some("https://directory.test"),
            fingerprint: Some(resolve_keyid(kp)),
            public_key_text: None,
            force: False,
          ),
          resolve_config(),
        )
        |> sandbox.run(sandbox)
      sandbox
    }
  }
  expect_success(case_entry.expect, sandbox)
}

fn expect_success(
  expect: Expect,
  sandbox: sandbox.Sandbox(Nil),
) -> Option(String) {
  case expect {
    Success(line) ->
      case sandbox.stdout {
        [] -> Some("the command printed nothing")
        [actual, ..] ->
          case first_line(actual) == line {
            True -> None
            False ->
              Some(
                "stdout drifted\n  expected: "
                <> line
                <> "\n  actual:   "
                <> first_line(actual),
              )
          }
      }
    SuccessPrefix(prefix) ->
      case sandbox.stdout {
        [] -> Some("the command printed nothing")
        [actual, ..] ->
          case string.starts_with(first_line(actual), prefix) {
            True -> None
            False ->
              Some(
                "stdout drifted\n  expected prefix: "
                <> prefix
                <> "\n  actual:         "
                <> first_line(actual),
              )
          }
      }
    SuccessLines(lines) ->
      case string.join(sandbox.stdout, "\n") == string.join(lines, "\n") {
        True -> None
        False ->
          Some(
            "stdout drifted\n  expected: "
            <> string.join(lines, "\n")
            <> "\n  actual:   "
            <> string.join(sandbox.stdout, "\n"),
          )
      }
  }
}

fn first_line(text: String) -> String {
  case string.split(text, "\n") {
    [line, ..] -> line
    [] -> ""
  }
}

// ---------------------------------------------------------------------------
// Matching and the guards.
// ---------------------------------------------------------------------------

/// Check one guide: every ```sh block must match exactly one table entry,
/// every entry must be consumed, and an empty guide with an empty table is a
/// broken parser, not a pass.
fn check_guide(
  path: String,
  cases: List(Case),
  fixture: published_fixture.Fixture,
) -> List(String) {
  case simplifile.read(path) {
    Error(_) -> ["cannot read " <> path]
    Ok(guide) -> {
      let blocks = sh_blocks(guide)
      case list.length(blocks), list.length(cases), blocks, cases {
        0, 0, _, _ -> [
          "no sh blocks and no entries for " <> path <> ": the parser is broken",
        ]
        _, _, _, _ -> {
          let failures =
            list.filter_map(blocks, fn(block) {
              case
                list.find(cases, fn(case_entry) {
                  entry_matches(case_entry, block)
                })
              {
                Ok(found) ->
                  case found.skip {
                    Some(_) -> Error(Nil)
                    None ->
                      case run_case(fixture, found) {
                        None -> Error(Nil)
                        Some(failure) -> Ok(failure)
                      }
                  }
                Error(Nil) ->
                  Ok(
                    path
                    <> ": the guide has a block this test does not know: "
                    <> first_line(block),
                  )
              }
            })
          let unused =
            list.filter_map(cases, fn(case_entry) {
              case
                list.any(blocks, fn(block) { entry_matches(case_entry, block) })
              {
                True -> Error(Nil)
                False ->
                  Ok(
                    path
                    <> ": a table entry no guide block matches: "
                    <> first_line(case_entry.key),
                  )
              }
            })
          list.append(failures, unused)
        }
      }
    }
  }
}

fn entry_matches(case_entry: Case, block: String) -> Bool {
  case case_entry.skip {
    Some(_) -> first_line(block) == first_line(case_entry.key)
    None -> normalise(block) == normalise(case_entry.key)
  }
}

fn normalise(text: String) -> String {
  text
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { !string.is_empty(line) })
  |> string.join(" ")
}

/// Every ```sh block's content, in document order.
fn sh_blocks(guide: String) -> List(String) {
  do_sh_blocks(string.split(guide, "\n"), [])
}

fn do_sh_blocks(lines: List(String), acc: List(String)) -> List(String) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] ->
      case string.trim(line) {
        "```sh" -> {
          let #(block, rest) = until_fence(rest, [])
          do_sh_blocks(rest, [block, ..acc])
        }
        _ -> do_sh_blocks(rest, acc)
      }
  }
}

/// Every ```eyg block's content, in document order.
fn eyg_blocks(guide: String) -> List(String) {
  do_eyg_blocks(string.split(guide, "\n"), [])
}

fn do_eyg_blocks(lines: List(String), acc: List(String)) -> List(String) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] ->
      case string.trim(line) {
        "```eyg" -> {
          let #(block, rest) = until_fence(rest, [])
          do_eyg_blocks(rest, [block, ..acc])
        }
        _ -> do_eyg_blocks(rest, acc)
      }
  }
}

fn until_fence(
  lines: List(String),
  acc: List(String),
) -> #(String, List(String)) {
  case lines {
    [] -> #(string.join(list.reverse(acc), "\n"), [])
    [line, ..rest] ->
      case string.trim(line) {
        "```" -> #(string.join(list.reverse(acc), "\n"), rest)
        _ -> until_fence(rest, [line, ..acc])
      }
  }
}

/// The guide's one ```eyg fence is the fragment of the scenario's app file,
/// not a standalone program: the sh fence below it runs the same bytes as
/// app/main.eyg. The accounting keeps the rule honest - an unaccounted eyg
/// fence fails.
fn check_eyg_fences(path: String) -> List(String) {
  case simplifile.read(path) {
    Error(_) -> ["cannot read " <> path]
    Ok(guide) ->
      case eyg_blocks(guide) {
        [] -> [path <> ": no eyg fences at all - the guide lost its example"]
        ["@hello"] -> []
        [block, ..] -> [
          path
          <> ": an eyg fence this test does not know: "
          <> first_line(block),
        ]
      }
  }
}
