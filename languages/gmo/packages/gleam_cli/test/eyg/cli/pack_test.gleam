import eyg/cli/helpers
import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/cli/internal/tar
import eyg/cli/pack
import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/bit_array
import gleam/json
import gleam/list
import gleam/option.{Some}
import gleam/string
import loam/sandbox
import loam/sandbox/fs
import loam/system
import multiformats/cid/v1
import touch_grass/source

/// H5, the degenerate shapes that are not errors. An empty entry file holds no
/// program: the pack refuses at the parse, naming the end of input. It never
/// packs a bundle of nothing, and it never guesses that the empty file meant
/// the empty term.
pub fn pack_refuses_an_empty_entry_file_test() {
  let files = [#("/project/empty.eyg", "")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project")
  let assert #(sandbox.Returned(Error(reason)), _) =
    pack.execute(source.File("empty.eyg"), "/out/x.eygpkg", helpers.config)
    |> sandbox.run(sandbox)
  assert string.contains(reason, "unexpected end of input")
}

/// A module whose spine is only `let` declarations — a transformer-only
/// module — packs without a dummy trailing expression: the entry falls
/// back to the block parse, whose tail is `Vacant`. The packed block is
/// the declaration chain itself, nothing appended.
pub fn pack_a_transformer_only_module_without_a_trailing_expression_test() {
  let files = [
    #(
      "/project/field_get.eyg",
      "let helper = (x) -> { !int_add(x, 1) }\n"
        <> "let field_get = {transformer: (arg) -> { Ok(Int(helper(1))) }, effects: []}",
    ),
  ]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project")
  let assert #(sandbox.Returned(Ok(0)), written) =
    pack.execute(
      source.File("field_get.eyg"),
      "/out/field_get.eygpkg",
      helpers.config,
    )
    |> sandbox.run(sandbox)
  let assert [root_text] = written.stdout
  let assert Ok(#(root, <<>>)) = v1.from_string(root_text)
  let assert Ok(bytes) =
    fs.read_bits(written.file_system, "/out/field_get.eygpkg")
  let assert Ok(container) = bundle.parse(bytes)
  let assert [#(block_cid, block_bytes)] = container.blocks
  assert block_cid == root
  let assert Ok(node) = json.parse_bits(block_bytes, dag_json.decoder(Nil))
  // The block is the two lets over a Vacant tail: no trailing expression
  // was invented, and no binding was dropped.
  let assert #(
    ir.Let("helper", _, #(ir.Let("field_get", _, #(ir.Vacant, _)), _)),
    _,
  ) = node
}

/// H5, the degenerate shape that is not an error either: a module with no
/// imports and no exports - the final expression `42` is not an export spine -
/// packs as a bundle of one block, and the root is the CID of the term itself.
/// The bundle layer is export-blind by design: the export set is the record
/// and diff layers' view of a module, never a pack gate.
pub fn pack_a_module_with_no_imports_or_exports_test() {
  let files = [#("/project/mod.eyg", "42")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project")
  let assert #(sandbox.Returned(Ok(0)), written) =
    pack.execute(source.File("mod.eyg"), "/out/mod.eygpkg", helpers.config)
    |> sandbox.run(sandbox)
  let assert [root_text] = written.stdout
  let assert Ok(#(root, <<>>)) = v1.from_string(root_text)
  // The root is the term's own CID: the packed block is the canonical IR of
  // `42`, nothing added, nothing removed.
  assert root == helpers.cid_from_tree(ir.integer(42))
  let assert Ok(bytes) = fs.read_bits(written.file_system, "/out/mod.eygpkg")
  let assert Ok(container) = bundle.parse(bytes)
  let assert [container_root] = container.manifest.roots
  assert container_root == root
  // One block: the module itself. No imports, no closure to walk.
  let assert [#(_, _)] = container.blocks
}

/// `eyg bundle` is local: the bundle it writes is content, and nothing here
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

pub fn pack_rejects_a_free_name_test() {
  let files = [#("/project/app/main.eyg", "typo")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Error(reason)), _) =
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg", helpers.config)
    |> sandbox.run(sandbox)
  assert string.contains(reason, "free name: typo")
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

/// Without `--classes` the pass never runs, so the class hole is still a
/// free name when the loader reaches it: the publish gate rejects it, naming
/// the name. Packing a hole raw was the pre-gate behaviour; §5.2 makes a free
/// name at publish a typo, and the elaborated path above is the only way a
/// hole-shaped module is packed.
pub fn pack_without_the_flag_rejects_the_free_name_test() {
  let files = [#("/project/mod.eyg", class_hole_module)]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project")
  let assert #(sandbox.Returned(Error(reason)), _) =
    pack.execute(source.File("mod.eyg"), "/out/mod.eygpkg", helpers.config)
    |> sandbox.run(sandbox)
  assert string.contains(reason, "free name: monoid")
}

/// The whole path the dispatcher takes: load the config from the environment,
/// then pack. Two sandboxes that run this get bundles a consumer cannot tell
/// apart, whatever the machine's state was.
fn load_config_and_pack(
  entry: source.Input,
  out: String,
) -> system.Effect(Result(Int, String)) {
  use loaded <- system.then(config.load())
  use config <- system.try(case loaded {
    Ok(config) -> Ok(config)
    Error(_) -> Error("config could not be loaded")
  })
  pack.execute(entry, out, config)
}

/// H4: determinism across machines. The same tree, packed in two sandboxes
/// that differ in everything the bundle must not see - the working directory,
/// `HOME`, and every absolute path on the way to the files - produces
/// byte-identical bundles. The config goes through `config.load()`, so the
/// directories derived from `HOME` differ between the two runs too.
pub fn pack_is_byte_identical_across_sandboxes_test() {
  let main = "import \"../lib/foo.eyg\""
  let foo = "\"Hi\""
  let sandbox_a =
    sandbox.sandbox()
    |> sandbox.with_files([
      #("/machine-a/project/app/main.eyg", main),
      #("/machine-a/project/lib/foo.eyg", foo),
    ])
    |> sandbox.with_cwd("/machine-a/project/app")
    |> sandbox.with_env("HOME", "/home/alice")
  let sandbox_b =
    sandbox.sandbox()
    |> sandbox.with_files([
      #("/machine-b/work/app/main.eyg", main),
      #("/machine-b/work/lib/foo.eyg", foo),
    ])
    |> sandbox.with_cwd("/machine-b/work/app")
    |> sandbox.with_env("HOME", "/home/bob")
  let assert #(sandbox.Returned(Ok(0)), written_a) =
    load_config_and_pack(source.File("main.eyg"), "/out/hello.eygpkg")
    |> sandbox.run(sandbox_a)
  let assert #(sandbox.Returned(Ok(0)), written_b) =
    load_config_and_pack(source.File("main.eyg"), "/out/hello.eygpkg")
    |> sandbox.run(sandbox_b)
  // The root CID is the same, and every byte of the bundle is the same.
  assert written_a.stdout == written_b.stdout
  let assert Ok(bytes_a) =
    fs.read_bits(written_a.file_system, "/out/hello.eygpkg")
  let assert Ok(bytes_b) =
    fs.read_bits(written_b.file_system, "/out/hello.eygpkg")
  assert bytes_a == bytes_b
}
