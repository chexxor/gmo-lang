import eyg/cli/helpers
import eyg/cli/internal/bundle
import eyg/cli/internal/tar
import eyg/ir/attachment
import eyg/ir/cid
import gleam/bit_array
import gleam/crypto
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import midas/continuation
import multiformats/cid/v1

/// The container layer is what `eyg add` trusts about a bundle someone else
/// made, so every test here is a refusal: the round trip proves the writer
/// and reader agree, and each refusal proves a shape the toolchain does not
/// know is rejected by name rather than guessed at. Block bytes are hashed
/// for real (`crypto.hash`), so the CIDs under test are CIDs.
fn cid_of(bytes: BitArray) -> v1.Cid {
  cid.from_block(bytes, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(x) { x })
}

fn cid_text(text: String) -> String {
  v1.to_string(cid_of(bit_array.from_string(text)))
}

fn block(text: String) -> #(v1.Cid, BitArray, List(v1.Cid)) {
  let bytes = bit_array.from_string(text)
  #(cid_of(bytes), bytes, [])
}

fn two_blocks() -> List(#(v1.Cid, BitArray, List(v1.Cid))) {
  [block("the first module"), block("the second module")]
}

fn root_of(blocks: List(#(v1.Cid, BitArray, List(v1.Cid)))) -> v1.Cid {
  case blocks {
    [first, ..] -> first.0
    [] -> panic as "the test always builds at least one block"
  }
}

fn bundle_of(entries: List(tar.Entry)) -> BitArray {
  let assert Ok(bytes) = tar.write(entries)
  bytes
}

fn manifest_bytes(
  spec: String,
  roots: List(String),
  blocks: List(#(String, List(String))),
  release: String,
  attachments: List(#(String, String, String)),
) -> BitArray {
  json.to_string(
    json.object([
      #("spec", json.string(spec)),
      #("roots", json.array(roots, of: json.string)),
      #("release", json.string(release)),
      #(
        "blocks",
        json.array(blocks, of: fn(entry) {
          json.object([
            #("cid", json.string(entry.0)),
            #("dependencies", json.array(entry.1, of: json.string)),
          ])
        }),
      ),
      #(
        "attachments",
        json.array(attachments, of: fn(entry) {
          json.object([
            #("for", json.string(entry.0)),
            #("tag", json.string(entry.1)),
            #("cid", json.string(entry.2)),
          ])
        }),
      ),
    ]),
  )
  |> bit_array.from_string
}

fn manifest_entry(spec: String, roots: List(String)) -> tar.Entry {
  tar.Entry(
    name: "manifest.json",
    contents: manifest_bytes(spec, roots, [], cid_text("release"), []),
  )
}

// ---------------------------------------------------------------- round trip

pub fn round_trip_preserves_roots_blocks_and_dependencies_test() {
  let first = block("the first module")
  let second = block("the second module")
  let with_deps = #(second.0, second.1, [first.0])
  let blocks = [first, with_deps]
  let root = first.0

  let assert Ok(bytes) =
    bundle.build([root], blocks, helpers.release_for([root]), [], [])
  let assert Ok(container) = bundle.parse(bytes)

  assert container.manifest.roots == [root]
  assert container.manifest.spec == bundle.spec

  let carried = container.blocks
  assert list.length(carried) == 2
  let assert [first_carried, second_carried] = carried
  assert first_carried.1 == first.1
  assert second_carried.1 == second.1

  case
    list.find(container.manifest.blocks, fn(entry) {
      v1.to_string(entry.cid) == v1.to_string(second.0)
    })
  {
    Ok(found) -> {
      assert found.dependencies == [first.0]
    }
    Error(Nil) -> panic as "the second block is declared"
  }
}

pub fn empty_dependency_lists_round_trip_test() {
  let blocks = two_blocks()
  let assert Ok(bytes) =
    bundle.build(
      [root_of(blocks)],
      blocks,
      helpers.release_for([root_of(blocks)]),
      [],
      [],
    )
  let assert Ok(container) = bundle.parse(bytes)
  list.each(container.manifest.blocks, fn(entry) {
    assert entry.dependencies == []
  })
}

// ---------------------------------------------------------------- build refusals

pub fn build_refuses_a_bundle_without_roots_test() {
  let assert Error(reason) =
    bundle.build([], two_blocks(), helpers.release_for([]), [], [])
  assert string.contains(reason, "at least one root")
}

pub fn build_refuses_duplicate_blocks_test() {
  let only = block("one module")
  let assert Error(reason) =
    bundle.build([only.0], [only, only], helpers.release_for([only.0]), [], [])
  assert string.contains(reason, "same block twice")
}

pub fn build_refuses_a_root_it_does_not_deliver_test() {
  let blocks = two_blocks()
  let absent = cid_of(bit_array.from_string("a module in the bundle"))
  let assert Error(reason) =
    bundle.build([absent], blocks, helpers.release_for([absent]), [], [])
  assert string.contains(reason, "every root must be delivered")
}

pub fn build_refuses_a_dependency_it_does_not_carry_test() {
  let only = block("one module")
  let absent =
    cid_of(bit_array.from_string("a module that is not in the bundle"))
  let assert Error(reason) =
    bundle.build(
      [only.0],
      [#(only.0, only.1, [absent])],
      helpers.release_for([only.0]),
      [],
      [],
    )
  assert string.contains(reason, "does not carry")
}

// ---------------------------------------------------------------- parse refusals

pub fn parse_refuses_bytes_that_are_not_a_tar_test() {
  let assert Error(_) = bundle.parse(bit_array.from_string("not a tar at all"))
}

pub fn parse_refuses_a_bundle_without_a_manifest_test() {
  let bytes =
    bundle_of([tar.Entry(name: "blocks/whatever", contents: <<1, 2, 3>>)])
  let assert Error(reason) = bundle.parse(bytes)
  assert string.contains(reason, "no manifest.json")
}

pub fn parse_refuses_two_manifests_test() {
  let bytes =
    bundle_of([
      manifest_entry(bundle.spec, []),
      manifest_entry(bundle.spec, []),
    ])
  let assert Error(reason) = bundle.parse(bytes)
  assert string.contains(reason, "more than one manifest.json")
}

pub fn parse_refuses_a_manifest_that_is_not_json_test() {
  let bytes =
    bundle_of([tar.Entry(name: "manifest.json", contents: <<0, 1, 2>>)])
  let assert Error(reason) = bundle.parse(bytes)
  assert string.contains(reason, "not valid JSON")
}

pub fn parse_refuses_a_spec_it_does_not_know_test() {
  let bytes = bundle_of([manifest_entry("eyg/pkg/2", [])])
  let assert Error(reason) = bundle.parse(bytes)
  assert string.contains(reason, "eyg/pkg/2")
  assert string.contains(reason, bundle.spec)
}

pub fn parse_refuses_a_manifest_without_roots_test() {
  let bytes = bundle_of([manifest_entry(bundle.spec, [])])
  let assert Error(reason) = bundle.parse(bytes)
  assert string.contains(reason, "names no roots")
}

pub fn parse_refuses_a_root_that_is_not_a_cid_test() {
  let bytes = bundle_of([manifest_entry(bundle.spec, ["not-a-cid"])])
  let assert Error(reason) = bundle.parse(bytes)
  assert string.contains(reason, "not-a-cid")
}

pub fn parse_refuses_a_bundle_that_is_missing_a_declared_block_test() {
  let blocks = two_blocks()
  let root = root_of(blocks)
  let assert Ok(bytes) =
    bundle.build([root], blocks, helpers.release_for([root]), [], [])

  // Carry only the first block: the manifest still declares both.
  let assert [first, _second] = blocks
  let assert Ok(container) = bundle.parse(bytes)
  let only_first =
    tar.write([
      tar.Entry(name: "manifest.json", contents: manifest_of(bytes)),
      tar.Entry(name: entry_name(first), contents: first.1),
      tar.Entry(
        name: "blocks/" <> v1.to_string(container.descriptor.0),
        contents: container.descriptor.1,
      ),
    ])
  let assert Ok(only_first) = only_first
  let assert Error(reason) = bundle.parse(only_first)
  assert string.contains(reason, "refused incomplete")
}

pub fn parse_refuses_a_block_the_manifest_does_not_declare_test() {
  // The manifest declares only the first block; the tar carries that block
  // plus one the manifest never mentions.
  let assert [first, _second] = two_blocks()
  let release = helpers.release_for([first.0])
  let smuggled =
    bundle_of([
      tar.Entry(
        name: "manifest.json",
        contents: manifest_bytes(
          bundle.spec,
          [v1.to_string(first.0)],
          [#(v1.to_string(first.0), [])],
          v1.to_string(release.cid),
          [],
        ),
      ),
      tar.Entry(name: entry_name(first), contents: first.1),
      tar.Entry(
        name: "blocks/" <> v1.to_string(release.cid),
        contents: release.bytes,
      ),
      tar.Entry(name: "blocks/" <> cid_text("extra"), contents: <<9, 9>>),
    ])
  let assert Error(reason) = bundle.parse(smuggled)
  assert string.contains(reason, "does not declare")
}

pub fn parse_refuses_an_entry_that_is_not_a_block_test() {
  let blocks = two_blocks()
  let assert Ok(bytes) =
    bundle.build(
      [root_of(blocks)],
      blocks,
      helpers.release_for([root_of(blocks)]),
      [],
      [],
    )
  let with_extra =
    tar.write([
      tar.Entry(name: "manifest.json", contents: manifest_of(bytes)),
      tar.Entry(name: "README.md", contents: bit_array.from_string("hello")),
    ])
  let assert Ok(with_extra) = with_extra
  let assert Error(reason) = bundle.parse(with_extra)
  assert string.contains(reason, "not a block")
}

pub fn parse_refuses_a_block_name_that_is_not_a_cid_test() {
  // The manifest decodes cleanly (valid spec, a real root); the tar then
  // carries an entry under `blocks/` whose name is not a CID.
  let bytes =
    bundle_of([
      manifest_entry(bundle.spec, [cid_text("a root")]),
      tar.Entry(name: "blocks/definitely-not-a-cid", contents: <<1>>),
    ])
  let assert Error(reason) = bundle.parse(bytes)
  assert string.contains(reason, "definitely-not-a-cid")
}

// ---------------------------------------------------------------- attachments

fn attachment_block(
  code: Int,
  tag: String,
  for_: v1.Cid,
  text: String,
) -> #(bundle.Attachment, #(v1.Cid, BitArray)) {
  let bytes = bit_array.from_string(text)
  let attachment_cid = helpers.attachment_cid(code, bytes)
  #(
    bundle.Attachment(for: for_, tag:, cid: attachment_cid),
    #(attachment_cid, bytes),
  )
}

pub fn attachment_round_trip_retains_the_attachment_test() {
  let first = block("the first module")
  let #(attachment, attachment_bytes) =
    attachment_block(attachment.source_code, "eyg/source/1", first.0, "src")
  let assert Ok(bytes) =
    bundle.build(
      [first.0],
      [first],
      helpers.release_with([first.0], [attachment]),
      [attachment],
      [attachment_bytes],
    )
  let assert Ok(container) = bundle.parse(bytes)
  assert container.manifest.attachments == [attachment]
  assert container.attachment_blocks == [attachment_bytes]
  assert container.descriptor.0.content_type == attachment.release_code
}

pub fn unknown_attachment_tag_is_retained_test() {
  let first = block("the first module")
  let #(attachment, attachment_bytes) =
    attachment_block(0x300_099, "eyg/unknown/9", first.0, "future")
  let assert Ok(bytes) =
    bundle.build(
      [first.0],
      [first],
      helpers.release_with([first.0], [attachment]),
      [attachment],
      [attachment_bytes],
    )
  let assert Ok(container) = bundle.parse(bytes)
  assert container.manifest.attachments == [attachment]
}

pub fn build_refuses_duplicate_for_tag_test() {
  let first = block("the first module")
  let #(one, one_bytes) =
    attachment_block(attachment.source_code, "eyg/source/1", first.0, "one")
  let #(two, two_bytes) =
    attachment_block(attachment.source_code, "eyg/source/1", first.0, "two")
  let assert Error(reason) =
    bundle.build(
      [first.0],
      [first],
      helpers.release_with([first.0], [one, two]),
      [one, two],
      [one_bytes, two_bytes],
    )
  assert string.contains(reason, "(for, tag)")
}

pub fn build_refuses_an_attachment_it_does_not_carry_test() {
  let first = block("the first module")
  let #(attachment, _bytes) =
    attachment_block(attachment.source_code, "eyg/source/1", first.0, "src")
  let assert Error(reason) =
    bundle.build(
      [first.0],
      [first],
      helpers.release_with([first.0], [attachment]),
      [attachment],
      [],
    )
  assert string.contains(reason, "does not carry")
}

pub fn build_refuses_a_descriptor_that_disagrees_with_the_manifest_test() {
  let first = block("the first module")
  let #(attachment, attachment_bytes) =
    attachment_block(attachment.source_code, "eyg/source/1", first.0, "src")
  // Descriptor built for no attachments, manifest declares one.
  let assert Error(reason) =
    bundle.build(
      [first.0],
      [first],
      helpers.release_for([first.0]),
      [attachment],
      [attachment_bytes],
    )
  assert string.contains(reason, "disagrees")
}

pub fn parse_refuses_a_missing_descriptor_test() {
  let first = block("the first module")
  let assert Ok(bytes) =
    bundle.build([first.0], [first], helpers.release_for([first.0]), [], [])
  // Drop the descriptor entry, keep the manifest naming it.
  let assert Ok(entries) = tar.read(bytes, tar.default_limits)
  let without_descriptor =
    tar.write(
      list.filter(entries, fn(entry) {
        entry.name == "manifest.json" || entry.name == entry_name(first)
      }),
    )
  let assert Ok(without_descriptor) = without_descriptor
  let assert Error(reason) = bundle.parse(without_descriptor)
  assert string.contains(reason, "release descriptor")
}

pub fn parse_refuses_an_unknown_manifest_field_by_name_test() {
  let first = block("the first module")
  let assert Ok(bytes) =
    bundle.build([first.0], [first], helpers.release_for([first.0]), [], [])
  let assert Ok(entries) = tar.read(bytes, tar.default_limits)
  let tampered =
    tar.write(
      list.map(entries, fn(entry) {
        case entry.name {
          "manifest.json" ->
            tar.Entry(
              name: entry.name,
              contents: bit_array.from_string(string.replace(
                bit_array.to_string(entry.contents) |> result.unwrap(""),
                "\"attachments\":[]",
                "\"attachments\":[],\"surprise\":1",
              )),
            )
          _ -> entry
        }
      }),
    )
  let assert Ok(tampered) = tampered
  let assert Error(reason) = bundle.parse(tampered)
  assert string.contains(reason, "surprise")
}

pub fn build_is_byte_identical_across_calls_test() {
  let blocks = two_blocks()
  let root = root_of(blocks)
  let assert Ok(first) =
    bundle.build([root], blocks, helpers.release_for([root]), [], [])
  let assert Ok(second) =
    bundle.build([root], blocks, helpers.release_for([root]), [], [])
  assert first == second
}

pub fn same_bytes_under_two_tags_get_distinct_cids_test() {
  let bytes = bit_array.from_string("identical bytes")
  let source = helpers.attachment_cid(attachment.source_code, bytes)
  let sourcemap = helpers.attachment_cid(attachment.sourcemap_code, bytes)
  assert source != sourcemap
  assert source.content_type == attachment.source_code
  assert sourcemap.content_type == attachment.sourcemap_code
}

// ---------------------------------------------------------------- helpers

fn entry_name(block_entry: #(v1.Cid, BitArray, List(v1.Cid))) -> String {
  "blocks/" <> v1.to_string(block_entry.0)
}

/// The manifest bytes out of a bundle that built cleanly - the tamper tests
/// keep the manifest's own statements and change only what the tar carries.
fn manifest_of(bundle_bytes: BitArray) -> BitArray {
  let assert Ok(entries) = tar.read(bundle_bytes, tar.default_limits)
  case list.find(entries, fn(entry) { entry.name == "manifest.json" }) {
    Ok(entry) -> entry.contents
    Error(Nil) -> panic as "a built bundle always has a manifest"
  }
}
