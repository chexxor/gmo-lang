// The syntax guide's fences, accounted for.
//
// guides/learn/syntax.md is a reference: most ```eyg fences are complete programs,
// but some are fragments that reference bindings the prose defines, and some
// need a module or a host beyond a pure eval. Every fence is classified here:
//
//   Runs(output)   the fence evaluates and its first stdout line is `output`
//   RunsRun(output) the fence is a complete program that runs (not just evals)
//   RunsRunClasses(output) the fence is a complete program that runs under
//                  `--classes` with an empty table, the switch the guide's
//                  mode line names; its first stdout line is `output`
//   Fails(line)    the guide documents the failure; the first stderr line is
//                  `line` (an unfilled extern, a `todo`, an "incorrect" example)
//   Fragment(reason) the fence references bindings the prose defines; it is
//                  not a standalone program and does not run
//   Needs(reason)  the fence needs a module file or a host effect; the reason
//                  carries the trigger that would make it runnable
//
// Matching is by document order plus the fence's first line, so an inserted
// or reordered fence fails the suite instead of silently shifting the table.
// The non-vacuity guard: the fence count must equal the table size, and an
// empty guide with an empty table is a broken parser, not a pass.

import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/hub_fixture
import eyg/cli/internal/config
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

const guide_path = "../../guides/learn/syntax.md"

type Kind {
  Runs(output: String)
  RunsRun(output: String)
  RunsRunClasses(output: String)
  RunsExample
  Fails(line: String)
  Fragment(reason: String)
  Needs(reason: String)
}

type Entry {
  Entry(first_line: String, kind: Kind)
}

pub fn syntax_guide_examples_test() {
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
            "syntax guide examples drifted: " <> string.join(failures, "\n")
          panic as message
        }
      }
  }
}

fn int_of(n: Int) -> String {
  int.to_string(n)
}

/// Check one fence against the table: the entry at the fence's index must
/// carry the fence's first line, and the kind's expectation must hold.
fn check_fence(
  index: Int,
  fence: String,
  entries: List(Entry),
) -> Option(String) {
  case entry_at(entries, index) {
    None -> Some("the table has no entry at fence index " <> int_of(index))
    Some(entry) -> {
      let actual_first = first_line(fence)
      case actual_first == entry.first_line {
        False ->
          Some(
            "fence "
            <> int_of(index)
            <> " drifted from the table\n  table first line:  "
            <> entry.first_line
            <> "\n  guide first line:    "
            <> actual_first,
          )
        True -> run_kind(index, fence, entry.kind)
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

/// The table: one entry per fence, in document order. The first line pins the
/// fence the entry describes; the kind pins what must happen to it.
fn entries() -> List(Entry) {
  [
    // Comments: a complete program ending in `x`.
    Entry("// This is a comment", Runs("5")),
    // Integers.
    Entry("let x = 42", Runs("0")),
    // Strings.
    Entry("let a = \"hello, world\"", Runs("\"she said \\\"hi\\\"\"")),
    // Binaries.
    Entry("b\"hi\"", Runs("Binary(2 bytes): aGk=")),
    // Multi-line strings, flag off: the `"""` block is not lexed, and the
    // leftover quotes are the error the guide documents.
    Entry(
      "// run",
      Fails(
        "error: unexpected `\"\"` at position 35 — the expression is complete but there are leftover tokens",
      ),
    ),
    // Multi-line strings, flag on: an empty table is enough to switch the
    // syntax on, because there is no class to fill in.
    Entry("// run --classes []", RunsRunClasses("select 1")),
    // Variables: references names the prose defines, not the fence.
    Entry(
      "let _ = x",
      Fragment("x, my_value and counter1 are defined by the prose, not here"),
    ),
    // Vacant: a todo fails when the machine reaches it, and the guide says so.
    Entry("let value = todo", Fails("error: tried to run a todo")),
    // Let bindings: block form.
    Entry("let x = 5", Runs("5")),
    // Let bindings: expression position.
    Entry("let x = 5 x", Runs("5")),
    // Destructuring with renames: a complete program.
    Entry(
      "let {name: first, age: n} = {name: \"Bob\", age: 25, admin: True({})}",
      Runs("\"Bob\""),
    ),
    // Rest pattern: a complete program; `rest` is the record minus `name`.
    Entry(
      "let {name, ..rest} = {name: \"Bob\", age: 25, admin: True({})}",
      Runs("{admin: True({}), age: 25}"),
    ),
    // Destructuring shorthand: `person` comes from the prose's record example.
    Entry(
      "let {name, age} = person",
      Fragment("person is defined by the prose's record example, not here"),
    ),
    // Empty pattern: `record` and `result` come from the prose.
    Entry(
      "let {} = record",
      Fragment("record and result are referenced but not defined here"),
    ),
    // Extern: the guide documents that an unfilled extern cannot run.
    Entry("extern http : (Unit) -> String", Fails("error: tried to run a todo")),
    // Lambdas.
    Entry("(x) -> { x }", Runs("fn(x) { ... }")),
    Entry("(x, y) -> { x }", Runs("fn(x) { ... }")),
    // Destructuring parameters.
    Entry("({name, ..rest}) -> { name }", Runs("fn($) { ... }")),
    // Zero-argument functions: the guide marks this one incorrect.
    Entry(
      "// incorrect, no parameters",
      Fails(
        "error: expected a name or `{` to destructure, found `)` at position 29",
      ),
    ),
    // The corrected form: the lambda itself evaluates; the body does not run.
    Entry("// correct, at least one parameter", Runs("fn(_) { ... }")),
    // Calling functions.
    Entry("let double = (x) -> { !int_multiply(x, 2) }", Runs("10")),
    Entry("let add = (x, y) -> { !int_add(x, y) }", Runs("7")),
    // Recursion with !fix.
    Entry("let factorial = !fix((self, n) -> {", Runs("120")),
    // Function application: every name is from the prose.
    Entry(
      "let _ = f(x)",
      Fragment("f, x, y, outer, inner and value are from the prose"),
    ),
    // Infix operators.
    Entry(
      "let infixl 6 subtract = (x, y) -> { !int_subtract(x, y) }",
      Runs("7"),
    ),
    // Records.
    Entry("let _ = {}", Runs("{age: 30, name: \"Alice\"}")),
    // Field access: `person` is from the prose.
    Entry("person.name", Fragment("person is from the prose's record example")),
    // Record update: `person` is from the prose.
    Entry(
      "{age: 31, ..person}",
      Fragment("person is from the prose's record example"),
    ),
    // Record shorthand: a complete program.
    Entry("let name = \"Alice\"", Runs("{name: \"Alice\"}")),
    // Lists.
    Entry("let l1 = []", Runs("[\"a\", \"b\"]")),
    // Spread: `rest` is undefined; the fence illustrates the syntax only.
    Entry(
      "let list = [1, ..rest]",
      Fragment("rest is undefined; the fence illustrates spread syntax"),
    ),
    // Tags: a complete program ending in `False`.
    Entry("let _ = Ok", Runs("False")),
    // Tag application: `value` is from the prose.
    Entry(
      "let _ = Ok(value)",
      Fragment("value is undefined; the fence illustrates tag application"),
    ),
    // Match: `result` is from the prose.
    Entry(
      "match result {",
      Fragment("result is undefined; the fence illustrates match syntax"),
    ),
    // Match inline: a complete program.
    Entry("match Ok(5) {", Runs("5")),
    // Match in function form: a complete program.
    Entry("let handle_result = match {", Runs("42")),
    // Else branch: `x` is from the prose.
    Entry(
      "match x {",
      Fragment("x is undefined; the fence illustrates the else branch"),
    ),
    // Perform: Log has no host in the CLI; eval is pure.
    Entry(
      "perform Log(\"hello\")",
      Needs(
        "Log is an effect with no CLI handler and eval is pure - trigger: an effect-demo test that supplies a handler",
      ),
    ),
    // Handle: the handler value itself evaluates.
    Entry("handle Log", Runs("handle Log")),
    // Builtins: the fence mixes complete lines with undefined names.
    Entry(
      "let seven = !int_add(3, 4)",
      Fragment("x and y are undefined; the fence illustrates builtin syntax"),
    ),
    // Content reference: a bare CID loads as a module, not as an expression.
    Entry(
      "#bafyreigdmqpykrgxyahdnfmfzmc5j4bkwci6wf6fkdbapq7hfpmg2j3yqy",
      Needs(
        "a content reference resolves through the hub or the local store - trigger: an offline store fixture",
      ),
    ),
    // Relative references: the imports name real packages by path.
    Entry(
      "let fs = import \"../eyg_packages/fs/index.eyg\"",
      Needs(
        "illustrative; ends in a dangling `let`, which the parser refuses at the top level - trigger: a sign-off-gated syntax.md edit adding a trailing expression",
      ),
    ),
    // Complete example: filtering files: the same imports plus a file tree.
    Entry("let fs = import \"../eyg_packages/fs/index.eyg\"", RunsExample),
    // Complete example: pattern matching: a full program that runs.
    Entry("let parse_age = (s) -> {", RunsRun("42")),
  ]
}

/// Run the kinds that run. Fragment and Needs assert nothing but their
/// table position, which the first-line check above already pins.
fn run_kind(index: Int, fence: String, kind: Kind) -> Option(String) {
  case kind {
    Fragment(_) -> None
    Needs(_) -> None
    RunsRun(output) -> check_run(index, fence, output)
    RunsRunClasses(output) -> check_run_classes(index, fence, output)
    Runs(output) -> check_eval(index, fence, output)
    RunsExample -> check_example(index, fence)
    Fails(line) -> check_fail(index, fence, line)
  }
}

fn check_eval(index: Int, fence: String, output: String) -> Option(String) {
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
  case exit, first_line_of(stdout) {
    0, Ok(actual) ->
      case first_line(actual) == output {
        True -> None
        False -> drift(index, "eval", output, first_line(actual), stderr)
      }
    0, Error(Nil) -> Some(fence_label(index, "eval") <> " printed nothing")
    _, _ -> drift(index, "eval", output, "", stderr)
  }
}

fn check_run(index: Int, fence: String, output: String) -> Option(String) {
  let sandbox = sandbox.sandbox()
  let effect = run.execute(source.Code(fence), helpers.config, report.Text)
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
  case exit, first_line_of(stdout) {
    0, Ok(actual) ->
      case first_line(actual) == output {
        True -> None
        False -> drift(index, "run", output, first_line(actual), stderr)
      }
    0, Error(Nil) -> Some(fence_label(index, "run") <> " printed nothing")
    _, _ -> drift(index, "run", output, "", stderr)
  }
}

/// A fence whose mode line names `--classes` runs under the flag with an empty
/// table: the switch the guide shows is the switch the test turns on.
fn check_run_classes(
  index: Int,
  fence: String,
  output: String,
) -> Option(String) {
  let sandbox = sandbox.sandbox()
  let effect =
    run.execute(
      source.Code(fence),
      config.with_classes(helpers.config, Some(source.Code("[]"))),
      report.Text,
    )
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
  case exit, first_line_of(stdout) {
    0, Ok(actual) ->
      case first_line(actual) == output {
        True -> None
        False ->
          drift(index, "run --classes", output, first_line(actual), stderr)
      }
    0, Error(Nil) ->
      Some(fence_label(index, "run --classes") <> " printed nothing")
    _, _ -> drift(index, "run --classes", output, "", stderr)
  }
}

fn check_fail(index: Int, fence: String, line: String) -> Option(String) {
  let sandbox = sandbox.sandbox()
  let effect = eval.execute(source.Code(fence), helpers.config, report.Text)
  let assert #(sandbox.Returned(result), sandbox) =
    effect |> sandbox.run(sandbox)
  let #(exit, _, stderr) = case result {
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
  case exit, first_line_of(stderr) {
    1, Ok(actual) ->
      case first_line(actual) == line {
        True -> None
        False ->
          Some(
            fence_label(index, "eval")
            <> "\n  expected: "
            <> line
            <> "\n  actual:   "
            <> first_line(actual),
          )
      }
    1, Error(Nil) -> Some(fence_label(index, "eval") <> " printed nothing")
    other, _ ->
      Some(
        fence_label(index, "eval")
        <> " exited "
        <> int_of(other)
        <> ", expected 1",
      )
  }
}

/// A "Complete Example" fence runs as a file: its relative imports resolve
/// against the mounted package tree, `@standard` (which the fs module itself
/// imports) resolves through the offline hub fixture, and the CWD effect names
/// /work, where the file tree it filters lives. It must exit 0 and print
/// nothing - the filtered list is the program's value, not its output.
fn check_example(index: Int, fence: String) -> Option(String) {
  let fixture = hub_fixture.standard()
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/work")
    |> sandbox.with_files(package_files())
    |> sandbox.with_files(example_fixtures())
    |> sandbox.with_files([#("/guides/example.eyg", fence)])
    |> sandbox.with_network(
      fn(request, log) { hub_fixture.network(fixture, request, log) },
      [],
    )
  let effect =
    run.execute(source.File("/guides/example.eyg"), helpers.config, report.Text)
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
  case exit {
    0 ->
      case stdout {
        [] -> None
        non_empty ->
          Some(
            fence_label(index, "example")
            <> "\n  expected no output, got: "
            <> string.join(non_empty, "\n"),
          )
      }
    _ ->
      Some(
        fence_label(index, "example")
        <> "\n  exited "
        <> int_of(exit)
        <> ", expected 0\n  stderr: "
        <> string.join(stderr, "\n"),
      )
  }
}

/// The packages the example imports by relative path, plus the standard index
/// it imports directly. The fs module imports @standard itself, which the hub
/// fixture resolves.
fn package_files() -> List(#(String, String)) {
  let assert Ok(fs_source) = simplifile.read("../../eyg_packages/fs/index.eyg")
  let assert Ok(std_source) =
    simplifile.read("../../eyg_packages/standard/index.eyg.json")
  [
    #("/eyg_packages/fs/index.eyg", fs_source),
    #("/eyg_packages/standard/index.eyg.json", std_source),
  ]
}

/// A small file tree under the invocation directory the CWD effect names, so
/// the example's list_files has something to list and filter.
fn example_fixtures() -> List(#(String, String)) {
  [
    #("/work/app.gleam", "module app\n"),
    #("/work/notes.txt", "notes\n"),
    #("/work/lib/util.gleam", "module util\n"),
  ]
}

fn drift(
  index: Int,
  what: String,
  expected: String,
  actual: String,
  stderr: List(String),
) -> Option(String) {
  Some(
    fence_label(index, what)
    <> "\n  expected: "
    <> expected
    <> "\n  actual:   "
    <> actual
    <> "\n  stderr:   "
    <> string.join(stderr, "\n"),
  )
}

fn fence_label(index: Int, what: String) -> String {
  "fence " <> int_of(index) <> " (" <> what <> ")"
}

fn first_line_of(lines: List(String)) -> Result(String, Nil) {
  case lines {
    [] -> Error(Nil)
    [line, ..] -> Ok(line)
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
