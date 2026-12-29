//// The grammar guide names every keyword the lexer can produce.

//
// guides/learn/grammar.md is derived from eyg/parser/token.gleam and
// parser.gleam, not the other way round. Adding a keyword to the lexer
// without updating the guide fails here; re-spelling a production without
// touching keywords is caught only by review, which the guide itself says.

import eyg/parser/token
import gleam/list
import gleam/string
import simplifile

pub fn grammar_guide_names_every_keyword_test() {
  let assert Ok(guide) = simplifile.read("../../../../guides/learn/grammar.md")
  let missing =
    token.keywords()
    |> list.filter(fn(keyword) { !string.contains(guide, keyword) })
  assert missing == []
}

pub fn grammar_guide_names_its_source_test() {
  let assert Ok(guide) = simplifile.read("../../../../guides/learn/grammar.md")
  assert string.contains(guide, "parser.gleam")
}
