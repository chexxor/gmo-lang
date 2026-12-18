//// The resolver ladder (M2 chunk b): mirrors in order, then the witness
//// tier, under the taxonomy's one rule - authority failures never fall
//// through; transport failures always do (`loam/ns_errors`).
////
//// The ladder is the resolver's decision core; it does not print, pin or
//// land. A successful lookup returns an Outcome carrying the two signals
//// the caller acts on - `first_contact` for TOFU (the resolver prints the
//// fingerprint and pins it, like SSH), `key_changed` for a rotation the
//// ladder has already validated against the predecessor. The mutations -
//// landing the record's canonical bytes under its CID, pinning the witness
//// - are the caller's, because the caller owns the data directory's
//// lifecycle; the ladder's effect surface is reads and fetches.
////
//// Two anchor tracks climb the ladder (M2 chunk e2): the HTTPS track -
//// git version A - serves the pointer and the record bytes; the DNS
//// track - DoH version A - serves the pointer only, and takes the
//// ladder's HTTPS anchors as its mirrors for the bytes. Both tracks
//// return the same `anchor.Resolved`, and the taxonomy applies to both
//// unchanged: an authority failure from either track stops the ladder.
//// The well-known track (T15) joins the ladder: it serves both under
//// `/.well-known/eyg/`, through the same verification ladder.
////
//// The block the store holds under a record CID is the record's CANONICAL
//// bytes - the CID names the hash of those bytes, and the store refuses
//// anything else. A mirror serves the envelope (the signed evidence); the
//// predecessor fetch tolerates either form, because `decode_record` reads
//// the record fields and the CID check - run over the RECEIVED bytes, so
//// unknown fields stay inside the hashed bytes (spec/ns_format.md's
//// extension rule) - is what binds them to the address.
////
//// The fall-through rule, per class (spec/ns_format.md's taxonomy table):
//// Unauthorized and Stale stop the ladder where they stand - trying another
//// mirror for an authority failure is how a resolver gets hijacked.
//// Transient, Absent and Corrupt move to the next mirror, and after the
//// last mirror - reporting the last class seen - to the witness tier: the
//// last-seen record, if the witness names it and the store carries its
//// bytes. That is what "the resolver works offline-with-cache" means here -
//// not a cache hit in the performance sense, but the witness tier answering
//// when every mirror has fallen through.
////
//// The full transition check: an update is not believed until its
//// predecessor is produced - from the store first, the mirrors second -
//// re-hashed to the CID the witness pinned, and run through
//// `ns.verify_transition`'s five rules. A predecessor that cannot be
//// produced is a hard fail (Unauthorized): the witness exists so this
//// check is possible, and a client that lost the predecessor has lost its
//// witness. The cheap pre-check from memory alone (`seen_problem`) still
//// runs first, because a rollback needs no fetch to see.
////
//// The witness tier re-verifies the name and the CID, not the signatures:
//// a CID check is collision-infeasible - swapping the record content would
//// mean breaking SHA-256 - and the signatures were verified when the record
//// was fetched, with the witness pinning the key. Re-verifying signatures
//// offline would add nothing the CID check does not already guarantee.

import gleam/option.{type Option, None, Some}
import kryptos/eddsa
import loam/anchor
import loam/dns_anchor
import loam/ns
import loam/ns_cache
import loam/ns_errors
import loam/ns_record
import loam/record_store
import loam/system
import loam/well_known
import loam/witness
import multiformats/cid/v1
import ogre/origin

/// Where an answer came from. The caller reports the difference: an answer
/// from a mirror is live, an answer from the witness tier is the last-seen
/// record served because every mirror fell through.
pub type Source {
  FromAnchor
  FromWitness
}

/// What a lookup produced: the record, its CID, where the answer came
/// from, and the two signals - TOFU first contact, and the key-change
/// escalation (validated here; a rotation the ladder could not validate
/// never reaches the caller). The caller lands the record's canonical bytes
/// (`ns_record.canonical` is pure) under the CID and pins the witness
/// (`ns_cache.entry`).
pub type Outcome {
  Outcome(
    record: ns.Record,
    cid: v1.Cid,
    source: Source,
    first_contact: Bool,
    key_changed: Bool,
  )
}

/// The anchor tracks the ladder can climb: the HTTPS track serves pointer
/// and record bytes; the DNS track serves the pointer over DoH and takes
/// the ladder's HTTPS anchors as its mirrors for the bytes; the well-known
/// track serves both under `/.well-known/eyg/` (T15).
pub type Anchor {
  HttpsAnchor(origin.Origin)
  DohAnchor(origin.Origin)
  WellKnownAnchor(origin.Origin)
}

/// Look a name up: the anchors in order, then the witness tier. `keys` are
/// the keyids the client already trusts, with their key material - TOFU is
/// the caller's first-contact rule, and a name whose key the client has
/// never pinned is `KeyMismatch`: the named refusal W2 surfaces, not a
/// pinning event.
pub fn lookup(
  anchors: List(Anchor),
  name: String,
  records: record_store.Store,
  cache: ns_cache.Cache,
  keys: List(#(String, eddsa.PublicKey)),
) -> system.Effect(Result(Outcome, ns_errors.Class)) {
  use seen <- system.then(ns_cache.get(cache, name))
  use attempt <- system.then(try_anchors(anchors, name, keys))
  case attempt {
    Ok(resolved) -> witness(seen, resolved, records, anchors, cache)
    Error(class) -> witness_tier(seen, class, records, name)
  }
}

/// Try the anchors in order. An authority failure stops the ladder where it
/// stands; every other class moves to the next anchor. Exhausting the list
/// reports the LAST class seen - the witness tier needs to know what fell
/// through. With no anchors at all, the name is undiscovered: Absent.
fn try_anchors(
  anchors: List(Anchor),
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
) -> system.Effect(Result(anchor.Resolved, ns_errors.Class)) {
  case anchors {
    [] -> system.Done(Error(ns_errors.Absent))
    [entry, ..rest] ->
      system.then(resolve_entry(entry, anchors, name, keys), fn(result) {
        case result {
          Ok(resolved) -> system.Done(Ok(resolved))
          Error(class) ->
            case ns_errors.authority_failure(class) {
              True -> system.Done(Error(class))
              False ->
                case rest {
                  [] -> system.Done(Error(class))
                  _ -> try_anchors(rest, name, keys)
                }
            }
        }
      })
  }
}

/// One entry, dispatched by track. The DNS track's mirrors are the whole
/// ladder's HTTPS anchors, not just those behind the entry: the mirrors are
/// a property of the ladder, so a DNS entry at the head of the list still
/// sees the HTTPS entries behind it - and any others in the list.
fn resolve_entry(
  entry: Anchor,
  ladder: List(Anchor),
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
) -> system.Effect(Result(anchor.Resolved, ns_errors.Class)) {
  case entry {
    HttpsAnchor(site) -> anchor.resolve(site, name, keys)
    DohAnchor(site) ->
      dns_anchor.resolve(site, name, keys, https_anchors(ladder))
    WellKnownAnchor(site) -> well_known.resolve(site, name, keys)
  }
}

/// The HTTPS anchors in a ladder, in order: the bytes source for every
/// DNS entry. The well-known anchor is NOT one of them: a DNS mirror fetch
/// asks for `/records/<cid>`, and the well-known anchor serves its bytes
/// under its own prefix - `fetch_from_anchors` dispatches there instead.
fn https_anchors(anchors: List(Anchor)) -> List(origin.Origin) {
  case anchors {
    [] -> []
    [HttpsAnchor(site), ..rest] -> [site, ..https_anchors(rest)]
    [DohAnchor(_), ..rest] -> https_anchors(rest)
    [WellKnownAnchor(_), ..rest] -> https_anchors(rest)
  }
}

/// The witness check on a fresh answer: the cheap pre-check from memory
/// first (a rollback needs no fetch to see), then the full transition check
/// against the predecessor. First contact is TOFU: nothing to compare
/// against, nothing wrong.
///
/// The fork shape carries the split-view rule (T18): two validly signed
/// records for the same seq is not a verification failure - it is evidence
/// of a fork. The pair is persisted, named, under `eyg/forks/`, and use of
/// either is still refused until the user chooses: the refusal is the
/// security action, the persistence is the evidence, and the class is Stale
/// whether or not the pair lands.
fn witness(
  seen: Option(ns_cache.Seen),
  resolved: anchor.Resolved,
  records: record_store.Store,
  anchors: List(Anchor),
  cache: ns_cache.Cache,
) -> system.Effect(Result(Outcome, ns_errors.Class)) {
  case ns_cache.seen_problem(seen, resolved.record, resolved.cid), seen {
    Some(ns.Fork), Some(pinned) -> {
      use _persisted <- system.then(persist_fork(
        cache,
        witness.SplitView(
          name: resolved.record.name,
          first: pinned.record_cid,
          second: resolved.cid,
          seq: resolved.record.seq,
        ),
      ))
      system.Done(Error(ns_errors.Stale(Some(ns_errors.Fork))))
    }
    Some(ns.SeqRegression), Some(s) ->
      // The seen record and the offered record are both in hand: the
      // refusal names what moved backwards, not just the family.
      system.Done(
        Error(
          ns_errors.Stale(
            Some(ns_errors.Rollback(seen: s.seq, offered: resolved.record.seq)),
          ),
        ),
      )
    Some(problem), _ -> system.Done(Error(ns_errors.classify(problem)))
    None, _ ->
      case seen {
        None ->
          system.Done(
            Ok(Outcome(
              record: resolved.record,
              cid: resolved.cid,
              source: FromAnchor,
              first_contact: True,
              key_changed: False,
            )),
          )
        Some(pinned) ->
          system.then(fetch_predecessor(pinned, records, anchors), fn(found) {
            case found {
              Error(class) -> system.Done(Error(class))
              Ok(old_bytes) -> transition(pinned, old_bytes, resolved)
            }
          })
      }
  }
}

/// Best-effort persistence of the split-view pair: the fork is refused
/// whether or not the pair lands (the class is Stale either way), so a
/// write failure is swallowed rather than turned into a different error -
/// the refusal is the security action, the persistence is the evidence, and
/// a resolver that cannot write is not more secure for crashing here.
fn persist_fork(
  cache: ns_cache.Cache,
  view: witness.SplitView,
) -> system.Effect(Nil) {
  use persisted <- system.then(witness.put_split_view(
    witness.forks_beside(cache.directory),
    view,
  ))
  case persisted {
    Ok(Nil) -> system.Done(Nil)
    Error(_) -> system.Done(Nil)
  }
}

/// The predecessor's bytes: the store first - the caller landed the
/// canonical bytes when the predecessor was resolved - then the mirrors,
/// which serve the envelope. A missing block is not corruption: it moves
/// on. Corruption is a hard fail: a poisoned store is never folded into a
/// miss and served over.
fn fetch_predecessor(
  pinned: ns_cache.Seen,
  records: record_store.Store,
  anchors: List(Anchor),
) -> system.Effect(Result(BitArray, ns_errors.Class)) {
  use contents <- system.then(record_store.get(records, pinned.record_cid))
  case contents {
    record_store.Found(bytes) -> system.Done(Ok(bytes))
    record_store.Corrupt(_) -> system.Done(Error(ns_errors.Unauthorized))
    record_store.Missing ->
      system.then(fetch_from_anchors(anchors, pinned.record_cid), fn(fetched) {
        case fetched {
          Ok(bytes) -> system.Done(Ok(bytes))
          // Fail closed: the witness exists so this check is possible, and
          // a predecessor that cannot be produced from anywhere is a
          // security event, not an absence.
          Error(_) -> system.Done(Error(ns_errors.Unauthorized))
        }
      })
  }
}

fn fetch_from_anchors(
  anchors: List(Anchor),
  cid: v1.Cid,
) -> system.Effect(Result(BitArray, ns_errors.Class)) {
  case anchors {
    [] -> system.Done(Error(ns_errors.Absent))
    [HttpsAnchor(site), ..rest] ->
      system.then(anchor.fetch_record(site, cid), fn(result) {
        case result {
          Ok(bytes) -> system.Done(Ok(bytes))
          Error(_) -> fetch_from_anchors(rest, cid)
        }
      })
    // The DNS track serves the pointer only, never the record bytes: a
    // DNS entry is skipped here rather than asked for bytes it does not
    // serve.
    [DohAnchor(_), ..rest] -> fetch_from_anchors(rest, cid)
    // The well-known track serves record bytes under its own prefix.
    [WellKnownAnchor(site), ..rest] ->
      system.then(well_known.fetch_record(site, cid), fn(result) {
        case result {
          Ok(bytes) -> system.Done(Ok(bytes))
          Error(_) -> fetch_from_anchors(rest, cid)
        }
      })
  }
}

/// The full transition check: the predecessor's bytes must decode, re-hash
/// to the CID the witness pinned, and the new record must be a legitimate
/// successor. The key change is a signal, not a failure - the ladder
/// reports it having validated it here; an unannounced key change is
/// `ns.KeyChangeWithoutCommitment`, which classifies to Unauthorized.
fn transition(
  pinned: ns_cache.Seen,
  old_bytes: BitArray,
  resolved: anchor.Resolved,
) -> system.Effect(Result(Outcome, ns_errors.Class)) {
  case ns_record.decode_record(old_bytes) {
    Error(_) -> system.Done(Error(ns_errors.Unauthorized))
    Ok(old) ->
      case ns_record.signed_record_bytes(old_bytes) {
        Error(_) -> system.Done(Error(ns_errors.Unauthorized))
        Ok(signed) ->
          system.then(ns_record.cid_of_canonical_bytes(signed), fn(computed) {
            case computed {
              Error(_) -> system.Done(Error(ns_errors.Unauthorized))
              Ok(old_cid) ->
                case v1.to_string(old_cid) == v1.to_string(pinned.record_cid) {
                  False -> system.Done(Error(ns_errors.Unauthorized))
                  True ->
                    case
                      ns.verify_transition(
                        old,
                        pinned.record_cid,
                        resolved.record,
                        resolved.cid,
                      )
                    {
                      Error(ns.SeqRegression) ->
                        system.Done(
                          Error(
                            ns_errors.Stale(
                              Some(ns_errors.Rollback(
                                seen: old.seq,
                                offered: resolved.record.seq,
                              )),
                            ),
                          ),
                        )
                      Error(problem) ->
                        system.Done(Error(ns_errors.classify(problem)))
                      Ok(Nil) ->
                        system.Done(
                          Ok(Outcome(
                            record: resolved.record,
                            cid: resolved.cid,
                            source: FromAnchor,
                            first_contact: False,
                            key_changed: ns_cache.key_changed(
                              pinned,
                              resolved.record,
                            ),
                          )),
                        )
                    }
                }
            }
          })
      }
  }
}

/// The witness tier: every mirror fell through. The last-seen record
/// answers if the witness names it and the store carries its bytes - the
/// pinned path, with no clock trust: expiry gates names on the lookup path,
/// and the ladder has no clock. The bytes are re-verified by name and CID:
/// a CID check is collision-infeasible, and the signatures were verified at
/// fetch time (see the module doc).
fn witness_tier(
  seen: Option(ns_cache.Seen),
  fell_through: ns_errors.Class,
  records: record_store.Store,
  name: String,
) -> system.Effect(Result(Outcome, ns_errors.Class)) {
  case seen {
    None -> system.Done(Error(fell_through))
    Some(pinned) ->
      system.then(record_store.get(records, pinned.record_cid), fn(contents) {
        case contents {
          record_store.Found(bytes) -> from_witness_bytes(pinned, bytes, name)
          record_store.Corrupt(_) -> system.Done(Error(ns_errors.Unauthorized))
          record_store.Missing -> system.Done(Error(fell_through))
        }
      })
  }
}

fn from_witness_bytes(
  pinned: ns_cache.Seen,
  bytes: BitArray,
  name: String,
) -> system.Effect(Result(Outcome, ns_errors.Class)) {
  case ns_record.decode_record(bytes) {
    Error(_) -> system.Done(Error(ns_errors.Unauthorized))
    Ok(record) ->
      case ns.matches_name(record, name) {
        False -> system.Done(Error(ns_errors.Unauthorized))
        True ->
          case ns_record.signed_record_bytes(bytes) {
            Error(_) -> system.Done(Error(ns_errors.Unauthorized))
            Ok(signed) ->
              system.then(
                ns_record.cid_of_canonical_bytes(signed),
                fn(computed) {
                  case computed {
                    Error(_) -> system.Done(Error(ns_errors.Unauthorized))
                    Ok(cid) ->
                      case
                        v1.to_string(cid) == v1.to_string(pinned.record_cid)
                      {
                        False -> system.Done(Error(ns_errors.Unauthorized))
                        True ->
                          system.Done(
                            Ok(Outcome(
                              record: record,
                              cid: pinned.record_cid,
                              source: FromWitness,
                              first_contact: False,
                              key_changed: False,
                            )),
                          )
                      }
                  }
                },
              )
          }
      }
  }
}
