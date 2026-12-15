//// The M0a freeze: `spec/ir_suite.json` is the golden (text -> term -> CID)
//// corpus. The term -> CID half is frozen there and checked by the codec's own
//// tests (gleam_ir `dag_json_test`, gleam_compiler `spec_test`); this file is
//// the parser half: every entry that carries a `text` field must parse to
//// exactly the term the suite stores, and every term must canonicalise back
//// to the bytes its CID names.
////
//// The corpus is a property-test pair by design: if the surface grammar drifts
//// from the term grammar, or the term grammar drifts from its canonical bytes,
//// one of these tests fails against the same golden file.

import eyg/ir/cid
import eyg/ir/dag_json as codec
import eyg/ir/tree as ir
import eyg/parser
import gleam/crypto
import gleam/dynamic
import gleam/dynamic/decode
import gleam/io
import gleam/json
import gleam/list
import gleam/option
import gleeunit/should
import midas/continuation
import multiformats/cid/v1
import simplifile

type Fixture {
  Fixture(
    name: String,
    text: option.Option(String),
    source: dynamic.Dynamic,
    cid: String,
  )
}

fn suite_decoder() {
  decode.list({
    use name <- decode.field("name", decode.string)
    // `text` is null for the entries whose term has no exact surface form;
    // the field is present on every entry so a future entry that drops it is
    // an error here, not a silent skip.
    use text <- decode.field("text", decode.optional(decode.string))
    use source <- decode.field(
      "source",
      decode.new_primitive_decoder("raw", Ok),
    )
    use cid <- decode.field("cid", decode.string)
    decode.success(Fixture(name, text, source, cid))
  })
}

fn suite() {
  simplifile.read_bits("../../spec/ir_suite.json")
  |> should.be_ok
  |> json.parse_bits(suite_decoder())
  |> should.be_ok
}

fn hash_sha256(bytes) {
  continuation.return(crypto.hash(crypto.Sha256, bytes))
}

fn calculated_cid(source: ir.Node(_)) {
  cid.from_tree(source, hash_sha256)(fn(x) { x })
  |> v1.to_string
}

fn decoded_source(source: dynamic.Dynamic) {
  case decode.run(source, codec.decoder(Nil)) {
    Ok(term) -> term
    Error(_) ->
      panic as "the suite's source field is not a term in the codec grammar"
  }
}

fn report(name, message) {
  io.println(name <> ": " <> message)
  panic as { "spec conformance failed for " <> name }
}

/// The parser half of the freeze: `parse(text)` is the suite's `source`,
/// byte for byte in the term grammar. Spans are not part of the frozen term,
/// so the parsed annotations are cleared before the comparison.
pub fn text_parses_to_the_suite_term_test() {
  list.each(suite(), fn(fixture) {
    let Fixture(name, text, source, _) = fixture
    case text {
      option.None ->
        // A term-only entry: the suite records that no exact surface form
        // exists for this node. Nothing to parse.
        Nil
      option.Some(text) -> {
        let parsed = case parser.all_from_string(text) {
          Ok(parsed) -> parsed
          Error(_) -> report(name, "text did not parse: " <> text)
        }
        let expected = decoded_source(source)
        case ir.clear_annotation(parsed) == expected {
          True -> Nil
          False -> report(name, "parse(" <> text <> ") is not the suite term")
        }
      }
    }
  })
}

/// The term -> CID half, re-checked here so the corpus is one file in two
/// hands: the parser must agree with the codec's own suite test, and both must
/// agree with the bytes the CID names.
pub fn term_hashes_to_the_suite_cid_test() {
  list.each(suite(), fn(fixture) {
    let Fixture(name, _, source, expected) = fixture
    let term = decoded_source(source)
    let calculated = calculated_cid(term)
    case calculated == expected {
      True -> Nil
      False ->
        report(name, "calculated CID " <> calculated <> " is not " <> expected)
    }
  })
}

/// Canonicalisation drift silently invalidates a content-addressed ecosystem.
/// Every suite term must survive print-and-read unchanged: the canonical bytes
/// re-decode to the same term, and the term's block re-decodes to the same term.
pub fn canonical_round_trip_test() {
  list.each(suite(), fn(fixture) {
    let Fixture(name, _, source, _) = fixture
    let term = decoded_source(source)
    case json.parse(codec.to_string(term), codec.decoder(Nil)) {
      Ok(redecoded) if redecoded == term -> Nil
      _ -> report(name, "canonical text did not re-decode to the same term")
    }
    case json.parse_bits(codec.to_block(term), codec.decoder(Nil)) {
      Ok(redecoded) ->
        case redecoded == term {
          True -> Nil
          False ->
            report(name, "block bytes did not re-decode to the same term")
        }
      Error(_) -> report(name, "block bytes did not re-decode to the same term")
    }
  })
}
