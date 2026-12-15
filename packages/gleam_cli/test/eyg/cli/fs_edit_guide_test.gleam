// The runnable examples of the file guides, run.
//
// guides/explore_the_file_system.md and guides/modifying_text_files.md carry
// ```eyg fences that import the fs and edit packages by relative path and
// reach @standard through the hub. Every fence is accounted for here: each
// one runs in a sandbox that mounts the packages where the guides' relative
// imports resolve, the fixture files the examples read and write, and an
// offline hub serving the repository's standard package (hub_fixture), so
// `@standard` resolves without a network. The documented behaviour is
// asserted: the exit code, the output, and - for the fences that write - the
// file's content after the run.
//
// Matching is by document order plus the fence's first line, as in
// syntax_guide_test: a fence the table does not know fails the suite, and so
// does an entry no fence matches, and an empty guide with an empty table is
// a broken parser, not a pass.

import eyg/cli/hub_fixture
import eyg/cli/helpers
import eyg/cli/report
import eyg/cli/run
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import loam/sandbox
import loam/sandbox/fs
import loam/system
import simplifile
import touch_grass/source

/// What the suite asserts about a fence: the first stdout line it must
/// produce (`None`: it must produce no output at all), and the files whose
/// content it must leave behind after the run.
type Expect {
  Expect(stdout: Option(String), wrote: List(#(String, String)))
}

type Entry {
  Entry(first_line: String, expect: Expect)
}

pub fn fs_edit_guide_examples_test() {
  let fixture = hub_fixture.standard()
  let failures =
    list.append(
      check_guide(
        "../../guides/explore_the_file_system.md",
        explore_entries(),
        fixture,
      ),
      check_guide(
        "../../guides/modifying_text_files.md",
        modify_entries(),
        fixture,
      ),
    )
  // Each failure names the guide, so the first one is actionable.
  assert failures == []
}

// ---------------------------------------------------------------------------
// The tables. One entry per fence, in document order; the first line pins the
// fence, the expectation pins what must happen.
// ---------------------------------------------------------------------------

fn explore_entries() -> List(Entry) {
  [
    // List all file paths: the tree under the CWD is listed, the .json paths
    // filtered out of it. No output; exit 0 proves the whole chain - hub
    // fixture, relative import, CWD, ReadDirectory.
    Entry(
      "let fs = import \"../eyg_packages/fs/index.eyg\"",
      Expect(stdout: None, wrote: []),
    ),
    // List all files and folders: sizes included, the large ones kept.
    Entry(
      "let fs = import \"../eyg_packages/fs/index.eyg\"",
      Expect(stdout: None, wrote: []),
    ),
    // Read a file: hello.txt must be there for this to exit 0.
    Entry(
      "let fs = import \"../eyg_packages/fs/index.eyg\"",
      Expect(stdout: None, wrote: []),
    ),
    // Read part of a file: the same file, by range.
    Entry(
      "let fs = import \"../eyg_packages/fs/index.eyg\"",
      Expect(stdout: None, wrote: []),
    ),
  ]
}

fn modify_entries() -> List(Entry) {
  [
    // Write text: the file appears with exactly the written content.
    Entry(
      "let edit = import \"../eyg_packages/edit/index.eyg\"",
      Expect(
        stdout: Some("written"),
        wrote: [#("/work/notes.txt", "first draft\n")],
      ),
    ),
    // Patch a file: the one occurrence flips, nothing else moves.
    Entry(
      "let edit = import \"../eyg_packages/edit/index.eyg\"",
      Expect(
        stdout: Some("config updated"),
        wrote: [
          #(
            "/work/config.json",
            "{\n  \"name\": \"demo\",\n  \"debug\": true,\n  \"level\": 3\n}\n",
          ),
        ],
      ),
    ),
    // Grep file content: the matching lines are the program's value, not its
    // output; exit 0 proves README.md was read and searched.
    Entry(
      "let edit = import \"../eyg_packages/edit/index.eyg\"",
      Expect(stdout: None, wrote: []),
    ),
    // Append text: two writes, no separator between them.
    Entry(
      "let edit = import \"../eyg_packages/edit/index.eyg\"",
      Expect(stdout: None, wrote: [#("/work/log.txt", "pingping")]),
    ),
    // Append whole lines: each line gains its newline.
    Entry(
      "let edit = import \"../eyg_packages/edit/index.eyg\"",
      Expect(
        stdout: None,
        wrote: [#("/work/log.txt", "step one complete\nstep two complete\n")],
      ),
    ),
    // Composing edits: the only .gleam file under the CWD is patched, and
    // the patch is named on stdout.
    Entry(
      "let fs   = import \"../eyg_packages/fs/index.eyg\"",
      Expect(
        stdout: Some("patched: /work/app/fixture.gleam"),
        wrote: [
          #(
            "/work/app/fixture.gleam",
            "module fixture\n\nlet version = \"2.0\"\n\npub fn main() {\n  version\n}\n",
          ),
        ],
      ),
    ),
  ]
}

// ---------------------------------------------------------------------------
// Matching and running.
// ---------------------------------------------------------------------------

/// Check one guide: every ```eyg block must match exactly one table entry,
/// every entry must be consumed, and an empty guide with an empty table is a
/// broken parser, not a pass.
fn check_guide(
  path: String,
  entries: List(Entry),
  fixture: hub_fixture.Fixture,
) -> List(String) {
  case simplifile.read(path) {
    Error(_) -> ["cannot read " <> path]
    Ok(guide) -> {
      let fences = eyg_fences(guide)
      let fence_count = list.length(fences)
      let entry_count = list.length(entries)
      case fence_count, entry_count {
        0, 0 -> [
          "no eyg fences and no entries for "
          <> path
          <> ": the parser is broken",
        ]
        _, _ ->
          case fence_count == entry_count {
            False -> [
              "the guide carries "
              <> int.to_string(fence_count)
              <> " fences, the table has "
              <> int.to_string(entry_count),
            ]
            True ->
              list.filter_map(
                list.index_map(fences, fn(fence, index) { #(index, fence) }),
                fn(pair) {
                  case
                    check_fence(
                      path,
                      pair.0,
                      pair.1,
                      entries,
                      fixture,
                    )
                  {
                    None -> Error(Nil)
                    Some(failure) -> Ok(failure)
                  }
                },
              )
          }
      }
    }
  }
}

fn check_fence(
  guide: String,
  index: Int,
  fence: String,
  entries: List(Entry),
  fixture: hub_fixture.Fixture,
) -> Option(String) {
  case entry_at(entries, index) {
    None ->
      Some(
        "the table has no entry at fence index "
        <> int.to_string(index),
      )
    Some(entry) ->
      case first_line(fence) == entry.first_line {
        False ->
          Some(
            "fence "
            <> int.to_string(index)
            <> " drifted from the table\n  table first line:  "
            <> entry.first_line
            <> "\n  guide first line:    "
            <> first_line(fence),
          )
        True -> run_fence(guide, fence, entry.expect, fixture)
      }
  }
}

fn entry_at(entries: List(Entry), index: Int) -> Option(Entry) {
  case entries, index {
    [], _ -> None
    [entry, ..], 0 -> Some(entry)
    [_, ..rest], n -> entry_at(rest, n - 1)
  }
}

/// The fence runs as the guide places it: a file under /guides, so its
/// `../eyg_packages/...` imports resolve against the mounted packages, with
/// the CWD effect naming /work, where the fixture files live.
fn run_fence(
  guide: String,
  fence: String,
  expect: Expect,
  fixture: hub_fixture.Fixture,
) -> Option(String) {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/work")
    |> sandbox.with_files(package_files())
    |> sandbox.with_files(work_fixtures())
    |> sandbox.with_files([#("/guides/example.eyg", fence)])
    |> sandbox.with_network(
      fn(request, log) { hub_fixture.network(fixture, request, log) },
      [],
    )
  let effect = run.execute(
    source.File("/guides/example.eyg"),
    helpers.config,
    report.Text,
  )
  let assert #(sandbox.Returned(result), sandbox) =
    effect |> sandbox.run(sandbox)
  let #(exit, _stdout, stderr) = case result {
    Ok(status) -> #(status, sandbox.stdout, sandbox.stderr)
    Error(reason) -> {
      let write =
        report.write(report.words(reason), report.Text, fn(_) {
          system.Done(Nil)
        })
      let assert #(sandbox.Returned(Nil), sandbox) =
        write |> sandbox.run(sandbox)
      #(1, sandbox.stdout, sandbox.stderr)
    }
  }
  let failures =
    list.append(exit_failures(exit, stderr), expect_failures(sandbox, expect))
  case failures {
    [] -> None
    _ ->
      Some(
        guide
        <> ": "
        <> first_line(fence)
        <> "\n  "
        <> string.join(failures, "\n  "),
      )
  }
}

/// Every fence in these guides is a complete program: it must exit 0.
fn exit_failures(exit: Int, stderr: List(String)) -> List(String) {
  case exit {
    0 -> []
    _ ->
      [
        "the example exited "
        <> int.to_string(exit)
        <> ", expected 0\n  stderr: "
        <> string.join(stderr, "\n"),
      ]
  }
}

fn expect_failures(
  sandbox: sandbox.Sandbox(List(String)),
  expect: Expect,
) -> List(String) {
  let stdout_failure = case expect.stdout {
    Some(line) ->
      case first_line_of(sandbox.stdout) {
        Ok(actual) ->
          case first_line(actual) == line {
            True -> []
            False ->
              [
                "stdout drifted\n  expected: "
                <> line
                <> "\n  actual:   "
                <> first_line(actual),
              ]
          }
        Error(Nil) -> ["the example printed nothing"]
      }
    None ->
      case sandbox.stdout {
        [] -> []
        non_empty -> [
          "stdout should be empty, carried: "
          <> string.join(non_empty, "\n"),
        ]
      }
  }
  let write_failures =
    list.filter_map(expect.wrote, fn(pair) {
      let #(path, content) = pair
      case fs.read(sandbox.file_system, path) {
        Ok(actual) ->
          case actual == content {
            True -> Error(Nil)
            False ->
              Ok(
                "the file drifted\n  path:     "
                <> path
                <> "\n  expected: "
                <> show(content)
                <> "\n  actual:   "
                <> show(actual),
              )
          }
        Error(_) -> Ok("the file was not written: " <> path)
      }
    })
  list.append(stdout_failure, write_failures)
}

/// A file's content for a failure message: newlines visible, length stated.
fn show(text: String) -> String {
  "\""
  <> string.replace(text, "\n", "\\n")
  <> "\" ("
  <> int.to_string(string.length(text))
  <> " bytes)"
}

fn first_line_of(lines: List(String)) -> Result(String, Nil) {
  case lines {
    [] -> Error(Nil)
    [line, ..] -> Ok(line)
  }
}

// ---------------------------------------------------------------------------
// The mounted files.
// ---------------------------------------------------------------------------

/// The packages the guides import by relative path. The fence runs at
/// /guides/example.eyg, so `../eyg_packages/...` resolves to /eyg_packages.
fn package_files() -> List(#(String, String)) {
  let assert Ok(fs_source) = simplifile.read("../../eyg_packages/fs/index.eyg")
  let assert Ok(edit_source) =
    simplifile.read("../../eyg_packages/edit/index.eyg")
  [
    #("/eyg_packages/fs/index.eyg", fs_source),
    #("/eyg_packages/edit/index.eyg", edit_source),
  ]
}

/// The files the guides' examples read and write, under the invocation
/// directory the CWD effect names.
fn work_fixtures() -> List(#(String, String)) {
  [
    #("/work/hello.txt", "Hello from the fixture.\n"),
    #(
      "/work/config.json",
      "{\n  \"name\": \"demo\",\n  \"debug\": false,\n  \"level\": 3\n}\n",
    ),
    #(
      "/work/README.md",
      "# Demo project\n\nThis is an example README.\nIt has another line.\n",
    ),
    #(
      "/work/app/fixture.gleam",
      "module fixture\n\nlet version = \"1.0\"\n\npub fn main() {\n  version\n}\n",
    ),
  ]
}

// ---------------------------------------------------------------------------
// Guide parsing.
// ---------------------------------------------------------------------------

/// Every ```eyg block's content, in document order.
fn eyg_fences(guide: String) -> List(String) {
  do_fences(string.split(guide, "\n"), [])
}

fn do_fences(lines: List(String), acc: List(String)) -> List(String) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] ->
      case string.trim(line) {
        "```eyg" -> {
          let #(block, rest) = until_fence(rest, [])
          do_fences(rest, [block, ..acc])
        }
        _ -> do_fences(rest, acc)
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

fn first_line(text: String) -> String {
  case list.first(string.split(text, "\n")) {
    Ok(line) -> string.trim(line)
    Error(Nil) -> ""
  }
}