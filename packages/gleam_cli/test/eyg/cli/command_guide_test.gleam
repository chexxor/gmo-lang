// The runnable examples of the command guides, run.
//
// guides/learn/first_program.md, guides/learn/eyg_for_gleam_users.md, guides/build/extern.md
// and guides/use/cli.md each carry ```sh blocks. Every block is accounted for
// here: either it runs through the real command module in the loam sandbox
// and its documented behaviour is asserted, or it is an explicit skip with a
// reason (an installer, a usage synopsis, a shell pipeline). A guide that
// gains a block this test does not know about fails the suite, and so does
// a table entry no block matches, and so does a block whose behaviour has
// drifted from what the suite records.
//
// Matching: a runnable entry matches when the normalised block content (each
// line trimmed, space runs collapsed) equals its normalised key - so the
// guide's code is pinned whole. A skip entry matches on its first line only -
// a synopsis or a pipeline is long and brittle to pin whole, and a skip
// asserts nothing but its absence.
//
// The non-vacuity guard: a guide whose blocks and entries both come up empty
// fails (a parser that silently found nothing cannot pass), and every entry
// must be consumed by a block.

import eyg/cli/check
import eyg/cli/eval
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

/// One documented block: either a skip (with the reason it cannot run), or a
/// runnable example with the command parameters and the expectation.
type Case {
  Case(
    key: String,
    skip: Option(String),
    kind: Kind,
    // True when the example names a file path, false when it carries `-c` code.
    file: Bool,
    code: String,
    answers: List(#(String, String)),
    format: report.Format,
    expect: Expect,
  )
}

type Kind {
  Eval
  Run
  RunLinked
  Check
}

/// What the suite asserts about a runnable example.
type Expect {
  /// exit 0; the first line of stdout equals this.
  Success(line: String)
  /// exit 1; the first line of stderr equals this.
  Fail(line: String)
  /// exit 1; stdout is empty and stderr carries the report (the channel split
  /// the guide documents).
  Channels
  /// exit 1; some line of stderr contains every fragment (fields of the JSON
  /// report the guide's table describes).
  Contains(fragments: List(String))
}

pub fn command_guide_examples_test() {
  let failures =
    list.append(
      list.append(
        list.append(
          check_guide(
            "../../guides/learn/first_program.md",
            first_program_cases(),
          ),
          check_guide(
            "../../guides/learn/eyg_for_gleam_users.md",
            gleam_users_cases(),
          ),
        ),
        check_guide("../../guides/build/extern.md", extern_cases()),
      ),
      check_guide("../../guides/use/cli.md", cli_cases()),
    )
  // Each failure names the guide, so the first one is actionable.
  assert failures == []
}

// ---------------------------------------------------------------------------
// The tables. Keys are the guide's block text, normalised before comparison.
// ---------------------------------------------------------------------------

fn first_program_cases() -> List(Case) {
  [
    Case(
      key: "curl -fsSL https://eyg.run/install | bash",
      skip: Some("the installer is a network command, not an eyg example"),
      kind: Eval,
      file: False,
      code: "",
      answers: [],
      format: report.Text,
      expect: Success(""),
    ),
    Case(
      key: "eyg eval -c '!int_add(1, 2)'",
      skip: None,
      kind: Eval,
      file: False,
      code: "!int_add(1, 2)",
      answers: [],
      format: report.Text,
      expect: Success("3"),
    ),
    Case(
      key: "eyg eval -c '\nlet double = (x) -> { !int_multiply(x, 2) }\ndouble(21)\n'",
      skip: None,
      kind: Eval,
      file: False,
      code: "let double = (x) -> { !int_multiply(x, 2) }\ndouble(21)",
      answers: [],
      format: report.Text,
      expect: Success("42"),
    ),
    Case(
      key: "eyg run -c '\nlet greet = (name) -> {\n  perform StandardOut(!string_append(\"hello, \", name))\n}\ngreet(\"world\")\n'",
      skip: None,
      kind: Run,
      file: False,
      code: "let greet = (name) -> {\nperform StandardOut(!string_append(\"hello, \", name))\n}\ngreet(\"world\")",
      answers: [],
      format: report.Text,
      expect: Success("hello, world"),
    ),
    Case(
      // P1.3: a program is a block of lets plus one final expression, so each
      // effect but the last is bound with a let.
      key: "eyg run -c '\nlet line_one = perform StandardOut(\"one\\n\")\nlet line_two = perform StandardOut(\"two\\n\")\nperform StandardOut(\"three\\n\")\n'",
      skip: None,
      kind: Run,
      file: False,
      code: "let line_one = perform StandardOut(\"one\\n\")\nlet line_two = perform StandardOut(\"two\\n\")\nperform StandardOut(\"three\\n\")",
      answers: [],
      format: report.Text,
      expect: Success("one"),
    ),
    Case(
      key: "eyg run -c '\nlet describe = (value) -> {\n  match !int_compare(value, 0) {\n    Eq(_) -> { \"zero\" }\n    Lt(_) -> { \"negative\" }\n    Gt(_) -> { \"positive\" }\n  }\n}\nperform StandardOut(describe(5))\n'",
      skip: None,
      kind: Run,
      file: False,
      code: "let describe = (value) -> {\nmatch !int_compare(value, 0) {\nEq(_) -> { \"zero\" }\nLt(_) -> { \"negative\" }\nGt(_) -> { \"positive\" }\n}\n}\nperform StandardOut(describe(5))",
      answers: [],
      format: report.Text,
      expect: Success("positive"),
    ),
  ]
}

fn gleam_users_cases() -> List(Case) {
  [
    Case(
      key: "eyg eval -c '!int_add(1, 2)'",
      skip: None,
      kind: Eval,
      file: False,
      code: "!int_add(1, 2)",
      answers: [],
      format: report.Text,
      expect: Success("3"),
    ),
    Case(
      // The source carries a literal backslash-n: EYG reads it as a newline.
      key: "eyg run -c 'perform StandardOut(\"hello\\n\")'",
      skip: None,
      kind: Run,
      file: False,
      code: "perform StandardOut(\"hello\\n\")",
      answers: [],
      format: report.Text,
      expect: Success("hello"),
    ),
  ]
}

fn extern_cases() -> List(Case) {
  [
    Case(
      key: "eyg run checkout.eyg",
      skip: None,
      kind: Run,
      // The path form: the file is the guide's inline `-- checkout.eyg` block.
      file: True,
      code: "checkout.eyg",
      answers: [],
      format: report.Text,
      expect: Fail("error: tried to run a todo"),
    ),
    Case(
      key: "eyg run \\\n  --answer 'charge=(amount) -> { !string_append(\"AUTH-\", !int_to_string(amount)) }' \\\n  --answer 'send_receipt=(text) -> { !string_append(\"[sent] \", text) }' \\\n  checkout.eyg",
      skip: None,
      kind: RunLinked,
      file: True,
      code: "checkout.eyg",
      answers: [
        #(
          "charge",
          "(amount) -> { !string_append(\"AUTH-\", !int_to_string(amount)) }",
        ),
        #("send_receipt", "(text) -> { !string_append(\"[sent] \", text) }"),
      ],
      format: report.Text,
      expect: Success("[sent] Receipt for ada@example.com | AUTH-2500"),
    ),
    Case(
      key: "eyg run --answer 'charge=(amount) -> { !int_to_string(amount) }' \\
  --answer 'send_receipt=(text) -> { text }' -c \\
  'extern charge : (Integer) -> String
   extern send_receipt : (String) -> String
   perform StandardOut(send_receipt(charge(42)))'",
      skip: None,
      kind: RunLinked,
      file: False,
      code: "extern charge : (Integer) -> String\nextern send_receipt : (String) -> String\nperform StandardOut(send_receipt(charge(42)))",
      answers: [
        #("charge", "(amount) -> { !int_to_string(amount) }"),
        #("send_receipt", "(text) -> { text }"),
      ],
      format: report.Text,
      expect: Success("42"),
    ),
  ]
}

fn cli_cases() -> List(Case) {
  [
    Case(
      key: "eyg [--format text|json] [<command> [<args>]]",
      skip: Some("the usage synopsis, not a runnable example"),
      kind: Eval,
      file: False,
      code: "",
      answers: [],
      format: report.Text,
      expect: Success(""),
    ),
    Case(
      // The block documents both redirects at once: stdout empty on failure,
      // the report on stderr. One run asserts both halves.
      key: "eyg check -c 'missing_thing' 2>/dev/null   # prints nothing\neyg check -c 'missing_thing' 1>/dev/null   # prints the report",
      skip: None,
      kind: Check,
      file: False,
      code: "missing_thing",
      answers: [],
      format: report.Text,
      expect: Channels,
    ),
    Case(
      // Both commands in the block are the same check in the same encoding;
      // the JSON array is the report, whichever side the flag sits on.
      key: "eyg --format json check -c 'missing_thing'\neyg check --format json -c 'missing_thing'",
      skip: None,
      kind: Check,
      file: False,
      code: "missing_thing",
      answers: [],
      format: report.Json,
      expect: Contains([
        "[{\"stage\":\"check\"",
        "\"message\":\"missing variable 'missing_thing'\"",
      ]),
    ),
    Case(
      key: "eyg eval --format json -c 'let ok = \"🏃 ✅\" !int_add(ok, 1)'",
      skip: None,
      kind: Eval,
      file: False,
      code: "let ok = \"🏃 ✅\" !int_add(ok, 1)",
      answers: [],
      format: report.Json,
      // The guide's byte-vs-character claim: span [20, 35] in bytes, column
      // 16 in characters. The JSON carries both.
      expect: Contains(["\"span\":[20,35]", "\"column\":16"]),
    ),
    Case(
      key: "eyg --format json run some.eyg 2>&1 1>/dev/null | bun -e '",
      skip: Some(
        "a shell pipeline through bun, not an eyg command - trigger: an example test that parses the JSON report with bun",
      ),
      kind: Eval,
      file: False,
      code: "",
      answers: [],
      format: report.Text,
      expect: Success(""),
    ),
  ]
}

// ---------------------------------------------------------------------------
// Matching and running.
// ---------------------------------------------------------------------------

/// Check one guide: every ```sh block must match exactly one table entry,
/// every entry must be consumed, and an empty guide with an empty table is a
/// broken parser, not a pass.
fn check_guide(path: String, cases: List(Case)) -> List(String) {
  case simplifile.read(path) {
    Error(_) -> ["cannot read " <> path]
    Ok(guide) -> {
      let blocks = sh_blocks(guide)
      case list.length(blocks), list.length(cases), blocks, cases {
        0, 0, _, _ -> [
          "no sh blocks and no entries for " <> path <> ": the parser is broken",
        ]
        _, _, _, _ -> {
          let failures =
            list.filter_map(blocks, fn(block) {
              case
                list.find(cases, fn(case_entry) {
                  entry_matches(case_entry, block)
                })
              {
                Ok(found) ->
                  case found.skip {
                    Some(_) -> Error(Nil)
                    None ->
                      case run_example(path, block, found) {
                        None -> Error(Nil)
                        Some(failure) -> Ok(failure)
                      }
                  }
                Error(Nil) ->
                  Ok(
                    path
                    <> ": the guide has a block this test does not know: "
                    <> first_line(block),
                  )
              }
            })
          let unused =
            list.filter_map(cases, fn(case_entry) {
              case
                list.any(blocks, fn(block) { entry_matches(case_entry, block) })
              {
                True -> Error(Nil)
                False ->
                  Ok(
                    path
                    <> ": a table entry no guide block matches: "
                    <> first_line(case_entry.key),
                  )
              }
            })
          list.append(failures, unused)
        }
      }
    }
  }
}

fn entry_matches(case_entry: Case, block: String) -> Bool {
  case case_entry.skip {
    Some(_) -> first_line(block) == first_line(case_entry.key)
    None -> normalise(block) == normalise(case_entry.key)
  }
}

fn run_example(
  guide: String,
  block: String,
  case_entry: Case,
) -> Option(String) {
  let sandbox = case guide {
    "../../guides/build/extern.md" ->
      sandbox.with_files(sandbox.sandbox(), extern_files())
    _ -> sandbox.sandbox()
  }
  let input = case case_entry.file {
    True -> source.File(case_entry.code)
    False -> source.Code(case_entry.code)
  }
  let effect = case case_entry.kind, case_entry.answers {
    Eval, _ -> eval.execute(input, helpers.config, case_entry.format)
    Check, _ -> check.execute(input, helpers.config, case_entry.format)
    Run, [] -> run.execute(input, helpers.config, case_entry.format)
    RunLinked, pairs ->
      run.linked_execute(input, helpers.config, case_entry.format, pairs)
    _, _ -> panic as "a kind with no command module"
  }
  let assert #(sandbox.Returned(result), sandbox) =
    effect |> sandbox.run(sandbox)
  let #(exit, stdout, stderr) = case result {
    Ok(status) -> #(status, sandbox.stdout, sandbox.stderr)
    Error(reason) -> {
      let write =
        report.write(report.words(reason), case_entry.format, fn(_) {
          system.Done(Nil)
        })
      let assert #(sandbox.Returned(Nil), sandbox) =
        write |> sandbox.run(sandbox)
      #(1, sandbox.stdout, sandbox.stderr)
    }
  }
  let failure = case case_entry.expect {
    Success(line) ->
      case exit, first_line_of(stdout) {
        0, Ok(actual) ->
          case first_line(actual) == line {
            True -> None
            False ->
              Some(
                "stdout drifted\n  expected: "
                <> line
                <> "\n  actual:   "
                <> first_line(actual),
              )
          }
        0, Error(Nil) -> Some("the example printed nothing")
        other, _ ->
          Some(
            "the example exited "
            <> int.to_string(other)
            <> ", expected 0\n  stderr:   "
            <> string.join(stderr, "\n"),
          )
      }
    Fail(line) ->
      case exit, first_line_of(stderr) {
        1, Ok(actual) ->
          case first_line(actual) == line {
            True -> None
            False ->
              Some(
                "stderr drifted\n  expected: "
                <> line
                <> "\n  actual:   "
                <> first_line(actual),
              )
          }
        1, Error(Nil) -> Some("the example printed nothing on stderr")
        other, _ ->
          Some(
            "the example exited "
            <> int.to_string(other)
            <> ", expected 1\n  stderr:   "
            <> string.join(stderr, "\n"),
          )
      }
    Channels ->
      case exit, stdout, stderr {
        1, [], [_, ..] -> None
        1, [], [] -> Some("the failure wrote no report at all")
        1, non_empty, _ ->
          Some(
            "stdout should be empty, carried: " <> string.join(non_empty, "\n"),
          )
        other, _, _ ->
          Some("the example exited " <> int.to_string(other) <> ", expected 1")
      }
    Contains(fragments) ->
      case exit, stderr {
        1, lines ->
          case every_fragment(lines, fragments) {
            True -> None
            False ->
              Some(
                "the report lost a fragment\n  expected: "
                <> string.join(fragments, ", ")
                <> "\n  actual:   "
                <> string.join(lines, "\n"),
              )
          }
        other, _ ->
          Some("the example exited " <> int.to_string(other) <> ", expected 1")
      }
  }
  case failure {
    None -> None
    Some(text) -> Some(guide <> ": " <> first_line(block) <> "\n  " <> text)
  }
}

fn every_fragment(lines: List(String), fragments: List(String)) -> Bool {
  case fragments {
    [] -> True
    [fragment, ..rest] ->
      case list.any(lines, fn(line) { string.contains(line, fragment) }) {
        True -> every_fragment(lines, rest)
        False -> False
      }
  }
}

/// The first line in EMISSION order. The sandbox captures stdout and stderr
/// newest-first (see loam/sandbox.gleam), so the list is reversed before the
/// head is taken; single-line captures are unaffected.
fn first_line_of(lines: List(String)) -> Result(String, Nil) {
  case list.reverse(lines) {
    [] -> Error(Nil)
    [line, ..] -> Ok(line)
  }
}

// ---------------------------------------------------------------------------
// Guide parsing.
// ---------------------------------------------------------------------------

/// Every ```sh block's content, in document order.
fn sh_blocks(guide: String) -> List(String) {
  do_sh_blocks(string.split(guide, "\n"), [])
}

fn do_sh_blocks(lines: List(String), acc: List(String)) -> List(String) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] ->
      case string.trim(line) {
        "```sh" -> {
          let #(block, rest) = until_fence(rest, [])
          do_sh_blocks(rest, [block, ..acc])
        }
        _ -> do_sh_blocks(rest, acc)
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

/// The inline input files of guides/build/extern.md: every ```eyg block whose
/// first line is `-- <path>`, mounted under `/` like the reading guide's.
fn extern_files() -> List(#(String, String)) {
  case simplifile.read("../../guides/build/extern.md") {
    Error(_) -> []
    Ok(guide) -> do_extern_files(string.split(guide, "\n"), [])
  }
}

fn do_extern_files(
  lines: List(String),
  acc: List(#(String, String)),
) -> List(#(String, String)) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] ->
      case string.trim(line) {
        "```eyg" -> {
          let #(block, rest) = until_fence(rest, [])
          case string.split(block, "\n") {
            [first, ..body] ->
              case string.starts_with(string.trim(first), "-- ") {
                True -> {
                  let label =
                    string.trim(string.slice(
                      string.trim(first),
                      3,
                      string.length(string.trim(first)),
                    ))
                  let content = string.join(list.append(body, [""]), "\n")
                  do_extern_files(rest, [#("/" <> label, content), ..acc])
                }
                False -> do_extern_files(rest, acc)
              }
            [] -> do_extern_files(rest, acc)
          }
        }
        _ -> do_extern_files(rest, acc)
      }
  }
}

/// Normalise a block for matching: each line trimmed, space runs collapsed
/// to one space, lines joined with newlines.
fn normalise(block: String) -> String {
  block
  |> string.split("\n")
  |> list.map(normalise_line)
  |> string.join("\n")
}

fn normalise_line(line: String) -> String {
  collapse_spaces(string.trim(line))
}

fn collapse_spaces(line: String) -> String {
  line
  |> string.split(" ")
  |> list.filter(fn(part) { part != "" })
  |> string.join(" ")
}

fn first_line(text: String) -> String {
  case list.first(string.split(text, "\n")) {
    Ok(line) -> string.trim(line)
    Error(Nil) -> ""
  }
}
