// The guide's examples, run.
//
// Every `eyg check -c` example documented in guides/internals/type_system.md is executed
// here through the real check module, in the loam sandbox, and the recorded
// output is asserted. A success example records the inferred type the checker
// prints on stdout (exit 0); a failure example records the first line of the
// report the checker writes on stderr (exit 1). The guide cannot drift from
// what the checker prints without this suite going red: an example whose output
// no longer matches its recorded block, or an example this test cannot parse,
// fails the suite.
//
// The two ```text blocks that carry no command (a message-shape sample) are not
// runnable examples and are skipped - only ```sh blocks paired with a following
// ```text block are run.

import eyg/cli/check
import eyg/cli/helpers
import eyg/cli/report
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import loam/sandbox
import loam/system
import simplifile
import touch_grass/source

const guide_path = "../../guides/internals/type_system.md"

/// One documented example: the `-c` code the guide carries and the recorded
/// output block that follows it.
type Example {
  Example(code: String, recorded: String)
}

pub fn type_system_guide_examples_test() {
  let assert Ok(guide) = simplifile.read(guide_path)
  let examples = pairs(guide)
  // No documented command example may go untested: the number of examples
  // this test runs equals the number of ```sh blocks the guide carries. A
  // parser that silently found fewer would pass vacuously, so the counts
  // must match.
  assert list.length(examples) == count_command_blocks(guide)
  let failures =
    list.filter_map(examples, fn(example) {
      case check_example(example) {
        Some(failure) -> Ok(failure)
        None -> Error(Nil)
      }
    })
  // Each failure names the example that drifted, so the first one is actionable.
  assert failures == []
}

/// The number of ```sh blocks the guide carries. Every one is a documented
/// command example, and every one must be run by `pairs`.
fn count_command_blocks(guide: String) -> Int {
  count_loop(string.split(guide, "\n"), 0)
}

fn count_loop(lines: List(String), acc: Int) -> Int {
  case lines {
    [] -> acc
    [line, ..rest] ->
      case string.trim(line) {
        "```sh" -> count_loop(rest, acc + 1)
        _ -> count_loop(rest, acc)
      }
  }
}

/// Every ```sh block together with the ```text block that follows it. A
/// command block with no recorded output after it is skipped only when it was
/// never paired; a standalone ```text (no preceding command) is a message-shape
/// sample, not a runnable example, and is skipped.
fn pairs(guide: String) -> List(Example) {
  do_pairs(string.split(guide, "\n"), [], None)
}

fn do_pairs(
  lines: List(String),
  completed: List(Example),
  pending: Option(String),
) -> List(Example) {
  case lines {
    [] -> list.reverse(completed)
    [line, ..rest] ->
      case string.trim(line) {
        "```sh" -> {
          let #(content, rest) = until_fence(rest, [])
          do_pairs(rest, completed, Some(content))
        }
        "```text" -> {
          let #(recorded, rest) = until_fence(rest, [])
          case pending {
            Some(sh) -> {
              let example = Example(code: parse_code(sh), recorded: recorded)
              do_pairs(rest, [example, ..completed], None)
            }
            None -> do_pairs(rest, completed, None)
          }
        }
        _ -> do_pairs(rest, completed, pending)
      }
  }
}

/// The lines of a fenced block, up to its closing fence. `acc` collects in
/// reverse, so the join reverses it back into document order.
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

/// The `-c` code of an `eyg check -c '<code>'` block. The code may span lines;
/// everything between the opening quote and the final quote is the program.
fn parse_code(content: String) -> String {
  let prefix = "eyg check -c '"
  case string.starts_with(content, prefix), string.ends_with(content, "'") {
    True, True ->
      string.slice(
        content,
        string.length(prefix),
        string.length(content) - string.length(prefix) - 1,
      )
    _, _ -> {
      let message =
        "the guide has an sh example that is not `eyg check -c '<code>'`: "
        <> content
      panic as message
    }
  }
}

/// Run one example and compare its recorded output. `None` means it held.
/// A recorded block starting with `error:` is a failure example (exit 1, report
/// on stderr); anything else is a success example (exit 0, inferred type on
/// stdout).
fn check_example(example: Example) -> Option(String) {
  let expected = first_line(example.recorded)
  let expected_exit = case string.starts_with(expected, "error:") {
    True -> 1
    False -> 0
  }
  let sandbox = sandbox.sandbox()
  let effect =
    check.execute(source.Code(example.code), helpers.config, report.Text, False)
  let assert #(sandbox.Returned(result), sandbox) =
    effect |> sandbox.run(sandbox)
  let #(exit, stdout, stderr) = case result {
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
  let output = case list.first(stdout) {
    Ok(line) -> line
    Error(Nil) ->
      case list.first(stderr) {
        Ok(line) -> line
        Error(Nil) -> ""
      }
  }
  let actual = first_line(output)
  let command = "eyg check -c '" <> example.code <> "'"
  case exit == expected_exit {
    False ->
      Some(
        "the example exited "
        <> int.to_string(exit)
        <> ", the guide records "
        <> int.to_string(expected_exit)
        <> "\n  command:  "
        <> command,
      )
    True ->
      case actual == expected {
        True -> None
        False ->
          Some(
            "the example's output drifted\n  command:  "
            <> command
            <> "\n  expected: "
            <> expected
            <> "\n  actual:   "
            <> actual,
          )
      }
  }
}

fn first_line(text: String) -> String {
  case list.first(string.split(text, "\n")) {
    Ok(line) -> line
    Error(_) -> ""
  }
}
