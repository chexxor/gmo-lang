import eyg/cli/add
import eyg/cli/helpers
import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/cli/internal/tar
import eyg/cli/pack
import eyg/ir/cid
import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/bit_array
import gleam/crypto
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import kryptos/eddsa
import loam/attestation
import loam/attestation_record
import loam/cbor
import loam/os
import loam/records
import loam/sandbox
import loam/sandbox/fs
import loam/store
import loam/system
import midas/continuation
import multiformats/cid/v1
import touch_grass/source

/// `eyg add` is the moment a bundle becomes local fact, so the tests patch the
/// bundle and check exactly what lands: verified blocks under the data
/// directory, a record that resolves the name to the root, and - the property
/// that makes add safe to run on anything - no module code ever executes.
fn test_config() -> config.Config {
  config.Config(
    client: helpers.config.client,
    dirs: os.Directories(
      config_dir: "/home/test",
      cache_dir: "/home/test",
      data_dir: "/home/test",
    ),
    styled: False,
    opt_in: config.off,
  )
}

fn test_registry() -> records.Registry {
  records.Registry("/home/test/eyg/records")
}

fn test_store() -> store.Store {
  store.Store("/home/test/eyg/blocks")
}

fn cid_of(bytes: BitArray) -> v1.Cid {
  cid.from_block(bytes, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(x) { x })
}

fn sample_bundle() -> BitArray {
  let root = cid_of(bit_array.from_string("the root module"))
  let dependency = cid_of(bit_array.from_string("the imported module"))
  let blocks = [
    #(root, bit_array.from_string("the root module"), [dependency]),
    #(dependency, bit_array.from_string("the imported module"), []),
  ]
  let assert Ok(bytes) =
    bundle.build([root], blocks, helpers.release_for([root]), [], [])
  bytes
}

pub fn add_lands_every_block_and_records_the_root_test() {
  let bytes = sample_bundle()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
    |> sandbox.with_now(1234)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  // Standard output names what landed.
  let assert [text] = landed.stdout
  assert string.contains(text, "hello")
  // The record resolves the name to the root, unkeyed, at the sandbox clock;
  // every block is in the store under its CID.
  let workflow = {
    use found <- system.then(records.get(test_registry(), "hello"))
    use root_landed <- system.then(store.has(test_store(), sample_root()))
    use dependency_landed <- system.then(store.has(
      test_store(),
      sample_dependency(),
    ))
    system.Done(#(found, root_landed, dependency_landed))
  }
  let assert #(sandbox.Returned(#(found, root_landed, dependency_landed)), _) =
    workflow |> sandbox.run(landed)
  case found {
    Some(record) -> {
      assert v1.to_string(record.module) == v1.to_string(sample_root())
      assert record.trust == records.Unkeyed
      assert record.added_at == 1234
    }
    None -> panic as "the record landed"
  }
  assert root_landed
  assert dependency_landed
}

pub fn add_refuses_a_block_whose_bytes_do_not_match_its_cid_test() {
  let bytes = sample_bundle()
  let assert Ok(entries) = tar.read(bytes, tar.default_limits)
  // The same tar, with one block's bytes replaced: the name still says one
  // CID, the bytes hash to another.
  let tampered_name = "blocks/" <> v1.to_string(sample_dependency())
  let tampered =
    tar.write(
      list.map(entries, fn(entry) {
        case entry.name {
          name if name == tampered_name ->
            tar.Entry(
              name: entry.name,
              contents: bit_array.from_string("tampered bytes instead"),
            )
          _ -> entry
        }
      }),
    )
  let assert Ok(tampered) = tampered
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", tampered)
  let assert #(sandbox.Returned(Error(reason)), refused) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  assert string.contains(reason, "do not hash to")
  // A refused add records nothing: the name still resolves nowhere.
  let workflow = records.get(test_registry(), "hello")
  let assert #(sandbox.Returned(None), _) = workflow |> sandbox.run(refused)
}

pub fn add_refuses_to_overwrite_an_existing_record_test() {
  let bytes = sample_bundle()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
    |> sandbox.with_now(1)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  // The same add again: an unkeyed add never overwrites a record.
  let assert #(sandbox.Returned(Error(reason)), _) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  assert string.contains(reason, "already exists")
}

pub fn add_records_under_the_given_name_test() {
  let bytes = sample_bundle()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/hello.eygpkg", Some("greeting"), test_config())
    |> sandbox.run(sandbox)
  let workflow = records.get(test_registry(), "greeting")
  let assert #(sandbox.Returned(Some(record)), _) =
    workflow |> sandbox.run(landed)
  assert v1.to_string(record.module) == v1.to_string(sample_root())
}

/// F12/F30: the `--as` name is held to the surface rule - a name the `@`
/// grammar cannot spell is refused here, not on a consumer's machine.
pub fn add_refuses_an_unspellable_as_name_test() {
  let bytes = sample_bundle()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
  let assert #(sandbox.Returned(Error(reason)), _) =
    add.execute("/bundles/hello.eygpkg", Some("greeting-pkg"), test_config())
    |> sandbox.run(sandbox)
  assert string.contains(reason, "not a name the language can spell")
}

/// H5: a bundle of one block resolves like any other. The record names the
/// single root, the block lands under its CID, and nothing in the resolver asks
/// whether the module exports anything - a bundle is a module and its closure,
/// and an empty closure is not a degenerate bundle, it is a bundle.
pub fn add_resolves_a_single_block_bundle_test() {
  let root = cid_of(bit_array.from_string("the only module"))
  let blocks = [#(root, bit_array.from_string("the only module"), [])]
  let assert Ok(bytes) =
    bundle.build([root], blocks, helpers.release_for([root]), [], [])
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/solo.eygpkg", bytes)
    |> sandbox.with_now(1234)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/solo.eygpkg", Some("solo"), test_config())
    |> sandbox.run(sandbox)
  let workflow = {
    use found <- system.then(records.get(test_registry(), "solo"))
    use root_landed <- system.then(store.has(test_store(), root))
    system.Done(#(found, root_landed))
  }
  let assert #(sandbox.Returned(#(found, root_landed)), _) =
    workflow |> sandbox.run(landed)
  case found {
    Some(record) -> {
      assert v1.to_string(record.module) == v1.to_string(root)
    }
    None -> panic as "the record landed"
  }
  assert root_landed
}

pub fn add_is_inert_for_a_module_with_effectful_top_levels_test() {
  // A module whose top level performs an effect. If add evaluated it, the
  // marker file would appear; add parses, verifies and records, and that is
  // all.
  let files = [
    #(
      "/project/app/main.eyg",
      "perform WriteFile({path: \"/marker.txt\", contents: !string_to_binary(\"x\")})",
    ),
  ]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), packed) =
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg", test_config())
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/out/hello.eygpkg", Some("performer"), test_config())
    |> sandbox.run(packed)
  // The record landed, and the marker never appeared.
  let workflow = records.get(test_registry(), "performer")
  let assert #(sandbox.Returned(Some(_)), landed) =
    workflow |> sandbox.run(landed)
  let marker = fs.read(landed.file_system, "/marker.txt")
  case marker {
    Error(_) -> Nil
    Ok(_) -> panic as "add ran the module it landed"
  }
}

pub fn add_prints_the_derived_requirements_test() {
  // A bundle whose single block is a real IR module: `let x = !equal;
  // perform ReadFile`. The report derives the name list from the walk and
  // states the effect row under the declarations in scope, splits `equal`
  // against the reachable contract - none is, in the sandbox, so the
  // checker's default table carries it - and names the contract as none
  // reachable. One write: what landed, and what the package requires.
  let node = ir.let_("x", ir.builtin("equal"), ir.perform("ReadFile"))
  let root = cid_of(dag_json.to_block(node))
  let assert Ok(bytes) =
    bundle.build(
      [root],
      [#(root, dag_json.to_block(node), [])],
      helpers.release_for([root]),
      [],
      [],
    )
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
    |> sandbox.with_now(1234)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  let assert [text] = landed.stdout
  assert string.contains(text, "Added hello")
  assert string.contains(text, "builtins: !equal")
  assert string.contains(text, "host grants needed: none")
  assert string.contains(
    text,
    "declared effects (under your declarations): ReadFile",
  )
  assert string.contains(text, "contract: none reachable")
}

/// H6: a signed statement whose digest names an algorithm this toolchain
/// does not know is not counted as an attestation for the landed CID - its
/// value is not a hash under a known algorithm, so counting it would claim
/// a fact the toolchain cannot verify. The refusal that names it is `eyg
/// attest show`/`verify`'s; the count here must not claim it.
pub fn add_does_not_count_an_unknown_digest_algorithm_statement_test() {
  let root = sample_root()
  // The statement: the repro/v1 predicate the producer writes, with the
  // subject digest's algorithm named sha512 and its value the root's CID.
  let attestation.Statement(subject: _, predicate_type:, predicate:) =
    attestation.repro_statement(
      root,
      root,
      root,
      "1",
      "javascript",
      1_734_336_000,
    )
  let statement =
    attestation.Statement(
      subject: attestation.Subject(
        name: "module",
        digest: attestation.Digest(
          algorithm: "sha512",
          value: v1.to_string(root),
        ),
      ),
      predicate_type: predicate_type,
      predicate: predicate,
    )
  let assert Ok(statement_bytes) = attestation.canonical(statement)
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let record =
    attestation_record.AttestationRecord(
      statement: statement_bytes,
      issuer: eddsa.public_key_to_bytes(public_key),
      issued: 1_734_336_000,
    )
  let assert Ok(signature) = attestation_record.sign(record, private_key)
  let assert Ok(envelope) = attestation_record.envelope(record, [signature])
  let assert Ok(signed) = attestation_record.signed_bytes(envelope)
  let statement_workflow = {
    use statement_cid <- system.then(cbor.cid_of_canonical_bytes(
      statement_bytes,
    ))
    system.Done(statement_cid)
  }
  let assert #(sandbox.Returned(Ok(statement_cid)), _) =
    sandbox.run(statement_workflow, sandbox.sandbox())
  let record_workflow = {
    use record_cid <- system.then(cbor.cid_of_canonical_bytes(signed))
    system.Done(record_cid)
  }
  let assert #(sandbox.Returned(Ok(record_cid)), _) =
    sandbox.run(record_workflow, sandbox.sandbox())
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", sample_bundle())
    |> sandbox.with_file_bits(
      "/home/test/eyg/attestations/"
        <> v1.to_string(statement_cid)
        <> "/"
        <> v1.to_string(record_cid),
      envelope,
    )
    |> sandbox.with_now(1234)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  let assert [report] = landed.stdout
  assert string.contains(report, "Added hello")
  assert string.contains(report, "attestations in the local store: none")
}

pub fn add_refuses_a_contract_cid_the_store_does_not_carry_test() {
  // The contract resolves BEFORE anything lands: a `--contract` CID the
  // store does not carry is a refusal that names the address, and the
  // refusal leaves no record and no block behind.
  let bytes = sample_bundle()
  let absent = v1.to_string(cid_of(bit_array.from_string("nobody landed it")))
  let config =
    config.Config(
      ..test_config(),
      opt_in: config.OptIn(..config.off, contract: Some(absent)),
    )
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
    |> sandbox.with_now(1234)
  let assert #(sandbox.Returned(Error(reason)), landed) =
    add.execute("/bundles/hello.eygpkg", None, config)
    |> sandbox.run(sandbox)
  assert string.contains(reason, "not in the store")
  assert [] == landed.stdout
}

// The sample bundle's two CIDs, named for the assertions above.
fn sample_root() -> v1.Cid {
  cid_of(bit_array.from_string("the root module"))
}

fn sample_dependency() -> v1.Cid {
  cid_of(bit_array.from_string("the imported module"))
}
