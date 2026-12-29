//// T2A: lessons decode totally and grade by `__answer__` substitution
//// through the existing `result.run` (plan §2).
////
//// Fixtures: the three generated snapshot lessons (pass on their
//// `@solution`, fail on a wrong fill, fail on a hole, fail on a
//// membrane count), plus malformed lessons refused with a named
//// reason — never a partial lesson.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/list
import gleam/option.{None, Some}
import gleeunit/should
import grout/exercise.{type Lesson}
import grout/exercises_snapshot

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn decode(id: String, text: String) -> Lesson {
  let assert Ok(lesson) = exercise.decode(id, text)
  lesson
}

fn lesson_by_id(id: String) -> Lesson {
  let assert Ok(#(_, text)) =
    list.find(exercises_snapshot.lessons, fn(entry) { entry.0 == id })
  decode(id, text)
}

fn solution_of(lesson: Lesson) -> ir.Node(Nil) {
  case lesson.solution {
    Some(text) -> corpus_ir(text)
    None -> panic as "no solution"
  }
}

// ---------------------------------------------------------------------------
// Decoding: the generated snapshot, and the malformed refusals
// ---------------------------------------------------------------------------

pub fn snapshot_lessons_all_decode_test() {
  should.be_true(exercises_snapshot.lessons != [])
  list.each(exercises_snapshot.lessons, fn(entry) {
    let #(id, text) = entry
    let lesson = decode(id, text)
    should.equal(lesson.id, id)
    should.be_true(lesson.prompt != "")
    should.be_true(lesson.tests != [])
    should.be_true(lesson.hints != [])
    case lesson.solution {
      Some(_) -> should.be_true(True)
      None -> should.equal(1, 0)
    }
  })
}

pub fn malformed_missing_prompt_refused_test() {
  case exercise.decode("bad", "@code\n42\n@test t | 42\n__answer__\n") {
    Error(exercise.MissingPrompt) -> should.be_true(True)
    _ -> should.equal(1, 0)
  }
}

pub fn malformed_no_tests_refused_test() {
  case exercise.decode("bad", "@prompt\nDo a thing.\n@code\n42\n") {
    Error(exercise.NoTests) -> should.be_true(True)
    _ -> should.equal(1, 0)
  }
}

pub fn malformed_bad_test_header_refused_test() {
  case
    exercise.decode(
      "bad",
      "@prompt\nDo a thing.\n@code\n42\n@test no-pipe\n__answer__\n",
    )
  {
    Error(exercise.BadTestHeader(_)) -> should.be_true(True)
    _ -> should.equal(1, 0)
  }
}

pub fn malformed_unparseable_code_refused_test() {
  case
    exercise.decode(
      "bad",
      "@prompt\nDo a thing.\n@code\nlet x =\n@test t | 42\n__answer__\n",
    )
  {
    Error(exercise.UnparseableCode(_)) -> should.be_true(True)
    _ -> should.equal(1, 0)
  }
}

pub fn malformed_leading_text_refused_test() {
  case
    exercise.decode(
      "bad",
      "stray text\n@prompt\nDo a thing.\n@code\n42\n@test t | 42\n__answer__\n",
    )
  {
    Error(exercise.UnknownMarker(_)) -> should.be_true(True)
    _ -> should.equal(1, 0)
  }
}

// ---------------------------------------------------------------------------
// Grading: substitution through result.run
// ---------------------------------------------------------------------------

pub fn solution_passes_test() {
  let lesson = lesson_by_id("add-one")
  let grade = exercise.grade(lesson, solution_of(lesson), 0, 0)
  exercise.passes(grade) |> should.equal(True)
  exercise.render(grade)
  |> should.equal("passed 1/1 · hints used 0\n  ✓ adds to two")
}

pub fn wrong_fill_fails_on_test_test() {
  let lesson = lesson_by_id("add-one")
  let grade = exercise.grade(lesson, corpus_ir("!int_add(2, 1)"), 0, 0)
  exercise.passes(grade) |> should.equal(False)
  let assert exercise.Grade(results, 0, 0, 0) = grade
  should.equal(results, [#("adds to two", False)])
}

pub fn hole_fails_on_holes_test() {
  let lesson = lesson_by_id("add-one")
  let grade = exercise.grade(lesson, corpus_ir(lesson.code), 0, 0)
  exercise.passes(grade) |> should.equal(False)
  let exercise.Grade(_, holes, _, _) = grade
  should.equal(holes, 1)
}

pub fn membrane_count_fails_test() {
  let lesson = lesson_by_id("add-one")
  // Even a document that would pass the tests fails while a membrane
  // record is attached — membranes are part of the pass rule.
  let grade = exercise.grade(lesson, solution_of(lesson), 1, 2)
  exercise.passes(grade) |> should.equal(False)
  exercise.render(grade)
  |> should.equal(
    "passed 1/1 · hints used 2 · holes: 0, membranes: 1\n  ✓ adds to two",
  )
}

pub fn greet_and_double_solutions_pass_test() {
  list.each(["greet", "double"], fn(id) {
    let lesson = lesson_by_id(id)
    exercise.passes(exercise.grade(lesson, solution_of(lesson), 0, 1))
    |> should.equal(True)
  })
}

pub fn starter_documents_do_not_pass_test() {
  // Every snapshot lesson's `@code` starter carries a hole, so grading
  // the starter itself never passes — the exercise is not pre-solved.
  list.each(exercises_snapshot.lessons, fn(entry) {
    let #(id, text) = entry
    let lesson = decode(id, text)
    exercise.passes(exercise.grade(lesson, corpus_ir(lesson.code), 0, 0))
    |> should.equal(False)
  })
}

pub fn decode_error_vocabulary_is_named_test() {
  // The DecodeError constructors are the refusal vocabulary; pin that
  // a duplicate section is named as such, not lumped into another.
  case
    exercise.decode(
      "bad",
      "@prompt\nOne.\n@prompt\nTwo.\n@code\n42\n@test t | 42\n__answer__\n",
    )
  {
    Error(exercise.DuplicateSection(section: "@prompt")) -> should.be_true(True)
    _ -> should.equal(1, 0)
  }
}
