//// `eyg cultivar procure <name>`: the user-facing sourcing command.
////
//// Resolve a name from the directory and land it: the local record tier
//// first, the hub after. The module's block is fetched from the client's
//// origins when the store does not carry it, and verified as it lands
//// (`store.put` recomputes the CID), so a block served under the wrong name
//// never enters the store. A later `eyg eval @<name>` resolves offline from
//// the store.
////
//// Nothing is pinned here: `resolve` owns the first-contact pin ceremony and
//// `lock` owns the lockfile. Procure only lands the bytes the name names.

import eyg/cli/internal/config
import eyg/hub/cache
import eyg/hub/client
import eyg/interpreter/simple_debug
import gleam/int
import gleam/option.{None, Some}
import gleam/string
import loam/execute
import loam/ns
import loam/records
import loam/store
import loam/system
import multiformats/cid/v1
import ogre/origin

pub fn execute(
  name: String,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  case ns.name_problem(name) {
    Some(reason) -> system.Done(Error(reason))
    None -> procure(name, config)
  }
}

fn procure(
  name: String,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  let registry = records.open(config.dirs)
  use maybe <- system.then(records.get(registry, name))
  case maybe {
    Some(record) -> landed(name, record.module, "the local record", config)
    None -> {
      let state =
        execute.State(
          config.client.origin,
          cache.empty(),
          store: Some(store.open(config.dirs)),
          records: Some(registry),
          offline: False,
          lock: None,
        )
      // The hub pull resolves the name to the module CID of its latest
      // release; the module itself is not evaluated here - procure lands the
      // bytes, it does not run them.
      use #(result, _) <- system.then(execute.resolve_package_cid(name, state))
      case result {
        Ok(cid) -> landed(name, cid, "the hub", config)
        Error(reason) ->
          system.Done(Error(
            "the cultivar @"
            <> name
            <> " could not be resolved: "
            <> simple_debug.describe(reason),
          ))
      }
    }
  }
}

/// Land the block the name names: the store first, the origins after.
/// `store.put` recomputes the CID from the bytes and refuses a mismatch
/// before writing, so what lands is what the name's record vouched for.
fn landed(
  name: String,
  cid: v1.Cid,
  source: String,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  let the_store = store.open(config.dirs)
  use has <- system.then(store.has(the_store, cid))
  case has {
    True -> report_only(name, cid, source, "already in the store")
    False ->
      fetch_module(cid, [config.client.origin, ..config.client.mirrors], [])
      |> system.then(fn(fetched) {
        case fetched {
          Error(reason) ->
            system.Done(Error(
              "the block "
              <> v1.to_string(cid)
              <> " that @"
              <> name
              <> " names is not in the store and no origin served it: "
              <> reason,
            ))
          Ok(bytes) -> land(name, cid, source, bytes, the_store)
        }
      })
  }
}

fn land(
  name: String,
  cid: v1.Cid,
  source: String,
  bytes: BitArray,
  the_store: store.Store,
) -> system.Effect(Result(Int, String)) {
  use landed <- system.then(store.put(the_store, cid, bytes))
  case landed {
    Error(reason) -> system.Done(Error(reason))
    Ok(Nil) -> report_only(name, cid, source, "landed in the store")
  }
}

fn report_only(
  name: String,
  cid: v1.Cid,
  source: String,
  outcome: String,
) -> system.Effect(Result(Int, String)) {
  use Nil <- system.then(system.stdout(report(name, cid, source, outcome)))
  system.Done(Ok(0))
}

/// The hub's module endpoint, origin then mirrors, in the client's order.
fn fetch_module(
  cid: v1.Cid,
  origins: List(origin.Origin),
  failed: List(String),
) -> system.Effect(Result(BitArray, String)) {
  case origins {
    [] ->
      system.Done(Error(
        "no origin served the module "
        <> v1.to_string(cid)
        <> ": "
        <> string.join(failed, "; "),
      ))
    [first, ..rest] -> {
      let request = client.fetch_module_request(cid, first)
      use response <- system.then(system.fetch(request))
      case response {
        Error(_) -> fetch_module(cid, rest, ["unreachable", ..failed])
        Ok(response) ->
          case response.status {
            200 -> system.Done(Ok(response.body))
            status ->
              fetch_module(cid, rest, [
                "status " <> int.to_string(status),
                ..failed
              ])
          }
      }
    }
  }
}

fn report(
  name: String,
  cid: v1.Cid,
  source: String,
  outcome: String,
) -> String {
  "procured @"
  <> name
  <> " from "
  <> source
  <> "\n  module: "
  <> v1.to_string(cid)
  <> " - "
  <> outcome
  <> "\n  `eyg eval @"
  <> name
  <> "` resolves offline from the store\n"
}
