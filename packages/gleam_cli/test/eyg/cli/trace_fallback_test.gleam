//// W4 — `eyg trace` Phase-1 fallback: honest frames for NoText modules.
////
//// The plan's contract, end to end in the sandbox:
////
//// (a) a runtime error inside an added package prints a frame naming the
////     module CID and stating node paths are unavailable for NoText modules -
////     here a package landed through the record tier and the store (what
////     `eyg add` lands), a program that reaches into it, and the failure the
////     package performs;
//// (b) it runs offline - the default sandbox refuses every fetch, and the
////     record + store answer the resolution without one.
////
//// The full form (node paths into the IR, source spans) stays behind the
//// B4/T12 trigger and is NOT built here: the fallback renders over the frame
//// machinery that already exists (`loam/execute` Frame/`source.Location`,
//// `diagnostic.render`), and the only new thing it says is what the row
//// cannot: ` (no source; node paths unavailable)`.
////
//// Well-formed documents throughout: the recorded malformed-input decoder
//// hang (`notes/dag-json-recursive-decoder-hang.md`) is not this suite's to
//// trigger.

import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/cli/report
import eyg/cli/run
import eyg/ir/dag_json
import gleam/json
import gleam/string
import loam/os
import loam/sandbox
import loam/store
import loam/system
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin
import touch_grass/source

const now = 1_734_336_000_000

// ---------------------------------------------------------------------------
// fixtures
// ---------------------------------------------------------------------------

fn test_config() -> config.Config {
  config.Config(
    client: client.Client(origin: origin.https("hub.test"), mirrors: []),
    dirs: os.Directories(
      config_dir: "/project/.eyg/config",
      cache_dir: "/project/.eyg/cache",
      data_dir: "/project/.eyg/data",
    ),
    styled: False,
    opt_in: config.off,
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

/// The local record that binds a package name to a module CID - the file
/// `eyg add` writes, in the form the record registry reads.
fn record_json(name: String, module: v1.Cid) -> String {
  json.to_string(
    json.object([
      #("spec", json.string("eyg/pkg/1")),
      #("name", json.string(name)),
      #("module", json.string(v1.to_string(module))),
      #("trust", json.string("unkeyed")),
      #("added_at", json.int(now)),
    ]),
  )
}

/// The added package: a module whose entry point aborts one call deep. The
/// failure happens inside the module, so the frame the reader follows into
/// the package is the NoText frame this contract is about.
const aborting_module =
  "let inner = (x) -> {\n  perform Abort(\"bad value\")\n}\n"
  <> "let outer = (x) -> {\n  inner(x)\n}\n"
  <> "outer"

// ---------------------------------------------------------------------------
// (a) + (b) the frame names the CID, says node paths are unavailable, offline
// ---------------------------------------------------------------------------

pub fn a_runtime_error_inside_an_added_package_names_the_cid_and_says_node_paths_are_unavailable_test() {
  let #(bytes, cid) = module_bytes(aborting_module)

  // The project the tests drive: `/project/main.eyg` references `@helper`,
  // the record binds `helper` to the module CID, and the store carries the
  // module block. The default sandbox refuses every fetch: the resolution
  // answers from the record and the store alone - contract (b).
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
    |> sandbox.with_files([
      #("/project/main.eyg", "let helper = @helper\nhelper(42)"),
      #(
        "/project/.eyg/data/eyg/records/helper.json",
        record_json("helper", cid),
      ),
    ])
    |> sandbox.with_file_bits(
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(cid),
      bytes,
    )

  let assert #(sandbox.Returned(Ok(1)), sandbox) =
    run.execute(source.File("./main.eyg"), test_config(), report.Text)
    |> sandbox.run(sandbox)

  // The diagnostic is on standard error: the failure inside the package, the
  // frame naming the module CID, and the statement of what the frame cannot
  // carry - contracts (a) and (b).
  let assert [error] = sandbox.stderr
  assert string.contains(error, "Aborted with reason: \"bad value\"")
  assert string.contains(error, "  in #" <> v1.to_string(cid))
  assert string.contains(error, "node paths unavailable")

  // Observation, not the contract: the user's call site does not appear in
  // the trace, and no frame carries the primary marker - `find_focus` has no
  // user-code frame to land on, and the runtime records no Trace frame for
  // the top-level call. The file-import baseline shows the same shape
  // (`abort_in_nested_helper.accepted`: no main frame either). Recorded here
  // so the next reader does not mistake it for a W4 regression; the trigger
  // to change it is the first operator who files it.
}
