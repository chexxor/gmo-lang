// The advanced effects guide's fences, accounted for.
//
// guides/use/advanced_effects.md shows effect-handler installation: four fences,
// two of which are complete programs that evaluate to a record (the handler
// machinery returning its result), one that performs a custom Update effect
// inside a computation and prints, and one that performs a host-provided Get
// effect. Every fence is classified here:
//
//   Runs(output)   the fence evaluates and its first stdout line is `output`
//   Needs(reason)  the fence performs an effect the pure eval and the sandbox
//                  do not model; the reason carries the trigger.
//
// Matching is by document order plus the fence's first line; the fence count
// must equal the table size.

import eyg/cli/eval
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

const guide_path = "../../../../guides/use/advanced_effects.md"

type Kind {
  Runs(output: String)
  Needs(reason: String)
}

type Entry {
  Entry(first_line: String, kind: Kind)
}

pub fn advanced_effects_guide_examples_test() {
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
        <> int_of(list.length(fences))
        <> " fences, the table has "
        <> int_of(list.length(entries))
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
            "advanced effects guide examples drifted: "
            <> string.join(failures, "\n")
          panic as message
        }
      }
  }
}

fn int_of(n: Int) -> String {
  int.to_string(n)
}

fn check_fence(
  index: Int,
  fence: String,
  entries: List(Entry),
) -> Option(String) {
  case entry_at(entries, index) {
    None -> Some("the table has no entry at fence index " <> int_of(index))
    Some(entry) ->
      case first_line(fence) == entry.first_line {
        False ->
          Some(
            "fence "
            <> int_of(index)
            <> " drifted from the table\n  table first line:  "
            <> entry.first_line
            <> "\n  guide first line:    "
            <> first_line(fence),
          )
        True ->
          case entry.kind {
            Needs(_) -> None
            Runs(output) -> check_run(index, fence, output)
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

fn check_run(index: Int, fence: String, output: String) -> Option(String) {
  let sandbox = sandbox.sandbox()
  let effect = eval.execute(source.Code(fence), helpers.config, report.Text)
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
  let label = "fence " <> int_of(index)
  case exit, list.first(stdout) {
    0, Ok(actual) ->
      case first_line(actual) == output {
        True -> None
        False ->
          Some(
            label
            <> " stdout drifted\n  expected: "
            <> output
            <> "\n  actual:   "
            <> first_line(actual),
          )
      }
    0, Error(Nil) -> Some(label <> " printed nothing")
    _, _ ->
      Some(
        label
        <> " exited "
        <> int_of(exit)
        <> ", expected 0\n  stderr: "
        <> string.join(stderr, "\n"),
      )
  }
}

/// The table: one entry per fence, in document order.
fn entries() -> List(Entry) {
  [
    // with_counter: the handler machinery evaluates to its result record.
    Entry(
      "let with_counter = (initial, computation) -> {",
      Runs("{count: 3, value: \"Done\"}"),
    ),
    // The counter that prints: it performs Update and StandardOut inside the
    // computation; the pure eval and the sandbox do not model those.
    Entry(
      "let with_counter = (initial, computation) -> {",
      Needs(
        "the computation performs Update and StandardOut - trigger: a run through the CLI host, or a sandbox model of Update",
      ),
    ),
    // with_state: evaluates to its result record.
    Entry(
      "let with_state = (initial, f) -> {",
      Runs("{state: 1, value: [0, 2, 1]}"),
    ),
    // main: performs the host-provided Get effect.
    Entry(
      "let main = (_) -> {",
      Needs(
        "Get is a host-provided effect - trigger: a run through the CLI host",
      ),
    ),
  ]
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
