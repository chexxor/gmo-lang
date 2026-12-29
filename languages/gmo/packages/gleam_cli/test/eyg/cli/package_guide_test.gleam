// The runnable examples of the package guides, run.
//
// guides/use/writing_tests_with_aok.md, guides/use/json.md and guides/use/locate_me.md
// carry ```eyg fences that name `@aok`, `@json` and `@standard`. Every
// fence is accounted for here: each one runs in a sandbox with an offline
// hub serving the published forms of json, aok and the standard package
// (published_fixture), so the package references resolve without a
// network. The documented behaviour is asserted: the exit code, and the
// value the fence evaluates to.
//
// The harness is `eyg eval`, not `eyg run`: these fences are value-shaped
// programs - test definitions and pure encoders - and eval prints the
// final value, which is what the guides document the fences to return
// ("Will return Ok(...)", "will return \"{...}\""). `eyg run` is the wrong
// lens here: a program that performs no effect of its own exits 1 with the
// produced-nothing info (run.gleam's rule, corpus C7/E3, bottleneck bn15),
// which would pin the CLI's contract instead of the packages' behaviour.
// That contract has its own test (run_test's "program produced nothing").
//
// A fence the suite accounts for but does not run is a `Needs`: the reason
// carries the trigger that would make it runnable, as in
// cli_effects_guide_test and syntax_guide_test. The fences that need one:
//
//   - the json fences that end in a dangling let (the top-level rule wants
//     a trailing expression) - the same sign-off item as syntax.md's
//     fence 38;
//   - the json fence whose program parses JSON: `parse` performs
//     DecodeJSON, a host the CLI provides (computer.gleam) and the sandbox
//     does not model - trigger: run through the CLI binary.
//
// Matching is by document order plus the fence's first line: a fence the
// table does not know fails the suite, and so does an entry no fence
// matches, and an empty guide with an empty table is a broken parser, not
// a pass.

import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/published_fixture
import eyg/cli/report
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import loam/sandbox
import loam/system
import simplifile
import touch_grass/source

type Kind {
  /// The fence is a complete program that evaluates through the fixture's
  /// hub; `eyg eval` prints its final value, and the pin is the first line
  /// of that rendering.
  Runs(output: String)
  /// A fence the suite accounts for but does not run; the reason names the
  /// trigger that would make it runnable.
  Needs(reason: String)
}

type Entry {
  Entry(first_line: String, kind: Kind)
}

pub fn package_guide_examples_test() {
  let failures = case published_fixture.packages() {
    Error(reason) -> ["the published fixture failed: " <> reason]
    Ok(fixture) ->
      list.flatten([
        check_guide(
          "../../../../guides/use/writing_tests_with_aok.md",
          aok_entries(),
          fixture,
        ),
        check_guide("../../../../guides/use/json.md", json_entries(), fixture),
        check_guide(
          "../../../../guides/use/locate_me.md",
          locate_me_entries(),
          fixture,
        ),
      ])
  }
  // Each failure names the guide, so the first one is actionable.
  assert failures == []
}

// ---------------------------------------------------------------------------
// The tables. One entry per fence, in document order; the first line pins the
// fence, the kind pins what must happen.
// ---------------------------------------------------------------------------

fn aok_entries() -> List(Entry) {
  [
    // The addition test: a test record, defined not run. The pin is the
    // list's rendering - it proves @aok resolved, the whole published
    // closure (index, assert, expect) evaluated, and the record
    // destructured; the assertion inside the closure runs under `eyg test`.
    Entry(
      "let {assert, expect} = @aok",
      Runs("[{name: \"addition test\", test: fn(_) { ... }}]"),
    ),
    // The greeting test: the effectful `greet` is a value here; the
    // expectations run under `eyg test`, not in this fence.
    Entry(
      "let {assert, expect} = @aok",
      Runs("[{name: \"greeting test\", test: fn(_) { ... }}]"),
    ),
    // The exit test: `expect.run` handles Exit itself, so the fence is a
    // complete program - its value is the exit check's result, and the pin
    // is that value: if the exit chain ever breaks, this fails.
    Entry("let {assert, expect} = @aok", Runs("7")),
  ]
}

fn locate_me_entries() -> List(Entry) {
  [
    // The module fence: defines get_location and get_city and returns them
    // as a record. The top-level destructurings force @standard and @json
    // to resolve and evaluate; the pin is the record's rendering. The
    // guide's http call is never made by the fence itself - the functions
    // are values here - so no ipinfo fixture is needed.
    Entry(
      "let {http: http, result: result, string: string} = @standard",
      Runs("{get_city: fn(_) { ... }, get_location: fn(_) { ... }}"),
    ),
    // The usage snippets: dangling lets that reference the bindings the
    // module fence owns - shapes to copy into a program, not programs.
    Entry(
      "let location = get_location({})",
      Needs(
        "usage fragment: a dangling let referencing bindings the module fence owns",
      ),
    ),
    Entry(
      "let city = get_city({})",
      Needs(
        "usage fragment: a dangling let referencing bindings the module fence owns",
      ),
    ),
    Entry(
      "let city = get_city({})",
      Needs(
        "usage fragment: a dangling let referencing bindings the module fence owns",
      ),
    ),
  ]
}

fn json_entries() -> List(Entry) {
  [
    // Fences 0, 1 and 3 are fragments: they end in a dangling let.
    Entry(
      "let {parse: parse, decode: decode} = @json",
      Needs(
        "the fence ends in a dangling let: the top-level rule wants a trailing expression; same sign-off item as syntax.md fence 38",
      ),
    ),
    Entry(
      "let {parse: parse, decode: decode} = @json",
      Needs("the fence ends in a dangling let, as fence 0 does"),
    ),
    // The object-parsing fence: `parse` performs DecodeJSON, a host the CLI
    // provides and the sandbox does not model.
    Entry(
      "let {parse: parse, decode: decode} = @json",
      Needs(
        "parse performs DecodeJSON - a host the CLI provides and the sandbox does not model; trigger: run through the CLI binary (precedent: cli_effects_guide_test)",
      ),
    ),
    Entry(
      "let {parse: parse, decode: decode} = @json",
      Needs("the fence ends in a dangling let, as fence 0 does"),
    ),
    // The encoding fence: encoders are pure values - no effects, no parser
    // - so the fence is a complete program. Its value is the encoded
    // document the guide documents. Its module chain reaches the pinned
    // `@standard:1:...` references in encode.eyg, so a passing run also
    // proves the pull carries the standard release and the anchored CID
    // matches the one encode.eyg names.
    Entry(
      "let {encode} = @json",
      Runs(
        "\"{\\\"name\\\":\\\"Ada\\\",\\\"tags\\\":[\\\"admin\\\"],\\\"age\\\":36,\\\"active\\\":true,\\\"manager\\\":null}\"",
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
  fixture: published_fixture.Fixture,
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
                  case check_fence(path, pair.0, pair.1, entries, fixture) {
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
  fixture: published_fixture.Fixture,
) -> Option(String) {
  case entry_at(entries, index) {
    None ->
      Some("the table has no entry at fence index " <> int.to_string(index))
    Some(entry) ->
      case entry_first_line(entry) == first_line(fence) {
        False ->
          Some(
            guide
            <> ": fence "
            <> int.to_string(index)
            <> " drifted from the table\n  table first line:  "
            <> entry_first_line(entry)
            <> "\n  guide first line:    "
            <> first_line(fence),
          )
        True ->
          case entry.kind {
            Needs(_) -> None
            Runs(output) -> check_eval(guide, index, fence, output, fixture)
          }
      }
  }
}

fn entry_first_line(entry: Entry) -> String {
  case entry {
    Entry(first_line:, ..) -> first_line
  }
}

fn entry_at(entries: List(Entry), index: Int) -> Option(Entry) {
  case entries, index {
    [], _ -> None
    [entry, ..], 0 -> Some(entry)
    [_, ..rest], n -> entry_at(rest, n - 1)
  }
}

/// The fence evaluates where a reader would copy it to: the CWD is the
/// sandbox's, and the offline hub serves the published forms of the
/// packages the fences name. The value eval prints is the pin.
fn check_eval(
  guide: String,
  index: Int,
  fence: String,
  output: String,
  fixture: published_fixture.Fixture,
) -> Option(String) {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_network(
      fn(request, log) { published_fixture.network(fixture, request, log) },
      [],
    )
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
  let label =
    guide <> ": fence " <> int.to_string(index) <> " (" <> first_line(fence)
  case exit, first_line_of(stdout) {
    0, Ok(actual) ->
      case first_line(actual) == output {
        True -> None
        False ->
          Some(
            label
            <> "\n  expected: "
            <> output
            <> "\n  actual:   "
            <> first_line(actual),
          )
      }
    0, Error(Nil) -> Some(label <> "\n  the example printed nothing")
    _, _ ->
      Some(
        label
        <> "\n  the example exited "
        <> int.to_string(exit)
        <> ", expected 0\n  stderr: "
        <> string.join(stderr, "\n"),
      )
  }
}

fn first_line_of(lines: List(String)) -> Result(String, Nil) {
  case lines {
    [] -> Error(Nil)
    [line, ..] -> Ok(line)
  }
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
