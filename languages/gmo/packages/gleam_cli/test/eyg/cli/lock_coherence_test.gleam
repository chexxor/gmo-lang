//// H9 - lock-time coherence: the lockfile refuses an ambiguous closure, and
//// `--verify` refuses a pin whose record was re-pointed.
////
//// (a) `eyg lock` refuses a closure that names one package as two different
////     CIDs - the source naming both (a bare `@shared` beside a pinned
////     `@shared:1:...`), or two landed dependencies pinning it differently.
////     The refusal names the package and every CID; nothing is written. The
////     unambiguous controls still write.
//// (b) `eyg lock --verify` refuses a local pin whose record now names a
////     different CID - the record-pin check reads the record the pin vouched
////     by, not just the CIDs.
////
//// The sandbox refuses every fetch: every package here is landed by `add`,
//// and every record is the flat registry `add` writes. A re-point is the
//// registry file for the name carrying a different module CID - the same
//// token, a different answer.

import eyg/cli/add
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/lock
import eyg/cli/pack
import eyg/cli/report
import gleam/bit_array
import gleam/json
import gleam/option.{Some}
import gleam/string
import loam/lock as eyg_lock
import loam/os
import loam/sandbox
import loam/sandbox/fs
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

/// Pack one entry from the sandbox's files; hand back the bundle bytes, the
/// root CID pack printed, and the sandbox with the outputs so far.
fn pack_entry(
  entry: String,
  out: String,
  sandbox: sandbox.Sandbox(a),
) -> #(BitArray, v1.Cid, sandbox.Sandbox(a)) {
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    pack.execute(source.File(entry), out, test_config())
    |> sandbox.run(sandbox)
  let assert [root_text, ..] = sandbox.stdout
  let assert Ok(#(root, <<>>)) = v1.from_string(root_text)
  let assert Ok(bundle) = fs.read_bits(sandbox.file_system, out)
  #(bundle, root, sandbox)
}

// ---------------------------------------------------------------------------
// (a) the lock refuses an ambiguous closure
// ---------------------------------------------------------------------------

/// The source itself names one package as two CIDs: `@shared` bare (the
/// record answers cid_v1) beside `@shared:1:` pinned to a different variant.
/// The lock refuses, names both CIDs, and writes nothing.
pub fn lock_refuses_a_source_naming_both_cids_of_one_package_test() {
  // Alice packs two variants of one package; their CIDs are what Bob names.
  let alice =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/alice")
    |> sandbox.with_files([
      #("/home/alice/v1.eyg", "\"v1\""),
      #("/home/alice/v2.eyg", "\"v2\""),
    ])
  let #(v1_bundle, cid_v1, alice) =
    pack_entry("v1.eyg", "/out/v1.eygpkg", alice)
  let #(_v2_bundle, cid_v2, _alice) =
    pack_entry("v2.eyg", "/out/v2.eygpkg", alice)

  // Bob lands v1 as @shared; his app names @shared bare AND pinned to v2.
  let app =
    "let bare = @shared\n"
    <> "let pinned = @shared:1:"
    <> v1.to_string(cid_v2)
    <> "\n"
    <> "bare\n"
  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/v1.eygpkg", v1_bundle)
    |> sandbox.with_files([#("/home/bob/app/main.eyg", app)])
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/v1.eygpkg", Some("shared"), test_config())
    |> sandbox.run(bob)

  let assert #(sandbox.Returned(Error(reason)), bob) =
    lock.execute(source.File("app/main.eyg"), test_config(), report.Text)
    |> sandbox.run(bob)
  assert string.contains(reason, "ambiguous")
  assert string.contains(reason, "@shared")
  assert string.contains(reason, v1.to_string(cid_v1))
  assert string.contains(reason, v1.to_string(cid_v2))
  // The lockfile is written whole or not at all: nothing was written.
  let assert Error(_) = fs.read(bob.file_system, "/home/bob/app/eyg.lock")
}

/// Two landed dependencies name one package differently: depa pins @shared
/// to v2's CID, depb pins it to v1's. The app references both by name; the
/// lock walks the closure, finds the two CIDs for @shared, refuses - and
/// writes nothing. This is the shape the plan's T1 names: two direct
/// dependencies resolving the same name to different CIDs.
pub fn lock_refuses_two_dependencies_naming_one_package_differently_test() {
  // Alice packs the two shared variants. They are never landed as @shared:
  // they are the CIDs the dependencies pin.
  let alice =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/alice")
    |> sandbox.with_files([
      #("/home/alice/v1.eyg", "\"v1\""),
      #("/home/alice/v2.eyg", "\"v2\""),
    ])
  let #(_v1_bundle, cid_v1, alice) =
    pack_entry("v1.eyg", "/out/v1.eygpkg", alice)
  let #(_v2_bundle, cid_v2, alice) =
    pack_entry("v2.eyg", "/out/v2.eygpkg", alice)

  // The two dependencies: each is one pinned reference, the form a published
  // module carries (pack resolves or refuses bare names; pinned rides through).
  let dep_a = "@shared:1:" <> v1.to_string(cid_v2) <> "\n"
  let dep_b = "@shared:1:" <> v1.to_string(cid_v1) <> "\n"
  let alice =
    alice
    |> sandbox.with_files([
      #("/home/alice/depa.eyg", dep_a),
      #("/home/alice/depb.eyg", dep_b),
    ])
  let #(bundle_a, _cid_a, alice) =
    pack_entry("depa.eyg", "/out/depa.eygpkg", alice)
  let #(bundle_b, _cid_b, _alice) =
    pack_entry("depb.eyg", "/out/depb.eygpkg", alice)

  // Bob lands both and references both by name.
  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/depa.eygpkg", bundle_a)
    |> sandbox.with_file_bits("/home/bob/depb.eygpkg", bundle_b)
    |> sandbox.with_files([
      #("/home/bob/app/main.eyg", "let a = @depa\nlet b = @depb\nb\n"),
    ])
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/depa.eygpkg", Some("depa"), test_config())
    |> sandbox.run(bob)
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/depb.eygpkg", Some("depb"), test_config())
    |> sandbox.run(bob)

  let assert #(sandbox.Returned(Error(reason)), bob) =
    lock.execute(source.File("app/main.eyg"), test_config(), report.Text)
    |> sandbox.run(bob)
  assert string.contains(reason, "ambiguous")
  assert string.contains(reason, "@shared")
  assert string.contains(reason, v1.to_string(cid_v1))
  assert string.contains(reason, v1.to_string(cid_v2))
  let assert Error(_) = fs.read(bob.file_system, "/home/bob/app/eyg.lock")
}

/// The unambiguous controls: a package named once locks, whether the name
/// arrives bare or pinned - and a pin agreeing with the record is still one
/// CID, not an ambiguity. The detection refuses incoherence, not names.
pub fn lock_still_writes_when_one_package_is_named_once_test() {
  let alice =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/alice")
    |> sandbox.with_files([#("/home/alice/v1.eyg", "\"v1\"")])
  let #(v1_bundle, cid_v1, _alice) =
    pack_entry("v1.eyg", "/out/v1.eygpkg", alice)

  let bare =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/v1.eygpkg", v1_bundle)
    |> sandbox.with_files([#("/home/bob/app/main.eyg", "@shared\n")])
  let assert #(sandbox.Returned(Ok(0)), bare) =
    add.execute("/home/bob/v1.eygpkg", Some("shared"), test_config())
    |> sandbox.run(bare)
  // Phase 1: the bare name alone.
  let assert #(sandbox.Returned(Ok(0)), bare) =
    lock.execute(source.File("app/main.eyg"), test_config(), report.Text)
    |> sandbox.run(bare)
  // Phase 2: the bare name beside a pin that agrees with the record.
  let agreeing =
    "let bare = @shared\n"
    <> "let pinned = @shared:1:"
    <> v1.to_string(cid_v1)
    <> "\n"
    <> "bare\n"
  let bare =
    bare |> sandbox.with_files([#("/home/bob/app/pinned.eyg", agreeing)])
  let assert #(sandbox.Returned(Ok(0)), bare) =
    lock.execute(source.File("app/pinned.eyg"), test_config(), report.Text)
    |> sandbox.run(bare)
  let assert Ok(lockfile) = fs.read(bare.file_system, "/home/bob/app/eyg.lock")
  let assert Ok(parsed) = eyg_lock.parse(lockfile)
  let assert Some(pinned) = eyg_lock.get(parsed, "shared")
  assert v1.to_string(pinned) == v1.to_string(cid_v1)
}

// ---------------------------------------------------------------------------
// (b) verify refuses a pin whose record was re-pointed
// ---------------------------------------------------------------------------

/// The record-pin check: a local pin vouched by the record registry, and the
/// record under that token now names a different CID. `--verify` refuses,
/// naming the re-point - the record the pin vouched by moved, which a
/// CID-only diff cannot say. The same run before the re-point says current.
pub fn lock_verify_refuses_a_pin_whose_record_was_repointed_test() {
  let alice =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/alice")
    |> sandbox.with_files([
      #("/home/alice/v1.eyg", "\"v1\""),
      #("/home/alice/v2.eyg", "\"v2\""),
    ])
  let #(v1_bundle, cid_v1, alice) =
    pack_entry("v1.eyg", "/out/v1.eygpkg", alice)
  let #(_v2_bundle, cid_v2, _alice) =
    pack_entry("v2.eyg", "/out/v2.eygpkg", alice)

  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/v1.eygpkg", v1_bundle)
    |> sandbox.with_files([#("/home/bob/app/main.eyg", "@shared\n")])
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/v1.eygpkg", Some("shared"), test_config())
    |> sandbox.run(bob)
  let assert #(sandbox.Returned(Ok(0)), bob) =
    lock.execute(source.File("app/main.eyg"), test_config(), report.Text)
    |> sandbox.run(bob)

  // Current: the record names what the lockfile pins.
  let assert #(sandbox.Returned(Ok(0)), bob) =
    lock.verify(source.File("app/main.eyg"), test_config(), report.Text)
    |> sandbox.run(bob)
  let assert [current, ..] = bob.stdout
  assert string.contains(current, "current")

  // The re-point: the registry file for @shared now names v2's CID. The
  // token is the same; the answer moved.
  let repointed =
    json.to_string(
      json.object([
        #("spec", json.string("eyg/pkg/1")),
        #("name", json.string("shared")),
        #("module", json.string(v1.to_string(cid_v2))),
        #("trust", json.string("unkeyed")),
        #("added_at", json.int(1_734_336_000)),
      ]),
    )
  let bob =
    bob
    |> sandbox.with_file_bits(
      "/home/test/eyg/records/shared.json",
      bit_array.from_string(repointed),
    )
  let assert #(sandbox.Returned(Error(reason)), _bob) =
    lock.verify(source.File("app/main.eyg"), test_config(), report.Text)
    |> sandbox.run(bob)
  assert string.contains(reason, "re-point")
  assert string.contains(reason, "@shared")
  assert string.contains(reason, v1.to_string(cid_v1))
  assert string.contains(reason, v1.to_string(cid_v2))
}
