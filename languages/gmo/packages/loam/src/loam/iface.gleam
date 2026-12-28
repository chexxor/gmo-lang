//// The interface block (M2 chunk d, version B): the roadmap's
//// `{exports, effects, accepts, requires}` with accepts = set membership
//// over signed evidence.
////
//// The subtyping judgment `iface(A) ⊑ iface(B)` was built and measured
//// (spike/iface-subtyping/): row polymorphism makes it fiddly - open rows
//// everywhere, opposite width directions for records and unions, tail
//// policies that diverge per kind - and the roadmap's own threshold says:
//// do not build the judgment. Version B is the operator's pick
//// (M2-escalations.md section 6): `accepts` is the list of prior interface
//// CIDs the publisher re-elaborated dependents against AND tested, each
//// entry certified by a `test/v1` attestation; `eyg upgrade` proposes the
//// newest release whose `accepts` contains the pinned interface AND
//// carries a test attestation for it. Set membership over signed evidence:
//// it demonstrates rather than decides.
////
//// The four slots, and what fills them today:
////
//// - `exports: name -> type-expression CID` - the slot the roadmap names.
////   The IR has no type-expression node (spike inventory item 6), so the
////   type serialization that would fill it does not exist yet; the slot
////   ships empty and the format does not change when the serializer lands.
//// - `effects` - declared effect labels. Review section 6: a declared row
////   is a declaration to be CHECKED against the derived value, warn on
////   mismatch - never the source of truth. This slot is that declaration.
//// - `accepts` - version B's set, one entry per prior interface: the prior
////   interface CID plus the CID of its `test/v1` attestation. The
////   attestation's own format is the attestation container (chunk e); an
////   entry without its attestation cannot exist in the format, which is
////   what makes "carries a test attestation" structural.
//// - `requires` - reserved, empty. What belongs in it is the 9/10
////   reconciliation the operator has not ruled on (response 9's `host[]`
////   in the block vs response 10's DERIVED requirements report beside the
////   record). The slot ships empty per the roadmap's own `requires: []`.
////
//// What this module deliberately does NOT do: it does not sign the block
//// (the record's publisher claim carries accepts when the record split
//// lands - response 9; signing lives there and in the attestation
//// container), it does not verify attestations (that needs the keying
//// answer and the container), and it does not touch `ns.Record` - the
//// record schema is frozen and wiring the block into it rides with the
//// record-split decision.

import gbor
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/string
import loam/cbor
import loam/system
import multiformats/cid/v1

/// The interface block: one per release, content-addressed by its canonical
/// bytes. See the module doc for what fills each slot today.
pub type Iface {
  Iface(
    /// The export names and their type-expression CIDs. Empty until the
    /// type serializer lands (the IR has no type-expression node).
    exports: Dict(String, v1.Cid),
    /// Declared effect labels - a declaration to be checked against the
    /// derived row, never the source of truth (review section 6).
    effects: List(String),
    /// Version B's set: prior interface CIDs, each with its `test/v1`
    /// attestation CID.
    accepts: List(AcceptEntry),
    /// Reserved, empty, until the 9/10 reconciliation is ruled on.
    requires: List(String),
  )
}

/// One prior interface the new release accepts: the prior interface's CID
/// and the CID of the `test/v1` attestation certifying that the publisher
/// re-elaborated dependents against it and tested them. Both halves are
/// structural: an entry is the pair, and a pair without the attestation
/// cannot be written.
pub type AcceptEntry {
  AcceptEntry(iface: v1.Cid, attestation: v1.Cid)
}

/// A release the upgrade rule may choose between: the record's publication
/// counter (monotonic - the chain guarantees it), the version token it
/// names, and the release's interface block.
pub type Candidate {
  Candidate(seq: Int, token: String, block: Iface)
}

/// Why the upgrade rule proposed nothing. `NoAcceptedRelease` is an answer,
/// not a failure: no release's accepts set contains the pinned interface
/// with a test attestation, so the client stays on its pin.
pub type UpgradeProblem {
  NoAcceptedRelease
}

/// The block's canonical bytes: the four slots as a DAG-CBOR map, keys
/// sorted by their encoded bytes (`loam/cbor` does the sorting). The lists
/// are ordered by the constructor, because canonical CBOR does not sort
/// arrays: `effects` and `requires` sort by label (UTF-8 byte order is
/// code-point order, so `string.compare` IS the encoded-bytes order), and
/// `accepts` sorts by the encoded bytes of each entry's canonical map. Two
/// blocks that differ only in list order have the same CID.
pub fn canonical(iface: Iface) -> Result(BitArray, String) {
  use exports <- result.try(exports_to_cbor(iface.exports))
  use accepts <- result.try(accepts_to_cbor(iface.accepts))
  let pairs = [
    #(gbor.CBString("exports"), exports),
    #(gbor.CBString("effects"), string_array(iface.effects)),
    #(gbor.CBString("accepts"), accepts),
    #(gbor.CBString("requires"), string_array(iface.requires)),
  ]
  use map <- result.try(cbor.canonical_map(pairs))
  cbor.to_bit_array(map)
}

/// The block's CID: the SHA-256 of its canonical bytes in a v1 CID with the
/// DAG-CBOR multicodec - the same construction the record CID uses. This
/// CID is what `accepts` entries carry: a prior interface is accepted by
/// the CID of ITS block.
pub fn block_cid(iface: Iface) -> system.Effect(Result(v1.Cid, String)) {
  case canonical(iface) {
    Error(reason) -> system.Done(Error(reason))
    Ok(bytes) -> cbor.cid_of_canonical_bytes(bytes)
  }
}

/// The block's shape rules. A block that fails them is not evidence for
/// anything - the block-side analogue of `ns.validate`:
///
/// - an interface may not be accepted twice (a duplicate entry is a
///   publisher mistake the set should not carry);
/// - effect labels are unique (a label listed twice promises nothing extra
///   and hides a typo's twin);
/// - `requires` carries no rule yet: the slot is reserved until the 9/10
///   reconciliation, and a rule for a slot whose contents are undecided
///   would be a guess.
pub fn check(iface: Iface) -> Result(Nil, String) {
  case find_duplicate(list.map(iface.accepts, fn(entry) { entry.iface })) {
    Error(duplicate) ->
      Error("the block accepts " <> v1.to_string(duplicate) <> " twice")
    Ok(Nil) ->
      case find_duplicate(iface.effects) {
        Error(duplicate) ->
          Error("the effect label " <> duplicate <> " is listed twice")
        Ok(Nil) -> Ok(Nil)
      }
  }
}

/// Decode the block's canonical bytes. All four slots are required: the
/// block's shape is the roadmap's four fields, and a document missing one
/// of them is not the format. The decoded `accepts` come back in canonical
/// (sorted) order, which is the order the CID names.
pub fn decode(bytes: BitArray) -> Result(Iface, String) {
  use value <- result.try(cbor.decode(bytes))
  use map <- result.try(cbor.as_map(value))
  use exports <- result.try(exports_from_map(map))
  use effects <- result.try(labels_from_map(map, "effects"))
  use accepts <- result.try(accepts_from_map(map))
  use requires <- result.try(labels_from_map(map, "requires"))
  Ok(Iface(
    exports: exports,
    effects: effects,
    accepts: accepts,
    requires: requires,
  ))
}

/// Does the block accept the given prior interface? Set membership - the
/// whole of version B's compatibility check. The entry's attestation is
/// structural: an entry IS the pair, so membership means "accepted AND
/// carries a test attestation". Whether the attestation itself verifies is
/// the container's job (chunk e), not this predicate's.
pub fn accepts_iface(iface: Iface, target: v1.Cid) -> Bool {
  list.any(iface.accepts, fn(entry) { entry.iface == target })
}

/// The upgrade rule (version B): among the candidates, propose the newest
/// release whose `accepts` contains the pinned interface. "Newest" is the
/// record's publication counter - monotonic by the chain rules, so the
/// ordering is the chain's guarantee, not this rule's. A tie on seq is a
/// fork the chain refuses upstream (`ns.verify_transition`), so the token
/// breaks it only to keep the rule deterministic; two candidates at the
/// same seq are a bug upstream, not a choice here.
pub fn choose(
  candidates: List(Candidate),
  pinned: v1.Cid,
) -> Result(Candidate, UpgradeProblem) {
  candidates
  |> list.filter(fn(candidate) { accepts_iface(candidate.block, pinned) })
  |> list.sort(newest_first)
  |> list.first()
  |> result.map_error(fn(_) { NoAcceptedRelease })
}

// -- ordering ---------------------------------------------------------------

fn newest_first(a: Candidate, b: Candidate) -> order.Order {
  case int.compare(a.seq, b.seq) {
    order.Eq -> string.compare(a.token, b.token)
    order.Gt -> order.Lt
    order.Lt -> order.Gt
  }
}

// -- shape rules ------------------------------------------------------------

fn find_duplicate(a: List(a)) -> Result(Nil, a) {
  case a {
    [] -> Ok(Nil)
    [first, ..rest] ->
      case list.contains(rest, first) {
        True -> Error(first)
        False -> find_duplicate(rest)
      }
  }
}

// -- encoding ---------------------------------------------------------------

fn string_array(labels: List(String)) -> gbor.CBOR {
  gbor.CBArray(
    labels
    |> list.sort(string.compare)
    |> list.map(gbor.CBString),
  )
}

fn exports_to_cbor(exports: Dict(String, v1.Cid)) -> Result(gbor.CBOR, String) {
  exports
  |> dict.to_list()
  |> list.map(fn(entry) { #(gbor.CBString(entry.0), cbor.cid_to_cbor(entry.1)) })
  |> cbor.canonical_map()
}

fn entry_to_cbor(entry: AcceptEntry) -> Result(gbor.CBOR, String) {
  cbor.canonical_map([
    #(gbor.CBString("attestation"), cbor.cid_to_cbor(entry.attestation)),
    #(gbor.CBString("iface"), cbor.cid_to_cbor(entry.iface)),
  ])
}

/// The accepts array: each entry is its canonical map, and the array is
/// ordered by the encoded bytes of those maps - two blocks that list the
/// same accepted interfaces in a different order hash to the same CID.
fn accepts_to_cbor(accepts: List(AcceptEntry)) -> Result(gbor.CBOR, String) {
  use pairs <- result.try(
    list.try_map(accepts, fn(entry) {
      use value <- result.try(entry_to_cbor(entry))
      use encoded <- result.try(cbor.to_bit_array(value))
      Ok(#(encoded, value))
    }),
  )
  Ok(gbor.CBArray(
    pairs
    |> list.sort(fn(a, b) { bit_array.compare(a.0, b.0) })
    |> list.map(fn(pair) { pair.1 }),
  ))
}

// -- decoding ---------------------------------------------------------------

fn exports_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(Dict(String, v1.Cid), String) {
  use value <- result.try(cbor.field(map, "exports"))
  use pairs <- result.try(cbor.as_map_value(value))
  list.try_map(pairs, fn(entry) {
    case entry {
      #(gbor.CBString(name), link) ->
        result.map(cbor.cbor_to_cid(link), fn(cid) { #(name, cid) })
      _ -> Error("an export name is not a string")
    }
  })
  |> result.map(dict.from_list)
}

fn labels_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(List(String), String) {
  use value <- result.try(cbor.field(map, name))
  case value {
    gbor.CBArray(entries) ->
      list.try_map(entries, fn(entry) {
        case entry {
          gbor.CBString(label) -> Ok(label)
          _ -> Error("an entry of " <> name <> " is not a string")
        }
      })
    _ -> Error("the field " <> name <> " is not an array")
  }
}

fn accepts_from_map(
  map: List(#(gbor.CBOR, gbor.CBOR)),
) -> Result(List(AcceptEntry), String) {
  use value <- result.try(cbor.field(map, "accepts"))
  case value {
    gbor.CBArray(entries) ->
      list.try_map(entries, fn(entry) {
        use pairs <- result.try(cbor.as_map_value(entry))
        use iface <- result.try(cid_field(pairs, "iface"))
        use attestation <- result.try(cid_field(pairs, "attestation"))
        Ok(AcceptEntry(iface: iface, attestation: attestation))
      })
    _ -> Error("the accepts field is not an array")
  }
}

fn cid_field(
  pairs: List(#(gbor.CBOR, gbor.CBOR)),
  name: String,
) -> Result(v1.Cid, String) {
  use value <- result.try(cbor.field(pairs, name))
  cbor.cbor_to_cid(value)
}
