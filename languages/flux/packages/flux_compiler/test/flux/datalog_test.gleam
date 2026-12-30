import eyg/interpreter/expression
import eyg/interpreter/simple_debug
import eyg/ir/document
import flux/pipeline
import gleam/string
import gleeunit

pub fn main() {
  gleeunit.main()
}

const roads =
  "
constraint RoadGraph {
  fact Road(\"Oslo\", 80, \"Bergen\")
  fact Road(\"Bergen\", 40, \"Stavanger\")
  fact Road(\"Stavanger\", 90, \"Kristiansand\")
  rule Path(x, y) :- Road(x, s, y), if (s >= 60)
  rule Path(x, z) :- Path(x, y), Road(y, s, z), if (s >= 60)
}
RoadGraph.query(\"Path\")"

fn run(source: String) -> String {
  case pipeline.compile(source) {
    Ok(node) ->
      case expression.execute(node, []) {
        Ok(value) -> simple_debug.inspect(value)
        Error(#(reason, _, _, _)) ->
          panic as { "runtime error: " <> simple_debug.describe(reason) }
      }
    Error(_e) -> panic as "compile error"
  }
}

pub fn transitive_closure_with_guard_test() {
  // Only roads >= 60 km/h count: Oslo->Bergen (80) and
  // Stavanger->Kristiansand (90) qualify directly; Bergen->Stavanger
  // (40) does not, so the transitive rule never fires across the
  // slow link and no path reaches Stavanger from the west.
  let got = run(roads)
  assert string.contains(got, "{_0: \"Oslo\", _1: \"Bergen\"}")
  assert string.contains(got, "{_0: \"Stavanger\", _1: \"Kristiansand\"}")
  assert !string.contains(got, "{_0: \"Bergen\", _1: \"Stavanger\"}")
  assert !string.contains(got, "{_0: \"Oslo\", _1: \"Stavanger\"}")
}

pub fn facts_are_queryable_test() {
  let got = run("constraint G { fact Edge(\"a\", \"b\") } G.query(\"Edge\")")
  assert got == "[{_0: \"a\", _1: \"b\"}]"
}

pub fn packet_round_trip_interop_test() {
  // The packet interop proof: a flux constraint compiles to a
  // dag-JSON document, re-opens through `eyg/ir/document` (the
  // same codec every EYG consumer uses), and runs identically.
  case pipeline.compile(roads) {
    Ok(node) -> {
      let text = document.encode(node)
      case document.open(text) {
        Ok(reopened) -> {
          case expression.execute(reopened, []) {
            Ok(value) -> {
              let got = simple_debug.inspect(value)
              assert string.contains(got, "{_0: \"Oslo\", _1: \"Bergen\"}")
              assert string.contains(
                got,
                "{_0: \"Stavanger\", _1: \"Kristiansand\"}",
              )
              assert !string.contains(
                got,
                "{_0: \"Bergen\", _1: \"Stavanger\"}",
              )
              assert !string.contains(got, "{_0: \"Oslo\", _1: \"Stavanger\"}")
            }
            Error(_) -> panic as "reopened packet did not run"
          }
        }
        Error(_) -> panic as "packet did not re-open"
      }
    }
    Error(_e) -> panic as "compile error"
  }
}

pub fn range_restriction_rejected_test() {
  // Head variable `z` is not bound by the body: the fixpoint
  // could invent values forever, so the checker refuses it.
  case
    pipeline.compile(
      "constraint Bad { fact Edge(\"a\", \"b\") rule Reach(x, z) :- Edge(x, y) } \"x\"",
    )
  {
    Error(_) -> Nil
    Ok(_) -> panic as "expected range-restriction error"
  }
}

pub fn non_ground_fact_rejected_test() {
  case pipeline.compile("constraint Bad { fact Edge(x, \"b\") } \"x\"") {
    Error(_) -> Nil
    Ok(_) -> panic as "expected ground-fact error"
  }
}
