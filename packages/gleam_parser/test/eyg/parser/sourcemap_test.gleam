//// Occurrence-address keying (§8 step 2). Every span below is what the
//// parser printed when the test was run, not what was assumed.

import eyg/parser/sourcemap
import gleam/list
import gleam/result
import gleeunit/should

pub fn a_single_variable_keys_at_the_root_test() {
  sourcemap.from_source("x")
  |> should.equal(Ok([sourcemap.Entry(address: [], span: #(0, 1))]))
}

pub fn an_application_keys_function_and_argument_test() {
  sourcemap.from_source("f(x)")
  |> should.equal(
    Ok([
      sourcemap.Entry(address: [], span: #(0, 4)),
      sourcemap.Entry(address: ["f"], span: #(0, 1)),
      sourcemap.Entry(address: ["a"], span: #(2, 3)),
    ]),
  )
}

pub fn a_let_keys_definition_and_body_test() {
  sourcemap.from_source("let a = 1\n  a")
  |> should.equal(
    Ok([
      sourcemap.Entry(address: [], span: #(0, 13)),
      sourcemap.Entry(address: ["v"], span: #(8, 9)),
      sourcemap.Entry(address: ["t"], span: #(12, 13)),
    ]),
  )
}

pub fn a_lambda_keys_its_body_test() {
  sourcemap.from_source("(x) -> { x }")
  |> should.equal(
    Ok([
      sourcemap.Entry(address: [], span: #(0, 12)),
      sourcemap.Entry(address: ["b"], span: #(9, 10)),
    ]),
  )
}

pub fn duplicate_subtrees_key_to_distinct_occurrences_test() {
  // The same subterm `x` occurs twice; a subtree CID would name both
  // alike. The addresses differ, and the spans are the two writes.
  let entries = sourcemap.from_source("f(x, x)") |> result.unwrap([])
  let xs =
    entries
    |> list.filter(fn(entry) { entry.span == #(2, 3) || entry.span == #(5, 6) })
  xs
  |> should.equal([
    sourcemap.Entry(address: ["f", "a"], span: #(2, 3)),
    sourcemap.Entry(address: ["a"], span: #(5, 6)),
  ])
}

pub fn non_ascii_source_keeps_byte_offsets_test() {
  // `"é"` is four bytes (quote, two-byte é, quote), so the body `a`
  // sits at byte 15, not at character 14.
  sourcemap.from_source("let a = \"é\"\n  a")
  |> should.equal(
    Ok([
      sourcemap.Entry(address: [], span: #(0, 16)),
      sourcemap.Entry(address: ["v"], span: #(8, 12)),
      sourcemap.Entry(address: ["t"], span: #(15, 16)),
    ]),
  )
}

pub fn sugar_keeps_a_span_at_the_bare_operator_name_test() {
  // §8.3.18: `1 add 2` desugars to `add(1, 2)`, but the function
  // occurrence keys at the bare operator name in the source (50..53),
  // not at a synthetic position.
  let assert Ok(entries) =
    sourcemap.from_source(
      "let infixl 6 add = (x, y) -> { !int_add(x, y) }\n1 add 2",
    )
  assert list.contains(
    entries,
    sourcemap.Entry(address: ["t", "f", "f"], span: #(50, 53)),
  )
}

pub fn unparseable_source_has_no_map_test() {
  sourcemap.from_source("let = ")
  |> should.be_error
}

pub fn keying_is_deterministic_test() {
  sourcemap.from_source("let a = 1\n  a")
  |> should.equal(sourcemap.from_source("let a = 1\n  a"))
}
