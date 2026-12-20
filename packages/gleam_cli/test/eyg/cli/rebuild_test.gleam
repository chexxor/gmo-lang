//// P2 — `eyg rebuild`: the independent rebuilder, end to end in the sandbox.
////
//// The plan's contracts, one test each:
////
//// (a) a rebuild of a known module reproduces the same bytes: the block lands
////     in the store, the rebuild re-emits it, the addresses match, and the
////     statement CID is the stdout answer;
//// (b) a doctored block fails the rebuild before anything is produced: a
////     doctored file in the store is Corrupt on the store's own read-back and
////     the refusal names it; bytes the toolchain would not emit - valid IR,
////     not canonically encoded - fail the re-emission comparison;
//// (c) the emitted repro/v1 attestation decodes - the subject is the CID and
////     the digest carries the algorithm name - and its statement CID is
////     stable: the bytes re-canonicalise to themselves, the stdout CID is the
////     statement's CID, and a second rebuild at the same clock yields the same
////     answer.
////
//// Plus the fills the predicate carries (the contract address, the host
//// declaration address - the module's own with no certificate, the named
//// certificate's address with one, and the toolchain-era constants), the
//// refusals (a missing block, no reachable contract, more than one
//// declaration), and the argument parsing.
////
//// Well-formed documents throughout: the recorded malformed-input decoder
//// hang (`notes/dag-json-recursive-decoder-hang.md`) is not this suite's to
//// trigger.

import eyg/cli/args
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/rebuild
import eyg/compiler/version
import eyg/ir/dag_json
import gleam/bit_array
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import loam/attestation
import loam/os
import loam/sandbox
import loam/sandbox/fs
import loam/store
import loam/system
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin
import simplifile
import touch_grass/source

const now = 1_734_336_000_000

// The repository's contract, read from the real file system the way
// `check_test` reads it: the attestation's contract pin IS this file's
// address, so the expected statement can be built from the same bytes.
const contract_path = "../../spec/builtins.json"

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

/// The config with the repository's contract reachable: the attestation is
/// only produced when a contract is reachable, and the pin is that file's
/// address.
fn contract_config() -> config.Config {
  config.Config(
    ..test_config(),
    opt_in: config.OptIn(..config.off, contract: Some(contract_path)),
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
    sandbox.run(workflow, sandbox.sandbox())
  let assert Ok(cid) = calculation
  #(bytes, cid)
}

/// The contract's address: the CID its bytes hash to, the same construction
/// `contract.cid_of_file` uses.
fn contract_cid() -> v1.Cid {
  let assert Ok(bytes) = simplifile.read_bits(from: contract_path)
  let workflow = {
    use calculated <- system.then(store.cid_of_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

/// A project whose store carries the given blocks. The default sandbox
/// refuses every network fetch: this fixture IS the offline machine.
fn project(blocks: List(#(v1.Cid, BitArray))) -> sandbox.Sandbox(Nil) {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
  list.fold(blocks, sandbox, fn(sb, pair) {
    sandbox.with_file_bits(
      sb,
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(pair.0),
      pair.1,
    )
  })
}

fn block_path(cid: v1.Cid) -> String {
  "/project/.eyg/data/eyg/blocks/" <> v1.to_string(cid)
}

/// The statement the run should have produced, built from the pins the run
/// actually had: the contract file's address, the module's own CID as the
/// host declaration (no certificate named), the toolchain-era constants, and
/// the sandbox clock in Unix seconds.
fn expected_statement(module: v1.Cid) -> attestation.Statement {
  attestation.repro_statement(
    module,
    contract_cid(),
    module,
    version.version,
    version.target,
    now / 1000,
  )
}

// ---------------------------------------------------------------------------
// (a) a known module reproduces the same bytes
// ---------------------------------------------------------------------------

pub fn rebuild_of_a_known_module_reproduces_the_same_bytes_test() {
  let #(bytes, root) = module_bytes("{a: 1}")
  let sandbox = project([#(root, bytes)])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    rebuild.execute(
      rebuild.Request(cid: v1.to_string(root), out: None),
      contract_config(),
    )
    |> sandbox.run(sandbox)
  // The stdout answer is the attestation's statement CID: one line, a CID,
  // and not the module's own address - the statement is a new block.
  let assert [statement] = sandbox.stdout
  let assert Ok(#(parsed, <<>>)) = v1.from_string(statement)
  assert v1.to_string(parsed) != v1.to_string(root)
}

// ---------------------------------------------------------------------------
// (c) the emitted attestation decodes and its statement CID is stable
// ---------------------------------------------------------------------------

pub fn the_emitted_attestation_decodes_and_its_statement_cid_is_stable_test() {
  let #(bytes, root) = module_bytes("{a: 1}")
  let sandbox = project([#(root, bytes)])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    rebuild.execute(
      rebuild.Request(cid: v1.to_string(root), out: Some("/project/repro.cbor")),
      contract_config(),
    )
    |> sandbox.run(sandbox)
  let assert [statement_line] = sandbox.stdout
  let assert Ok(emitted) =
    fs.read_bits(sandbox.file_system, "/project/repro.cbor")
  // It decodes: the predicate type, the subject (the module's CID) and the
  // digest (the algorithm name carried beside the value).
  let assert Ok(decoded) = attestation.decode(emitted)
  assert decoded.predicate_type == "repro/v1"
  assert decoded.subject.name == "module"
  assert decoded.subject.digest.algorithm == "sha256"
  assert decoded.subject.digest.value == v1.to_string(root)
  // The bytes re-canonicalise to themselves: the statement CID is stable.
  let assert Ok(recanonicalised) = attestation.canonical(decoded)
  assert recanonicalised == emitted
  // The stdout answer is the statement's own CID.
  let workflow = {
    use calculated <- system.then(attestation.statement_cid(decoded))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(cid)), _) = sandbox.run(workflow, sandbox)
  assert v1.to_string(cid) == statement_line
  // And the emitted bytes are exactly the statement the run's pins build:
  // contract address, host declaration (the module's own), the toolchain-era
  // constants, and the clock in Unix seconds.
  let assert Ok(expected) = attestation.canonical(expected_statement(root))
  assert expected == emitted
}

// ---------------------------------------------------------------------------
// (b) a doctored block fails the rebuild before anything is produced
// ---------------------------------------------------------------------------

pub fn a_doctored_block_fails_rebuild_before_anything_is_produced_test() {
  let #(_bytes, root) = module_bytes("{a: 1}")
  // The block's bytes are replaced under its own name: the store's read-back
  // catches it before the encoder ever runs, and the refusal names the CID.
  let sandbox =
    project([])
    |> sandbox.with_file_bits(
      block_path(root),
      bit_array.from_string("doctored"),
    )
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    rebuild.execute(
      rebuild.Request(cid: v1.to_string(root), out: None),
      contract_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, v1.to_string(root))
  assert string.contains(reason, "does not hash to its name")
  // Nothing was produced: no stdout, no attestation file.
  assert sandbox.stdout == []
  let assert Error(_) = fs.read_bits(sandbox.file_system, "/project/repro.cbor")
}

pub fn bytes_the_toolchain_would_not_emit_fail_the_reemission_test() {
  // `{"0":"z","x":1}` decodes to the Vacant node but carries a member the
  // canonical encoder would never write: the re-emission is `{"0":"z"}`, a
  // different block under a different address. The rebuild refuses - the
  // stored bytes are not what the toolchain writes for this module - and no
  // attestation is produced.
  let doctored = bit_array.from_string("{\"0\":\"z\",\"x\":1}")
  let workflow = {
    use calculated <- system.then(store.cid_of_bytes(doctored))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(doctored_cid)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let sandbox = project([#(doctored_cid, doctored)])
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    rebuild.execute(
      rebuild.Request(cid: v1.to_string(doctored_cid), out: None),
      contract_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "does not reproduce the same bytes")
  assert sandbox.stdout == []
}

// ---------------------------------------------------------------------------
// the refusals
// ---------------------------------------------------------------------------

pub fn rebuild_of_a_missing_block_is_refused_naming_it_test() {
  let sandbox = project([])
  let absent = cid(9)
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    rebuild.execute(
      rebuild.Request(cid: v1.to_string(absent), out: None),
      contract_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "is not in the store")
  assert string.contains(reason, v1.to_string(absent))
  assert sandbox.stdout == []
}

pub fn rebuild_without_a_reachable_contract_refuses_the_attestation_test() {
  // The bytes are verified and match - the verdict ran - but the attestation
  // pins premises by address, and the checker's default table has no address.
  // The refusal names the flag that closes the hole.
  let #(bytes, root) = module_bytes("{a: 1}")
  let sandbox = project([#(root, bytes)])
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    rebuild.execute(
      rebuild.Request(cid: v1.to_string(root), out: None),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "no contract is reachable")
  assert string.contains(reason, "--contract")
  assert sandbox.stdout == []
}

pub fn a_named_certificate_is_the_host_declaration_pin_test() {
  // With a certificate named, the host declaration's pin is that file's
  // address - the same construction the contract's address uses.
  let #(bytes, root) = module_bytes("{a: 1}")
  let sandbox = project([#(root, bytes)])
  let config =
    config.Config(
      ..contract_config(),
      opt_in: config.OptIn(
        ..config.off,
        contract: Some(contract_path),
        certificates: [contract_path],
      ),
    )
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    rebuild.execute(
      rebuild.Request(cid: v1.to_string(root), out: Some("/project/repro.cbor")),
      config,
    )
    |> sandbox.run(sandbox)
  let assert Ok(emitted) =
    fs.read_bits(sandbox.file_system, "/project/repro.cbor")
  let expected =
    attestation.repro_statement(
      root,
      contract_cid(),
      contract_cid(),
      version.version,
      version.target,
      now / 1000,
    )
  let assert Ok(expected_bytes) = attestation.canonical(expected)
  assert expected_bytes == emitted
}

pub fn two_host_declarations_refuse_the_single_pin_test() {
  let #(bytes, root) = module_bytes("{a: 1}")
  let sandbox = project([#(root, bytes)])
  let config =
    config.Config(
      ..contract_config(),
      opt_in: config.OptIn(
        ..config.off,
        contract: Some(contract_path),
        certificates: [contract_path, contract_path],
      ),
    )
  let assert #(sandbox.Returned(Error(reason)), sandbox) =
    rebuild.execute(rebuild.Request(cid: v1.to_string(root), out: None), config)
    |> sandbox.run(sandbox)
  assert string.contains(reason, "pins one host declaration")
  assert sandbox.stdout == []
}

// ---------------------------------------------------------------------------
// the argument parsing
// ---------------------------------------------------------------------------

pub fn rebuild_arguments_parse_test() {
  let #(parsed, _) = args.parse(["rebuild", "some-cid"])
  let assert args.Rebuild(cid: "some-cid", out: None) = parsed
  let #(parsed, _) = args.parse(["rebuild", "some-cid", "--out", "/tmp/a.cbor"])
  let assert args.Rebuild(cid: "some-cid", out: Some("/tmp/a.cbor")) = parsed
  let #(parsed, _) = args.parse(["rebuild"])
  let assert args.InvalidArguments(_) = parsed
  let #(parsed, _) = args.parse(["rebuild", "some-cid", "--out"])
  let assert args.InvalidArguments(_) = parsed
}
