//// The bidirectional domain binding (T16): the proof that a record's
//// `domain` field is not a claim but a claim met.
////
//// The one security rule the fediverse insists on (AT Proto: "the DID
//// document must claim the handle, and the handle must resolve to the DID
//// identifier" - otherwise "anybody could create handle aliases for
//// third-party accounts"; Mastodon's `alsoKnownAs` is the same lesson):
//// one direction is a claim anyone can make, two directions is a proof.
//// DNS names the key, **and the signed record names the domain**; a record
//// claiming a domain it cannot be found at is not a valid record
//// (spec/ns_format.md, ns/2 `domain`).
////
//// The two directions, and where each lives:
////
//// - the record names the domain: the signed `domain` field
////   (`ns.Record.domain`, ns/2). Signed, chain-verified like every field;
////   its shape is `ns.domain_problem`'s, refused by `ns.record_problem` on
////   every record;
//// - the domain names the key: the domain's anchor pointer
////   (`anchor.Pointer {rec, key}`, spec/ns_format.md "The anchor pointer"
////   - the TXT at `_eyg.<name>` on the DNS track, the blob or ref on the
////   git track) names the record's CID and a live signing key. The anchor
////   ladder already verifies that pointer against the record it serves
////   (`anchor.verify` steps 5-7); what it cannot verify is the direction
////   the record claims, because the ladder serves the name it was asked
////   for, not the domain the record talks about.
////
//// `check` is that missing direction, pure: given a record that names a
//// domain, the CID its canonical bytes hash to, and the anchor pointer the
//// domain publishes, the proof is that the pointer names this record and a
//// key the record vouches for - the active key, or the announced successor
//// (`keys.next`) during an overlap rotation, the same live-key rule the
//// anchor ladder uses. A record that names no domain has nothing to bind:
//// the field is optional until the domain tier exists (decision 11a,
//// option (a)) and passes vacuously.
////
//// **Enforcement is gated (recorded 2026-12-16, decision 11a option (a):
//// schema ships, enforcement follows M1.5).** The resolver does not run
//// `check` yet - there is no qualified/domain name reaching the parser to
//// trigger it, and the fetch of the domain's pointer is resolver work that
//// rides the M1.5 grammar merge. Until then the field is evidence like any
//// other: signed, chain-verified, never trusted alone. Trigger: the first
//// qualified/domain name reaching the parser. When enforcement lands, the
//// wiring point is the resolver's DNS track, after the record is verified
//// and before it is believed: fetch `_eyg.<record.domain>`'s pointer and
//// run `check`; a `DomainNotBound` is Unauthorized - hard fail, no
//// fall-through (the taxonomy, `ns_errors.classify`).
////
//// What this module deliberately does NOT do: it does not fetch anything
//// (the binding is handed to it - pure rules stay testable and the
//// resolver owns the ladder), it does not decide key material (the pointer
//// names a keyid; `verify_envelope` holds the key), and it does not refuse
//// records that name no domain.

import gleam/option.{type Option, None, Some}
import loam/anchor
import loam/ns
import multiformats/cid/v1

/// The bidirectional proof: the record names the domain (its signed
/// `domain` field), and the domain names the key (the anchor pointer the
/// domain publishes names this record's CID and a key the record vouches
/// for - the active key or its announced successor).
///
/// The arguments:
///
/// - `record`: the signed record, shape-verified by the caller
///   (`ns.validate` runs before the resolver believes a record);
/// - `record_cid`: the CID of the record's canonical bytes - the bytes the
///   pointer must name, recomputed over what arrived, never re-derived;
/// - `binding`: the anchor pointer the record's domain publishes
///   (`{rec, key}`).
///
/// The result:
///
/// - a record naming no domain is `Ok` - the field is optional until the
///   domain tier exists, and there is nothing to bind;
/// - a malformed domain is `Error(BadDomain)` - `ns.record_problem` refuses
///   it on every record, and the proof names it too, so a caller that
///   reaches `check` with a malformed domain cannot pass by accident;
/// - a pointer naming a different record is `Error(DomainNotBound)`: the
///   domain's authority points elsewhere, so the record's claim is false -
///   "a record claiming a domain it cannot be found at is not a valid
///   record";
/// - a pointer naming a key the record does not vouch for (not the active
///   key, not the announced successor) is `Error(DomainNotBound)`: the
///   domain names a stranger's key, which is the handle-alias attack in
///   one line;
/// - a pointer naming this record and a vouched key is `Ok`: one direction
///   was a claim, the second direction is the proof.
pub fn check(
  record: ns.Record,
  record_cid: v1.Cid,
  binding: anchor.Pointer,
) -> Result(Nil, ns.Problem) {
  case record.domain {
    None -> Ok(Nil)
    Some(domain) ->
      case ns.domain_problem(domain) {
        Some(reason) -> Error(ns.BadDomain(reason))
        None ->
          case binding.rec == record_cid {
            False ->
              Error(ns.DomainNotBound(
                "the domain's binding names record "
                <> v1.to_string(binding.rec)
                <> ", not "
                <> v1.to_string(record_cid),
              ))
            True ->
              case vouched_key(record, binding.key) {
                False ->
                  Error(ns.DomainNotBound(
                    "the domain's binding names key "
                    <> binding.key
                    <> ", which the record does not vouch for: not its "
                    <> "active key, nor its announced successor",
                  ))
                True -> Ok(Nil)
              }
          }
      }
  }
}

/// The key the binding names is a key the record vouches for: the active
/// signing key, or the successor the record pre-committed to through
/// `keys.next` during an overlap rotation - the same live-key rule the
/// anchor ladder's step 5 uses (`anchor.verify`: "the record's active key,
/// or its announced successor during a rotation").
fn vouched_key(record: ns.Record, key: String) -> Bool {
  key == record.keys.active
  || case record.keys.next {
    Some(next) -> key == next
    None -> False
  }
}

/// The domain a record names, if any - the resolver's hook for the gated
/// enforcement wiring: a record with `Some(domain)` is the one whose
/// domain's pointer the resolver must fetch and hand to `check`. `None`
/// both for "names no domain" and - by the field's optionality - for "the
/// domain tier does not exist yet".
pub fn named_domain(record: ns.Record) -> Option(String) {
  record.domain
}
