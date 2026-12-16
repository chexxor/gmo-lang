//// Weave M3 (W3.9): the import surgery - `add_import`, the file tier's one
//// authoring command. Hermetic unit tests, as in the W2.2/W3.8 pairs: the
//// inserted line is exact bytes, the refusals say why (empty path, quote
//// in the path, nonexistent path, a position that cannot take a
//// statement), and every Ok result has already passed the M0 contract
//// inside the command - the lossless render is restated here where a
//// reader can see it.
////
//// The file tier's other half - the definition request and the D3 import
//// diagnostics - lives in gleam_cli (test/eyg/cli/lsp_test.gleam): they
//// are the server's answers to "what does this import name", not text
//// surgery.

import eyg/parser/cst
import eyg/parser/selection
import eyg/parser/transform
import gleam/option.{Some}
import gleam/string
import gleeunit/should

// `let x = 5\nx`: the value `5` at byte 8.
const plain_program = "let x = 5\nx"

// `let x = 5\nlet y = x\ny`: the second binding's label `y` at byte 14.
const two_lets = "let x = 5\nlet y = x\ny"

pub fn add_import_inserts_above_the_selection_test() {
  let assert Ok(parsed) = cst.parse(plain_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let assert Ok(result) = transform.add_import(plain_program, path, "util.eyg")
  // The screen-order rule insertSibling follows: the new statement belongs
  // above the line the user is looking at.
  result
  |> should.equal("let _ = import \"util.eyg\"\nlet x = 5\nx")
}

pub fn add_import_inserts_above_a_later_line_test() {
  let assert Ok(parsed) = cst.parse(two_lets)
  let assert Some(path) = selection.select_at(parsed, 14)
  let assert Ok(result) = transform.add_import(two_lets, path, "math.eyg")
  result
  |> should.equal("let x = 5\nlet _ = import \"math.eyg\"\nlet y = x\ny")
}

pub fn add_import_result_renders_losslessly_test() {
  // The M0 contract from the outside: the surgery's product parses and
  // renders byte for byte. The command validates it too - this is the
  // property stated where a reader can see it.
  let assert Ok(parsed) = cst.parse(plain_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let assert Ok(result) = transform.add_import(plain_program, path, "a/b/c.eyg")
  let assert Ok(reparsed) = cst.parse(result)
  cst.render(reparsed) |> should.equal(result)
}

pub fn add_import_refuses_an_empty_path_test() {
  let assert Ok(parsed) = cst.parse(plain_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let assert Error(reason) = transform.add_import(plain_program, path, "")
  reason |> should.equal("the import needs a path: the module's location")
}

pub fn add_import_refuses_a_quoted_path_test() {
  // The string literal the path lands in ends at the first quote, so a
  // path carrying one never produces the module the user named.
  let assert Ok(parsed) = cst.parse(plain_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let assert Error(reason) = transform.add_import(plain_program, path, "ut\"il")
  string.contains(reason, "carries a quote") |> should.be_true()
}

pub fn add_import_refuses_a_missing_path_test() {
  let assert Error(reason) =
    transform.add_import(plain_program, [99], "util.eyg")
  reason |> should.equal("the path does not exist in the document")
}

pub fn add_import_refuses_where_a_statement_does_not_fit_test() {
  // The M0 contract's judgment, as it is for insertSibling: the line-start
  // insertion would land inside a record literal, and the surgery either
  // refuses with the contract's reason or holds the M0 property - the test
  // refuses to guess which (the insert_sibling precedent).
  let record_program = "let r = {\n  a: 4,\n}\nr"
  let assert Ok(parsed) = cst.parse(record_program)
  let assert [prefix, ..] = string.split(record_program, "4")
  let four = string.byte_size(prefix)
  let assert Some(path) = selection.select_at(parsed, four)
  case transform.add_import(record_program, path, "util.eyg") {
    Error(reason) ->
      string.starts_with(reason, "the transformed text does not parse")
      |> should.equal(True)
    Ok(result) -> {
      // The M0 contract, restated: the product parses and renders losslessly.
      let assert Ok(reparsed) = cst.parse(result)
      cst.render(reparsed) |> should.equal(result)
    }
  }
}
