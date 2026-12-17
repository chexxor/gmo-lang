//// The resolver's error taxonomy (M2 chunk b, pure half): the classes the
//// roadmap names (response §7.1) and the record-side mapping into them.
////
//// The rule that shapes the whole taxonomy: **authority failures never fall
//// through; transport failures always do.** An authority failure (bad
//// signature, name mismatch, unknown key, expiry, rollback) is a hard fail -
//// trying another mirror or tier for it is how a resolver gets hijacked. A
//// transport failure (timeout, 5xx, SERVFAIL) moves to the next mirror, then
//// the next tier. The resolver (chunk b) implements the ladder; this module
//// supplies the classes, the record-side mapping, and the one predicate that
//// says which side of the rule a class falls on.

import loam/ns

/// The roadmap's five classes (response §7.1). Each doc comment is the
/// roadmap's own rule - the resolver implements it, it does not re-decide it.
pub type Class {
  /// Timeout, 5xx, SERVFAIL → next mirror, then tier.
  Transient
  /// NXDOMAIN, 404 → next tier if discovery, else fail.
  Absent
  /// Bad signature, name mismatch, unknown key → hard fail, security event,
  /// no fallback.
  Unauthorized
  /// The anchor's record names a key this client has not pinned: the
  /// key-mismatch form of an authority failure. Hard fail, named, and it
  /// never falls through to another anchor or tier - the pin is the
  /// evidence, and a record signed by a different key is not evidence for
  /// this name. W2's `eyg trust` refuses it by name; the ladder stops.
  KeyMismatch
  /// Expired, seq regression, token fork → hard fail.
  Stale
  /// CID mismatch → next mirror, then hard fail.
  Corrupt
}

/// The record-side mapping: every `ns.Problem` the pure rules can raise, and
/// the class it belongs to. The roadmap names some directly (name mismatch →
/// Unauthorized; expired, seq regression, token fork → Stale); the rest are
/// mapped by the rule the taxonomy exists for - authority failures never fall
/// through - and each choice is a test.
pub fn classify(problem: ns.Problem) -> Class {
  case problem {
    ns.NameMismatch -> Unauthorized
    ns.Expired -> Stale
    ns.SeqRegression -> Stale
    ns.TokenFork(_) -> Stale
    // A fork is a fork whether it shows at the same seq or in a token.
    ns.Fork -> Stale
    // A broken chain is the fork shape in the prev link - a rollback or an
    // alternative chain wearing a signature - so it lands with the rollback
    // family: hard fail, no fall-through.
    ns.BrokenChain -> Stale
    // An unannounced key change is the detectable form of an unknown key:
    // security event, no fallback.
    ns.KeyChangeWithoutCommitment -> Unauthorized
    // A hostile name - a path walk - is a security event, not a broken
    // mirror.
    ns.BadName(_) -> Unauthorized
    // The anchor's bytes are not a record of this spec, the record is
    // internally inconsistent, or it carries no releases: format failures. A
    // mirror may be broken, so they fall to the next mirror and then hard
    // fail - they are not authority failures, because the authority signed
    // nothing wrong; the bytes simply are not a record.
    ns.WrongSpec(_) -> Corrupt
    // The carriage ladder is an ns/2 field: an ns/1 record claiming one is
    // the same format failure - the bytes are not a record of this spec.
    ns.GatewaysNeedNs2 -> Corrupt
    // The domain field is an ns/2 field: the same format failure for the
    // same reason.
    ns.DomainNeedNs2 -> Corrupt
    // A hostile domain shape - a path walk in domain clothing - is the same
    // security event as a hostile name: hard fail, no fallback.
    ns.BadDomain(_) -> Unauthorized
    // The bidirectional binding failed: the record names a domain whose
    // anchor does not name this record and its live key. One direction is a
    // claim, two is a proof, and the claim is false - an authority failure,
    // no fall-through (spec/ns_format.md, ns/2 `domain`).
    ns.DomainNotBound(_) -> Unauthorized
    ns.LatestUnknown(_) -> Corrupt
    ns.NoReleases -> Corrupt
  }
}

/// The rule that shapes the ladder: authority failures never fall through.
/// Unauthorized and Stale are authority failures; the resolver must hard-fail
/// on them instead of trying another mirror or tier. Transient, Absent and
/// Corrupt fall through per their class rules (mirrors first, then tiers -
/// the resolver implements the ladder).
pub fn authority_failure(class: Class) -> Bool {
  case class {
    Unauthorized -> True
    KeyMismatch -> True
    Stale -> True
    Transient -> False
    Absent -> False
    Corrupt -> False
  }
}
