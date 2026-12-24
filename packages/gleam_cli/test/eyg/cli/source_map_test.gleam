//// §8 step 4 tenants: `eyg/source/1` + `eyg/sourcemap/1` - encoding,
//// caret rendering in an imported module, absent-map fallback, and
//// non-ASCII byte offsets.

import eyg/cli/helpers
import eyg/cli/internal/source_map
import eyg/ir/attachment
import eyg/ir/cid
import gleam/bit_array
import gleam/crypto
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import loam/sandbox
import loam/store
import midas/continuation
import multiformats/cid/v1

fn cid_of(bytes: BitArray) -> v1.Cid {
  cid.from_block(bytes, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(x) { x })
}

fn test_store() -> store.Store {
  store.Store("/home/test/eyg/blocks")
}

pub fn encode_decode_round_trip_sorts_by_address_test() {
  let source = cid_of(bit_array.from_string("the source block"))
  let entries = [
    source_map.Entry(address: ["t"], offset: 12, length: 1),
    source_map.Entry(address: [], offset: 0, length: 13),
    source_map.Entry(address: ["v"], offset: 8, length: 1),
  ]
  let assert Ok(decoded) = source_map.decode(source_map.encode(source, entries))
  assert decoded.source == source
  assert list.map(decoded.entries, fn(entry) { entry.address })
    == [[], ["t"], ["v"]]
}

pub fn decode_refuses_an_unknown_spec_test() {
  let bytes =
    bit_array.from_string(
      "{\"spec\":\"eyg/sourcemap/2\",\"source\":\"x\",\"entries\":[]}",
    )
  let assert Error(reason) = source_map.decode(bytes)
  assert string.contains(reason, "eyg/sourcemap/2")
}

pub fn from_source_keys_occurrence_addresses_test() {
  let source = cid_of(bit_array.from_string("the source block"))
  let assert Ok(bytes) = source_map.from_source(source, "let a = 1\n  a")
  let assert Ok(decoded) = source_map.decode(bytes)
  assert decoded.entries
    == [
      source_map.Entry(address: [], offset: 0, length: 13),
      source_map.Entry(address: ["t"], offset: 12, length: 1),
      source_map.Entry(address: ["v"], offset: 8, length: 1),
    ]
}

pub fn caret_renders_the_line_and_caret_test() {
  let assert Ok(rendered) = source_map.caret("let a = 1\n  a", 12, 1)
  assert rendered == "2:3\n  a\n  ^"
}

pub fn line_column_counts_characters_not_bytes_test() {
  // `é` is two bytes; the body `a` is at byte 15 but column 3.
  assert source_map.line_column("let a = \"é\"\n  a", 15) == #(2, 3)
}

pub fn caret_keeps_byte_offsets_for_non_ascii_source_test() {
  let assert Ok(rendered) = source_map.caret("let a = \"é\"\n  a", 15, 1)
  assert rendered == "2:3\n  a\n  ^"
}

pub fn lookup_is_none_when_no_map_was_landed_test() {
  let entry = cid_of(bit_array.from_string("the module"))
  let workflow = source_map.lookup(test_store(), entry)
  let assert #(sandbox.Returned(None), _) =
    workflow |> sandbox.run(sandbox.sandbox())
}

pub fn lookup_finds_a_landed_map_test() {
  let entry = cid_of(bit_array.from_string("the module"))
  let source = cid_of(bit_array.from_string("the source block"))
  let map_bytes =
    source_map.encode(source, [
      source_map.Entry(address: ["t"], offset: 12, length: 1),
    ])
  let map_cid = helpers.attachment_cid(attachment.sourcemap_code, map_bytes)
  let sandbox = sandbox.sandbox()
  let assert #(sandbox.Returned(Ok(Nil)), sandbox) =
    store.put(test_store(), map_cid, map_bytes) |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Ok(Nil)), sandbox) =
    store.index_add(test_store(), entry, "eyg/sourcemap/1", map_cid)
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Some(found)), _) =
    source_map.lookup(test_store(), entry) |> sandbox.run(sandbox)
  assert found.source == source
  assert found.entries
    == [
      source_map.Entry(address: ["t"], offset: 12, length: 1),
    ]
}
