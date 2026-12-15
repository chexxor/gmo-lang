import eyg/cli/internal/bundle
import eyg/cli/internal/tar
import eyg/ir/cid
import gleam/bit_array
import gleam/crypto
import gleam/json
import gleam/list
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
) -> BitArray {
  json.to_string(
    json.object([
      #("spec", json.string(spec)),
      #("roots", json.array(roots, of: json.string)),
      #(
        "blocks",
        json.array(blocks, of: fn(entry) {
          json.object([
            #("cid", json.string(entry.0)),
            #("dependencies", json.array(entry.1, of: json.string)),
          ])
        }),
      ),
    ]),
  )
  |> bit_array.from_string
}

fn manifest_entry(spec: String, roots: List(String)) -> tar.Entry {
  tar.Entry(name: "manifest.json", contents: manifest_bytes(spec, roots, []))
}

// ---------------------------------------------------------------- round trip

pub fn round_trip_preserves_roots_blocks_and_dependencies_test() {
  let first = block("the first module")
  let second = block("the second module")
  let with_deps = #(second.0, second.1, [first.0])
  let blocks = [first, with_deps]
  let root = first.0

  let assert Ok(bytes) = bundle.build([root], blocks)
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
  let assert Ok(bytes) = bundle.build([root_of(blocks)], blocks)
  let assert Ok(container) = bundle.parse(bytes)
  list.each(container.manifest.blocks, fn(entry) {
    assert entry.dependencies == []
  })
}

// ---------------------------------------------------------------- build refusals

pub fn build_refuses_a_bundle_without_roots_test() {
  let assert Error(reason) = bundle.build([], two_blocks())
  assert string.contains(reason, "at least one root")
}

pub fn build_refuses_duplicate_blocks_test() {
  let only = block("one module")
  let assert Error(reason) = bundle.build([only.0], [only, only])
  assert string.contains(reason, "same block twice")
}

pub fn build_refuses_a_root_it_does_not_deliver_test() {
  let blocks = two_blocks()
  let absent = cid_of(bit_array.from_string("a module in the bundle"))
  let assert Error(reason) = bundle.build([absent], blocks)
  assert string.contains(reason, "every root must be delivered")
}

pub fn build_refuses_a_dependency_it_does_not_carry_test() {
  let only = block("one module")
  let absent =
    cid_of(bit_array.from_string("a module that is not in the bundle"))
  let assert Error(reason) =
    bundle.build([only.0], [#(only.0, only.1, [absent])])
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
  let assert Ok(bytes) = bundle.build([root], blocks)

  // Carry only the first block: the manifest still declares both.
  let assert [first, _second] = blocks
  let only_first =
    tar.write([
      tar.Entry(name: "manifest.json", contents: manifest_of(bytes)),
      tar.Entry(name: entry_name(first), contents: first.1),
    ])
  let assert Ok(only_first) = only_first
  let assert Error(reason) = bundle.parse(only_first)
  assert string.contains(reason, "refused incomplete")
}

pub fn parse_refuses_a_block_the_manifest_does_not_declare_test() {
  // The manifest declares only the first block; the tar carries that block
  // plus one the manifest never mentions.
  let assert [first, _second] = two_blocks()
  let smuggled =
    bundle_of([
      tar.Entry(
        name: "manifest.json",
        contents: manifest_bytes(bundle.spec, [v1.to_string(first.0)], [
          #(v1.to_string(first.0), []),
        ]),
      ),
      tar.Entry(name: entry_name(first), contents: first.1),
      tar.Entry(name: "blocks/" <> cid_text("extra"), contents: <<9, 9>>),
    ])
  let assert Error(reason) = bundle.parse(smuggled)
  assert string.contains(reason, "does not declare")
}

pub fn parse_refuses_an_entry_that_is_not_a_block_test() {
  let blocks = two_blocks()
  let assert Ok(bytes) = bundle.build([root_of(blocks)], blocks)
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
