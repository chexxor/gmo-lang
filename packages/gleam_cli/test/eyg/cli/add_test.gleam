import eyg/cli/add
import eyg/cli/helpers
import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/cli/internal/tar
import eyg/cli/pack
import eyg/ir/cid
import gleam/bit_array
import gleam/crypto
import gleam/list
import gleam/option.{None, Some}
import gleam/string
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
  let assert Ok(bytes) = bundle.build([root], blocks)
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
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg")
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

// The sample bundle's two CIDs, named for the assertions above.
fn sample_root() -> v1.Cid {
  cid_of(bit_array.from_string("the root module"))
}

fn sample_dependency() -> v1.Cid {
  cid_of(bit_array.from_string("the imported module"))
}
