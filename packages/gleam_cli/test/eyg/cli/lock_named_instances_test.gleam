//// §5.3: a named (`@packet:version`) instance entry in a `--classes` table is
//// resolved at `eyg lock` time to a `Content` CID pin keyed `packet:version`,
//// recording the table CID on the pin. Elaboration then reads the pin
//// offline; it never fetches to resolve a name.

import eyg/cli/helpers
import eyg/cli/hub_fixture
import eyg/cli/internal/config
import eyg/cli/lock
import eyg/cli/report
import gleam/bit_array
import gleam/dict
import gleam/option.{Some}
import gleam/string
import loam/lock as eyg_lock
import loam/sandbox
import loam/sandbox/fs
import loam/store
import touch_grass/source

const table_json: String =
  "[{\"label\": \"monoid\", \"parameter\": 1, \"tail\": 2, \"fields\": ["
  <> "[\"empty\", [\"var\", 1]],"
  <> "[\"append\", [\"fun\", [\"var\", 1], \"empty\", [\"fun\", [\"var\", 1], \"empty\", [\"var\", 1]]]]"
  <> "]}, {\"name\": \"monoid_int\", \"package\": \"standard\", \"version\": 1}]"

pub fn lock_pins_a_named_instance_entry_test() {
  let fixture = hub_fixture.standard()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_files([
      #("/project/main.eyg", "1"),
      #("/project/classes.json", table_json),
    ])
    |> sandbox.with_network(
      fn(request, _acc) {
        let #(answer, _log) = hub_fixture.network(fixture, request, [])
        #(answer, Nil)
      },
      Nil,
    )
  let cfg =
    config.with_classes(helpers.config, Some(source.File("classes.json")))
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    lock.execute(source.File("main.eyg"), cfg, report.Text)
    |> sandbox.run(sandbox)
  let assert Ok(text) = fs.read(sandbox.file_system, "/project/eyg.lock")
  let assert Ok(locked) = eyg_lock.parse(text)
  assert eyg_lock.get_version(locked, "standard", 1) == Some(fixture.cid)
  // The table CID recorded on the pin is the CID of the exact table bytes.
  let assert #(sandbox.Returned(Ok(table_cid)), _) =
    store.cid_of_bytes(bit_array.from_string(table_json))
    |> sandbox.run(sandbox.sandbox())
  assert eyg_lock.table_of(locked, "standard", 1) == Some(table_cid)
  assert string.contains(text, "\"table\"")
  assert dict.size(locked.entries) == 1
}
