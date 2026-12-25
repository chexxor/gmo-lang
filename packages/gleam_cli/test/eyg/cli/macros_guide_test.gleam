//// The ```eyg fence in guides/use/macros.md, run with --macros.

//
// The guide's first fence is the dictionary-insertion example:
// `add(1, 2)` with the flag on expands to `add(add_int, 1, 2)`
// and evaluates to 3. The suite runs the fence as written,
// so a fence that drifts from the expander fails here.

import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/report
import gleam/string
import loam/sandbox
import simplifile
import touch_grass/source

pub fn macros_guide_fence_evaluates_with_the_flag_test() {
  let assert Ok(guide) = simplifile.read("../../guides/use/macros.md")
  let assert Ok(program) = first_fence(guide, "```eyg")
  let assert #(sandbox.Returned(Ok(0)), run) =
    eval.execute(
      source.Code(program),
      config.with_macros(helpers.config, True),
      report.Text,
    )
    |> sandbox.run(sandbox.sandbox())
  let assert [printed] = run.stdout
  assert printed == "3"
}

pub fn macros_guide_fence_is_unchanged_without_the_flag_test() {
  let assert Ok(guide) = simplifile.read("../../guides/use/macros.md")
  let assert Ok(program) = first_fence(guide, "```eyg")
  let assert #(sandbox.Returned(Ok(0)), run) =
    eval.execute(source.Code(program), helpers.config, report.Text)
    |> sandbox.run(sandbox.sandbox())
  let assert [printed] = run.stdout
  // Without --macros, `add(1, 2)` is a partial application.
  assert printed != "3"
}

fn first_fence(text: String, opener: String) -> Result(String, Nil) {
  case string.split(text, "\n") {
    [] -> Error(Nil)
    [line, ..rest] ->
      case string.trim(line) == opener {
        True -> {
          let #(block, _) = until_fence(rest, [])
          Ok(block)
        }
        False -> first_fence(string.join(rest, "\n"), opener)
      }
  }
}

fn until_fence(
  lines: List(String),
  acc: List(String),
) -> #(String, List(String)) {
  case lines {
    [] -> #(string.join(list_reverse(acc), "\n"), [])
    [line, ..rest] ->
      case string.trim(line) {
        "```" -> #(string.join(list_reverse(acc), "\n"), rest)
        _ -> until_fence(rest, [line, ..acc])
      }
  }
}

fn list_reverse(a: List(t)) -> List(t) {
  case a {
    [] -> []
    [x, ..rest] -> list_append(list_reverse(rest), [x])
  }
}

fn list_append(a: List(t), b: List(t)) -> List(t) {
  case a {
    [] -> b
    [x, ..rest] -> [x, ..list_append(rest, b)]
  }
}
