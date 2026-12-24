//// The checker's errors in the shared diagnostic shape.
////
//// The checker already blames a node - `contextual.blame` moves a type mismatch
//// to the argument or the callee - and reports it with the context of that node,
//// so the position, the reason and what each unresolved type is called all
//// travel together. This module is where that report becomes the container the
//// CLI carries, with the words the checker's own vocabulary supplies. It also
//// builds the one message no stage raised from a reason: the run-time
//// "produced nothing" info (`produced_nothing`).

import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/type_/binding/debug
import eyg/analysis/type_/binding/error
import eyg/cli/internal/source_map
import eyg/compiler/capability
import eyg/parser/diagnostic
import gleam/list
import gleam/option.{type Option, None, Some}
import loam/store
import loam/system
import multiformats/cid/v1
import touch_grass/source

/// Every error of a checked program, each pointing at the node the checker
/// blamed. `cwd` shapes the label the reader would type for that file.
pub fn from_analysis(
  reports: List(infer.Report(source.Location)),
  cwd: String,
) -> List(diagnostic.Diagnostic) {
  list.map(reports, fn(report) { diagnostic_for(report, cwd) })
}

fn diagnostic_for(
  report: infer.Report(source.Location),
  cwd: String,
) -> diagnostic.Diagnostic {
  diagnostic.Diagnostic(
    stage: diagnostic.Check,
    severity: diagnostic.Error,
    message: debug.render_reason_at(report.reason, report.context),
    cause: None,
    hint: Some(debug.hint_at(report.reason, report.context)),
    sites: report_sites(report, cwd),
  )
}

/// `from_analysis`, with a store behind it: a primary site read from
/// IR JSON for a `Content(cid)` module - the annotation shape a
/// store block carries - is upgraded to a caret when the store holds
/// an `eyg/source/1` and an `eyg/sourcemap/1` for that CID and the
/// map keys the report's occurrence address. Absent either block,
/// or an unkeyed address, the diagnostic is exactly `from_analysis`'s:
/// the caller renders as it did before the tenant existed.
///
/// Frame sites keep their `NoText` shape: a frame's origin location
/// carries no occurrence address, so there is nothing to key on.
pub fn from_analysis_enriched(
  reports: List(infer.Report(source.Location)),
  cwd: String,
  content_store: store.Store,
) -> system.Effect(List(diagnostic.Diagnostic)) {
  enrich_all(reports, cwd, content_store, [])
}

fn enrich_all(
  reports: List(infer.Report(source.Location)),
  cwd: String,
  content_store: store.Store,
  acc: List(diagnostic.Diagnostic),
) -> system.Effect(List(diagnostic.Diagnostic)) {
  case reports {
    [] -> system.Done(list.reverse(acc))
    [report, ..rest] -> {
      use enriched <- system.then(enrich_report(report, cwd, content_store))
      enrich_all(rest, cwd, content_store, [enriched, ..acc])
    }
  }
}

fn enrich_report(
  report: infer.Report(source.Location),
  cwd: String,
  content_store: store.Store,
) -> system.Effect(diagnostic.Diagnostic) {
  let base = diagnostic_for(report, cwd)
  case primary_site(base) {
    Some(site) if site.mapping == diagnostic.NoText ->
      case content_cid(report.node) {
        Some(cid) ->
          upgrade_primary(base, site, cid, report.address, content_store)
        None -> system.Done(base)
      }
    _ -> system.Done(base)
  }
}

fn primary_site(diagnostic: diagnostic.Diagnostic) -> Option(diagnostic.Site) {
  list.find(diagnostic.sites, fn(site) { site.role == diagnostic.Primary })
  |> option_from_result
}

fn option_from_result(result: Result(a, Nil)) -> Option(a) {
  case result {
    Ok(value) -> Some(value)
    Error(_) -> None
  }
}

fn content_cid(location: source.Location) -> Option(v1.Cid) {
  case location {
    source.Location(source.Content(cid), _) -> Some(cid)
    _ -> None
  }
}

fn upgrade_primary(
  base: diagnostic.Diagnostic,
  site: diagnostic.Site,
  cid: v1.Cid,
  address: List(String),
  content_store: store.Store,
) -> system.Effect(diagnostic.Diagnostic) {
  use map <- system.then(source_map.lookup(content_store, cid))
  case map {
    None -> system.Done(base)
    Some(map) -> {
      use text <- system.then(source_map.lookup_source(content_store, cid))
      case text {
        None -> system.Done(base)
        Some(text) ->
          case source_map.find_entry(map, address) {
            None -> system.Done(base)
            Some(entry) ->
              system.Done(
                diagnostic.Diagnostic(
                  ..base,
                  sites: list.map(base.sites, fn(other) {
                    case other.role {
                      diagnostic.Primary ->
                        diagnostic.Site(
                          role: diagnostic.Primary,
                          label: site.label,
                          code: text,
                          span: #(entry.offset, entry.offset + entry.length),
                          mapping: diagnostic.Text,
                          detail: site.detail,
                        )
                      _ -> other
                    }
                  }),
                ),
              )
          }
      }
    }
  }
}

/// The caret's site, plus a frame when a mismatch says where its requirement
/// came from. Only a type mismatch has an origin worth showing: every other
/// reason is about one node, and a frame for it would point the reader at a
/// construct they have not been told is involved.
fn report_sites(
  report: infer.Report(source.Location),
  cwd: String,
) -> List(diagnostic.Site) {
  let primary = source_site(report.node, cwd)
  case report.origin, report.reason {
    Some(infer.Origin(node: location, by: _)),
      error.TypeMismatch(supplied:, required:)
    -> [
      primary,
      site_at(
        diagnostic.Frame,
        Some(debug.frame_detail(supplied, required, report.context)),
        location,
        cwd,
      ),
    ]
    _, _ -> [primary]
  }
}

/// A checker reason with no source position attached: the editor analyses a
/// block into node paths rather than spans, so it has the reason and nothing
/// to point at. The message is still the checker's own vocabulary.
pub fn from_reason(reason: error.Reason) -> diagnostic.Diagnostic {
  diagnostic.Diagnostic(
    stage: diagnostic.Check,
    severity: diagnostic.Error,
    message: debug.render_reason(reason),
    cause: None,
    hint: Some(debug.hint(reason)),
    sites: [
      diagnostic.Site(
        role: diagnostic.Primary,
        label: "",
        code: "",
        span: #(0, 0),
        mapping: diagnostic.NoPosition,
        detail: None,
      ),
    ],
  )
}

/// What the compiler refuses to compile, each pointing at the construct the
/// reader has to change. The words are the compiler's own
/// (`capability.render_reason`); only the shape is shared.
///
/// This runs on the parsed tree, before `compiler.to_js` erases the meta for
/// codegen, which is the only way the position the reader typed survives into
/// the report.
pub fn from_capability(
  findings: List(#(source.Location, capability.Reason)),
  cwd: String,
) -> List(diagnostic.Diagnostic) {
  list.map(findings, fn(finding) {
    let #(location, reason) = finding
    diagnostic.Diagnostic(
      stage: diagnostic.Compile,
      severity: diagnostic.Error,
      message: capability.render_reason(reason),
      cause: None,
      hint: Some(capability.hint(reason)),
      sites: [source_site(location, cwd)],
    )
  })
}

fn source_site(location: source.Location, cwd: String) -> diagnostic.Site {
  site_at(diagnostic.Primary, None, location, cwd)
}

/// A program that ran to completion without performing an effect of its own.
///
/// Exiting 0 here is silent success: nothing tells the reader a program that
/// did nothing apart from one that was compiled down to nothing (corpus `C7`,
/// `E3`, bottleneck `bn15`). The message is info, not even a warning - nothing
/// went wrong and nothing needs attention, the reader just deserves to know -
/// and `eyg run` exits non-zero so a script can notice.
/// There is no site: the program has no position to blame; it ran, to the end,
/// and did nothing observable.
pub fn produced_nothing() -> diagnostic.Diagnostic {
  diagnostic.Diagnostic(
    stage: diagnostic.Run,
    severity: diagnostic.Info,
    message: "the program produced nothing",
    cause: None,
    hint: Some(
      "the program performed no effect, so it had nothing to show - print a value with perform StandardOut, or perform another effect",
    ),
    sites: [],
  )
}

fn site_at(
  role: diagnostic.Role,
  detail: Option(String),
  location: source.Location,
  cwd: String,
) -> diagnostic.Site {
  let source.Location(origin, content) = location
  let label = source.origin_label(origin, cwd)
  case content {
    source.Text(code:, span:) ->
      diagnostic.Site(
        role:,
        label:,
        code:,
        span:,
        mapping: diagnostic.Text,
        detail:,
      )
    // Read from IR JSON: the node has an origin but no text its span indexes.
    source.Json ->
      diagnostic.Site(
        role:,
        label:,
        code: "",
        span: #(0, 0),
        mapping: diagnostic.NoText,
        detail:,
      )
  }
}
