import eyg/cli/helpers
import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/cli/internal/tar
import eyg/cli/pack
import gleam/bit_array
import gleam/list
import gleam/option.{Some}
import gleam/string
import loam/sandbox
import loam/sandbox/fs
import multiformats/cid/v1
import touch_grass/source

/// `eyg pack` is local: the bundle it writes is content, and nothing here
/// touches the network. The tests pack real files in the sandbox and read the
/// bundle back through the container parser, so what they prove is the shape
/// `eyg add` will see.
pub fn pack_writes_a_bundle_of_the_module_and_its_imports_test() {
  let files = [
    #("/project/app/main.eyg", "import \"../lib/foo.eyg\""),
    #("/project/lib/foo.eyg", "\"Hi\""),
  ]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), written) =
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg", helpers.config)
    |> sandbox.run(sandbox)
  // Standard output carries the root CID, and nothing else.
  let assert [root_text] = written.stdout
  let assert Ok(#(root, <<>>)) = v1.from_string(root_text)
  // The written file parses back as a bundle of exactly this root and its
  // two blocks - the entry and the import it pulls in.
  let assert Ok(bytes) = fs.read_bits(written.file_system, "/out/hello.eygpkg")
  let assert Ok(container) = bundle.parse(bytes)
  assert container.manifest.roots == [root]
  assert list.length(container.blocks) == 2
  // The root block is the entry module's own bytes.
  let assert Ok(entries) = tar.read(bytes, tar.default_limits)
  case list.find(entries, fn(entry) { entry.name == "manifest.json" }) {
    Ok(manifest) -> {
      let assert Ok(text) = bit_array.to_string(manifest.contents)
      assert string.contains(text, v1.to_string(root))
    }
    Error(Nil) -> panic as "the bundle has a manifest"
  }
}

pub fn pack_refuses_an_import_that_does_not_resolve_test() {
  let files = [#("/project/app/main.eyg", "import \"../lib/nowhere.eyg\"")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Error(reason)), _) =
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg", helpers.config)
    |> sandbox.run(sandbox)
  assert string.contains(reason, "unknown reference")
}

pub fn pack_refuses_a_package_reference_it_cannot_resolve_locally_test() {
  let files = [#("/project/app/main.eyg", "@unknown")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Error(reason)), _) =
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg", helpers.config)
    |> sandbox.run(sandbox)
  assert string.contains(reason, "unknown reference: @unknown")
}

/// The monoid class of the guide, as the JSON a caller hands `--classes`.
const monoid_table: String =
  "[{\"label\": \"monoid\", \"parameter\": 1, \"tail\": 2, \"fields\": ["
  <> "[\"empty\", [\"var\", 1]],"
  <> "[\"append\", [\"fun\", [\"var\", 1], \"empty\", [\"fun\", [\"var\", 1], \"empty\", [\"var\", 1]]]]"
  <> "]}]"

/// A module with a class hole and its instance in scope: the one shape the
/// 0.2 probe packed raw, and the shape the C3 fix must resolve before hashing.
const class_hole_module: String =
  "let sum_pair = (d, x, y) -> { d.append(x, y) }\n"
  <> "let monoid_int = {empty: 0, append: (a, b) -> { a }}\n"
  <> "sum_pair(monoid, 1, 2)"

/// The 0.2 decision, pinned: packing with `--classes` runs the class-dictionary
/// pass before hashing, so the bundle's root block carries the resolved instance
/// (`monoid_int`), not the class hole (`monoid`). A consumer adding this bundle
/// needs no table.
pub fn pack_elaborates_a_class_hole_before_hashing_test() {
  let files = [#("/project/mod.eyg", class_hole_module)]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project")
  let config =
    config.with_classes(helpers.config, Some(source.Code(monoid_table)))
  let assert #(sandbox.Returned(Ok(0)), written) =
    pack.execute(source.File("mod.eyg"), "/out/mod.eygpkg", config)
    |> sandbox.run(sandbox)
  // Standard output carries the root CID, and nothing else.
  let assert [root_text] = written.stdout
  let assert Ok(#(root_cid, <<>>)) = v1.from_string(root_text)
  let assert Ok(bytes) = fs.read_bits(written.file_system, "/out/mod.eygpkg")
  let assert Ok(container) = bundle.parse(bytes)
  // One module, no imports: one block, the root.
  let assert [#(root, root_bytes)] = container.blocks
  assert root == root_cid
  let assert Ok(block_text) = bit_array.to_string(root_bytes)
  // The class hole is gone from the packed IR...
  assert False == string.contains(block_text, "{\"0\":\"v\",\"l\":\"monoid\"}")
  // ...and the resolved instance is what the block carries.
  assert True == string.contains(block_text, "\"l\":\"monoid_int\"")
}

/// Without `--classes` the pass never runs, so the same module packs with the
/// hole as it was written: the flag is the only switch, and one that is not given
/// changes nothing about what is packed.
pub fn pack_without_the_flag_still_carries_the_hole_test() {
  let files = [#("/project/mod.eyg", class_hole_module)]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project")
  let assert #(sandbox.Returned(Ok(0)), written) =
    pack.execute(source.File("mod.eyg"), "/out/mod.eygpkg", helpers.config)
    |> sandbox.run(sandbox)
  let assert Ok(bytes) = fs.read_bits(written.file_system, "/out/mod.eygpkg")
  let assert Ok(container) = bundle.parse(bytes)
  let assert [#(_root, root_bytes)] = container.blocks
  let assert Ok(block_text) = bit_array.to_string(root_bytes)
  // The hole is packed as written when no table was named.
  assert True == string.contains(block_text, "{\"0\":\"v\",\"l\":\"monoid\"}")
}
