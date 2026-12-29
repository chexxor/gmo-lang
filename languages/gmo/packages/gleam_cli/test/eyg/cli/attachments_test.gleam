//// §8 step-3 acceptance suite (proposal §8.3), numbered by the proposal.
//// Tests 8, 9, 19, 21 are elaboration-dependent and land with step 4;
//// test 15 (hub descriptor-first refusal) is deferred: `procure` fetches
//// only a module CID from the hub and never sees a descriptor, so there
//// is no hub bundle path to refuse yet. Tests 13 and 18 live in
//// `languages/gmo/packages/gleam_parser/test/eyg/parser/sourcemap_test.gleam`;
//// test 10 lives in `gc_test.gleam` beside the other sweep tests.

import eyg/cli/add
import eyg/cli/helpers
import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/cli/internal/tar
import eyg/cli/pack
import eyg/cli/procure
import eyg/ir/attachment
import eyg/ir/cid
import gleam/bit_array
import gleam/crypto
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import loam/os
import loam/sandbox
import loam/sandbox/fs
import loam/store
import loam/system
import midas/continuation
import multiformats/cid/v1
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

fn cid_of(bytes: BitArray) -> v1.Cid {
  cid.from_block(bytes, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(x) { x })
}

fn test_store() -> store.Store {
  store.Store("/home/test/eyg/blocks")
}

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

fn bundle_with_attachment(
  code: Int,
  tag: String,
  root_text: String,
  attachment_text: String,
) -> BitArray {
  let root = cid_of(bit_array.from_string(root_text))
  let #(attachment, attachment_bytes) =
    attachment_block(code, tag, root, attachment_text)
  let assert Ok(bytes) =
    bundle.build(
      [root],
      [#(root, bit_array.from_string(root_text), [])],
      helpers.release_with([root], [attachment]),
      [attachment],
      [attachment_bytes],
    )
  bytes
}

// §8.3.1: pack with/without attachments is byte-identical across runs.
pub fn section8_01_pack_is_byte_identical_across_runs_test() {
  let files = [#("/project/app/main.eyg", "42")]
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_files(files)
    |> sandbox.with_cwd("/project/app")
  let assert #(sandbox.Returned(Ok(0)), first) =
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg", test_config())
    |> sandbox.run(sandbox)
  let first_bytes = read_bits(first.file_system, "/out/hello.eygpkg")
  let assert #(sandbox.Returned(Ok(0)), second) =
    pack.execute(source.File("main.eyg"), "/out/hello.eygpkg", test_config())
    |> sandbox.run(first)
  let second_bytes = read_bits(second.file_system, "/out/hello.eygpkg")
  assert first_bytes == second_bytes
}

fn read_bits(file_system: fs.Entry, path: String) -> BitArray {
  fs.read_bits(file_system, path) |> result_unwrap_bits(path)
}

fn result_unwrap_bits(result: Result(BitArray, _), path: String) -> BitArray {
  case result {
    Ok(bytes) -> bytes
    Error(_) -> panic as { "bundle bytes are present: " <> path }
  }
}

// §8.3.2: an unknown tag is retained through add and indexed.
pub fn section8_02_unknown_tag_retained_through_add_test() {
  let bytes =
    bundle_with_attachment(
      0x300_099,
      "eyg/unknown/9",
      "the root module",
      "future bytes",
    )
  let root = cid_of(bit_array.from_string("the root module"))
  let attachment_cid =
    helpers.attachment_cid(0x300_099, bit_array.from_string("future bytes"))
  let sandbox =
    sandbox.sandbox() |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  let workflow = {
    use found <- system.then(store.lookup_attachment(
      test_store(),
      root,
      attachment_cid,
    ))
    use indexed <- system.then(store.index_all(test_store()))
    system.Done(#(found, indexed))
  }
  let assert #(sandbox.Returned(#(found, indexed)), _) =
    workflow |> sandbox.run(landed)
  case found {
    store.Found(bytes:) -> {
      assert bytes == bit_array.from_string("future bytes")
      Nil
    }
    _ -> panic as "the unknown-tag attachment is retained and lookable-up"
  }
  assert list.any(indexed, fn(entry) {
    entry.tag == "eyg/unknown/9"
    && v1.to_string(entry.cid) == v1.to_string(attachment_cid)
  })
}

// §8.3.3: wrong hash refused, for an attachment as for a module.
pub fn section8_03_wrong_hash_attachment_refused_test() {
  let bytes =
    bundle_with_attachment(
      attachment.source_code,
      "eyg/source/1",
      "the root module",
      "src",
    )
  let assert Ok(entries) = tar.read(bytes, tar.default_limits)
  let tampered_name =
    "blocks/"
    <> v1.to_string(helpers.attachment_cid(
      attachment.source_code,
      bit_array.from_string("src"),
    ))
  let assert Ok(tampered) =
    tar.write(
      list.map(entries, fn(entry) {
        case entry.name {
          name if name == tampered_name ->
            tar.Entry(
              name: entry.name,
              contents: bit_array.from_string("tampered"),
            )
          _ -> entry
        }
      }),
    )
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", tampered)
  let assert #(sandbox.Returned(Error(reason)), _) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  assert string.contains(reason, "do not hash to")
}

// §8.3.4: an attachment survives `add` offline (no hub involved).
pub fn section8_04_attachment_survives_add_offline_test() {
  let bytes =
    bundle_with_attachment(
      attachment.source_code,
      "eyg/source/1",
      "the root module",
      "the user source",
    )
  let root = cid_of(bit_array.from_string("the root module"))
  let attachment_cid =
    helpers.attachment_cid(
      attachment.source_code,
      bit_array.from_string("the user source"),
    )
  let sandbox =
    sandbox.sandbox() |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  let workflow = store.lookup_attachment(test_store(), root, attachment_cid)
  let assert #(sandbox.Returned(store.Found(bytes:)), _) =
    workflow |> sandbox.run(landed)
  assert bytes == bit_array.from_string("the user source")
}

// §8.3.5: swapping attachments between two manifests is refused.
// The manifest and tar stay internally consistent (both attachments
// carried and declared); only the descriptor is rewritten to state a
// different attachment set, so the descriptor-agreement check is the
// one that fires.
pub fn section8_05_manifest_attachment_swapping_refused_test() {
  let root = cid_of(bit_array.from_string("the root module"))
  let #(source, source_bytes) =
    attachment_block(attachment.source_code, "eyg/source/1", root, "source")
  let #(sourcemap, sourcemap_bytes) =
    attachment_block(attachment.sourcemap_code, "eyg/sourcemap/1", root, "map")
  let assert Ok(bytes) =
    bundle.build(
      [root],
      [#(root, bit_array.from_string("the root module"), [])],
      helpers.release_with([root], [source, sourcemap]),
      [source, sourcemap],
      [source_bytes, sourcemap_bytes],
    )
  let assert Ok(entries) = tar.read(bytes, tar.default_limits)
  let assert Ok(container) = bundle.parse(bytes)
  let forged_descriptor = bundle.descriptor_bytes("", "", 0, [root], [source])
  let descriptor_name = "blocks/" <> v1.to_string(container.descriptor.0)
  let assert Ok(forged) =
    tar.write(
      list.map(entries, fn(entry) {
        case entry.name {
          name if name == descriptor_name ->
            tar.Entry(name: entry.name, contents: forged_descriptor)
          _ -> entry
        }
      }),
    )
  let assert Error(reason) = bundle.parse(forged)
  assert string.contains(reason, "disagrees")
}

// §8.3.6: duplicate (for, tag) refused at build.
pub fn section8_06_duplicate_for_tag_refused_test() {
  let root = cid_of(bit_array.from_string("the root module"))
  let #(one, one_bytes) =
    attachment_block(attachment.source_code, "eyg/source/1", root, "one")
  let #(two, two_bytes) =
    attachment_block(attachment.source_code, "eyg/source/1", root, "two")
  let assert Error(reason) =
    bundle.build(
      [root],
      [#(root, bit_array.from_string("the root module"), [])],
      helpers.release_with([root], [one, two]),
      [one, two],
      [one_bytes, two_bytes],
    )
  assert string.contains(reason, "(for, tag)")
}

// §8.3.7: same bytes under two tags get distinct CIDs.
pub fn section8_07_same_bytes_two_tags_distinct_cids_test() {
  let bytes = bit_array.from_string("identical bytes")
  assert helpers.attachment_cid(attachment.source_code, bytes)
    != helpers.attachment_cid(attachment.sourcemap_code, bytes)
}

// §8.3.12: the lockfile pins only the descriptor CID; roots and the
// attachment set derive from the descriptor the manifest names.
pub fn section8_12_roots_and_attachments_derive_from_descriptor_test() {
  let bytes =
    bundle_with_attachment(
      attachment.classes_code,
      "eyg/classes/1",
      "the root module",
      "the class table",
    )
  let assert Ok(container) = bundle.parse(bytes)
  let assert Ok(descriptor) = bundle.parse_descriptor(container.descriptor.1)
  assert container.manifest.release == container.descriptor.0
  assert descriptor.roots == container.manifest.roots
  assert descriptor.attachments == container.manifest.attachments
}

// §8.3.14: tar caps refuse with a named error.
pub fn section8_14_tar_caps_refuse_with_named_error_test() {
  let bytes =
    bundle_with_attachment(
      attachment.source_code,
      "eyg/source/1",
      "root",
      "src",
    )
  let assert Error(reason) =
    tar.read(
      bytes,
      tar.Limits(max_entries: 1, max_entry: 1024, max_total: 4096),
    )
  assert string.contains(reason, "entries")
}

// §8.3.16: manifest/descriptor mismatch refused.
pub fn section8_16_manifest_descriptor_mismatch_refused_test() {
  let root = cid_of(bit_array.from_string("the root module"))
  let #(attachment, attachment_bytes) =
    attachment_block(attachment.source_code, "eyg/source/1", root, "src")
  let assert Error(reason) =
    bundle.build(
      [root],
      [#(root, bit_array.from_string("the root module"), [])],
      helpers.release_for([root]),
      [attachment],
      [attachment_bytes],
    )
  assert string.contains(reason, "disagrees")
}

// §8.3.17: a rogue attachment for a foreign module is retained but
// unreachable under the root it does not belong to.
pub fn section8_17_rogue_attachment_ignored_for_other_modules_test() {
  let root = cid_of(bit_array.from_string("the root module"))
  let foreign = cid_of(bit_array.from_string("a foreign module"))
  let #(attachment, attachment_bytes) =
    attachment_block(
      attachment.source_code,
      "eyg/source/1",
      foreign,
      "rogue source",
    )
  let assert Ok(bytes) =
    bundle.build(
      [root],
      [#(root, bit_array.from_string("the root module"), [])],
      helpers.release_with([root], [attachment]),
      [attachment],
      [attachment_bytes],
    )
  let sandbox =
    sandbox.sandbox() |> sandbox.with_file_bits("/bundles/hello.eygpkg", bytes)
  let assert #(sandbox.Returned(Ok(0)), landed) =
    add.execute("/bundles/hello.eygpkg", None, test_config())
    |> sandbox.run(sandbox)
  let workflow = {
    use for_root <- system.then(store.lookup_attachment(
      test_store(),
      root,
      attachment.cid,
    ))
    use for_foreign <- system.then(store.lookup_attachment(
      test_store(),
      foreign,
      attachment.cid,
    ))
    system.Done(#(for_root, for_foreign))
  }
  let assert #(sandbox.Returned(#(for_root, for_foreign)), _) =
    workflow |> sandbox.run(landed)
  assert for_root == store.Missing
  case for_foreign {
    store.Found(_) -> Nil
    _ -> panic as "the rogue attachment is retained under its own module"
  }
}

// §8.3.20: an unknown codec is retained and verified by re-hash.
pub fn section8_20_unknown_codec_retained_and_verified_test() {
  let code = 0x300_abc
  let bytes = bit_array.from_string("unknown codec bytes")
  let attachment_cid = helpers.attachment_cid(code, bytes)
  let sandbox = sandbox.sandbox()
  let assert #(sandbox.Returned(Ok(Nil)), landed) =
    store.put(test_store(), attachment_cid, bytes) |> sandbox.run(sandbox)
  assert attachment.is_attachment_code(code)
  let assert #(sandbox.Returned(store.Found(bytes: got)), _) =
    store.get(test_store(), attachment_cid) |> sandbox.run(landed)
  assert got == bytes
}

// §8.3.15: the hub-facing procure path refuses descriptor-first.
// The hub ships module blocks only (no bundle/descriptor endpoint),
// so when a release descriptor already in the store binds the
// resolved CID as a root with attachments, procure refuses - naming
// the packet and the attachment count - before fetching a payload.
// The rule is exercised on the store scan itself, with a pre-landed
// descriptor; no hub round trip is involved.
pub fn section8_15_refusal_names_packet_and_attachment_count_test() {
  let root = cid_of(bit_array.from_string("the root module"))
  let descriptor =
    bundle.parse_descriptor(
      bundle.descriptor_bytes("", "", 0, [root], [
        bundle.Attachment(for: root, tag: "eyg/source/1", cid: cid_of(<<1>>)),
        bundle.Attachment(for: root, tag: "eyg/sourcemap/1", cid: cid_of(<<2>>)),
      ]),
    )
    |> result_unwrap_descriptor
  let assert Some(reason) = procure.refusal_for([descriptor], "stock", root)
  assert string.contains(reason, "@stock")
  assert string.contains(reason, "2 attachment(s)")
  // A descriptor for another root, or with no attachments, refuses nothing.
  let other_root = cid_of(bit_array.from_string("another module"))
  assert procure.refusal_for([descriptor], "stock", other_root) == None
  let bare =
    bundle.parse_descriptor(bundle.descriptor_bytes("", "", 0, [root], []))
    |> result_unwrap_descriptor
  assert procure.refusal_for([bare], "stock", root) == None
}

fn result_unwrap_descriptor(
  result: Result(bundle.Descriptor, String),
) -> bundle.Descriptor {
  case result {
    Ok(descriptor) -> descriptor
    Error(reason) -> panic as { "descriptor parses: " <> reason }
  }
}

pub fn section8_15_refuse_if_described_scans_the_store_test() {
  let root = cid_of(bit_array.from_string("the root module"))
  let descriptor_bytes =
    bundle.descriptor_bytes("", "", 0, [root], [
      bundle.Attachment(for: root, tag: "eyg/source/1", cid: cid_of(<<1>>)),
    ])
  let descriptor_cid =
    helpers.attachment_cid(attachment.release_code, descriptor_bytes)
  let sandbox = sandbox.sandbox()
  let assert #(sandbox.Returned(Ok(Nil)), landed) =
    store.put(test_store(), descriptor_cid, descriptor_bytes)
    |> sandbox.run(sandbox)
  let assert #(sandbox.Returned(Error(reason)), _) =
    procure.refuse_if_described(test_store(), "stock", root)
    |> sandbox.run(landed)
  assert string.contains(reason, "@stock")
  assert string.contains(reason, "1 attachment(s)")
  // A CID no descriptor binds is not refused.
  let assert #(sandbox.Returned(Ok(Nil)), _) =
    procure.refuse_if_described(
      test_store(),
      "stock",
      cid_of(bit_array.from_string("unbound")),
    )
    |> sandbox.run(landed)
}

// §8.3.22: descriptor missing from a v1 tar is a named error.
pub fn section8_22_descriptor_missing_is_named_error_test() {
  let root = cid_of(bit_array.from_string("the root module"))
  let assert Ok(bytes) =
    bundle.build(
      [root],
      [#(root, bit_array.from_string("the root module"), [])],
      helpers.release_for([root]),
      [],
      [],
    )
  let assert Ok(entries) = tar.read(bytes, tar.default_limits)
  let assert Ok(without) =
    tar.write(
      list.filter(entries, fn(entry) {
        entry.name == "manifest.json"
        || entry.name == "blocks/" <> v1.to_string(root)
      }),
    )
  let assert Error(reason) = bundle.parse(without)
  assert string.contains(reason, "release descriptor")
}
