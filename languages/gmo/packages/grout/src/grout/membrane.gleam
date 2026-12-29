//// Membranes: a fill whose type does not fit goes INSIDE the hole (grout.md
//// §7.3, review B2; Hazelnut's membrane rule, the draft's M5).
////
//// A membrane is **editor state, not document state**. `Vacant` has no child
//// slot (`#(Vacant, Nil)`), so a membrane-clad hole cannot carry its body in
//// the document: the hole keeps its `Vacant` (and keeps its expected type),
//// the term becomes the membrane's body, and the verdict — the error text —
//// lives AT the hole, never as "the program is ill-typed" (I3). The document
//// stays raw IR at every state, so it still classifies: the expect map runs
//// over it exactly as before the fill.
////
//// The verdict is attached by ONE named function — `classify` below is §6's
//// `classifyMembrane` (the plan's signature elides the document, but a hole's
//// requirement comes from its position in the document, so the document is
//// the context the classification needs). `classify` over the bare document
//// would see a membrane-clad hole as `Vacant` and never surface the body's
//// error (review B2, consequence 2) — hence the per-membrane call, not a new
//// pass: fill the body into the hole of a COPY, run the ONE checker
//// (`eyg_analysis`, the same module `eyg check` and the expect map drive),
//// and read the diagnostic the fill introduced against the unfilled
//// document's baseline. No second checker, no new pass (C2, the holes
//// precedent).
////
//// Attribution: the fill introduced a diagnostic when the non-Todo report
//// count grows over the baseline (a clean document — no pre-existing error —
//// attributes exactly). The first `TypeMismatch` becomes `Mismatch` (the
//// error names the mismatch at the hole: what the reader supplied, what the
//// position required); any other introduced diagnostic becomes `Rejected`,
//// rendered with the checker's own reason text. LIMITATION (recorded): on a
//// document that already carries errors, the count delta is the attribution
//// signal and the first report need not be the fill's — the membrane
//// acceptance and every corpus program are clean, so V4 measures the exact
//// case.
////
//// Undo moves both (review B2, consequence 3): the membrane is ONE state
//// pair — body + verdict — and `detach` removes the pair together. The
//// document never moved (the hole kept its `Vacant`), so removing the record
//// restores the state pair exactly. Full history (selection + membrane state
//// through every edit) is P7/V6's business; this module is V4's minimal pair.
////
//// Hole identity (review N6/D4): V4 keys membranes on the hole's PATH.
//// `Vacant` carries no id, so a structural edit can leave a membrane pointing
//// at a different hole — the full HoleId assignment + remapping suite is
//// V6's; V4 records the coupling rather than pretending it away.

import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/type_/binding
import eyg/analysis/type_/binding/debug
import eyg/analysis/type_/binding/error
import eyg/ir/tree as ir
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import holes/document

/// What the checker says about a membrane-clad hole.
pub type Verdict {
  /// The body fits the hole's position: no membrane is needed — the fill is
  /// accepted and the document takes the term.
  Fits
  /// The fill introduced the checker's own type mismatch: `supplied` is the
  /// type of the term the reader wrote at the hole, `required` is the type the
  /// position demanded before the value was supplied (the mismatch report's
  /// own order, `error.TypeMismatch`).
  Mismatch(supplied: String, required: String)
  /// The fill introduced some other diagnostic (an unbound name, an unknown
  /// builtin): the body is rejected at the hole, `reason` is the checker's own
  /// text for it.
  Rejected(reason: String)
}

/// The membrane record: the hole's body and the verdict attached to it. One
/// state pair — undo removes both together (review B2, consequence 3).
pub type Membrane {
  Membrane(body: ir.Node(Nil), verdict: Verdict)
}

/// Why classification refused: the path names no fillable hole, or the pure
/// context stopped at a reference it cannot resolve (the import boundary
/// `eyg check` and the LSP carry — the same one the expect map records).
pub type ClassifyError {
  NotAHole(document.EditError)
  Lookup(ir.Reference)
}

/// The membrane map: hole path -> membrane. Editor state (§7.3): never in the
/// document, ephemeral (save writes IR only — the `.eyg.json` format is not
/// ours to extend, review B2 consequence 1). Keyed on the hole's path in V4;
/// HoleId remapping is V6's (D4).
pub type Membranes =
  Dict(List(Int), Membrane)

/// The empty membrane map — the state every edit starts from.
pub fn empty() -> Membranes {
  dict.new()
}

/// The membrane at a hole, if any.
pub fn get(membranes: Membranes, hole: List(Int)) -> Option(Membrane) {
  case dict.get(membranes, hole) {
    Ok(found) -> Some(found)
    Error(Nil) -> None
  }
}

/// Attach (or replace) the membrane at a hole.
pub fn attach(
  membranes: Membranes,
  hole: List(Int),
  membrane: Membrane,
) -> Membranes {
  dict.insert(membranes, hole, membrane)
}

/// Undo of a membrane fill: the membrane (body + verdict — ONE state pair)
/// leaves with the hole's record. The document never moved — the hole kept its
/// `Vacant` and its expected type — so this restores the state pair exactly
/// (review B2, consequence 3; P7 is V6's full history).
pub fn detach(membranes: Membranes, hole: List(Int)) -> Membranes {
  dict.delete(membranes, hole)
}

/// True when the verdict accepts the body (the fill goes into the document and
/// no membrane is created).
pub fn is_fit(membrane: Membrane) -> Bool {
  case membrane.verdict {
    Fits -> True
    _ -> False
  }
}

/// The error text that lives AT the hole — never "the program is ill-typed"
/// (I3). A fit renders as the fill's acceptance.
pub fn render(membrane: Membrane) -> String {
  case membrane.verdict {
    Fits -> "fills the hole"
    Mismatch(supplied, required) ->
      "type error at hole: supplied "
      <> supplied
      <> ", hole requires "
      <> required
    Rejected(reason) -> "rejected at hole: " <> reason
  }
}

// ---------------------------------------------------------------------------
// classifyMembrane — the one named function (§6, §7.3, review B2)
// ---------------------------------------------------------------------------

/// Classify a fill: run the ONE checker over the document with `body` filled
/// into the hole at `path`, and read the diagnostic the fill introduced. The
/// unfilled document's non-Todo reports are the baseline; the fill introduced
/// a diagnostic when the count grows over it. The verdict names the mismatch
/// at the hole (what was supplied, what the position required) or renders the
/// checker's own reason for any other introduced diagnostic.
///
/// Refusals are total: a path that names no hole (`NotAHole`) or a document the
/// pure context cannot resolve (`Lookup` — an import) refuse, and the caller
/// decides. Nothing is classified halfway.
pub fn classify(
  doc: ir.Node(Nil),
  hole: List(Int),
  body: ir.Node(Nil),
) -> Result(Membrane, ClassifyError) {
  use baseline <- result.try(non_todo_reports(doc))
  use filled <- result.try(
    document.fill(doc, hole, body) |> result.map_error(NotAHole),
  )
  use reports <- result.try(non_todo_reports(filled))
  case list.length(reports) > list.length(baseline) {
    True -> Ok(Membrane(body: body, verdict: verdict_of(reports)))
    False -> Ok(Membrane(body: body, verdict: Fits))
  }
}

/// The verdict of an introduced diagnostic: the first type mismatch (the error
/// names the mismatch), else the first non-Todo reason in the checker's own
/// text.
fn verdict_of(reports: List(error.Reason)) -> Verdict {
  case first_mismatch(reports) {
    Some(#(supplied, required)) ->
      Mismatch(
        supplied: debug.render_type(supplied),
        required: debug.render_type(required),
      )
    None ->
      case reports {
        [reason, ..] -> Rejected(reason: debug.render_reason(reason))
        [] -> Fits
      }
  }
}

fn first_mismatch(
  reports: List(error.Reason),
) -> Option(#(binding.Mono, binding.Mono)) {
  case reports {
    [] -> None
    [report, ..rest] ->
      case report {
        error.TypeMismatch(supplied, required) -> Some(#(supplied, required))
        _ -> first_mismatch(rest)
      }
  }
}

/// The non-Todo reports of a document under the ONE checker. A `Todo` report
/// IS the document's hole (the holes precedent: classify splits Todo from
/// errors), so it is not a diagnostic of the fill. A document the pure context
/// cannot resolve stops at the `Lookup` — the same boundary the expect map
/// records, the host's concern to resolve.
fn non_todo_reports(
  doc: ir.Node(Nil),
) -> Result(List(error.Reason), ClassifyError) {
  case infer.check(infer.pure(), doc) {
    infer.Done(analysis) ->
      Ok(
        list.filter_map(infer.all_reports(analysis), fn(report) {
          case report.reason {
            error.Todo -> Error(Nil)
            other -> Ok(other)
          }
        }),
      )
    infer.Lookup(reference: reference, resume: _) -> Error(Lookup(reference))
  }
}
