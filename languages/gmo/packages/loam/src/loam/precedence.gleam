//// Anchor precedence and the conflict refusal (T15, goal mxqo8w4m-t3rqqt,
//// 2026-12-16; roadmap resolutions 7, 8 and 10).
////
//// The precedence rule, per spec/ns_format.md ("Anchor precedence") and
//// the rough-cases layer: DNS TXT > `.well-known` > the record's own
//// gateway list, and **two kinds disagreeing is a refusal, not a tie to
//// break** - show both, stop.
////
//// What is NOT here: the gateway list. Resolution 7 made it a phase-2
//// carriage ladder, never a discovery input - "the list is carriage, not
//// evidence" - so it never enters this decision at all. The record's
//// gateways decide where bytes come FROM once the record is in hand; they
//// never decide what is true. The only two discovery tracks left are the
//// DNS TXT track and the well-known track, and this module is the rule
//// between them.
////
//// The refusal is the authority failure resolution 8 names: two kinds
//// claiming different bindings for one name is `binding-conflict` -
//// Unauthorized, hard, no fall-through, both bindings shown. A client that
//// cannot tell which authority speaks for the name has no answer to give,
//// and guessing by track order would be the tie-break the rule refuses.
////
//// Agreement is structural: the two tracks serve the SAME pointer format
//// (`anchor.Pointer`, {rec, key}), so "agree" is pointer equality - the
//// same CID and the same key, spelled once. The DNS track's verdict layer
//// already collapses duplicates within one zone; this module decides
//// BETWEEN zones of kinds.
//// precedence is the rule for the tracks that speak of a domain, not of a
//// configured origin.

import gleam/list
import gleam/option.{None, Some}
import loam/anchor

/// The discovery tracks this rule ranks. The git track is not here: a pin
/// names its own locator and the pin's ceremony is the authority decision;
pub type Kind {
  /// The DNS TXT track at `_eyg.<name>`.
  DnsTxt
  /// The well-known track at `/.well-known/eyg/<name>`.
  WellKnown
}

/// What the discovery tracks said about a name.
pub type Verdict {
  /// One binding - or the preferred kind's when the two kinds agree.
  Verdict(pointer: anchor.Pointer, kind: Kind)
  /// The two kinds name different bindings: refuse, show both. The list
  /// carries every distinct binding, DNS first - the display names what
  /// disagrees, never which one wins (nothing wins; the refusal is the
  /// answer).
  Conflict(bindings: List(anchor.Pointer))
  /// No track answered: nothing to prefer, nothing to refuse. The ladder
  /// moves to the next tier (the witness tier, or the named failure).
  Undiscovered
}

/// The precedence decision. Both tracks present: they must agree - the DNS
/// binding is the answer, by precedence, and the agreement is what makes it
/// safe to prefer it. One track present: its binding, by precedence over
/// nothing. Neither: undiscovered.
pub fn decide(
  dns: option.Option(anchor.Pointer),
  well_known: option.Option(anchor.Pointer),
) -> Verdict {
  case dns, well_known {
    Some(dns_pointer), Some(well_known_pointer) ->
      case dns_pointer == well_known_pointer {
        True -> Verdict(pointer: dns_pointer, kind: DnsTxt)
        False -> Conflict(bindings: [dns_pointer, well_known_pointer])
      }
    Some(dns_pointer), None -> Verdict(pointer: dns_pointer, kind: DnsTxt)
    None, Some(well_known_pointer) ->
      Verdict(pointer: well_known_pointer, kind: WellKnown)
    None, None -> Undiscovered
  }
}

/// The conflict's display shape: one line per distinct binding, DNS first
/// - `decide` builds the list in that order, so position one is the kind
/// label. The caller prints both - the refusal is named by showing what
/// disagrees.
pub fn conflict_lines(verdict: Verdict) -> List(String) {
  case verdict {
    Conflict(bindings) ->
      case bindings {
        [dns, well_known] -> [
          "dns-txt: " <> anchor.pointer_to_json(dns),
          "well-known: " <> anchor.pointer_to_json(well_known),
        ]
        _ -> list.map(bindings, fn(binding) { anchor.pointer_to_json(binding) })
      }
    _ -> []
  }
}
