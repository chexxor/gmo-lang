import flux/diagnostics
import flux/pipeline
import gleam/string
import gleeunit

pub fn main() {
  gleeunit.main()
}

fn expect_ok(source: String) {
  case pipeline.compile(source) {
    Ok(_) -> Nil
    Error(e) ->
      panic as { "expected compile ok, got: " <> diagnostics.render(e) }
  }
}

fn expect_refinement_error(source: String, needle: String) {
  case pipeline.compile(source) {
    Error(diagnostics.RefinementError(message)) -> {
      assert string.contains(message, needle)
      Nil
    }
    Error(other) ->
      panic as {
        "expected refinement error, got: " <> diagnostics.render(other)
      }
    Ok(_) -> panic as "expected refinement error, but compilation succeeded"
  }
}

// ---------------------------------------------------------------------
// Accepted: inside the decidable fragment.
// ---------------------------------------------------------------------

pub fn inc_preserves_lower_bound_test() {
  // v >= x proves because the affine form of the result is x + 1.
  expect_ok("let inc = (x: Int): {Int | v >= x} -> { !int_add(x, 1) }; 42")
}

pub fn nonnegative_param_test() {
  expect_ok(
    "let succ = (x: {Int | x >= 0}): {Int | v > 0} -> { !int_add(x, 1) }; 42",
  )
}

pub fn linear_combination_test() {
  // 2*x - 1 >= 1 when x >= 1.
  expect_ok(
    "let f = (x: {Int | x >= 1}): {Int | v >= 1} -> { !int_subtract(!int_multiply(x, 2), 1) }; 42",
  )
}

pub fn match_join_identical_branches_test() {
  // Both branches return the same constant, so the join stays
  // exact and v == 0 proves.
  expect_ok(
    "let f = (x: Int): {Int | v == 0} -> { match x { 0 -> { 0 } | (_) -> { 0 } } }; 42",
  )
}

pub fn let_binding_test() {
  expect_ok(
    "let f = (x: {Int | x >= 5}): {Int | v >= 5} -> { let y = x; y }; 42",
  )
}

pub fn disjunction_test() {
  expect_ok("let f = (x: {Int | x >= 0}): {Int | v >= 0 || v < 0} -> { x }; 42")
}

pub fn equality_of_literals_test() {
  expect_ok("let f = (s: String): {String | v == \"hi\"} -> { \"hi\" }; 42")
}

pub fn measure_on_param_accepted_test() {
  // A structural measure in a parameter refinement is in fragment
  // and contributes a bound; no return refinement to prove here.
  expect_ok("let f = (xs: {List | len(xs) >= 0}): Int -> { 0 }; 42")
}

pub fn unrefined_defs_unaffected_test() {
  expect_ok("let f = (x: Int): Int -> { !int_add(x, 1) }; 42")
}

pub fn infix_operator_usable_in_refinements_test() {
  // `plus` desugars to int_add in refinements at its declared
  // precedence, so v >= x plus 1 still proves for x plus 1.
  expect_ok(
    "let infix 4 plus = int_add let inc = (x: Int): {Int | v >= x plus 1} -> { x plus 1 }; 42",
  )
}

pub fn infix_operator_in_refinement_binds_tighter_than_comparison_test() {
  // Precedence 4 sits between comparison (3) and `* / %` (5), so
  // `x plus 1 > 0` parses as `(x plus 1) > 0` and proves from x >= 0.
  expect_ok(
    "let infix 4 plus = int_add let f = (x: {Int | x >= 0}): {Int | v > 0} -> { x plus 1 }; 42",
  )
}

// ---------------------------------------------------------------------
// Rejected: out of fragment, with named diagnostics.
// ---------------------------------------------------------------------

pub fn nonlinear_term_rejected_test() {
  expect_refinement_error(
    "let f = (x: Int, y: Int): {Int | v == x * y} -> { x }; 42",
    "nonlinear",
  )
}

pub fn division_rejected_test() {
  expect_refinement_error(
    "let f = (x: Int): {Int | v == x / 2} -> { x }; 42",
    "division/modulo",
  )
}

pub fn quantified_refinement_rejected_test() {
  expect_refinement_error(
    "let f = (x: Int): {Int | forall y: Int, y >= 0} -> { x }; 42",
    "quantified",
  )
}

pub fn nonstructural_measure_rejected_test() {
  expect_refinement_error(
    "let f = (xs: Int): {Int | v >= len(xs + 1)} -> { xs }; 42",
    "non-structural",
  )
}

pub fn unknown_measure_rejected_test() {
  expect_refinement_error(
    "let f = (xs: Int): {Int | v >= depth(xs)} -> { xs }; 42",
    "unknown measure",
  )
}

pub fn bare_value_not_predicate_test() {
  expect_refinement_error(
    "let f = (x: Int): {Int | x} -> { x }; 42",
    "not a predicate",
  )
}

pub fn noninteger_comparison_rejected_test() {
  expect_refinement_error(
    "let f = (s: String): {String | s < \"a\"} -> { s }; 42",
    "non-integer",
  )
}

// ---------------------------------------------------------------------
// Rejected: inside the fragment but unprovable from the bounds.
// The checker must say "cannot prove" - never accept, never hang.
// ---------------------------------------------------------------------

pub fn unprovable_lower_bound_test() {
  expect_refinement_error(
    "let f = (x: Int): {Int | v >= 0} -> { x }; 42",
    "cannot prove",
  )
}

pub fn unprovable_correlation_test() {
  // x + y >= 0 is not provable from x >= 0 alone; interval
  // evaluation of x + y is unbounded below. Sound rejection.
  expect_refinement_error(
    "let f = (x: {Int | x >= 0}, y: Int): {Int | v >= 0} -> { !int_add(x, y) }; 42",
    "cannot prove",
  )
}

pub fn unprovable_equality_test() {
  expect_refinement_error(
    "let f = (x: String): {String | v == \"hi\"} -> { x }; 42",
    "cannot prove",
  )
}

pub fn boundary_cases_terminate_test() {
  // Fragment boundary: unbounded vars and nested arithmetic.
  // v >= x + y proves here because the affine form of the result
  // is exactly x + y (correlation preserved). Each case must
  // finish (reject or accept) without search - the suite
  // completing is the proof.
  expect_ok(
    "let f = (x: Int, y: Int): {Int | v >= x + y} -> { !int_add(x, y) }; 42",
  )
  expect_ok("let f = (x: Int): {Int | v >= x} -> { x }; 42")
}
