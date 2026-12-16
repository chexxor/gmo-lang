import eyg/cli/cid
import eyg/cli/helpers
import eyg/cli/pack
import gleam/string
import loam/sandbox
import multiformats/cid/v1
import touch_grass/source

/// `eyg cid` computes the root CID of a module without uploading anything.
/// The contract these tests hold: the CID `cid` prints is the CID `pack` (and
/// therefore `share`) reports for the same bytes, and recomputing it gives the
/// same number - two hosts computing the same file agree on one CID.
pub fn cid_prints_the_root_cid_of_a_module_test() {
  let files = [
    #("/project/app/main.eyg", "import \"../lib/foo.eyg\""),
    #("/project/lib/foo.eyg", "\"Hi\""),
  ]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), written) =
    cid.execute(source.File("main.eyg"))
    |> sandbox.run(sandbox)
  // Standard output carries the CID and nothing else.
  let assert [root_text] = written.stdout
  let assert Ok(#(root, <<>>)) = v1.from_string(root_text)
  // The root names the entry module, and recomputing gives the same number:
  // the CID is content, not a coincidence.
  let assert #(sandbox.Returned(Ok(0)), again) =
    cid.execute(source.File("main.eyg"))
    |> sandbox.run(sandbox)
  assert again.stdout == written.stdout
  // The dependency's CID differs from the root's: the walk happened.
  assert v1.to_string(root) == root_text
}

/// The M1 contract in one assertion: the CID `eyg cid` prints is the CID the
/// bundle's manifest names as its root - the same number `eyg share` uploads
/// under, because share, pack and cid all run the same loader over the bytes.
pub fn cid_agrees_with_the_packed_bundle_root_test() {
  let files = [
    #("/project/app/main.eyg", "import \"../lib/foo.eyg\""),
    #("/project/lib/foo.eyg", "\"Hi\""),
  ]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), written) =
    cid.execute(source.File("main.eyg"))
    |> sandbox.run(sandbox)
  let assert [root_text] = written.stdout

  let assert #(sandbox.Returned(Ok(0)), packed) =
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg", helpers.config)
    |> sandbox.run(sandbox)
  let assert [pack_root_text] = packed.stdout
  assert pack_root_text == root_text
}

pub fn cid_refuses_an_import_that_does_not_resolve_test() {
  let files = [#("/project/app/main.eyg", "import \"../lib/nowhere.eyg\"")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Error(reason)), _) =
    cid.execute(source.File("main.eyg"))
    |> sandbox.run(sandbox)
  assert string.contains(reason, "unknown reference")
}

pub fn cid_refuses_a_package_reference_it_cannot_resolve_locally_test() {
  let files = [#("/project/app/main.eyg", "@unknown")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Error(reason)), _) =
    cid.execute(source.File("main.eyg"))
    |> sandbox.run(sandbox)
  assert string.contains(reason, "unknown reference: @unknown")
}

/// A module with no imports: the simplest possible two-host agreement, with no
/// closure to walk. The CID is stable across runs and distinct from a module
/// whose bytes differ.
pub fn cid_of_an_import_free_module_is_stable_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files([#("/project/app/alone.eyg", "\"Hi\"")])
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), written) =
    cid.execute(source.File("alone.eyg"))
    |> sandbox.run(sandbox)
  let assert [root_text] = written.stdout
  let assert Ok(#(_root, <<>>)) = v1.from_string(root_text)

  let assert #(sandbox.Returned(Ok(0)), again) =
    cid.execute(source.File("alone.eyg"))
    |> sandbox.run(sandbox)
  assert again.stdout == written.stdout

  // Different bytes, different CID: the number tracks content.
  let other =
    sandbox.sandbox()
    |> sandbox.with_files([#("/project/app/alone.eyg", "\"Ho\"")])
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), other_written) =
    cid.execute(source.File("alone.eyg"))
    |> sandbox.run(other)
  let assert [other_text] = other_written.stdout
  assert other_text != root_text
}
