//// Weave W3.8 gate: the two effect diagnostics fire on hand-built broken
//// programs - D1 the perform at the module's top level, D2 the handler
//// that does not cover the perform next to it. The programs are hand-built
//// on purpose: the corpus has no effect programs, and the failures these
//// diagnostics localise are exactly the ones the corpus never writes.

import eyg/cli/effect_diagnostics
import eyg/ir/tree as ir
import gleam/list
import gleam/string
import gleeunit/should
import touch_grass/source

fn parse(text: String) -> ir.Node(source.Location) {
  let assert Ok(parsed) = source.parse_diagnostic(text, source.Code(text), "")
  parsed
}

/// The byte offset of `needle`'s first occurrence in `text`: split_once
/// makes the prefix explicit, byte_size counts the bytes. This stdlib has no
/// index_of; the helper is the test's own.
fn offset_of(text: String, needle: String) -> Int {
  case string.split_once(text, needle) {
    Ok(#(prefix, _rest)) -> string.byte_size(prefix)
    Error(Nil) -> -1
  }
}

fn of_kind(
  diagnostics: List(effect_diagnostics.EffectDiagnostic),
  kind: effect_diagnostics.Kind,
) -> List(effect_diagnostics.EffectDiagnostic) {
  list.filter(diagnostics, fn(diagnostic) { diagnostic.kind == kind })
}

// --- D1: the perform at the module's top level -----------------------------

pub fn d1_top_level_perform_fires_test() {
  let program = "perform StandardOut(\"hi\")"
  let found =
    of_kind(
      effect_diagnostics.diagnostics(parse(program)),
      effect_diagnostics.TopLevelPerform,
    )
  list.length(found) |> should.equal(1)
  let assert Ok(entry) = list.first(found)
  string.contains(entry.message, "module's top level") |> should.be_true()
  string.contains(entry.message, "StandardOut") |> should.be_true()
  // The perform leaf: `perform StandardOut` - 19 bytes from 0.
  entry.span |> should.equal(#(0, 19))
}

pub fn d1_let_definition_at_top_level_fires_test() {
  let program = "let greeting = perform StandardOut(\"hi\")\ngreeting"
  let found =
    of_kind(
      effect_diagnostics.diagnostics(parse(program)),
      effect_diagnostics.TopLevelPerform,
    )
  list.length(found) |> should.equal(1)
  let assert Ok(entry) = list.first(found)
  // Blamed at the perform itself, not at the binding.
  let at = offset_of(program, "perform StandardOut")
  entry.span.0 |> should.equal(at)
}

pub fn d1_inside_a_function_is_silent_test() {
  let program = "let f = (_) -> { perform StandardOut(\"hi\") }\nf"
  effect_diagnostics.diagnostics(parse(program)) |> should.equal([])
}

// --- D2: the handler that does not cover ------------------------------------

const d2_broken =
  "let f = (_) -> {\n"
  <> "  let covered = handle StandardOut(todo, (_) -> { 1 })\n"
  <> "  let stray = perform StandardOut(\"y\")\n"
  <> "  covered\n"
  <> "}\nf"

pub fn d2_uncovered_perform_fires_test() {
  let found =
    of_kind(
      effect_diagnostics.diagnostics(parse(d2_broken)),
      effect_diagnostics.UncoveredPerform,
    )
  list.length(found) |> should.equal(1)
  let assert Ok(entry) = list.first(found)
  string.contains(entry.message, "does not cover") |> should.be_true()
  string.contains(entry.message, "StandardOut") |> should.be_true()
  // Blamed at the stray perform, not at the handler.
  let at = offset_of(d2_broken, "perform StandardOut(\"y\")")
  entry.span.0 |> should.equal(at)
}

const d2_covered =
  "let f = (_) -> {\n"
  <> "  handle StandardOut(todo, (_) -> {\n"
  <> "    let _ = perform StandardOut(\"y\")\n"
  <> "    1\n"
  <> "  })\n"
  <> "}\nf"

pub fn d2_covered_perform_is_silent_test() {
  // The perform sits inside the handler's continuation: covered, silent.
  effect_diagnostics.diagnostics(parse(d2_covered)) |> should.equal([])
}

const d2_curried_broken =
  "let f = (_) -> {\n"
  <> "  let stray = perform Increment({})\n"
  <> "  handle Increment((x) -> { x }, (_) -> { 1 })(stray)\n"
  <> "}\nf"

pub fn d2_curried_handler_cover_test_test() {
  // The curried form `handle L(h, k)(lift)`: the continuation is still the
  // spine's second argument, and the stray perform is still outside it.
  let found =
    of_kind(
      effect_diagnostics.diagnostics(parse(d2_curried_broken)),
      effect_diagnostics.UncoveredPerform,
    )
  list.length(found) |> should.equal(1)
  let assert Ok(entry) = list.first(found)
  string.contains(entry.message, "Increment") |> should.be_true()
}

pub fn d2_without_a_handler_is_silent_test() {
  // No handler in the scope: the checker's MissingEffect is that case's
  // report; D2 stays silent.
  let program = "let f = (_) -> { perform StandardOut(\"y\") }\nf"
  effect_diagnostics.diagnostics(parse(program)) |> should.equal([])
}

pub fn d2_nested_lambda_is_its_own_scope_test() {
  // The perform sits in a nested lambda outside the continuation: the nested
  // scope has no handler, so D2 is silent there - whether the OUTER handler
  // covers it depends on where the nested function is called, a question
  // this pass cannot answer (recorded boundary).
  let program =
    "let f = (_) -> {\n"
    <> "  let covered = handle StandardOut(todo, (_) -> { 1 })\n"
    <> "  let g = (_) -> { perform StandardOut(\"y\") }\n"
    <> "  g\n"
    <> "}\nf"
  effect_diagnostics.diagnostics(parse(program)) |> should.equal([])
}

// --- the two interacting -----------------------------------------------------

pub fn d1_wins_over_d2_at_the_module_level_test() {
  // A top-level handle and a top-level perform: the perform is D1's (no
  // handler can be installed at the top level); there is no lambda scope,
  // so D2 has nothing to say.
  let program =
    "let relayed = handle StandardOut(todo, (_) -> { 1 })\n"
    <> "perform StandardOut(\"x\")"
  let diagnostics = effect_diagnostics.diagnostics(parse(program))
  list.length(diagnostics) |> should.equal(1)
  let assert Ok(entry) = list.first(diagnostics)
  entry.kind |> should.equal(effect_diagnostics.TopLevelPerform)
}
