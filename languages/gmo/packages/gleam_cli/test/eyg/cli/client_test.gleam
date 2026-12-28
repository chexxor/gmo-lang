import eyg/cli/helpers
import eyg/cli/internal/client
import eyg/ir/dag_json
import gleam/bit_array
import gleam/dict
import gleam/http/request.{type Request}
import gleam/http/response
import gleam/string
import kryptos/eddsa
import loam/sandbox
import midas/effect
import multiformats/cid/v1
import ogre/origin
import touch_grass/source
import untethered/keypair

// The M1 verify command lives here: the same CID fetched from two hosts
// succeeds. A CID names content, not a server, so any origin that serves the
// bytes may answer - and the fetch verifies the CID on the way in, so a host
// cannot substitute a different module by accident or design.

fn primary() {
  origin.https("primary.test")
}

fn mirror() {
  origin.https("mirror.test")
}

/// The dependency module and its three faces: the tree, its CID's string, and
/// the JSON the hub serves for it.
fn dep_fixture() {
  let assert Ok(node) = source.parse("\"hi\"", source.Inline)
  let cid = helpers.cid_from_tree(node)
  #(cid, v1.to_string(cid), dag_json.to_string(node))
}

/// A network that answers each host with the status and body it was given;
/// an unknown host is a 404.
fn network(
  served: dict.Dict(String, #(Int, String)),
  request: Request(BitArray),
  acc,
) -> #(Result(response.Response(BitArray), effect.FetchError), acc) {
  case dict.get(served, request.host) {
    Ok(#(status, body)) -> #(
      Ok(response.new(status) |> response.set_body(bit_array.from_string(body))),
      acc,
    )
    Error(Nil) -> #(
      Ok(response.new(404) |> response.set_body(bit_array.from_string(""))),
      acc,
    )
  }
}

pub fn get_module_from_the_primary_test() {
  let #(cid, _cid_text, body) = dep_fixture()
  let served =
    dict.from_list([
      #("primary.test", #(200, body)),
      #("mirror.test", #(200, body)),
    ])
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_network(
      fn(request, acc) { network(served, request, acc) },
      [],
    )
  let client = client.Client(origin: primary(), mirrors: [mirror()])
  let assert #(sandbox.Returned(result), _) =
    client.get_module(cid, client) |> sandbox.run(sandbox)
  let assert Ok(_) = result
}

pub fn get_module_falls_through_to_a_mirror_test() {
  // The primary does not serve the CID; the mirror does. The fetch succeeds
  // via the fallback - the same CID from two hosts.
  let #(cid, _cid_text, body) = dep_fixture()
  let served = dict.from_list([#("mirror.test", #(200, body))])
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_network(
      fn(request, acc) { network(served, request, acc) },
      [],
    )
  let client = client.Client(origin: primary(), mirrors: [mirror()])
  let assert #(sandbox.Returned(result), _) =
    client.get_module(cid, client) |> sandbox.run(sandbox)
  let assert Ok(_) = result
}

pub fn get_module_names_every_origin_it_tried_test() {
  let #(cid, _cid_text, _body) = dep_fixture()
  // A host nobody asked about: the primary and the mirror both 404.
  let served = dict.from_list([#("elsewhere.test", #(200, "x"))])
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_network(
      fn(request, acc) { network(served, request, acc) },
      [],
    )
  let client = client.Client(origin: primary(), mirrors: [mirror()])
  let assert #(sandbox.Returned(result), _) =
    client.get_module(cid, client) |> sandbox.run(sandbox)
  case result {
    Error(reason) -> {
      // The reasons are listed in the order the origins were tried:
      // primary first, mirror second.
      case string.split(reason, "; ") {
        [primary_entry, mirror_entry] -> {
          assert string.contains(primary_entry, "primary.test")
          assert string.contains(mirror_entry, "mirror.test")
        }
        _ -> panic as "the refusal must name exactly the two origins tried"
      }
    }
    Ok(_) -> panic as "a fetch no origin served must be refused"
  }
}

/// A network that refuses every host before any response exists: the
/// transport is dead. The fetch-error seam of with_network, not the 404 one.
fn dead_network(_request, acc) {
  #(Error(effect.NetworkError("ECONNREFUSED: Unable to connect")), acc)
}

fn dead_origin_sandbox() {
  sandbox.sandbox() |> sandbox.with_network(dead_network, [])
}

fn fresh_keypair() -> keypair.Keypair(eddsa.PrivateKey, eddsa.PublicKey) {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  keypair.Keypair(key_id: "test", private_key:, public_key:)
}

/// F40: `eyg signatory initial` under a dead origin answered "Network
/// Error: ..." with no hub named. The refusal must name the origin it tried.
pub fn initialise_principal_under_a_dead_origin_names_the_origin_test() {
  let sandbox = dead_origin_sandbox()
  let client = client.Client(origin: primary(), mirrors: [])
  let assert #(sandbox.Returned(result), _) =
    client.initialise_principal(fresh_keypair(), client)
    |> sandbox.run(sandbox)
  case result {
    Error(reason) -> {
      assert string.contains(reason, "primary.test")
      assert string.contains(reason, "could not be reached")
    }
    Ok(_) -> panic as "a dead origin must refuse signatory initial"
  }
}

/// The same naming on the signatory pull site: one helper, more than one
/// call site proved.
pub fn pull_principal_under_a_dead_origin_names_the_origin_test() {
  let sandbox = dead_origin_sandbox()
  let client = client.Client(origin: primary(), mirrors: [])
  let assert #(sandbox.Returned(result), _) =
    client.pull_principal(client) |> sandbox.run(sandbox)
  case result {
    Error(reason) -> {
      assert string.contains(reason, "primary.test")
      assert string.contains(reason, "could not be reached")
    }
    Ok(_) -> panic as "a dead origin must refuse the signatory pull"
  }
}
