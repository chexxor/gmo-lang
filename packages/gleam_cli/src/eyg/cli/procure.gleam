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

import eyg/cli/internal/bundle
import eyg/cli/internal/config
import eyg/hub/cache
import eyg/hub/client
import eyg/interpreter/simple_debug
import eyg/ir/attachment
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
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
          store: None,
          records: None,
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
  // Descriptor-first refusal (§8.3.15): the hub ships module blocks,
  // never bundles, so a descriptor already in the store that binds this
  // CID as a root with attachments means the name names a packet
  // whose attachment set this command cannot land. Refuse before
  // fetching any payload - landing the bare module would strand the
  // attachments the descriptor binds to it.
  use refused <- system.then(refuse_if_described(the_store, name, cid))
  use Nil <- system.try(refused)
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

/// Refuse when any release descriptor in the store names `cid` as a
/// root with a non-empty attachment set. The refusal names the packet
/// and the offending attachment count. Pure over the parsed
/// descriptors, so the rule is testable without a hub.
pub fn refusal_for(
  descriptors: List(bundle.Descriptor),
  name: String,
  cid: v1.Cid,
) -> Option(String) {
  case
    list.find(descriptors, fn(descriptor) {
      list.any(descriptor.roots, fn(root) {
        v1.to_string(root) == v1.to_string(cid)
      })
      && descriptor.attachments != []
    })
  {
    Error(_) -> None
    Ok(descriptor) ->
      Some(
        "the packet @"
        <> name
        <> " is described by a release descriptor carrying "
        <> int.to_string(list.length(descriptor.attachments))
        <> " attachment(s) for module "
        <> v1.to_string(cid)
        <> ": procure lands module blocks only, not the attachment set the descriptor binds to it",
      )
  }
}

/// Scan the store for release descriptors and refuse per `refusal_for`.
/// Blocks that are not descriptors, and descriptor bytes that do
/// not parse, are not this command's evidence and are skipped.
pub fn refuse_if_described(
  the_store: store.Store,
  name: String,
  cid: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  use all <- system.then(store.all(the_store))
  use descriptors <- system.then(descriptors_in(the_store, all, []))
  case refusal_for(descriptors, name, cid) {
    Some(reason) -> system.Done(Error(reason))
    None -> system.Done(Ok(Nil))
  }
}

fn descriptors_in(
  the_store: store.Store,
  cids: List(v1.Cid),
  acc: List(bundle.Descriptor),
) -> system.Effect(List(bundle.Descriptor)) {
  case cids {
    [] -> system.Done(list.reverse(acc))
    [first, ..rest] ->
      case first.content_type == attachment.release_code {
        False -> descriptors_in(the_store, rest, acc)
        True -> {
          use found <- system.then(store.get(the_store, first))
          case found {
            store.Found(bytes:) ->
              case bundle.parse_descriptor(bytes) {
                Ok(descriptor) ->
                  descriptors_in(the_store, rest, [descriptor, ..acc])
                Error(_) -> descriptors_in(the_store, rest, acc)
              }
            _ -> descriptors_in(the_store, rest, acc)
          }
        }
      }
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
