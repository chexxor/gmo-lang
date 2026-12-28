//// §8 step 4 tenants: `eyg/classes/1` loading from the entry release
//// descriptor only, provenance reports, and the §8.3 tests that gate
//// step 4 (8, 9, 19, 21).

import eyg/analysis/class_/elaborate
import eyg/cli/helpers
import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/cli/internal/opt_in
import eyg/cli/internal/tenant
import eyg/ir/attachment
import eyg/ir/cid
import gleam/bit_array
import gleam/crypto
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/string
import loam/sandbox
import loam/store
import loam/system
import midas/continuation
import multiformats/cid/v1
import touch_grass/source as source_io

const monoid_table: String =
  "[{\"label\": \"monoid\", \"parameter\": 1, \"tail\": 2, \"fields\": ["
  <> "[\"empty\", [\"var\", 1]],"
  <> "[\"append\", [\"fun\", [\"var\", 1], \"empty\", [\"fun\", [\"var\", 1], \"empty\", [\"var\", 1]]]]"
  <> "]}]"

fn test_config() -> config.Config {
  helpers.config
}

fn cid_of(bytes: BitArray) -> v1.Cid {
  cid.from_block(bytes, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(x) { x })
}

fn test_store() -> store.Store {
  store.Store("/home/test/eyg/blocks")
}

fn classes_bytes(text: String) -> BitArray {
  bit_array.from_string(text)
}

/// Land a classes attachment for `for` and index it.
fn land_classes(
  sandbox: sandbox.Sandbox(a),
  for_: v1.Cid,
  text: String,
) -> #(v1.Cid, sandbox.Sandbox(a)) {
  let bytes = classes_bytes(text)
  let attachment_cid = helpers.attachment_cid(attachment.classes_code, bytes)
  let assert #(sandbox.Returned(Ok(Nil)), landed) =
    store.put(test_store(), attachment_cid, bytes) |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(Nil)), indexed) =
    store.index_add(test_store(), for_, "eyg/classes/1", attachment_cid)
    |> sandbox.run(landed)
  #(attachment_cid, indexed)
}

fn descriptor_with(
  entry: v1.Cid,
  attachments: List(bundle.Attachment),
) -> BitArray {
  bundle.descriptor_bytes("", "", 0, [entry], attachments)
}

// §8.3.8: an uninstalled packet's table is invisible - loading reads
// only the descriptor's attachments for the entry module.
pub fn section8_08_uninstalled_packet_table_invisible_test() {
  let entry = cid_of(bit_array.from_string("the entry module"))
  let foreign = cid_of(bit_array.from_string("a foreign module"))
  let #(foreign_cid, sandbox) =
    land_classes(sandbox.sandbox(), foreign, monoid_table)
  // The descriptor names no classes attachment for the entry at all.
  let descriptor = descriptor_with(entry, [])
  let workflow = tenant.load_classes(descriptor, entry, test_store())
  let assert #(sandbox.Returned(Ok(#(classes, instances, table_cids))), _) =
    workflow |> sandbox.run(sandbox)
  assert classes == []
  assert instances == []
  assert table_cids == []
  let _ = foreign_cid
}

// §8.3.9 / 21: elaboration is reproducible offline from the lockfile's
// descriptor CID - the table read is the descriptor's, and only it.
pub fn section8_21_only_the_descriptors_table_is_consulted_test() {
  let entry = cid_of(bit_array.from_string("the entry module"))
  let foreign = cid_of(bit_array.from_string("a foreign module"))
  // Two tables in the store: the descriptor's and a rogue one for a
  // foreign module. Only the descriptor's may be read.
  let #(descriptor_cid, sandbox) =
    land_classes(sandbox.sandbox(), entry, monoid_table)
  let #(_rogue_cid, sandbox) =
    land_classes(
      sandbox,
      foreign,
      "[{\"label\": \"rogue\", \"parameter\": 1, \"tail\": 2, \"fields\": []}]",
    )
  let attachment =
    bundle.Attachment(for: entry, tag: "eyg/classes/1", cid: descriptor_cid)
  let descriptor = descriptor_with(entry, [attachment])
  let workflow = {
    use loaded <- system.then(tenant.load_classes(
      descriptor,
      entry,
      test_store(),
    ))
    system.Done(loaded)
  }
  let assert #(sandbox.Returned(Ok(#(classes, _instances, table_cids))), _) =
    workflow |> sandbox.run(sandbox)
  assert table_cids == [descriptor_cid]
  assert list.map(classes, fn(class) { class.label }) == ["monoid"]
}

pub fn load_classes_from_store_reads_the_descriptor_test() {
  let entry = cid_of(bit_array.from_string("the entry module"))
  let #(table_cid, sandbox) =
    land_classes(sandbox.sandbox(), entry, monoid_table)
  let descriptor =
    descriptor_with(entry, [
      bundle.Attachment(for: entry, tag: "eyg/classes/1", cid: table_cid),
    ])
  let descriptor_cid =
    helpers.attachment_cid(attachment.release_code, descriptor)
  let assert #(sandbox.Returned(Ok(Nil)), sandbox) =
    store.put(test_store(), descriptor_cid, descriptor) |> sandbox.run(sandbox)
  let workflow =
    tenant.load_classes_from_store(test_store(), descriptor_cid, entry)
  let assert #(sandbox.Returned(Ok(#(classes, _, table_cids))), _) =
    workflow |> sandbox.run(sandbox)
  assert table_cids == [table_cid]
  assert list.length(classes) == 1
}

pub fn provenance_report_pins_cids_and_sorts_selections_test() {
  let module = cid_of(bit_array.from_string("the module"))
  let table = cid_of(bit_array.from_string("the table"))
  let report =
    tenant.provenance(module, [table], None, [
      elaborate.Selection(
        class: "monoid",
        instance: "monoid_string",
        head: "string",
        origin: elaborate.InScope,
      ),
      elaborate.Selection(
        class: "monoid",
        instance: "monoid_int",
        head: "int",
        origin: elaborate.InScope,
      ),
    ])
  let text = bit_array.to_string(report) |> result_unwrap
  assert string.contains(text, v1.to_string(module))
  assert string.contains(text, v1.to_string(table))
  assert string.contains(text, tenant.elaborator_version)
  assert string.contains(text, "\"override\":null")
  // Sorted by head: int before string.
  case string.split(text, "\"head\":\"string\"") {
    [before, _] -> {
      assert string.contains(before, "\"head\":\"int\"")
      Nil
    }
    _ -> panic as "both selections are in the report"
  }
}

fn result_unwrap(result: Result(String, Nil)) -> String {
  case result {
    Ok(text) -> text
    Error(_) -> panic as "text"
  }
}

// §8.3.9 (independent of §8.3.21): elaboration inputs are
// reproducible offline from the lockfile's descriptor CID and the
// pinned elaborator version. Two stores are built from scratch: the
// first holds only the descriptor's table; the second also holds
// rogue tables - one indexed under the entry CID itself, one under
// a foreign module. Loading through the same descriptor CID in
// both yields the same classes, the same table CIDs and the same
// provenance bytes, and the provenance pins the elaborator version.
pub fn section8_09_reproducible_from_descriptor_cid_and_elaborator_test() {
  let entry = cid_of(bit_array.from_string("the entry module"))
  let foreign = cid_of(bit_array.from_string("a foreign module"))
  let rogue_table =
    "[{\"label\": \"rogue\", \"parameter\": 1, \"tail\": 2, \"fields\": []}]"
  // Store A: only the descriptor's table.
  let #(table_cid, sandbox_a) =
    land_classes(sandbox.sandbox(), entry, monoid_table)
  let descriptor =
    descriptor_with(entry, [
      bundle.Attachment(for: entry, tag: "eyg/classes/1", cid: table_cid),
    ])
  let descriptor_cid =
    helpers.attachment_cid(attachment.release_code, descriptor)
  let assert #(sandbox.Returned(Ok(Nil)), sandbox_a) =
    store.put(test_store(), descriptor_cid, descriptor)
    |> sandbox.run(sandbox_a)
  // Store B: the same, plus rogue tables under the entry and a
  // foreign module - neither is named by the descriptor.
  let #(rogue_entry_cid, sandbox_b) =
    land_classes(sandbox.sandbox(), entry, rogue_table)
  let #(_rogue_foreign_cid, sandbox_b) =
    land_classes(sandbox_b, foreign, rogue_table)
  let #(_again, sandbox_b) = land_classes(sandbox_b, entry, monoid_table)
  let assert #(sandbox.Returned(Ok(Nil)), sandbox_b) =
    store.put(test_store(), descriptor_cid, descriptor)
    |> sandbox.run(sandbox_b)
  assert rogue_entry_cid != table_cid
  let selections = [
    elaborate.Selection(
      class: "monoid",
      instance: "monoid_int",
      head: "int",
      origin: elaborate.InScope,
    ),
  ]
  let workflow = {
    use loaded <- system.then(tenant.load_classes_from_store(
      test_store(),
      descriptor_cid,
      entry,
    ))
    system.Done(
      result.map(loaded, fn(loaded_pair) {
        let #(classes, instances, table_cids) = loaded_pair
        #(
          list.map(classes, fn(class) { class.label }),
          list.length(instances),
          table_cids,
          tenant.provenance(entry, table_cids, None, selections),
        )
      }),
    )
  }
  let assert #(sandbox.Returned(Ok(from_a)), _) =
    workflow |> sandbox.run(sandbox_a)
  let assert #(sandbox.Returned(Ok(from_b)), _) =
    workflow |> sandbox.run(sandbox_b)
  assert from_a == from_b
  assert from_a.0 == ["monoid"]
  assert from_a.2 == [table_cid]
  let provenance_text = bit_array.to_string(from_a.3) |> result_unwrap
  assert string.contains(provenance_text, tenant.elaborator_version)
  // The descriptor CID is the pin: the same bytes in both stores
  // carry the same attachment set, so the provenance above is a
  // function of the pin plus the elaborator version alone.
  assert string.contains(provenance_text, v1.to_string(entry))
}

// §8.3.19: one imported dictionary function used at `int` and at
// `string` re-generalizes - the same hole fills per use site.
pub fn section8_19_one_function_two_heads_test() {
  let entry = cid_of(bit_array.from_string("the entry module"))
  let #(table_cid, sandbox) =
    land_classes(sandbox.sandbox(), entry, monoid_table)
  let descriptor =
    descriptor_with(entry, [
      bundle.Attachment(for: entry, tag: "eyg/classes/1", cid: table_cid),
    ])
  let workflow = tenant.load_classes(descriptor, entry, test_store())
  let assert #(sandbox.Returned(Ok(#(classes, instances, _))), sandbox) =
    workflow |> sandbox.run(sandbox)
  let program =
    "let monoid_int = {empty: 0, append: (a, b) -> { !int_add(a, b) }}\n"
    <> "let monoid_string = {empty: \"\", append: (a, b) -> { !string_append(a, b) }}\n"
    <> "let combine = (d, x, y) -> { d.append(x, y) }\n"
    <> "let n = combine(monoid, 3, 4)\n"
    <> "let title = combine(monoid, \"sum: \", \"total\")\nn"
  let assert Ok(tree) = source_io.parse(program, source_io.Inline)
  let assert #(sandbox.Returned(Ok(#(_rewritten, selections, _table_cid))), _) =
    opt_in.elaborate_tree(
      classes,
      instances,
      test_config(),
      tree,
      table_cid,
      "",
    )
    |> sandbox.run(sandbox)
  assert list.map(selections, fn(selection) {
      #(selection.class, selection.head)
    })
    == [#("monoid", "int"), #("monoid", "string")]
}
