//// The ```eyg fence in guides/use/class_dictionaries.md, run.

//
// The user-facing guide's one EYG fence is the entry program from its
// first example. It is not runnable as written - `add` is a class hole -
// so this suite elaborates it against the guide's own ```json table and
// asserts the selection the guide documents. A page whose fence drifts
// from the pass fails here, not in a reader's terminal.

import eyg/cli/elaborate
import eyg/cli/helpers
import eyg/cli/report
import gleam/list
import gleam/string
import loam/sandbox
import simplifile
import touch_grass/source

pub fn class_dictionaries_guide_fence_elaborates_test() {
  let assert Ok(guide) =
    simplifile.read("../../../../guides/use/class_dictionaries.md")
  let assert Ok(#(program, table)) = fences(guide)
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    elaborate.execute(
      source.Code(program),
      source.Code(table),
      helpers.config,
      report.Text,
    )
    |> sandbox.run(sandbox.sandbox())
  // The sandbox captures stdout newest-first; the selection line is first.
  let assert [selection, ..] = list.reverse(sandbox.stdout)
  assert selection == "add int -> add_int"
}

/// The first ```eyg fence and the first ```json fence in the guide.
fn fences(guide: String) -> Result(#(String, String), Nil) {
  let lines = string.split(guide, "\n")
  case first_fence(lines, "```eyg"), first_fence(lines, "```json") {
    Ok(program), Ok(table) -> Ok(#(program, table))
    _, _ -> Error(Nil)
  }
}

fn first_fence(lines: List(String), opener: String) -> Result(String, Nil) {
  case lines {
    [] -> Error(Nil)
    [line, ..rest] ->
      case string.trim(line) == opener {
        True -> {
          let #(block, _) = until_fence(rest, [])
          Ok(block)
        }
        False -> first_fence(rest, opener)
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
