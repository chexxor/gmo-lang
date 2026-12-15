import eyg/cli/compile
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/report
import eyg/ir/dag_json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import loam/os
import loam/sandbox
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
