//// Every ```eyg fence in guides/use/macros.md, run with --macros,
//// plus every file in examples/macros/.
////
//// The guide builds transformers up step by step: identity,
//// head rename, decision on the encoding, helpers. Each fence
//// is a complete program, so the suite runs the fence as
//// written — a fence that drifts from the expander fails here.

import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/internal/config
import eyg/cli/report
import gleam/list
import gleam/string
import loam/sandbox
import simplifile
import touch_grass/source

fn eval_macros(program: String) {
  eval.execute(
    source.Code(program),
    config.with_macros(helpers.config, True),
    report.Text,
  )
  |> sandbox.run(sandbox.sandbox())
}

pub fn every_guide_fence_evaluates_with_the_flag_test() {
  let assert Ok(guide) = simplifile.read("../../guides/use/macros.md")
  let assert [first, ..rest] = all_fences(guide)
  list.each([first, ..rest], fn(program) {
    let assert #(sandbox.Returned(Ok(0)), _run) = eval_macros(program)
  })
}

pub fn the_add_fence_is_unchanged_without_the_flag_test() {
  let assert Ok(guide) = simplifile.read("../../guides/use/macros.md")
  let assert Ok(program) =
    find_fence(all_fences(guide), "let add = {transformer")
  let assert #(sandbox.Returned(Ok(0)), run) =
    eval.execute(source.Code(program), helpers.config, report.Text)
    |> sandbox.run(sandbox.sandbox())
  let assert [printed] = run.stdout
  // Without --macros, `add(1, 2)` is a partial application.
  assert printed != "3"
}

pub fn every_macro_example_evaluates_with_the_flag_test() {
  let examples = [
    #("../../examples/macros/identity_macros.eyg", "42"),
    #("../../examples/macros/merge_macros.eyg", "{x: 10, y: 20, z: 30}"),
    #("../../examples/macros/add_macros.eyg", "3"),
    #("../../examples/macros/helper_macros.eyg", "3"),
    #("../../examples/macros/composition_macros.eyg", "42"),
    #("../../examples/macros/self_recursion_macros.eyg", "0"),
    #("../../examples/macros/mutual_recursion_macros.eyg", "0"),
  ]
  list.each(examples, fn(pair) {
    let assert Ok(code) = simplifile.read(pair.0)
    let assert #(sandbox.Returned(Ok(0)), run) = eval_macros(code)
    let assert [printed] = run.stdout
    assert printed == pair.1
  })
}

fn find_fence(fences: List(String), needle: String) -> Result(String, Nil) {
  case fences {
    [] -> Error(Nil)
    [first, ..rest] ->
      case string.contains(first, needle) {
        True -> Ok(first)
        False -> find_fence(rest, needle)
      }
  }
}

fn all_fences(text: String) -> List(String) {
  collect_fences(string.split(text, "\n"), False, [], [])
}

fn collect_fences(
  lines: List(String),
  in_fence: Bool,
  current: List(String),
  done: List(String),
) -> List(String) {
  case lines {
    [] ->
      case in_fence {
        True -> [string.join(list_reverse(current), "\n"), ..done]
        False -> list_reverse(done)
      }
    [line, ..rest] ->
      case string.trim(line) == "```eyg" {
        True -> collect_fences(rest, True, [], done)
        False ->
          case string.trim(line) == "```", in_fence {
            True, True ->
              collect_fences(rest, False, [], [
                string.join(list_reverse(current), "\n"),
                ..done
              ])
            _, _ ->
              case in_fence {
                True -> collect_fences(rest, True, [line, ..current], done)
                False -> collect_fences(rest, False, [], done)
              }
          }
      }
  }
}

fn list_reverse(a: List(t)) -> List(t) {
  case a {
    [] -> []
    [x, ..rest] -> list_append(list_reverse(rest), [x])
  }
}

fn list_append(a: List(a), b: List(a)) -> List(a) {
  case a {
    [] -> b
    [x, ..rest] -> [x, ..list_append(rest, b)]
  }
}
