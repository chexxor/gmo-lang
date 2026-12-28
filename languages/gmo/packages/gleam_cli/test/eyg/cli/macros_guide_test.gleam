//// Every ```eyg fence in guides/use/macros.md, run with --macros,
//// plus every file in examples/macros/.
////
//// The guide builds transformers up step by step: identity,
//// head rename, decision on the encoding, helpers. Each fence
//// is a complete program, so the suite runs the fence as
//// written — a fence that drifts from the expander fails here.
//// T0 of docs/world/proposed/typed-expansion-track.md:
//// `first_lambda_error` scans only the final lambda of the
//// preceding-lets spine, so an ill-typed helper body is
//// unchecked while the same error inside the transformer
//// lambda is reported. This test pins the gap; fixing it is
//// runtime work, not part of T0.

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
    #("../../examples/macros/field_macros.eyg", "[37, \"ada\", 37, 2]"),
    #(
      "../../examples/macros/record_ops_macros.eyg",
      "[{x: 1, y: 3, z: 4}, {age: 37, name: \"Ada\"}, {x: 1, z: 3}, {x: 1, z: 3}]",
    ),
  ]
  list.each(examples, fn(pair) {
    let assert Ok(code) = simplifile.read(pair.0)
    let assert #(sandbox.Returned(Ok(0)), run) = eval_macros(code)
    let assert [printed] = run.stdout
    assert printed == pair.1
  })
}

pub fn transformer_helpers_are_not_checked_test() {
  let head = [
    "let var = (name) -> { Var(name) }",
    "let call = (head, args) -> {",
    "  !list_fold(args, head, (arg, acc) -> { Apply({func: acc, arg: arg}) })",
    "}",
  ]
  let tail = [
    "let id = (x) -> { x }",
    "twice(41)",
  ]
  let gap =
    string.concat(
      list.flatten([
        ["let unused_bad = (x) -> { nope(x) }"],
        head,
        [
          "let twice = {transformer: (a) -> {",
          "  Ok(call(var(\"id\"), [a]))",
          "}, effects: []}",
        ],
        tail,
      ]),
    )
  let assert #(sandbox.Returned(Ok(0)), run) = eval_macros(gap)
  let assert [printed] = run.stdout
  assert printed == "41"

  let control =
    string.concat(
      list.flatten([
        head,
        [
          "let twice = {transformer: (a) -> {",
          "  let _ = nope(a)",
          "  Ok(call(var(\"id\"), [a]))",
          "}, effects: []}",
        ],
        tail,
      ]),
    )
  let assert #(sandbox.Returned(Error(_)), _) = eval_macros(control)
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
