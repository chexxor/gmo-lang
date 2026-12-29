//// Type-hole suggestions (plan §3): candidate fillings for a hole,
//// generated from the hole's expected `binding.Mono` shape and kept
//// only when the ONE checker proves them.
////
//// A suggestion is an OFFER, never an edit: the reader picks one and
//// the host fills it through the existing `KeyFillWith` — the membrane
//// stays until a fill is chosen (Hazel's type-hole inference shifts
//// errors on selection; grout keeps the membrane). `suggest` is total:
//// an unconstrained hole (the honest `Unknown`), a non-hole path, a
//// `Lookup` boundary, or a shape with no candidate all yield `[]` —
//// never a guessed filling.
////
//// Ranking: exact-shape candidates first, then holes-bearing ones
//// (record fields / union payloads / lambda bodies that fall back to
//// `Vacant`). At most `max_suggestions` are returned, so a nested
//// shape cannot flood the UI; the cap is stated here and in the host.

import eyg/analysis/type_/isomorphic as t
import eyg/ir/tree as ir
import gleam/list
import gleam/option.{type Option, None, Some}
import grout/expect
import grout/membrane

const max_suggestions = 6

/// One offered filling: a reader-facing name and the IR body to fill.
pub type Suggestion {
  Suggestion(name: String, body: ir.Node(Nil))
}

/// Suggest fillings for the hole at `hole` in `doc`, proved by the one
/// checker (`membrane.classify`): a candidate is returned only when
/// its verdict is `Fits`.
pub fn suggest(doc: ir.Node(Nil), hole: List(Int)) -> List(Suggestion) {
  case expect.expect_at(doc, hole) {
    Ok(Some(expect.Expected(typ))) ->
      generate(typ)
      |> list.filter(fn(candidate) {
        case membrane.classify(doc, hole, candidate.body) {
          Ok(m) -> membrane.is_fit(m)
          Error(_) -> False
        }
      })
      |> list.take(max_suggestions)
    _ -> []
  }
}

// ---------------------------------------------------------------------------
// Candidate generation — one table over the Mono (t.Type(Int)) shape
// ---------------------------------------------------------------------------

fn generate(typ: t.Type(Int)) -> List(Suggestion) {
  case typ {
    t.Integer -> [Suggestion(name: "0", body: ir.integer(0))]
    t.String -> [Suggestion(name: "\"\"", body: ir.string(""))]
    t.Empty -> [Suggestion(name: "{}", body: ir.empty())]
    t.List(element) -> {
      let empty_list = Suggestion(name: "[]", body: ir.tail())
      case first_candidate(element) {
        Some(body) -> [
          empty_list,
          Suggestion(
            name: "[…]",
            // `Cons` is curried over the item: Apply(Apply(Cons, item), rest)
            body: ir.apply(ir.apply(ir.cons(), body), ir.tail()),
          ),
        ]
        None -> [empty_list]
      }
    }
    t.Record(rows) -> [record_suggestion(rows)]
    t.Union(rows) -> union_suggestions(rows)
    t.Fun(_arg, _eff, ret) -> [
      Suggestion(
        name: "(x) -> …",
        body: ir.lambda("x", first_candidate(ret) |> option.unwrap(ir.vacant())),
      ),
    ]
    // Binary, Var, Never, Promise, EffectExtend: no honest candidate
    // from the shape alone — the checker stays the arbiter.
    _ -> []
  }
}

/// The first candidate for a shape, if any (used for nested slots).
fn first_candidate(typ: t.Type(Int)) -> Option(ir.Node(Nil)) {
  case generate(typ) {
    [first, ..] -> Some(first.body)
    [] -> None
  }
}

/// A record from its row chain: `RowExtend(label, field, rest)` down to
/// `Empty`, built as an `Apply(Extend(label), field)` spine ending in
/// `Empty` — the desugared record form. A field with no candidate
/// becomes a hole (holes-bearing, ranked after exact shapes).
fn record_suggestion(rows: t.Type(Int)) -> Suggestion {
  let fields = collect_rows(rows)
  let body =
    list.fold(list.reverse(fields), ir.empty(), fn(rest, field) {
      let #(label, field_body) = field
      // `Extend` is curried over the field value: Apply(Apply(Extend, field), rest)
      ir.apply(ir.apply(ir.extend(label), field_body), rest)
    })
  Suggestion(name: "{…}", body: body)
}

/// Union branches: one `Tag(label)` applied to the payload's first
/// candidate (or a hole) per `RowExtend` branch.
fn union_suggestions(rows: t.Type(Int)) -> List(Suggestion) {
  collect_rows(rows)
  |> list.map(fn(branch) {
    let #(label, payload) = branch
    Suggestion(name: label, body: ir.apply(ir.tag(label), payload))
  })
}

/// Flatten a row chain into `#(label, payload-candidate)` pairs, in
/// source order. A payload with no candidate becomes a hole.
fn collect_rows(rows: t.Type(Int)) -> List(#(String, ir.Node(Nil))) {
  case rows {
    t.RowExtend(label, field, rest) -> [
      #(label, first_candidate(field) |> option.unwrap(ir.vacant())),
      ..collect_rows(rest)
    ]
    _ -> []
  }
}
