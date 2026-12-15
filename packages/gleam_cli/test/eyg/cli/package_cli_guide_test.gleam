// The runnable examples of guides/packages.md, run.
//
// The guide's ```sh fences are the package-manager command surface: cid,
// pack, add, lock, lock --verify, fetch and check --offline. Every block is
// accounted for here: each one runs through the real command module in the
// loam sandbox and its documented behaviour is asserted, or it is an
// explicit skip with a reason (the git configuration line). A guide that
// gains a block this test does not know fails the suite, and so does an
// entry no block matches.
//
// The scenarios are the guide's own story, on the sandbox file system:
//
//   - Alice packs `hello.eyg` (with its local import `greeting.eyg`);
//   - the bundle bytes travel (the test threads them; the chat channel in
//     real life - usecase_test pins the same crossing);
//   - Bob adds the bundle, evaluates `@hello` from app/main.eyg, locks,
//     verifies the lock, and checks offline. The sandbox refuses every
//     network fetch, so a passing run is an offline run: the record and
//     the store are the whole resolution.
//
// The pins are literal CIDs and strings, not re-derived values: the guide
// claims the CID is "the same number" on every machine that runs the same
// loader over the same bytes, and a literal pin is what turns that claim
// into a failure when it drifts. The fetch example runs against the
// published fixture's network (published_fixture), which serves the
// standard package's module block at /modules/<cid>.

import eyg/cli/add
import eyg/cli/check
import eyg/cli/cid
import eyg/cli/eval
import eyg/cli/fetch
import eyg/cli/helpers
import eyg/cli/hub_fixture
import eyg/cli/lock
import eyg/cli/pack
import eyg/cli/published_fixture
import eyg/cli/report
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import loam/sandbox
import loam/sandbox/fs
import multiformats/cid/v1
import simplifile
import touch_grass/source

type Kind {
  /// `eyg cid <file>` on Alice's machine.
  Cid
  /// `eyg pack --entry <file> --out <bundle>` on Alice's machine.
  Pack
  /// `eyg add <bundle> --as hello` on Bob's machine.
  Add
  /// `eyg eval app/main.eyg` after the add.
  Evaluate
  /// `eyg lock app/main.eyg` after the add.
  Lock
  /// `eyg lock --verify app/main.eyg` after the add and the lock.
  LockVerify
  /// `eyg check --offline app/main.eyg` after the add.
  CheckOffline
  /// `eyg fetch <standard-cid>` through the fixture's network.
  Fetch
}

type Expect {
  /// exit 0; the first line of stdout equals this.
  Success(line: String)
  /// exit 0; the first line of stdout starts with this. For a command whose
  /// output is the whole of a large module (fetch prints the block's JSON):
  /// the prefix pins the opening of the encoding, the exit code pins the run.
  SuccessPrefix(prefix: String)
}

type Case {
  Case(key: String, skip: Option(String), kind: Kind, expect: Expect)
}

pub fn package_cli_guide_examples_test() {
  let failures = case published_fixture.packages() {
    Error(reason) -> ["the published fixture failed: " <> reason]
    Ok(fixture) ->
      list.append(
        check_guide("../../guides/packages.md", package_cases(fixture), fixture),
        check_eyg_fences("../../guides/packages.md"),
      )
  }
  // Each failure names the guide, so the first one is actionable.
  assert failures == []
}

// ---------------------------------------------------------------------------
// The table. Keys are the guide's block text, normalised before comparison.
// ---------------------------------------------------------------------------

/// The root CID of the guide's friend package (`hello.eyg` importing
/// `greeting.eyg`). Literal on purpose - see the header.
const hello_root_cid =
  "baguqeerao2bxcf3tjyh4pgpwalqmmyon3ruzl4d3juuj3azbdpq2j4j3jita"

fn package_cases(_fixture: published_fixture.Fixture) -> List(Case) {
  let root = hello_root_cid
  let standard = v1.to_string(hub_fixture.standard().cid)
  [
    Case(key: "eyg cid hello.eyg", skip: None, kind: Cid, expect: Success(root)),
    Case(
      key: "eyg pack --entry hello.eyg --out hello.eygpkg",
      skip: None,
      kind: Pack,
      expect: Success(root),
    ),
    Case(
      key: "eyg add hello.eygpkg --as hello",
      skip: None,
      kind: Add,
      expect: Success("Added hello " <> root),
    ),
    Case(
      key: "eyg eval app/main.eyg",
      skip: None,
      kind: Evaluate,
      expect: Success("\"Hello from my friend\""),
    ),
    Case(
      key: "eyg lock app/main.eyg",
      skip: None,
      kind: Lock,
      expect: Success("Locked 1 package in /home/bob/app/eyg.lock"),
    ),
    Case(
      key: "eyg lock --verify app/main.eyg",
      skip: None,
      kind: LockVerify,
      expect: Success("The lockfile at /home/bob/app/eyg.lock is current"),
    ),
    Case(
      key: "git config merge.eyg-lock.driver 'eyg lock --merge %O %A %B'",
      skip: Some(
        "git configuration, not an eyg example - the driver's contract is pinned by lock's merge tests",
      ),
      kind: Lock,
      expect: Success(""),
    ),
    Case(
      key: "eyg fetch " <> standard,
      skip: None,
      kind: Fetch,
      // fetch prints the whole module block as compact JSON; the pin is the
      // opening of the standard package's encoding, not the whole line.
      expect: SuccessPrefix("{\"0\":\"l\",\"l\":\"equal\""),
    ),
    Case(
      key: "eyg check --offline app/main.eyg",
      skip: None,
      kind: CheckOffline,
      expect: Success("String"),
    ),
  ]
}

// ---------------------------------------------------------------------------
// The scenarios.
// ---------------------------------------------------------------------------

/// Alice's machine: the friend's package, one module and its local import.
fn hello_files() -> List(#(String, String)) {
  [
    #(
      "/home/alice/hello.eyg",
      "let greeting = import \"./greeting.eyg\"\ngreeting",
    ),
    #("/home/alice/greeting.eyg", "\"Hello from my friend\""),
  ]
}

fn alice() -> sandbox.Sandbox(_) {
  sandbox.sandbox()
  |> sandbox.with_files(hello_files())
  |> sandbox.with_cwd("/home/alice")
}

/// Pack on Alice's machine and hand back the bundle bytes - what travels
/// over the chat channel.
fn bundle_bytes() -> BitArray {
  let sandbox = alice()
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    pack.execute(source.File("hello.eyg"), "/home/alice/hello.eygpkg")
    |> sandbox.run(sandbox)
  let assert Ok(bundle) =
    fs.read_bits(sandbox.file_system, "/home/alice/hello.eygpkg")
  bundle
}

/// Bob's machine: the bundle and an app that imports the package by name.
fn bob(bundle: BitArray) -> sandbox.Sandbox(_) {
  sandbox.sandbox()
  |> sandbox.with_cwd("/home/bob")
  |> sandbox.with_file_bits("/home/bob/hello.eygpkg", bundle)
  |> sandbox.with_files([#("/home/bob/app/main.eyg", "@hello")])
}

/// Bob's machine after the add: the record and the store are landed, so
/// every later scenario resolves `@hello` without a network.
fn bob_after_add() -> sandbox.Sandbox(_) {
  let bob = bob(bundle_bytes())
  let assert #(sandbox.Returned(Ok(0)), bob) =
    add.execute("/home/bob/hello.eygpkg", Some("hello"), helpers.config)
    |> sandbox.run(bob)
  bob
}

fn bob_after_lock() -> sandbox.Sandbox(_) {
  let bob = bob_after_add()
  let assert #(sandbox.Returned(Ok(0)), bob) =
    lock.execute(source.File("app/main.eyg"), helpers.config, report.Text)
    |> sandbox.run(bob)
  bob
}

// ---------------------------------------------------------------------------
// Running one case.
// ---------------------------------------------------------------------------

fn run_case(
  fixture: published_fixture.Fixture,
  case_entry: Case,
) -> Option(String) {
  let sandbox = case case_entry.kind {
    Cid -> {
      let sandbox = alice()
      let assert #(sandbox.Returned(Ok(0)), sandbox) =
        cid.execute(source.File("hello.eyg")) |> sandbox.run(sandbox)
      sandbox
    }
    Pack -> {
      let sandbox = alice()
      let assert #(sandbox.Returned(Ok(0)), sandbox) =
        pack.execute(source.File("hello.eyg"), "/home/alice/hello.eygpkg")
        |> sandbox.run(sandbox)
      sandbox
    }
    Add -> {
      let bob = bob(bundle_bytes())
      let assert #(sandbox.Returned(Ok(0)), bob) =
        add.execute("/home/bob/hello.eygpkg", Some("hello"), helpers.config)
        |> sandbox.run(bob)
      bob
    }
    Evaluate -> {
      let bob = bob_after_add()
      let assert #(sandbox.Returned(Ok(0)), bob) =
        eval.execute(source.File("app/main.eyg"), helpers.config, report.Text)
        |> sandbox.run(bob)
      bob
    }
    Lock -> {
      let bob = bob_after_add()
      let assert #(sandbox.Returned(Ok(0)), bob) =
        lock.execute(source.File("app/main.eyg"), helpers.config, report.Text)
        |> sandbox.run(bob)
      bob
    }
    LockVerify -> {
      let bob = bob_after_lock()
      let assert #(sandbox.Returned(Ok(0)), bob) =
        lock.verify(source.File("app/main.eyg"), helpers.config, report.Text)
        |> sandbox.run(bob)
      bob
    }
    CheckOffline -> {
      let bob = bob_after_add()
      let assert #(sandbox.Returned(Ok(0)), bob) =
        check.execute(
          source.File("app/main.eyg"),
          helpers.config,
          report.Text,
          True,
        )
        |> sandbox.run(bob)
      bob
    }
    Fetch -> {
      let sandbox =
        sandbox.sandbox()
        |> sandbox.with_network(
          fn(request, _acc) {
            let #(answer, _log) =
              published_fixture.network(fixture, request, [])
            #(answer, Nil)
          },
          Nil,
        )
      let assert #(sandbox.Returned(Ok(0)), sandbox) =
        fetch.execute(v1.to_string(hub_fixture.standard().cid), helpers.config)
        |> sandbox.run(sandbox)
      sandbox
    }
  }
  expect_success(case_entry.expect, sandbox)
}

fn expect_success(
  expect: Expect,
  sandbox: sandbox.Sandbox(Nil),
) -> Option(String) {
  case expect {
    Success(line) ->
      case sandbox.stdout {
        [] -> Some("the command printed nothing")
        [actual, ..] ->
          case first_line(actual) == line {
            True -> None
            False ->
              Some(
                "stdout drifted\n  expected: "
                <> line
                <> "\n  actual:   "
                <> first_line(actual),
              )
          }
      }
    SuccessPrefix(prefix) ->
      case sandbox.stdout {
        [] -> Some("the command printed nothing")
        [actual, ..] ->
          case string.starts_with(first_line(actual), prefix) {
            True -> None
            False ->
              Some(
                "stdout drifted\n  expected prefix: "
                <> prefix
                <> "\n  actual:         "
                <> first_line(actual),
              )
          }
      }
  }
}

fn first_line(text: String) -> String {
  case string.split(text, "\n") {
    [line, ..] -> line
    [] -> ""
  }
}

// ---------------------------------------------------------------------------
// Matching and the guards.
// ---------------------------------------------------------------------------

/// Check one guide: every ```sh block must match exactly one table entry,
/// every entry must be consumed, and an empty guide with an empty table is a
/// broken parser, not a pass.
fn check_guide(
  path: String,
  cases: List(Case),
  fixture: published_fixture.Fixture,
) -> List(String) {
  case simplifile.read(path) {
    Error(_) -> ["cannot read " <> path]
    Ok(guide) -> {
      let blocks = sh_blocks(guide)
      case list.length(blocks), list.length(cases), blocks, cases {
        0, 0, _, _ -> [
          "no sh blocks and no entries for " <> path <> ": the parser is broken",
        ]
        _, _, _, _ -> {
          let failures =
            list.filter_map(blocks, fn(block) {
              case
                list.find(cases, fn(case_entry) {
                  entry_matches(case_entry, block)
                })
              {
                Ok(found) ->
                  case found.skip {
                    Some(_) -> Error(Nil)
                    None ->
                      case run_case(fixture, found) {
                        None -> Error(Nil)
                        Some(failure) -> Ok(failure)
                      }
                  }
                Error(Nil) ->
                  Ok(
                    path
                    <> ": the guide has a block this test does not know: "
                    <> first_line(block),
                  )
              }
            })
          let unused =
            list.filter_map(cases, fn(case_entry) {
              case
                list.any(blocks, fn(block) { entry_matches(case_entry, block) })
              {
                True -> Error(Nil)
                False ->
                  Ok(
                    path
                    <> ": a table entry no guide block matches: "
                    <> first_line(case_entry.key),
                  )
              }
            })
          list.append(failures, unused)
        }
      }
    }
  }
}

fn entry_matches(case_entry: Case, block: String) -> Bool {
  case case_entry.skip {
    Some(_) -> first_line(block) == first_line(case_entry.key)
    None -> normalise(block) == normalise(case_entry.key)
  }
}

fn normalise(text: String) -> String {
  text
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { !string.is_empty(line) })
  |> string.join(" ")
}

/// Every ```sh block's content, in document order.
fn sh_blocks(guide: String) -> List(String) {
  do_sh_blocks(string.split(guide, "\n"), [])
}

fn do_sh_blocks(lines: List(String), acc: List(String)) -> List(String) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] ->
      case string.trim(line) {
        "```sh" -> {
          let #(block, rest) = until_fence(rest, [])
          do_sh_blocks(rest, [block, ..acc])
        }
        _ -> do_sh_blocks(rest, acc)
      }
  }
}

/// Every ```eyg block's content, in document order.
fn eyg_blocks(guide: String) -> List(String) {
  do_eyg_blocks(string.split(guide, "\n"), [])
}

fn do_eyg_blocks(lines: List(String), acc: List(String)) -> List(String) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] ->
      case string.trim(line) {
        "```eyg" -> {
          let #(block, rest) = until_fence(rest, [])
          do_eyg_blocks(rest, [block, ..acc])
        }
        _ -> do_eyg_blocks(rest, acc)
      }
  }
}

fn until_fence(
  lines: List(String),
  acc: List(String),
) -> #(String, List(String)) {
  case lines {
    [] -> #(string.join(list.reverse(acc), "\n"), [])
    [line, ..rest] ->
      case string.trim(line) {
        "```" -> #(string.join(list.reverse(acc), "\n"), rest)
        _ -> until_fence(rest, [line, ..acc])
      }
  }
}

/// The guide's one ```eyg fence is the fragment of the scenario's app file,
/// not a standalone program: the sh fence below it runs the same bytes as
/// app/main.eyg. The accounting keeps the rule honest - an unaccounted eyg
/// fence fails.
fn check_eyg_fences(path: String) -> List(String) {
  case simplifile.read(path) {
    Error(_) -> ["cannot read " <> path]
    Ok(guide) ->
      case eyg_blocks(guide) {
        [] -> [path <> ": no eyg fences at all - the guide lost its example"]
        ["@hello"] -> []
        [block, ..] -> [
          path
          <> ": an eyg fence this test does not know: "
          <> first_line(block),
        ]
      }
  }
}
