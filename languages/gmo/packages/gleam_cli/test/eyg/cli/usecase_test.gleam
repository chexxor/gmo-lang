//// The end-to-end use-case ladder: each sharing situation the shipped
//// toolchain serves gets one integration test here, driving the real CLI
//// modules - pack, add, lock, eval - through the sandbox the way the
//// commands drive them on a machine. The sandbox refuses every network
//// fetch, so a passing run is an offline run.
////
//// The ladder (`.ai-work/code-sharing-situations.md`):
////
//// - workspace: relative imports - already covered by `run_test` and
////   `check_test` (including `check_offline_relative_import_test`), so not
////   repeated here;
//// - localhost: two projects, one store - `localhost_...` below;
//// - friend: pack -> add -> eval across two machines - `friend_...` below;
//// - air-gapped: pinned runs, offline forever - `air_gapped_...` below;
//// - the lockfile round trip (M1.75's verify): two machines, identical CIDs
////   - `lockfile_...` below;
//// - team: multiple publishers sharing a namespace - `team_...` below;
//// - stranger: first-time resolution, with the certificate-provenance rule
////   (Finding 2) enforced: bytes that arrived by bundle extraction are
////   browsable, never grantable - `stranger_...` below.

import eyg/cli/add
import eyg/cli/check
import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/lock
import eyg/cli/pack
import eyg/cli/report
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import loam/lock as lock_file
import loam/os
import loam/sandbox
import loam/sandbox/fs
import multiformats/cid/v1
import touch_grass/source

/// The friend's package: one module and the local import pack pulls into the
/// bundle. Two blocks in one file - the closure is the package.
fn friend_files() -> List(#(String, String)) {
  [
    #(
      "/home/alice/hello.eyg",
      "let greeting = import \"./greeting.eyg\"\ngreeting",
    ),
    #("/home/alice/greeting.eyg", "\"Hello from my friend\""),
  ]
}

/// The app Bob writes after adding: it imports the package by name.
fn bob_app() -> List(#(String, String)) {
  [#("/home/bob/app/main.eyg", "@hello")]
}

/// Pack the friend's package on Alice's machine and hand back the bundle
/// bytes, the root CID pack printed, and Alice's sandbox with the bundle file
/// in it. The bytes are what travels over the chat channel.
fn pack_friend_bundle() -> #(BitArray, v1.Cid, sandbox.Sandbox(_)) {
  let alice =
    sandbox.sandbox()
    |> sandbox.with_files(friend_files())
    |> sandbox.with_cwd("/home/alice")
  let assert #(sandbox.Returned(Ok(0)), alice) =
    pack.execute(
      source.File("hello.eyg"),
      "/home/alice/hello.eygpkg",
      helpers.config,
    )
    |> sandbox.run(alice)
  // Standard output carries the root CID, and nothing else.
  let assert [root_text] = alice.stdout
  let assert Ok(#(root, <<>>)) = v1.from_string(root_text)
  let assert Ok(bundle) =
    fs.read_bits(alice.file_system, "/home/alice/hello.eygpkg")
  #(bundle, root, alice)
}

/// One registry and one store shared by two projects: the fixed data
/// directory is what makes them share (the localhost rung).
fn shared_config() -> config.Config {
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

/// The friend rung (M0b - the scenario the operator asked about): Alice packs
/// her module into one file and sends it over the chat channel; Bob adds it
/// with zero accounts and zero fees, and his app importing `@hello`
/// evaluates. The sandbox refuses every fetch, so nothing here touches the
/// hub: the record and the store `add` landed are the whole resolution.
pub fn friend_packs_sends_adds_and_evaluates_test() {
  // The chat channel stands in for the sandbox file system: bytes out of
  // Alice's machine, bytes into Bob's.
  let #(bundle, _root, _alice) = pack_friend_bundle()
  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/hello.eygpkg", bundle)
    |> sandbox.with_files(bob_app())
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/hello.eygpkg", Some("hello"), helpers.config)
    |> sandbox.run(bob)
  let assert #(sandbox.Returned(Ok(0)), bob) =
    eval.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(bob)
  // add names what landed; eval prints the friend's module, reached through
  // the record and the store - the import inside the package resolves from
  // the same store, so the closure travels with the bundle. The sandbox keeps
  // stdout newest-first; reversing puts it back in emission order.
  let assert [added, output] = list.reverse(bob.stdout)
  assert string.contains(added, "hello")
  assert string.trim_end(output) == "\"Hello from my friend\""
  assert [] == bob.stderr
}

/// The air-gapped rung: anything pinned in the store runs offline forever.
/// Bob adds the bundle once, then evaluates the same app twice - each run
/// starts from an empty in-run cache (eval builds a fresh one per call), so
/// the second run can only resolve through the persistent store. The sandbox
/// refuses every fetch, and there is no clock to trust.
pub fn air_gapped_pinned_runs_work_offline_repeatedly_test() {
  let #(bundle, _root, _alice) = pack_friend_bundle()
  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/hello.eygpkg", bundle)
    |> sandbox.with_files(bob_app())
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/hello.eygpkg", Some("hello"), helpers.config)
    |> sandbox.run(bob)
  let assert #(sandbox.Returned(Ok(0)), bob) =
    eval.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(bob)
  let assert #(sandbox.Returned(Ok(0)), bob) =
    eval.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(bob)
  let assert [added, first, second] = list.reverse(bob.stdout)
  assert string.contains(added, "hello")
  assert string.trim_end(first) == "\"Hello from my friend\""
  // The store outlives the run that filled it: the second run sees the same
  // value, from an empty cache, with no network.
  assert string.trim_end(second) == "\"Hello from my friend\""
  assert [] == bob.stderr
}

/// The localhost rung: two projects on one machine share the persistent
/// store. Project A adds the package; project B - a different directory, the
/// same fixed data directory - imports it by name.
pub fn localhost_two_projects_share_one_store_test() {
  let #(bundle, _root, _alice) = pack_friend_bundle()
  let machine =
    sandbox.sandbox()
    |> sandbox.with_files([#("/projects/b/main.eyg", "@hello")])
    |> sandbox.with_file_bits("/bundles/hello.eygpkg", bundle)
  // Project A lands the package in the shared store.
  let machine = machine |> sandbox.with_cwd("/projects/a")
  let assert #(sandbox.Returned(Ok(0)), machine) =
    add.execute("/bundles/hello.eygpkg", Some("hello"), shared_config())
    |> sandbox.run(machine)
  // Project B imports it through the same registry and store.
  let machine = machine |> sandbox.with_cwd("/projects/b")
  let assert #(sandbox.Returned(Ok(0)), machine) =
    eval.execute(source.File("main.eyg"), shared_config(), report.Text)
    |> sandbox.run(machine)
  let assert [added, output] = list.reverse(machine.stdout)
  assert string.contains(added, "hello")
  assert string.trim_end(output) == "\"Hello from my friend\""
  assert [] == machine.stderr
}

/// M1.75's verify: the lockfile round trip yields identical CIDs on two
/// machines. Machine A adds the package and locks its app - the pin is what
/// the record resolved. Machine B receives the bundle and the lockfile, adds
/// the bundle, and evaluates: the lock tier resolves the pin, and the CID it
/// pins is the CID pack printed on machine A.
pub fn lockfile_round_trip_yields_identical_cids_test() {
  let #(bundle, root, _alice) = pack_friend_bundle()

  // Machine A: add, then lock the app that imports @hello.
  let alice =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/alice")
    |> sandbox.with_file_bits("/home/alice/hello.eygpkg", bundle)
    |> sandbox.with_files([#("/home/alice/app/main.eyg", "@hello")])
  let assert #(sandbox.Returned(Ok(0)), alice) =
    add.execute("/home/alice/hello.eygpkg", Some("hello"), helpers.config)
    |> sandbox.run(alice)
  let assert #(sandbox.Returned(Ok(0)), alice) =
    lock.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(alice)
  let assert Ok(lockfile) =
    fs.read(alice.file_system, "/home/alice/app/eyg.lock")
  // The round trip starts here: the pin is the root CID pack printed.
  let assert Ok(parsed) = lock_file.parse(lockfile)
  let assert Some(pinned) = lock_file.get(parsed, "hello")
  assert v1.to_string(pinned) == v1.to_string(root)

  // Machine B: the bundle lands, the lockfile rides beside the source.
  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/hello.eygpkg", bundle)
    |> sandbox.with_files([
      #("/home/bob/app/main.eyg", "@hello"),
      #("/home/bob/app/eyg.lock", lockfile),
    ])
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/hello.eygpkg", Some("hello"), helpers.config)
    |> sandbox.run(bob)
  let assert #(sandbox.Returned(Ok(0)), bob) =
    eval.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(bob)
  let assert [added, output] = list.reverse(bob.stdout)
  assert string.contains(added, "hello")
  assert string.trim_end(output) == "\"Hello from my friend\""
  assert [] == bob.stderr
}

/// M2 team rung: multiple publishers share a namespace. Alice and Bob each
/// publish their own package. Charlie adds both and can use either: one app
/// per package, because a script is a single expression - a name is imported
/// per app, never twice in one file. This proves the record system supports
/// multiple independent publishers side by side.
pub fn team_multiple_publishers_can_publish_test() {
  // Alice packs her version
  let alice =
    sandbox.sandbox()
    |> sandbox.with_files([#("/home/alice/hello.eyg", "\"Hello from Alice\"")])
    |> sandbox.with_cwd("/home/alice")
  let assert #(sandbox.Returned(Ok(0)), alice) =
    pack.execute(
      source.File("hello.eyg"),
      "/home/alice/hello.eygpkg",
      helpers.config,
    )
    |> sandbox.run(alice)
  let assert Ok(bundle) =
    fs.read_bits(alice.file_system, "/home/alice/hello.eygpkg")

  // Bob packs his version (different name)
  let bob =
    sandbox.sandbox()
    |> sandbox.with_files([#("/home/bob/goodbye.eyg", "\"Goodbye from Bob\"")])
    |> sandbox.with_cwd("/home/bob")
  let assert #(sandbox.Returned(Ok(0)), bob) =
    pack.execute(
      source.File("goodbye.eyg"),
      "/home/bob/goodbye.eygpkg",
      helpers.config,
    )
    |> sandbox.run(bob)
  let assert Ok(bob_bundle) =
    fs.read_bits(bob.file_system, "/home/bob/goodbye.eygpkg")

  // Charlie adds both packages, then uses each: one app per package, since a
  // script file holds a single expression.
  let charlie =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/charlie")
    |> sandbox.with_file_bits("/home/charlie/alice.eygpkg", bundle)
    |> sandbox.with_file_bits("/home/charlie/bob.eygpkg", bob_bundle)
    |> sandbox.with_files([
      #("/home/charlie/app/hello.eyg", "@hello"),
      #("/home/charlie/app/goodbye.eyg", "@goodbye"),
    ])

  let assert #(sandbox.Returned(Ok(0)), charlie) =
    add.execute("/home/charlie/alice.eygpkg", Some("hello"), helpers.config)
    |> sandbox.run(charlie)

  let assert #(sandbox.Returned(Ok(0)), charlie) =
    add.execute("/home/charlie/bob.eygpkg", Some("goodbye"), helpers.config)
    |> sandbox.run(charlie)

  let assert #(sandbox.Returned(Ok(0)), charlie) =
    eval.execute(source.File("app/hello.eyg"), helpers.config, report.Text)
    |> sandbox.run(charlie)

  let assert #(sandbox.Returned(Ok(0)), charlie) =
    eval.execute(source.File("app/goodbye.eyg"), helpers.config, report.Text)
    |> sandbox.run(charlie)

  // Both publishers' packages coexist in one registry: each app resolves its
  // own name through the record and the store, with no hub in sight.
  let assert [first_added, second_added, hello, goodbye] =
    list.reverse(charlie.stdout)
  assert string.contains(first_added, "hello")
  assert string.contains(second_added, "goodbye")
  assert string.trim_end(hello) == "\"Hello from Alice\""
  assert string.trim_end(goodbye) == "\"Goodbye from Bob\""
  assert [] == charlie.stderr
}

/// M2 stranger rung: first-time resolution via bundle. Bob has never seen
/// Alice's package. He adds the bundle and evaluates. This proves the
/// stranger discovery path works end-to-end.
pub fn stranger_first_time_resolution_test() {
  let #(bundle, _root, _alice) = pack_friend_bundle()

  // Bob is a stranger - he has never seen the package before
  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/hello.eygpkg", bundle)
    |> sandbox.with_files([#("/home/bob/app/main.eyg", "@hello")])

  // Bob adds the package (first-time discovery)
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/hello.eygpkg", Some("hello"), helpers.config)
    |> sandbox.run(bob)

  // Bob evaluates - should get Alice's package
  let assert #(sandbox.Returned(Ok(0)), bob) =
    eval.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(bob)

  let assert [added, output] = list.reverse(bob.stdout)
  assert string.contains(added, "hello")
  assert string.trim_end(output) == "\"Hello from my friend\""
  assert [] == bob.stderr
}

/// M2 stranger rung with certificate provenance (Finding 2), enforced: a
/// certificate whose bytes arrived by bundle extraction is browsable, never
/// grantable. Bob adds Alice's bundle - the blocks land in his store - then
/// tries to declare his program with a store block as the `--certificate`.
/// The refusal happens where the declaration is read, before any certificate
/// byte is read, and it names the provenance.
pub fn stranger_bundle_originated_certificate_is_not_a_grant_test() {
  let #(bundle, root, _alice) = pack_friend_bundle()

  // Bob's machine: the package manager's landing zones are under his home.
  let bob_dirs =
    os.Directories(
      config_dir: "/home/bob",
      cache_dir: "/home/bob",
      data_dir: "/home/bob",
    )
  let bob_config =
    config.Config(
      client: helpers.config.client,
      dirs: bob_dirs,
      styled: False,
      opt_in: config.off,
    )
  let bob =
    sandbox.sandbox()
    |> sandbox.with_cwd("/home/bob")
    |> sandbox.with_file_bits("/home/bob/hello.eygpkg", bundle)
    |> sandbox.with_files([#("/home/bob/app/main.eyg", "@hello")])

  // Bob adds the package (first-time discovery): the bundle's bytes land in
  // the store under his home.
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/hello.eygpkg", Some("hello"), bob_config)
    |> sandbox.run(bob)

  // The block the bundle landed is bytes that arrived by extraction. Passing
  // it as the certificate is refused as a grant, and the refusal names the
  // provenance - the landing zone the path resolves inside.
  let extracted = "/home/bob/eyg/blocks/" <> v1.to_string(root)
  let declaring =
    config.Config(
      ..bob_config,
      opt_in: config.OptIn(
        classes: None,
        macros: False,
        macros_tier2: False,
        contract: None,
        ffi: [],
        certificates: [extracted],
      ),
    )
  let assert #(sandbox.Returned(Error(reason)), bob) =
    check.execute(source.File("app/main.eyg"), declaring, report.Text)
    |> sandbox.run(bob)
  assert string.contains(reason, "bundle extraction")
  assert string.contains(reason, "browsable")
  assert string.contains(reason, extracted)

  // The same program without the extracted certificate still checks: the rule
  // refuses the provenance, not the package.
  let assert #(sandbox.Returned(Ok(0)), bob) =
    check.execute(source.File("app/main.eyg"), bob_config, report.Text)
    |> sandbox.run(bob)
  let assert [added, _type] = list.reverse(bob.stdout)
  assert string.contains(added, "hello")
}
