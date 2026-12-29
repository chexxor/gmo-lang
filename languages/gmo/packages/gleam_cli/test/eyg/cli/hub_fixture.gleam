// The offline hub fixture for the guide tests.
//
// A fence that names `@standard` resolves it through the lookup ladder:
// lockfile (none in the test config) -> records registry (none) -> hub pull.
// The hub client performs its HTTP through `system.fetch`, and the loam
// sandbox gives a test an injectable network (`sandbox.with_network`), so
// the fixture answers two routes from the repository's own standard package
// and `@standard` resolves without a network:
//
//   GET /packages/pull?since=N   the first page carries the release entry,
//                                later pages are empty - which is what ends
//                                the pull (an entry page would re-arm it);
//   GET /modules/<cid>           the module tree. The client recomputes the
//                                CID from the bytes it parses and compares,
//                                so the body must be the tree the advertised
//                                CID names.
//
// The payload is built with the publisher's own encoders, so the substrate
// encoding inside the JSON string is never hand-written.

import eyg/cli/helpers
import eyg/hub/publisher
import eyg/ir/dag_json
import gleam/bit_array
import gleam/http/request.{type Request}
import gleam/http/response
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import midas/effect
import multiformats/cid/v1
import simplifile
import untethered/ledger/schema as lschema

/// The repository's standard package - the tree the fixture serves as
/// `@standard`.
const standard_path = "../../../../eyg_packages/standard/index.eyg.json"

/// The two bodies the fixture serves, and the CID they answer for.
pub type Fixture {
  Fixture(
    /// The module tree, as the hub serves it at /modules/<cid>.
    body: String,
    /// The CID the pull advertises and the client recomputes.
    cid: v1.Cid,
    /// The first pull page: one release entry for `standard`.
    pull: String,
  )
}

/// Build the fixture from the repository's standard tree.
pub fn standard() -> Fixture {
  let assert Ok(text) = simplifile.read(standard_path)
  let assert Ok(node) = json.parse(from: text, using: dag_json.decoder(Nil))
  let cid = helpers.cid_from_tree(node)
  // The signatory is any CID the decoder accepts: nothing on the pull path
  // verifies it, and the fixture is not a publishing tool.
  let entry = publisher.first(cid, "fixture-key", "standard", cid)
  let payload = json.to_string(publisher.encode(entry))
  let wire =
    lschema.ArchivedEntry(
      cursor: 1,
      cid:,
      payload:,
      entity: cid,
      sequence: 1,
      previous: None,
      type_: "release",
    )
  let pull = json.to_string(lschema.entries_response_encode([wire]))
  Fixture(body: text, cid:, pull:)
}

/// Answer the fixture's two routes; anything else is a 404. Each request
/// path is recorded in the accumulator, so a test can assert which routes
/// were actually hit.
pub fn network(
  fixture: Fixture,
  request: Request(BitArray),
  log: List(String),
) -> #(Result(response.Response(BitArray), effect.FetchError), List(String)) {
  let answer = case request.path {
    "/packages/pull" ->
      case since(request) {
        0 -> answered(200, fixture.pull)
        _ -> answered(200, "{\"entries\":[]}")
      }
    "/modules/" <> requested ->
      case requested == v1.to_string(fixture.cid) {
        True -> answered(200, fixture.body)
        False -> answered(404, "")
      }
    _ -> answered(404, "")
  }
  #(answer, [request.path, ..log])
}

fn answered(
  status: Int,
  body: String,
) -> Result(response.Response(BitArray), effect.FetchError) {
  Ok(response.new(status) |> response.set_body(bit_array.from_string(body)))
}

/// The pull's `since` parameter: 0 on the first pull (the query is empty -
/// the defaults are left out), the last entry's cursor after that. A page
/// after the fixture's single entry is empty, which is what ends the pull.
fn since(request: Request(BitArray)) -> Int {
  case request.query {
    Some(query) ->
      query
      |> string.split("&")
      |> list.filter_map(fn(pair) {
        case string.split(pair, "=") {
          ["since", value] ->
            case int.parse(value) {
              Ok(n) -> Ok(n)
              Error(_) -> Error(Nil)
            }
          _ -> Error(Nil)
        }
      })
      |> list.first
      |> result.unwrap(or: 0)
    None -> 0
  }
}
