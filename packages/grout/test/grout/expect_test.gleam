//// The expect map's evidence (grout.md §8 V4; the V4 contract's first item).
////
//// The signal: every Vacant has an expected type or an honest Unknown. These
//// tests pin the mechanism on hole-bearing shapes — a builtin argument (the
//// position requires the parameter type), an unconstrained hole (the honest
//// Unknown), a list element beside integers, and the root hole — and then run
//// the whole corpus: every hole in every program classifies as Expected or
//// Unknown, never neither.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import grout/corpus_snapshot
import grout/expect.{type Expectation, Expected, Unknown}

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn expectation_at(doc: ir.Node(Nil), path: List(Int)) -> Option(Expectation) {
  let assert Ok(expectations) = expect.expect_all(doc)
  case
    list.find(expectations, fn(entry) {
      let #(hole, _) = entry
      hole == path
    })
  {
    Ok(#(_, expectation)) -> Some(expectation)
    Error(Nil) -> None
  }
}

// ---------------------------------------------------------------------------
// The mechanism, pinned on shapes
// ---------------------------------------------------------------------------

pub fn builtin_argument_expects_parameter_test() {
  // `!int_add(todo, 1)` — the hole is int_add's first argument; the position
  // requires Integer (the builtin's parameter, read from the checker's own
  // signature table through unification). The hole sits at [0, 1]: root Apply's
  // func (the inner Apply), then its argument.
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Some(expectation) = expectation_at(doc, [0, 1])
  case expectation {
    Expected(_) -> should.be_true(True)
    Unknown -> should.equal("Unexpected Unknown", "Expected a type")
  }
  should.be_true(string.contains(expect.render(expectation), "Integer"))
}

pub fn unconstrained_hole_is_unknown_test() {
  // `let x = todo` then `x` — the hole's type is never constrained; the honest
  // Unknown, never a fabricated type. The hole is the Let's definition [0].
  let doc = corpus_ir("let x = todo\nx")
  let assert Some(expectation) = expectation_at(doc, [0])
  should.be_true(expect.is_unknown(expectation))
  should.equal(expect.render(expectation), "Unknown")
}

pub fn list_element_expects_element_type_test() {
  // `[todo, 1, 2]` — the hole is a list element beside integers; the position
  // requires the element type. Every hole in the document is Expected.
  let doc = corpus_ir("[todo, 1, 2]")
  let assert Ok(expectations) = expect.expect_all(doc)
  should.be_true(expectations != [])
  let all_expected =
    list.all(expectations, fn(entry) {
      let #(_, expectation) = entry
      case expectation {
        Expected(_) -> True
        Unknown -> False
      }
    })
  should.equal(all_expected, True)
}

pub fn root_hole_is_unknown_test() {
  // The bare root hole — nothing constrains it; the honest Unknown.
  let doc = corpus_ir("todo")
  let assert Some(expectation) = expectation_at(doc, [])
  should.be_true(expect.is_unknown(expectation))
}

// ---------------------------------------------------------------------------
// The corpus: every hole classifies as Expected or Unknown, never neither
// ---------------------------------------------------------------------------

pub fn corpus_holes_all_classify_test() {
  // The signal over the whole corpus: every Vacant in every program has an
  // expected type or an honest Unknown. The expect map reuses the pure checker
  // context, so a document that imports stops at the `Lookup` — the SAME
  // boundary `eyg check` and the LSP carry, and the host's concern to resolve.
  // The realistic/ programs import, so they are the boundary; every other
  // program is checked and every one of its holes classified.
  //
  // The counts are evidence: the corpus is complete programs, so its holes are
  // unconstrained (Unknown); the Expected cases are the shape tests above and
  // the 12-program golden fixture. What must hold: every corpus program parses
  // (0 parse failures, 0 no-IR), every program is accounted for (checked +
  // boundary == total), and the checked ones' holes are all classified.
  let total = list.length(corpus_snapshot.programs)
  let #(checked, holes, unknowns, parse_failed, no_ir, boundary) =
    list.fold(corpus_snapshot.programs, #(0, 0, 0, 0, 0, 0), fn(acc, entry) {
      let #(checked, holes, unknowns, parse_failed, no_ir, boundary) = acc
      let #(_name, source) = entry
      case cst.parse(source) {
        Error(_) -> #(
          checked,
          holes,
          unknowns,
          parse_failed + 1,
          no_ir,
          boundary,
        )
        Ok(parsed) ->
          case cst.to_ir(parsed) {
            None -> #(
              checked,
              holes,
              unknowns,
              parse_failed,
              no_ir + 1,
              boundary,
            )
            Some(node) ->
              case expect.expect_all(ir.clear_annotation(node)) {
                Error(_) -> #(
                  checked,
                  holes,
                  unknowns,
                  parse_failed,
                  no_ir,
                  boundary + 1,
                )
                Ok(expectations) -> {
                  let holes_here = list.length(expectations)
                  let unknowns_here =
                    list.fold(expectations, 0, fn(u, entry) {
                      let #(_, expectation) = entry
                      case expect.is_unknown(expectation) {
                        True -> u + 1
                        False -> u
                      }
                    })
                  #(
                    checked + 1,
                    holes + holes_here,
                    unknowns + unknowns_here,
                    parse_failed,
                    no_ir,
                    boundary,
                  )
                }
              }
          }
      }
    })
  io.println("V4 expect map over the corpus")
  io.println("  programs: " <> int.to_string(total))
  io.println("  checked (pure context): " <> int.to_string(checked))
  io.println("  boundary (imports -> Lookup): " <> int.to_string(boundary))
  io.println("  parse failures: " <> int.to_string(parse_failed))
  io.println("  no-IR: " <> int.to_string(no_ir))
  io.println("  holes found: " <> int.to_string(holes))
  io.println("  holes Unknown: " <> int.to_string(unknowns))
  io.println("  holes Expected: " <> int.to_string(holes - unknowns))
  // Every corpus program parses to IR (the snapshot is fresh — the projection
  // sweep depends on it); the only skips are the import boundary.
  should.equal(parse_failed, 0)
  should.equal(no_ir, 0)
  // Every program is accounted for.
  should.equal(checked + boundary, total)
  should.be_true(checked > 0)
}

// ---------------------------------------------------------------------------
// T1B: type_at — the all-node map from one checker run
// ---------------------------------------------------------------------------

pub fn type_at_let_definition_test() {
  // `let x = 1 in x` — the definition node [0] is Integer.
  let doc = corpus_ir("let x = 1\nx")
  let assert Ok(Some(node_type)) = expect.type_at(doc, [0])
  should.equal(expect.render_node_type(node_type), "Integer")
}

pub fn type_at_apply_argument_test() {
  // `!int_add(1, 2)` — the second argument [1] is Integer.
  let doc = corpus_ir("!int_add(1, 2)")
  let assert Ok(Some(node_type)) = expect.type_at(doc, [1])
  should.equal(expect.render_node_type(node_type), "Integer")
}

pub fn type_at_lambda_body_test() {
  // `\x -> x + 1` — the lambda body [0] is Integer.
  let doc = corpus_ir("(x) -> { !int_add(x, 1) }")
  let assert Ok(Some(node_type)) = expect.type_at(doc, [0])
  should.equal(expect.render_node_type(node_type), "Integer")
}

pub fn type_at_unbound_is_unknown_test() {
  // `let x = todo in x` — the hole [0] is unconstrained: honest Unknown.
  let doc = corpus_ir("let x = todo\nx")
  let assert Ok(Some(node_type)) = expect.type_at(doc, [0])
  should.equal(expect.render_node_type(node_type), "Unknown")
}

pub fn type_at_missing_path_is_none_test() {
  let doc = corpus_ir("42")
  should.equal(expect.type_at(doc, [0, 0]), Ok(None))
}

pub fn expect_all_with_types_holes_match_expect_all_test() {
  let doc = corpus_ir("!int_add(todo, 1)")
  let assert Ok(#(holes, _types)) = expect.expect_all_with_types(doc)
  let assert Ok(holes_only) = expect.expect_all(doc)
  should.equal(list.length(holes), list.length(holes_only))
  should.be_true(
    list.all(holes, fn(entry) {
      let #(_, e) = entry
      case e {
        Unknown -> False
        Expected(_) -> True
      }
    }),
  )
}
