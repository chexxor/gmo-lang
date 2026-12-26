//// The `b"..."` binary literal. The lexer decodes it with the same
//// escape rules as an ordinary string; the parser turns the decoded
//// text into an `ir.Binary` node carrying its bytes.

import eyg/ir/tree as ir
import eyg/parser
import eyg/parser/lexer
import eyg/parser/token as t
import gleam/bit_array
import gleam/string
import gleeunit/should

pub fn binary_literal_lexes_as_one_token_test() {
  "b\"hi\""
  |> lexer.lex
  |> should.equal([#(t.Binary("hi"), #(0, 5))])
}

pub fn binary_literal_span_covers_the_prefix_test() {
  "let a = b\"hi\""
  |> lexer.lex
  |> should.equal([
    #(t.Let, #(0, 3)),
    #(t.Whitespace(" "), #(3, 4)),
    #(t.Name("a"), #(4, 5)),
    #(t.Whitespace(" "), #(5, 6)),
    #(t.Equal, #(6, 7)),
    #(t.Whitespace(" "), #(7, 8)),
    #(t.Binary("hi"), #(8, 13)),
  ])
}

pub fn bare_b_stays_a_name_test() {
  "b"
  |> lexer.lex
  |> should.equal([#(t.Name("b"), #(0, 1))])
}

pub fn binary_literal_decodes_escapes_like_a_string_test() {
  "b\"a\\n\\t\\\"\\\\\""
  |> lexer.lex
  |> should.equal([#(t.Binary("a\n\t\"\\"), #(0, 12))])
}

pub fn binary_literal_parses_to_an_ir_binary_node_test() {
  let source = "b\"hi\""
  parser.all_from_string(source)
  |> should.equal(
    Ok(#(ir.Binary(bit_array.from_string("hi")), #(0, string.byte_size(source)))),
  )
}

pub fn binary_literal_and_string_are_distinct_nodes_test() {
  let assert Ok(#(binary, _)) = parser.all_from_string("b\"hi\"")
  let assert Ok(#(string_node, _)) = parser.all_from_string("\"hi\"")
  case #(binary, string_node) {
    #(ir.Binary(_), ir.String(_)) -> Nil
    _ -> panic as "b\"hi\" must parse to Binary, not String"
  }
}
