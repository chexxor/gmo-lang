import eyg/cli/compile
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/report
import eyg/compiler/js
import eyg/ir/cid
import eyg/ir/dag_json
import gleam/bit_array
import gleam/crypto
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import loam/os
import loam/sandbox
import loam/sandbox/fs
import midas/continuation.{return}
import multiformats/cid/v1
import touch_grass/source

/// The dependency module the import tests share: a string, so its top level is
/// a single expression that splices cleanly into the importer.
const dep_source = "\"hi from dep\""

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

/// The dependency's tree, its CID, and its block as JSON text - the three
/// things the reference tests need, derived from one parse so they agree.
fn dep_fixture() {
  let assert Ok(dep_node) = source.parse(dep_source, source.Inline)
  let cid_text = v1.to_string(helpers.cid_from_tree(dep_node))
  let block_text = dag_json.to_string(dep_node)
  #(cid_text, block_text, dag_json.to_block(dep_node))
}

fn joined_stdout(sandbox: sandbox.Sandbox(_)) -> String {
  sandbox.stdout |> list.reverse |> string.join("\n")
}

pub fn compile_simple_expression_test() {
  let input = source.Code("3")
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute(input, helpers.config, report.Text, None, False)
    |> sandbox.run(sandbox.sandbox())
  assert Ok(0) == output
  assert ["3"] == sandbox.stdout
}

pub fn compile_module_test() {
  let input = source.Code("let num = 5\nnum")
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute_with_options(
      input,
      helpers.config,
      report.Text,
      None,
      False,
      js.Options(module: True, uncurried: False),
      [],
      [],
    )
    |> sandbox.run(sandbox.sandbox())
  assert Ok(0) == output
  assert ["let num$0 = 5;\nexport default num$0"] == sandbox.stdout
}

pub fn compile_stdin_test() {
  let sandbox = sandbox.sandbox() |> sandbox.with_stdin("45")
  let input = source.Stdin
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute(input, helpers.config, report.Text, None, False)
    |> sandbox.run(sandbox)
  assert Ok(0) == output
  assert ["45"] == sandbox.stdout
}

pub fn compile_file_test() {
  let sandbox = sandbox.sandbox() |> sandbox.with_file("/main.eyg", "145")
  let input = source.File("/main.eyg")
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute(input, helpers.config, report.Text, None, False)
    |> sandbox.run(sandbox)
  assert Ok(0) == output
  assert ["145"] == sandbox.stdout
}

// The fact-7 regression: a module that imports a local file used to reach
// codegen with a `Reference` node still in the tree, and the JS backend
// rendered it as `eygBreak {UnsupportedExpression: "Reference"}`. The
// compiler now inlines the imported module before codegen.

pub fn compile_relative_import_inlines_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(
      "/main.eyg",
      "let greeting = import \"./dep.eyg\"\ngreeting",
    )
    |> sandbox.with_file("/dep.eyg", dep_source)
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute(
      source.File("/main.eyg"),
      helpers.config,
      report.Text,
      None,
      False,
    )
    |> sandbox.run(sandbox)
  assert Ok(0) == output
  let js = joined_stdout(sandbox)
  // The imported module's value is in the output...
  assert string.contains(js, "hi from dep")
  // ...and no reference survived to codegen.
  assert !string.contains(js, "eygBreak")
}

pub fn compile_missing_import_refused_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file("/main.eyg", "let x = import \"./missing.eyg\"\nx")
  let assert #(sandbox.Returned(output), _) =
    compile.execute(
      source.File("/main.eyg"),
      helpers.config,
      report.Text,
      None,
      False,
    )
    |> sandbox.run(sandbox)
  case output {
    Error(reason) -> {
      assert string.contains(reason, "missing.eyg")
    }
    Ok(_) -> panic as "a missing import must be refused, not compiled"
  }
}

pub fn compile_import_cycle_refused_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file("/a.eyg", "let b = import \"./b.eyg\"\nb")
    |> sandbox.with_file("/b.eyg", "let a = import \"./a.eyg\"\na")
  let assert #(sandbox.Returned(output), _) =
    compile.execute(
      source.File("/a.eyg"),
      helpers.config,
      report.Text,
      None,
      False,
    )
    |> sandbox.run(sandbox)
  case output {
    Error(reason) -> {
      assert string.contains(reason, "cycle")
    }
    Ok(_) -> panic as "a cycle must be refused, not walked forever"
  }
}

// The hermetic `--refs` compile: a content reference resolves from the refs
// file alone, and the same module compiles to the same JavaScript whether it
// arrived through the refs file or through the block store.

pub fn compile_refs_hermetic_test() {
  let #(cid_text, block_text, _bytes) = dep_fixture()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(
      "/main.eyg",
      "let greeting = #" <> cid_text <> "\ngreeting",
    )
    |> sandbox.with_file(
      "/refs.json",
      "{\"" <> cid_text <> "\": " <> block_text <> "}",
    )
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute(
      source.File("/main.eyg"),
      helpers.config,
      report.Text,
      Some("/refs.json"),
      True,
    )
    |> sandbox.run(sandbox)
  assert Ok(0) == output
  let js = joined_stdout(sandbox)
  assert string.contains(js, "hi from dep")
  assert !string.contains(js, "eygBreak")
}

pub fn compile_refs_same_js_as_store_test() {
  let #(cid_text, block_text, bytes) = dep_fixture()
  let refs_sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(
      "/main.eyg",
      "let greeting = #" <> cid_text <> "\ngreeting",
    )
    |> sandbox.with_file(
      "/refs.json",
      "{\"" <> cid_text <> "\": " <> block_text <> "}",
    )
  let assert #(sandbox.Returned(refs_output), refs_sandbox) =
    compile.execute(
      source.File("/main.eyg"),
      helpers.config,
      report.Text,
      Some("/refs.json"),
      True,
    )
    |> sandbox.run(refs_sandbox)
  let store_sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(
      "/main.eyg",
      "let greeting = #" <> cid_text <> "\ngreeting",
    )
    |> sandbox.with_file_bits("/home/test/eyg/blocks/" <> cid_text, bytes)
  let assert #(sandbox.Returned(store_output), store_sandbox) =
    compile.execute(
      source.File("/main.eyg"),
      test_config(),
      report.Text,
      None,
      True,
    )
    |> sandbox.run(store_sandbox)
  assert Ok(0) == refs_output
  assert Ok(0) == store_output
  // The M1 verify command: the hermetic compile and the store-resolved
  // compile produce the same JavaScript.
  assert refs_sandbox.stdout == store_sandbox.stdout
}

pub fn compile_refs_missing_entry_refused_test() {
  let #(cid_text, block_text, _bytes) = dep_fixture()
  let other = "#baguqeerat6kjk2gjedpjcv4tuh5qiozijzgbhenep5cjfbe7vgc2ehjcqlma"
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(
      "/main.eyg",
      "let greeting = " <> other <> "\ngreeting",
    )
    // The refs file carries the dep CID, validly; main asks for another.
    |> sandbox.with_file(
      "/refs.json",
      "{\"" <> cid_text <> "\": " <> block_text <> "}",
    )
  let assert #(sandbox.Returned(output), _) =
    compile.execute(
      source.File("/main.eyg"),
      helpers.config,
      report.Text,
      Some("/refs.json"),
      True,
    )
    |> sandbox.run(sandbox)
  case output {
    Error(reason) -> {
      assert string.contains(reason, "no entry for")
    }
    Ok(_) ->
      panic as "a content reference missing from the refs file must be refused"
  }
}

pub fn compile_refs_corrupt_entry_refused_test() {
  // The key is a valid CID, but the block does not hash to it.
  let #(cid_text, _block_text, _bytes) = dep_fixture()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(
      "/main.eyg",
      "let greeting = #" <> cid_text <> "\ngreeting",
    )
    |> sandbox.with_file(
      "/refs.json",
      "{\"" <> cid_text <> "\": {\"0\":\"s\",\"v\":\"tampered\"}}",
    )
  let assert #(sandbox.Returned(output), _) =
    compile.execute(
      source.File("/main.eyg"),
      helpers.config,
      report.Text,
      Some("/refs.json"),
      True,
    )
    |> sandbox.run(sandbox)
  case output {
    Error(reason) -> {
      assert string.contains(reason, "does not hash to its name")
    }
    Ok(_) ->
      panic as "a refs entry that does not hash to its CID must be refused"
  }
}

pub fn compile_offline_without_block_refused_test() {
  let #(cid_text, _block_text, _bytes) = dep_fixture()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file(
      "/main.eyg",
      "let greeting = #" <> cid_text <> "\ngreeting",
    )
  let assert #(sandbox.Returned(output), _) =
    compile.execute(
      source.File("/main.eyg"),
      helpers.config,
      report.Text,
      None,
      True,
    )
    |> sandbox.run(sandbox)
  case output {
    Error(reason) -> {
      assert string.contains(reason, "on disk")
    }
    Ok(_) -> panic as "an offline compile with no block on disk must be refused"
  }
}

pub fn compile_package_without_record_refused_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file("/main.eyg", "let greeting = @nosuchpackage\ngreeting")
  let assert #(sandbox.Returned(output), _) =
    compile.execute(
      source.File("/main.eyg"),
      helpers.config,
      report.Text,
      None,
      False,
    )
    |> sandbox.run(sandbox)
  case output {
    Error(reason) -> {
      assert string.contains(reason, "no record for")
    }
    Ok(_) -> panic as "a package name with no record must be refused"
  }
}

// The compile cache (M5.5): the first compile fills the cache under the
// cache directory, the next identical compile emits the stored bytes, and a
// corrupted entry is recomputed rather than emitted - wrong bytes never
// leave the tool.

fn cache_directory() -> String {
  // test_config puts every directory at /home/test, and the cache lives at
  // `cache_dir/eyg/compile`.
  "/home/test/eyg/compile"
}

fn cache_entries(sandbox: sandbox.Sandbox(Nil)) -> List(String) {
  let assert Ok(entries) =
    fs.read_directory(sandbox.file_system, cache_directory())
  entries
}

/// The CID the emitted bytes hash to, through the same path the cache's own
/// frame checksum uses.
fn cached_cid(js: String) -> v1.Cid {
  cid.from_block(bit_array.from_string(js), fn(data) {
    return(crypto.hash(crypto.Sha256, data))
  })(fn(calculated) { calculated })
}

pub fn compile_cache_hit_and_corruption_test() {
  let config = test_config()
  let sandbox = sandbox.sandbox() |> sandbox.with_file("/main.eyg", "\"three\"")
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute(source.File("/main.eyg"), config, report.Text, None, False)
    |> sandbox.run(sandbox)
  assert Ok(0) == output
  let first = joined_stdout(sandbox)

  // The fill wrote exactly one entry, and the entry is a frame whose
  // checksum matches the bytes it carries.
  let assert [name] = cache_entries(sandbox)
  let assert Ok(frame) =
    fs.read(sandbox.file_system, cache_directory() <> "/" <> name)
  let assert Ok(#(checksum, js)) = string.split_once(frame, "\n")
  assert first == js
  assert v1.to_string(cached_cid(js)) == checksum

  // The second compile emits the same bytes, from the cache: still exactly
  // one entry, and the frame is untouched.
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute(source.File("/main.eyg"), config, report.Text, None, False)
    |> sandbox.run(sandbox)
  assert Ok(0) == output
  // stdout prepends: the head is this run's output alone.
  let assert Ok(second) = list.first(sandbox.stdout)
  assert first == second
  let assert [name] = cache_entries(sandbox)

  // Corrupt the entry: the next compile recomputes instead of emitting the
  // stored bytes, and the recompute overwrites the entry with a valid frame.
  let sandbox =
    sandbox
    |> sandbox.with_file_bits(cache_directory() <> "/" <> name, <<
      255,
      254,
      253,
    >>)
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute(source.File("/main.eyg"), config, report.Text, None, False)
    |> sandbox.run(sandbox)
  assert Ok(0) == output
  let assert Ok(third) = list.first(sandbox.stdout)
  assert first == third
  let assert [name] = cache_entries(sandbox)
  let assert Ok(frame) =
    fs.read(sandbox.file_system, cache_directory() <> "/" <> name)
  let assert Ok(#(checksum, js)) = string.split_once(frame, "\n")
  assert first == js
  assert v1.to_string(cached_cid(js)) == checksum
}

// --- compile-time linking of externs ---

fn compile_linked(
  input: source.Input,
  answers: List(#(String, String)),
  externs: List(#(String, String, String, Int)),
) {
  compile.execute_with_options(
    input,
    helpers.config,
    report.Text,
    None,
    False,
    js.Options(module: False, uncurried: False),
    answers,
    externs,
  )
}

pub fn compile_unfilled_extern_refused_test() {
  let input = source.Code("extern greet : (String) -> String\ngreet(\"hi\")")
  let assert #(sandbox.Returned(output), sandbox) =
    compile.execute(input, helpers.config, report.Text, None, False)
    |> sandbox.run(sandbox.sandbox())
  assert Ok(1) == output
  assert [] == sandbox.stdout
  assert string.contains(
    sandbox.stderr |> list.reverse |> string.join(""),
    "undefined symbol: greet",
  )
}

pub fn compile_extern_eyg_answer_fills_test() {
  let input = source.Code("extern greet : (String) -> String\ngreet(\"hi\")")
  let assert #(sandbox.Returned(output), sandbox) =
    compile_linked(input, [#("greet", "(text) -> { text }")], [])
    |> sandbox.run(sandbox.sandbox())
  assert Ok(0) == output
  assert !string.contains(joined_stdout(sandbox), "NotImplemented")
}

pub fn compile_extern_foreign_answer_emits_eyg_foreign_test() {
  let input =
    source.Code("extern ffi greet : (String) -> String\ngreet(\"hi\")")
  let assert #(sandbox.Returned(output), sandbox) =
    compile_linked(input, [], [#("greet", "./host.mjs", "greet", 1)])
    |> sandbox.run(sandbox.sandbox())
  assert Ok(0) == output
  assert string.contains(
    joined_stdout(sandbox),
    "let greet = eygForeign(\"./host.mjs\", \"greet\", 1)",
  )
}

pub fn compile_extern_foreign_arity_mismatch_refused_test() {
  let input =
    source.Code("extern ffi greet : (String) -> String\ngreet(\"hi\")")
  let assert #(sandbox.Returned(output), sandbox) =
    compile_linked(input, [], [#("greet", "./host.mjs", "greet", 2)])
    |> sandbox.run(sandbox.sandbox())
  assert Ok(1) == output
  assert [] == sandbox.stdout
  assert string.contains(
    sandbox.stderr |> list.reverse |> string.join(""),
    "foreign function of arity 2",
  )
}

pub fn compile_extern_unknown_result_type_passes_category_test() {
  // `Json` is not a type the checker knows: the link keeps the
  // category verdict (callable ascription, foreign binding) and lets
  // use sites constrain the result.
  let input = source.Code("extern ffi decode : (String) -> Json\ndecode(\"x\")")
  let assert #(sandbox.Returned(output), _) =
    compile_linked(input, [], [#("decode", "./host.mjs", "decode", 1)])
    |> sandbox.run(sandbox.sandbox())
  assert Ok(0) == output
}

pub fn compile_extern_ffi_refuses_eyg_answer_test() {
  // `extern ffi` declares a foreign loader: an EYG-source --answer is
  // refused as a kind mismatch, not silently filled.
  let input =
    source.Code("extern ffi greet : (String) -> String\ngreet(\"hi\")")
  let assert #(sandbox.Returned(output), sandbox) =
    compile_linked(input, [#("greet", "(text) -> { text }")], [])
    |> sandbox.run(sandbox.sandbox())
  assert Ok(1) == output
  assert [] == sandbox.stdout
  assert string.contains(
    sandbox.stderr |> list.reverse |> string.join(""),
    "declared `extern ffi` but was answered with EYG source",
  )
}

pub fn compile_plain_extern_refuses_foreign_answer_test() {
  // The mirror image: a plain `extern` takes EYG source only.
  let input = source.Code("extern greet : (String) -> String\ngreet(\"hi\")")
  let assert #(sandbox.Returned(output), sandbox) =
    compile_linked(input, [], [#("greet", "./host.mjs", "greet", 1)])
    |> sandbox.run(sandbox.sandbox())
  assert Ok(1) == output
  assert [] == sandbox.stdout
  assert string.contains(
    sandbox.stderr |> list.reverse |> string.join(""),
    "declared `extern` but was answered with a foreign export",
  )
}
