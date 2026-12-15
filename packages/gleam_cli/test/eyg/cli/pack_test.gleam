import eyg/cli/internal/bundle
import eyg/cli/internal/tar
import eyg/cli/pack
import gleam/bit_array
import gleam/list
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
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg")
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
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg")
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
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg")
    |> sandbox.run(sandbox)
  assert string.contains(reason, "unknown reference: @unknown")
}
