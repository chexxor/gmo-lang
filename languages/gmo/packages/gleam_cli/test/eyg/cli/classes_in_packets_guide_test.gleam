//// The ```eyg fences in guides/use/classes_in_packets.md, run as one program.
////
//// The woven page's fences are the chunks of its .lit source, and the
//// tangled sibling is the program they make. This suite runs that sibling
//// against the class table in the guide's ```json fence and asserts the
//// output against the guide's ```text fence, so the page's prose claim
//// about what the ledger prints is checked, not just the tangling.

import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/report
import eyg/cli/run
import gleam/list
import gleam/option.{Some}
import gleam/string
import loam/sandbox
import simplifile
import touch_grass/source

pub fn classes_in_packets_tangled_program_runs_test() {
  let assert Ok(guide) =
    simplifile.read("../../../../guides/use/classes_in_packets.md")
  let assert Ok(program) =
    simplifile.read("../../../../guides/use/classes_in_packets.eyg")
  let assert Ok(table) = first_fence(guide, "```json")
  let assert Ok(expected) = first_fence(guide, "```text")
  let cfg = config.with_classes(helpers.config, Some(source.Code(table)))
  let assert #(sandbox.Returned(Ok(0)), captured) =
    run.execute(source.Code(program), cfg, report.Text)
    |> sandbox.run(sandbox.sandbox())
  let printed =
    captured.stdout
    |> list.reverse
    |> string.join("")
    |> string.split("\n")
    |> list.filter(fn(line) { line != "" })
  assert printed == string.split(string.trim(expected), "\n")
}

/// The body of the first fence opened by `opener` in the guide.
fn first_fence(text: String, opener: String) -> Result(String, Nil) {
  case first_fence_go(string.split(text, "\n"), opener) {
    Ok(block) -> Ok(string.join(block, "\n"))
    Error(_) -> Error(Nil)
  }
}

fn first_fence_go(
  lines: List(String),
  opener: String,
) -> Result(List(String), Nil) {
  case lines {
    [] -> Error(Nil)
    [line, ..rest] ->
      case string.trim(line) == opener {
        True -> Ok(until_fence(rest, []))
        False -> first_fence_go(rest, opener)
      }
  }
}

fn until_fence(lines: List(String), acc: List(String)) -> List(String) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] ->
      case string.trim(line) {
        "```" -> list.reverse(acc)
        _ -> until_fence(rest, [line, ..acc])
      }
  }
}
