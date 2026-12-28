//// §8 step 4, `eyg/source/1` + `eyg/sourcemap/1` wired into the tools:
//// `eyg bundle --with-source` emits the tenant attachments, and a
//// diagnostic against a `Content(cid)` module read from IR JSON draws
//// a caret from the store's source map. Absent the map, the output is
//// the un-enriched one, byte for byte.

import eyg/analysis/inference/levels_j/contextual as infer
import eyg/cli/check
import eyg/cli/diagnostics
import eyg/cli/helpers
import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/cli/internal/contract
import eyg/cli/internal/source_map
import eyg/cli/pack
import eyg/cli/report
import eyg/ir/attachment
import eyg/ir/cid
import eyg/ir/dag_json
import eyg/parser/diagnostic
import gleam/bit_array
import gleam/crypto
import gleam/json
import gleam/list
import gleam/string
import loam/os
import loam/platform/computer
import loam/sandbox
import loam/sandbox/fs
import loam/store
import loam/system
import midas/continuation
import multiformats/cid/v1
import touch_grass/interface
import touch_grass/source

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

fn test_store() -> store.Store {
  store.Store("/home/test/eyg/blocks")
}

fn cid_of(bytes: BitArray) -> v1.Cid {
  cid.from_block(bytes, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(x) { x })
}

fn read_bits(file_system: fs.Entry, path: String) -> BitArray {
  case fs.read_bits(file_system, path) {
    Ok(bytes) -> bytes
    Error(_) -> panic as { "bundle bytes are present: " <> path }
  }
}

// --with-source: the entry and its import each carry a source block
// (the user-written bytes) and a sourcemap block keyed from them, and
// the descriptor agrees with the manifest.
pub fn pack_with_source_carries_source_and_sourcemap_test() {
  let files = [
    #("/project/app/main.eyg", "import \"../lib/foo.eyg\""),
    #("/project/lib/foo.eyg", "!int_add(1, 2)"),
  ]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), written) =
    pack.execute_with_source(
      source.File("main.eyg"),
      "/out/hello.eygpkg",
      test_config(),
      True,
    )
    |> sandbox.run(sandbox)
  let assert [root_text] = written.stdout
  let assert Ok(#(root, <<>>)) = v1.from_string(root_text)
  let assert Ok(container) =
    bundle.parse(read_bits(written.file_system, "/out/hello.eygpkg"))
  // Two modules (entry + import), two attachments each.
  assert list.length(container.manifest.attachments) == 4
  assert list.length(container.attachment_blocks) == 4
  let tags =
    list.map(container.manifest.attachments, fn(a) { a.tag })
    |> list.sort(string.compare)
  assert tags
    == [
      "eyg/source/1",
      "eyg/source/1",
      "eyg/sourcemap/1",
      "eyg/sourcemap/1",
    ]
  // Every attachment is `for` one of the two delivered blocks.
  let delivered =
    list.map(container.blocks, fn(block) { block.0 }) |> list.prepend(root)
  assert list.all(container.manifest.attachments, fn(a) {
    list.any(delivered, fn(d) { v1.to_string(d) == v1.to_string(a.for) })
  })
  // The descriptor the tar carries states the same attachment set.
  let assert Ok(descriptor) = bundle.parse_descriptor(container.descriptor.1)
  assert descriptor.attachments == container.manifest.attachments
  assert descriptor.roots == container.manifest.roots
  // The dependency's source block is its user-written bytes.
  let dep_cid = case
    list.filter(container.blocks, fn(block) {
      v1.to_string(block.0) != v1.to_string(root)
    })
  {
    [block] -> block.0
    _ -> panic as "exactly one dependency block"
  }
  let dep_source = case
    list.find(container.manifest.attachments, fn(a) {
      a.tag == "eyg/source/1" && v1.to_string(a.for) == v1.to_string(dep_cid)
    })
  {
    Ok(attachment) ->
      case
        list.find(container.attachment_blocks, fn(block) {
          v1.to_string(block.0) == v1.to_string(attachment.cid)
        })
      {
        Ok(block) -> block.1
        Error(_) -> panic as "the dependency source block is carried"
      }
    Error(_) -> panic as "a source attachment for the dependency"
  }
  assert bit_array.to_string(dep_source) == Ok("!int_add(1, 2)")
}

pub fn pack_with_source_is_byte_identical_across_runs_test() {
  let files = [#("/project/app/main.eyg", "42")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), first) =
    pack.execute_with_source(
      source.File("main.eyg"),
      "/out/hello.eygpkg",
      test_config(),
      True,
    )
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(0)), second) =
    pack.execute_with_source(
      source.File("main.eyg"),
      "/out/hello.eygpkg",
      test_config(),
      True,
    )
    |> sandbox.run(first)
  assert read_bits(first.file_system, "/out/hello.eygpkg")
    == read_bits(second.file_system, "/out/hello.eygpkg")
}

pub fn pack_without_source_carries_no_attachments_test() {
  let files = [#("/project/app/main.eyg", "42")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), written) =
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg", test_config())
    |> sandbox.run(sandbox)
  let assert Ok(container) =
    bundle.parse(read_bits(written.file_system, "/out/hello.eygpkg"))
  assert container.manifest.attachments == []
  assert container.attachment_blocks == []
}

// ------------------------------------------------------------------
// The caret: a module read from IR JSON (the `Content(cid)` / `Json`
// annotation shape the store path produces) is blamed at an occurrence
// address; with its source and map in the store, the diagnostic
// renders the source line and caret for that address.

const bad_module = "!int_add(1, \"2\")"

fn json_tree(module_cid: v1.Cid) {
  let assert Ok(parsed) =
    source.parse_input(bad_module, source.File("/imported/bad.eyg"))
  let bytes = dag_json.to_block(parsed)
  let json_text = case bit_array.to_string(bytes) {
    Ok(text) -> text
    Error(_) -> panic as "the block is text"
  }
  let assert Ok(tree) =
    json.parse(
      json_text,
      dag_json.decoder(source.Location(source.Content(module_cid), source.Json)),
    )
  tree
}

fn bad_module_cid() -> v1.Cid {
  let assert Ok(parsed) =
    source.parse_input(bad_module, source.File("/imported/bad.eyg"))
  cid_of(dag_json.to_block(parsed))
}

fn land_attachment(
  sandbox: sandbox.Sandbox(a),
  for_: v1.Cid,
  tag: String,
  code: Int,
  bytes: BitArray,
) -> #(v1.Cid, sandbox.Sandbox(a)) {
  let attachment_cid = helpers.attachment_cid(code, bytes)
  let assert #(sandbox.Returned(Ok(Nil)), landed) =
    store.put(test_store(), attachment_cid, bytes) |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(Nil)), indexed) =
    store.index_add(test_store(), for_, tag, attachment_cid)
    |> sandbox.run(landed)
  #(attachment_cid, indexed)
}

fn reports_for(tree) -> system.Effect(List(infer.Report(source.Location))) {
  use declared <- system.then(contract.declare(helpers.config))
  case declared {
    Error(_) -> system.Done([])
    Ok(#(grant, _foreign)) -> {
      let context =
        infer.pure()
        |> infer.with_effects(interface.types(computer.effects()))
        |> infer.with_builtins(grant)
      use #(_, _, errors, _) <- system.then(check.check_from(
        tree,
        "/project",
        context,
        helpers.state(),
      ))
      system.Done(errors)
    }
  }
}

fn render_enriched(
  tree,
  sandbox: sandbox.Sandbox(a),
) -> #(String, sandbox.Sandbox(a)) {
  let workflow = {
    use errors <- system.then(reports_for(tree))
    use enriched <- system.then(diagnostics.from_analysis_enriched(
      errors,
      "/project",
      test_store(),
    ))
    system.Done(diagnostic.render(enriched))
  }
  let assert #(sandbox.Returned(text), landed) =
    workflow |> sandbox.run(sandbox)
  #(text, landed)
}

pub fn enriched_diagnostic_draws_caret_in_content_module_test() {
  let module_cid = bad_module_cid()
  let tree = json_tree(module_cid)
  let sandbox = sandbox.sandbox()
  // Land the tenant attachments for the module, the way `add` does.
  let assert Ok(map_bytes) = source_map.from_source(module_cid, bad_module)
  let #(_source_cid, sandbox) =
    land_attachment(
      sandbox,
      module_cid,
      "eyg/source/1",
      attachment.source_code,
      bit_array.from_string(bad_module),
    )
  let #(_map_cid, sandbox) =
    land_attachment(
      sandbox,
      module_cid,
      "eyg/sourcemap/1",
      attachment.sourcemap_code,
      map_bytes,
    )
  let #(rendered, _) = render_enriched(tree, sandbox)
  // The primary site draws the source line and caret under the
  // string argument. (The frame site stays NoText: it carries no
  // occurrence address to key on - see diagnostics.from_analysis_enriched.)
  assert string.contains(rendered, "→ in #" <> v1.to_string(module_cid) <> ":1")
  assert string.contains(rendered, "1 | !int_add(1, \"2\")")
  assert string.contains(rendered, "^" <> "^")
}

pub fn enriched_diagnostic_without_map_is_byte_identical_test() {
  let module_cid = bad_module_cid()
  let tree = json_tree(module_cid)
  let workflow = {
    use errors <- system.then(reports_for(tree))
    let plain = diagnostic.render(diagnostics.from_analysis(errors, "/project"))
    use enriched <- system.then(diagnostics.from_analysis_enriched(
      errors,
      "/project",
      test_store(),
    ))
    system.Done(#(plain, diagnostic.render(enriched)))
  }
  let assert #(sandbox.Returned(#(plain, enriched)), _) =
    workflow |> sandbox.run(sandbox.sandbox())
  // Absent map: the enriched form is the un-enriched form, exactly.
  assert enriched == plain
  assert string.contains(enriched, "(no source; node paths unavailable)")
}

// A CLI-level fallback: an imported `.eyg.json` dependency whose
// document shape does not match the term (an extra member) is read
// positionless, and `check` reports the NoText fallback, exit 1.
pub fn check_json_dependency_falls_back_to_no_text_test() {
  let assert Ok(parsed) =
    source.parse_input(bad_module, source.File("/project/bad.eyg"))
  let json_text = case bit_array.to_string(dag_json.to_block(parsed)) {
    Ok(text) -> text
    Error(_) -> panic as "the block is text"
  }
  let with_extra = case string.split_once(json_text, "{") {
    Ok(#(before, after)) -> before <> "{\"extra\": 1, " <> after
    Error(_) -> panic as "the JSON text opens with an object"
  }
  let files = [
    #("/project/main.eyg", "import \"./bad.eyg.json\""),
    #("/project/bad.eyg.json", with_extra),
  ]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project")
  let assert #(sandbox.Returned(Ok(1)), checked) =
    check.execute(source.File("main.eyg"), helpers.config, report.Text)
    |> sandbox.run(sandbox)
  let assert [message] = checked.stderr
  assert string.contains(message, "type mismatch")
  assert string.contains(message, "(no source; node paths unavailable)")
}
