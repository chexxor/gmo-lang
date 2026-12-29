//// Code exercises (plan §2): a lesson is EYG source with marker lines,
//// decoded by a small total, pure decoder here; grading runs the
//// exercise document through the existing `result.run`, never a new
//// evaluator.
////
//// Lesson format (`.lesson` files under `lessons/`, generated into
//// `test/grout/exercises_snapshot.gleam` by `generate/exercises_snapshot.sh`,
//// mirroring the corpus precedent):
////
////     @prompt
////     prose lines
////     @code
////     starter EYG source (may contain `todo` holes)
////     @test <name> | <expected rendered value>
////     test EYG source; the literal `__answer__` is replaced by the
////     exercise document's projected text before `result.run`
////     @hints
////     - one hint per line, revealed one at a time by the host
////     @solution
////     reference EYG source (never shown until the exercise passes)
////
//// `decode` is total: a malformed lesson is refused with a named
//// `DecodeError`, never a partial lesson. The grader's pass rule is
//// the plan's: no holes, no membranes, and every `@test` completes
//// with its expected rendered value. Scoring is per-test pass/fail
//// plus a hints-used count — no points economy in v1.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result as lib_result
import gleam/string
import grout/projection
import grout/result

/// One `@test`: a name, the rendered value `result.run` must produce,
/// and the program body (which may name `__answer__`).
pub type TestCase {
  TestCase(name: String, expected: String, body: String)
}

/// A decoded lesson.
pub type Lesson {
  Lesson(
    id: String,
    prompt: String,
    code: String,
    tests: List(TestCase),
    hints: List(String),
    solution: Option(String),
  )
}

/// Why a lesson was refused: each reason names the section or marker
/// that broke, so a lesson author can find it.
pub type DecodeError {
  MissingPrompt
  MissingCode
  NoTests
  EmptySection(section: String)
  BadTestHeader(line: String)
  DuplicateSection(section: String)
  UnknownMarker(marker: String)
  UnparseableCode(reason: String)
}

/// The grading verdict: per-test pass/fail, the document's hole and
/// membrane counts, and how many hints were used.
pub type Grade {
  Grade(
    results: List(#(String, Bool)),
    holes: Int,
    membranes: Int,
    hints_used: Int,
  )
}

/// True when the grade passes: no holes, no membranes, every test passed.
pub fn passes(grade: Grade) -> Bool {
  grade.holes == 0
  && grade.membranes == 0
  && list.all(grade.results, fn(r) {
    let #(_, ok) = r
    ok
  })
  && grade.results != []
}

/// Render a grade for a reader: `passed n/m · hints used k`, then one
/// line per test.
pub fn render(grade: Grade) -> String {
  let total = list.length(grade.results)
  let passed_count =
    list.fold(grade.results, 0, fn(n, r) {
      let #(_, ok) = r
      case ok {
        True -> n + 1
        False -> n
      }
    })
  "passed "
  <> int.to_string(passed_count)
  <> "/"
  <> int.to_string(total)
  <> " · hints used "
  <> int.to_string(grade.hints_used)
  <> case grade.holes, grade.membranes {
    0, 0 -> ""
    h, m ->
      " · holes: " <> int.to_string(h) <> ", membranes: " <> int.to_string(m)
  }
  <> "\n"
  <> string.join(
    list.map(grade.results, fn(r) {
      let #(name, ok) = r
      case ok {
        True -> "  ✓ " <> name
        False -> "  ✗ " <> name
      }
    }),
    "\n",
  )
}

// ---------------------------------------------------------------------------
// Decoder — total, named refusals, never partial
// ---------------------------------------------------------------------------

/// Decode a lesson file's text. `id` is the file stem the snapshot
/// carries (e.g. `"add-one"`). Sections appear in file order; a
/// marker line is exactly a line starting with `@`.
pub fn decode(id: String, text: String) -> Result(Lesson, DecodeError) {
  case go_sections(string.split(text, "\n"), None, []) {
    Error(e) -> Error(e)
    Ok(#(sections, pending)) ->
      case finish_section(pending, sections) {
        Error(e) -> Error(e)
        Ok(sections) -> build_lesson(id, sections)
      }
  }
}

type Section =
  #(String, List(String))

fn go_sections(
  lines: List(String),
  current: Option(Section),
  done: List(Section),
) -> Result(#(List(Section), Option(Section)), DecodeError) {
  case lines {
    [] -> Ok(#(done, current))
    [line, ..rest] ->
      case string.starts_with(line, "@") {
        True ->
          case current {
            None -> go_sections(rest, Some(#(line, [])), done)
            Some(finished) ->
              go_sections(
                rest,
                Some(#(line, [])),
                list.append(done, [finished]),
              )
          }
        False ->
          case current {
            None -> Error(UnknownMarker(line))
            Some(#(marker, body)) ->
              go_sections(
                rest,
                Some(#(marker, list.append(body, [line]))),
                done,
              )
          }
      }
  }
}

fn finish_section(
  pending: Option(Section),
  done: List(Section),
) -> Result(List(Section), DecodeError) {
  case pending {
    None -> Ok(done)
    Some(section) -> Ok(list.append(done, [section]))
  }
}

fn build_lesson(
  id: String,
  sections: List(Section),
) -> Result(Lesson, DecodeError) {
  use prompt <- lib_result.try(check_section(sections, "@prompt"))
  use code <- lib_result.try(check_section(sections, "@code"))
  use _ <- lib_result.try(check_unique(sections, "@prompt"))
  use _ <- lib_result.try(check_unique(sections, "@code"))
  use _ <- lib_result.try(check_unique(sections, "@hints"))
  use _ <- lib_result.try(check_unique(sections, "@solution"))
  let prompt_text = join_trimmed(prompt)
  let code_text = join_trimmed(code)
  use _ <- lib_result.try(require_nonempty("@prompt", prompt_text))
  use _ <- lib_result.try(require_nonempty("@code", code_text))
  // The starter must parse to IR — a lesson whose code cannot be
  // loaded is malformed, refused here rather than at first load.
  use _ <- lib_result.try(parseable_code(code_text))
  let tests =
    list.filter_map(sections, fn(section) {
      let #(marker, body) = section
      case string.starts_with(marker, "@test") {
        False -> Error(Nil)
        True -> Ok(#(marker, body))
      }
    })
  case tests {
    [] -> Error(NoTests)
    _ -> {
      let decoded =
        list.map(tests, fn(section) {
          let #(marker, body) = section
          decode_test(marker, body)
        })
      case
        list.fold(decoded, Ok([]), fn(acc, next) {
          case acc {
            Error(e) -> Error(e)
            Ok(so_far) ->
              case next {
                Ok(case_) -> Ok(list.append(so_far, [case_]))
                Error(e) -> Error(e)
              }
          }
        })
      {
        Error(e) -> Error(e)
        Ok(test_cases) -> {
          let hints = case section_body(sections, "@hints") {
            Some(lines) ->
              list.filter_map(lines, fn(line) {
                case string.starts_with(string.trim(line), "- ") {
                  True ->
                    Ok(string.trim(string.slice(string.trim(line), 2, 100_000)))
                  False -> Error(Nil)
                }
              })
            None -> []
          }
          let solution = case section_body(sections, "@solution") {
            Some(lines) ->
              case join_trimmed(lines) {
                "" -> None
                text -> Some(text)
              }
            None -> None
          }
          Ok(Lesson(
            id: id,
            prompt: prompt_text,
            code: code_text,
            tests: test_cases,
            hints: hints,
            solution: solution,
          ))
        }
      }
    }
  }
}

fn require_nonempty(section: String, text: String) -> Result(Nil, DecodeError) {
  case text {
    "" -> Error(EmptySection(section: section))
    _ -> Ok(Nil)
  }
}

fn parseable_code(code: String) -> Result(Nil, DecodeError) {
  case cst.parse(code) {
    Error(_) -> Error(UnparseableCode(reason: "starter code does not parse"))
    Ok(parsed) ->
      case cst.to_ir(parsed) {
        None ->
          Error(UnparseableCode(reason: "starter code does not convert to IR"))
        Some(_) -> Ok(Nil)
      }
  }
}

fn decode_test(
  marker: String,
  body: List(String),
) -> Result(TestCase, DecodeError) {
  // `@test <name> | <expected rendered value>` — the `|` separates
  // the name from the expected rendering, which may itself contain
  // spaces (e.g. a record rendering).
  let rest = string.trim(string.slice(marker, 5, 100_000))
  case string.split(rest, "|") {
    [name, expected] ->
      case string.trim(name) == "" || string.trim(expected) == "" {
        True -> Error(BadTestHeader(line: marker))
        _ ->
          case join_trimmed(body) {
            "" -> Error(EmptySection(section: marker))
            text ->
              Ok(TestCase(
                name: string.trim(name),
                expected: string.trim(expected),
                body: text,
              ))
          }
      }
    _ -> Error(BadTestHeader(line: marker))
  }
}

fn check_section(
  sections: List(Section),
  marker: String,
) -> Result(List(String), DecodeError) {
  case section_body(sections, marker) {
    Some(lines) -> Ok(lines)
    None ->
      case marker {
        "@prompt" -> Error(MissingPrompt)
        "@code" -> Error(MissingCode)
        _ -> Error(MissingCode)
      }
  }
}

fn check_unique(
  sections: List(Section),
  marker: String,
) -> Result(Nil, DecodeError) {
  let count =
    list.fold(sections, 0, fn(n, section) {
      let #(m, _) = section
      case m == marker {
        True -> n + 1
        False -> n
      }
    })
  case count > 1 {
    True -> Error(DuplicateSection(section: marker))
    False -> Ok(Nil)
  }
}

fn section_body(
  sections: List(Section),
  marker: String,
) -> Option(List(String)) {
  case list.find(sections, fn(section) { section.0 == marker }) {
    Ok(#(_, body)) -> Some(body)
    Error(_) -> None
  }
}

fn join_trimmed(lines: List(String)) -> String {
  string.trim(string.join(lines, "\n"))
}

// ---------------------------------------------------------------------------
// Grader — substitution, then the existing result.run
// ---------------------------------------------------------------------------

/// Grade `doc` against `lesson`. `membranes` is the editor state's
/// membrane count at the hole(s) — membranes are editor state, so the
/// caller (the host) reports it; `hints_used` is the host's count of
/// revealed hints. Every `@test` runs through `result.run` on the
/// case_.body with `__answer__` replaced by the document's projected
/// text (the plan's substitution rule, stated in each prompt).
pub fn grade(
  lesson: Lesson,
  doc: ir.Node(Nil),
  membranes: Int,
  hints_used: Int,
) -> Grade {
  let answer = case projection.project(doc) {
    Ok(projected) -> projected.text
    Error(_) -> ""
  }
  Grade(
    results: list.map(lesson.tests, fn(case_) {
      #(case_.name, run_test(case_, answer))
    }),
    holes: hole_count(doc),
    membranes: membranes,
    hints_used: hints_used,
  )
}

fn run_test(case_: TestCase, answer: String) -> Bool {
  let substituted = string.replace(case_.body, "__answer__", answer)
  case cst.parse(substituted) {
    Error(_) -> False
    Ok(parsed) ->
      case cst.to_ir(parsed) {
        None -> False
        Some(node) ->
          case result.run(ir.clear_annotation(node)) {
            result.Completed(value) -> value == case_.expected
            _ -> False
          }
      }
  }
}

/// Count `Vacant` nodes — the document's holes, by the same
/// `ir.children` walk the result panel uses.
fn hole_count(node: ir.Node(Nil)) -> Int {
  let #(exp, _) = node
  let here = case exp {
    ir.Vacant -> 1
    _ -> 0
  }
  here + list.fold(ir.children(node), 0, fn(n, child) { n + hole_count(child) })
}
