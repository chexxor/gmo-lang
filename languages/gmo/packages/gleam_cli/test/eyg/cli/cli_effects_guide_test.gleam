// The CLI effects reference's fences, accounted for.
//
// guides/use/cli_effects_reference.md is a catalogue: one fence per effect the
// CLI can name. The guide itself says the examples perform effects and are
// verified with `run`, not `eval`. Every fence is classified here:
//
//   Runs(expect, setup)  the fence runs through the sandbox; the exit code
//                        and (where the fence produces them) the first
//                        stdout/stderr lines are pinned. `setup` configures
//                        the sandbox (a file, stdin, an env var, a random
//                        fixture) the effect needs.
//   Fragment(reason)     the fence is an argument shape, not a program: a
//                        `let` with no final expression, or a record that
//                        references a name the prose or another fence owns.
//   Needs(reason)        the fence needs a host the sandbox does not model
//                        (a populated Search tree, the CLI's DecodeJSON and
//                        EYGParse hosts); the reason carries the trigger.
//
// Matching is by document order plus the fence's first line; the fence count
// must equal the table size, so an inserted fence fails the suite.

import eyg/cli/helpers
import eyg/cli/report
import eyg/cli/run
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import loam/sandbox
import loam/system
import simplifile
import touch_grass/source

const guide_path = "../../../../guides/use/cli_effects_reference.md"

type Expect {
  Expect(exit: Int, stdout_first: Option(String), stderr_first: Option(String))
}

type Kind {
  Runs(expect: Expect, setup: fn(sandbox.Sandbox(Nil)) -> sandbox.Sandbox(Nil))
  Fragment(reason: String)
  Needs(reason: String)
}

type Entry {
  Entry(first_line: String, kind: Kind)
}

fn plain() -> fn(sandbox.Sandbox(Nil)) -> sandbox.Sandbox(Nil) {
  fn(box) { box }
}

fn with_file_at(path: String, contents: String) -> Kind {
  Runs(
    expect: Expect(exit: 0, stdout_first: None, stderr_first: None),
    setup: fn(box) { sandbox.with_file(box, path, contents) },
  )
}

pub fn cli_effects_guide_examples_test() {
  let guide = case simplifile.read(guide_path) {
    Ok(text) -> text
    Error(_) -> {
      let message = "cannot read " <> guide_path
      panic as message
    }
  }
  let fences = eyg_fences(guide)
  let entries = entries()
  case list.length(fences) == list.length(entries) {
    False -> {
      let message =
        "the guide carries "
        <> int.to_string(list.length(fences))
        <> " fences, the table has "
        <> int.to_string(list.length(entries))
      panic as message
    }
    True ->
      case
        list.filter_map(
          list.index_map(fences, fn(fence, index) -> #(Int, String) {
            #(index, fence)
          }),
          fn(pair) {
            case check_fence(pair.0, pair.1, entries) {
              None -> Error(Nil)
              Some(failure) -> Ok(failure)
            }
          },
        )
      {
        [] -> Nil
        failures -> {
          let message =
            "cli effects guide examples drifted: "
            <> string.join(failures, "\n")
          panic as message
        }
      }
  }
}

fn check_fence(
  index: Int,
  fence: String,
  entries: List(Entry),
) -> Option(String) {
  case entry_at(entries, index) {
    None ->
      Some("the table has no entry at fence index " <> int.to_string(index))
    Some(entry) -> {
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
        True ->
          case entry.kind {
            Fragment(_) -> None
            Needs(_) -> None
            Runs(expect, setup) -> run_fence(index, fence, expect, setup)
          }
      }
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

fn run_fence(
  index: Int,
  fence: String,
  expect: Expect,
  setup: fn(sandbox.Sandbox(Nil)) -> sandbox.Sandbox(Nil),
) -> Option(String) {
  let box = setup(sandbox.sandbox())
  let effect = run.execute(source.Code(fence), helpers.config, report.Text)
  let #(outcome, box) = effect |> sandbox.run(box)
  let #(exit, stdout, stderr) = case outcome {
    sandbox.Returned(result) -> {
      let #(status, stdout, stderr) = case result {
        Ok(status) -> #(status, box.stdout, box.stderr)
        Error(reason) -> {
          let write =
            report.write(report.words(reason), report.Text, fn(_) {
              system.Done(Nil)
            })
          let assert #(sandbox.Returned(Nil), box) = write |> sandbox.run(box)
          #(1, box.stdout, box.stderr)
        }
      }
      #(status, stdout, stderr)
    }
    sandbox.Exited(status) -> #(status, box.stdout, box.stderr)
  }
  let label = "fence " <> int.to_string(index)
  case exit == expect.exit {
    False ->
      Some(
        label
        <> " exited "
        <> int.to_string(exit)
        <> ", expected "
        <> int.to_string(expect.exit)
        <> "\n  stderr: "
        <> string.join(stderr, "\n"),
      )
    True ->
      case expect.stdout_first, list.first(stdout) {
        Some(wanted), Ok(actual) ->
          case first_line(actual) == wanted {
            True -> channel_check(label, expect, box)
            False ->
              Some(
                label
                <> " stdout drifted\n  expected: "
                <> wanted
                <> "\n  actual:   "
                <> first_line(actual),
              )
          }
        Some(wanted), Error(Nil) ->
          Some(label <> " printed nothing on stdout, expected " <> wanted)
        None, _ -> channel_check(label, expect, box)
      }
  }
}

fn channel_check(
  label: String,
  expect: Expect,
  box: sandbox.Sandbox(Nil),
) -> Option(String) {
  case expect.stderr_first, list.first(box.stderr) {
    Some(wanted), Ok(actual) ->
      case first_line(actual) == wanted {
        True -> None
        False ->
          Some(
            label
            <> " stderr drifted\n  expected: "
            <> wanted
            <> "\n  actual:   "
            <> first_line(actual),
          )
      }
    Some(wanted), Error(Nil) ->
      Some(label <> " printed nothing on stderr, expected " <> wanted)
    None, _ -> None
  }
}

/// Every ```eyg fence's content, in document order.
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

/// The table: one entry per fence, in document order. The first line pins
/// the fence the entry describes; the kind pins what must happen to it.
fn entries() -> List(Entry) {
  [
    // ReadFile: a fixture file the match reads.
    Entry(
      "match perform ReadFile({path: \"data.txt\", offset: 0, limit: 1000000}) {",
      with_file_at("/data.txt", "file contents"),
    ),
    // WriteFile: against the sandbox filesystem.
    Entry(
      "perform WriteFile({path: \"out.txt\", contents: !string_to_binary(\"hello\")})",
      Runs(
        expect: Expect(exit: 0, stdout_first: None, stderr_first: None),
        setup: plain(),
      ),
    ),
    // DeleteFile: the sandbox filesystem, file absent, the Result is the value.
    Entry(
      "perform DeleteFile(\"scratch.txt\")",
      Runs(
        expect: Expect(exit: 0, stdout_first: None, stderr_first: None),
        setup: plain(),
      ),
    ),
    // AppendFile.
    Entry(
      "perform AppendFile({path: \"log.txt\", contents: !string_to_binary(\"a line\\n\")})",
      Runs(
        expect: Expect(exit: 0, stdout_first: None, stderr_first: None),
        setup: plain(),
      ),
    ),
    // MakeDirectory.
    Entry(
      "match perform MakeDirectory(\"build/output\") {",
      Runs(
        expect: Expect(exit: 0, stdout_first: None, stderr_first: None),
        setup: plain(),
      ),
    ),
    // ReadDirectory: the fixture filesystem's root is empty.
    Entry(
      "match perform ReadDirectory(\".\") {",
      Runs(
        expect: Expect(exit: 0, stdout_first: None, stderr_first: None),
        setup: plain(),
      ),
    ),
    // Search.
    Entry(
      "perform Search({path: \"/abs/root\", pattern: \"**/*.eyg\", limit: 20})",
      Needs(
        "Search needs a populated absolute-path tree and the CLI's search host - trigger: an end-to-end fixture with a file tree",
      ),
    ),
    // CWD shape.
    Entry(
      "let cwd = perform CWD({})",
      Fragment(
        "a `let` with no final expression: the fence shows the effect's shape in a binding",
      ),
    ),
    // Now shape.
    Entry(
      "let millis = perform Now({})",
      Fragment(
        "a `let` with no final expression: the fence shows the effect's shape in a binding",
      ),
    ),
    // StandardOut.
    Entry(
      "perform StandardOut(\"hello\\n\")",
      Runs(
        expect: Expect(exit: 0, stdout_first: Some("hello"), stderr_first: None),
        setup: plain(),
      ),
    ),
    // StandardError.
    Entry(
      "perform StandardError(\"reading 3 files\\n\")",
      Runs(
        expect: Expect(
          exit: 0,
          stdout_first: None,
          stderr_first: Some("reading 3 files"),
        ),
        setup: plain(),
      ),
    ),
    // StandardIn: the sandbox feeds stdin from a fixture.
    Entry(
      "match perform StandardIn({}) {",
      Runs(
        expect: Expect(exit: 0, stdout_first: None, stderr_first: None),
        setup: fn(box) { sandbox.with_stdin(box, "user input") },
      ),
    ),
    // Exit: the sandbox returns the status.
    Entry(
      "perform Exit(1)",
      Runs(
        expect: Expect(exit: 1, stdout_first: None, stderr_first: None),
        setup: plain(),
      ),
    ),
    // Random shape.
    Entry(
      "let dice = !int_add(perform Random(6), 1)",
      Fragment(
        "a `let` with no final expression: the fence shows the effect's shape in a binding",
      ),
    ),
    // Flip: a random fixture makes the branch deterministic.
    Entry(
      "match perform Flip({}) {",
      Runs(
        expect: Expect(exit: 0, stdout_first: None, stderr_first: None),
        setup: fn(box) { sandbox.with_random_values(box, [0]) },
      ),
    ),
    // Sleep shape.
    Entry(
      "let _ = perform Sleep(1000)  // wait 1 second",
      Fragment(
        "a `let` with no final expression: the fence shows the effect's shape in a binding",
      ),
    ),
    // Env: the sandbox feeds an env var from a fixture.
    Entry(
      "match perform Env(\"HOME\") {",
      Runs(
        expect: Expect(exit: 0, stdout_first: None, stderr_first: None),
        setup: fn(box) { sandbox.with_env(box, "HOME", "/fixture/home") },
      ),
    ),
    // Fetch request record.
    Entry(
      "let request = {",
      Fragment(
        "a truncated request record: the fence shows Fetch's argument shape, a `let` with no final expression",
      ),
    ),
    // DecodeJSON.
    Entry(
      "match perform DecodeJSON(!string_to_binary(\"{\\\"x\\\": 1}\")) {",
      Needs(
        "DecodeJSON is a host the CLI provides and the sandbox does not model - trigger: run through the CLI binary",
      ),
    ),
    // EYGParse.
    Entry(
      "match perform EYGParse(\"let x = 1\\nx\") {",
      Needs(
        "EYGParse is a host the CLI provides and the sandbox does not model - trigger: run through the CLI binary",
      ),
    ),
    // Hash shape.
    Entry(
      "let digest = perform Hash({algorithm: SHA256({}), bytes: !string_to_binary(\"abc\")})",
      Fragment(
        "a `let` with no final expression: the fence shows the effect's shape in a binding",
      ),
    ),
    // CreateKey shape.
    Entry(
      "let key = match perform CreateKey(Eddsa({})) {",
      Fragment(
        "a `let` with no final expression: the fence shows the effect's shape in a binding",
      ),
    ),
    // Sign: `key` comes from the CreateKey fence above.
    Entry(
      "match perform Sign({key: key, data: !string_to_binary(\"message\")}) {",
      Fragment(
        "key comes from the CreateKey fence above; the fence shows Sign's argument shape",
      ),
    ),
    // GitHub request record.
    Entry(
      "let request = {",
      Fragment(
        "a truncated request record for GitHub; the same shape question as the Fetch fence",
      ),
    ),
  ]
}
