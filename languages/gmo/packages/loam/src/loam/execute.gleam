//// Evaluate EYG with the computer harness and resolve imports through Loam effects.

import eyg/hub/cache.{type Cache}
import eyg/interpreter/block
import eyg/interpreter/break
import eyg/interpreter/evaluation
import eyg/interpreter/expression
import eyg/interpreter/simple_debug
import eyg/interpreter/state
import eyg/interpreter/value as v
import eyg/ir/dag_json
import eyg/ir/tree as ir
import eyg/parser/diagnostic
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import loam/lock
import loam/platform/computer
import loam/records
import loam/source as source_io
import loam/store
import loam/system
import multiformats/cid/v1
import ogre/origin
import touch_grass/source

pub type Module =
  cache.Module(source.Location)

pub type Value =
  state.Value(source.Location)

pub type Scope =
  state.Scope(source.Location)

pub type Env =
  state.Env(source.Location)

pub type Stack =
  state.Stack(source.Location)

pub type Reason =
  state.Reason(source.Location)

pub type Debug =
  state.Debug(source.Location)

/// What a reference lookup fails with.
///
/// `Failed` is the lookup's own failure - a reason with no position of its
/// own. The caller pairs it with the position that asked for the reference.
/// `Inner` is a failure inside the resolved source: that source's position
/// and stack travel with the reason, so the report blames where the failure
/// happened instead of the import that reached it.
pub type Resolution {
  Failed(reason: Reason)
  Inner(debug: Debug)
}

pub type State {
  State(
    origin: origin.Origin,
    cache: Cache(source.Location),
    store: Option(store.Store),
    records: Option(records.Registry),
    /// Offline refuses every hub path: the block store, the record registry
    /// and the file system still answer, but a module that is not on disk is
    /// named, not fetched. The checker sets it from `--offline`; every other
    /// command leaves it `False`.
    offline: Bool,
    /// The project lockfile, when the command loaded one. The lock tier sits
    /// above the record registry: a name pinned in the lockfile resolves to
    /// the pinned CID through the same path any CID does - store first, hub
    /// after - without consulting records or the hub for the name.
    /// `None` on every command that does not read a lockfile.
    lock: Option(lock.Lockfile),
  )
}

pub fn block(source, scope, state) {
  evaluation.await(block.execute(source, scope))
  |> loop(state, block.resume)
}

/// Evaluate a program and say whether it performed an effect of its own.
///
/// The third element is `True` when the program performed at least one effect
/// through the computer harness - its own `perform`s - and `False` when it
/// evaluated without performing any. The module resolution the tool does to
/// run the program (fetching an import) does not count: a program that only
/// names a package has still done nothing itself. `eyg run` uses this to
/// report the program that produced nothing (corpus `C7`, `E3`, bottleneck
/// `bn15`) instead of exiting 0 in silence.
pub fn block_tracked(source, scope, state) {
  produced_loop(
    evaluation.await(block.execute(source, scope)),
    state,
    False,
    block.resume,
  )
}

/// Rebuild a failed reason back into full debug information
pub fn try_await(
  result: system.Effect(#(Result(t, Resolution), State)),
  meta: source.Location,
  env: Env,
  k: Stack,
  then: fn(t, State) -> system.Effect(#(Result(r, Debug), State)),
) -> system.Effect(#(Result(r, Debug), State)) {
  use #(result, state) <- system.then(result)
  case result {
    Ok(value) -> then(value, state)
    Error(resolution) ->
      case resolution {
        // The lookup itself failed: pair the reason with the position that
        // asked for the reference.
        Failed(reason) -> system.Done(#(Error(#(reason, meta, env, k)), state))
        // The failure happened inside the resolved source and carries its
        // own position and stack: let it travel unchanged.
        Inner(debug) -> system.Done(#(Error(debug), state))
      }
  }
}

pub fn loop(
  return: evaluation.Evaluation(a, b, source.Location),
  state: State,
  resume_interpreter: fn(Value, Env, Stack) -> Result(b, Debug),
) -> system.Effect(#(a, State)) {
  use #(value, state, _) <- system.then(produced_loop(
    return,
    state,
    False,
    resume_interpreter,
  ))
  system.Done(#(value, state))
}

fn produced_loop(
  return: evaluation.Evaluation(a, b, source.Location),
  state: State,
  produced: Bool,
  resume_interpreter: fn(Value, Env, Stack) -> Result(b, Debug),
) -> system.Effect(#(a, State, Bool)) {
  case return {
    evaluation.Done(return) -> system.Done(#(return, state, produced))
    evaluation.Conclude(#(reason, meta, env, k), resume) -> {
      use #(outcome, state, produced) <- system.then(case reason {
        break.UnhandledEffect(label, lift) ->
          case computer.cast(label, lift) {
            Ok(effect) -> {
              use value <- system.map(computer.extrinsic(effect, meta.origin))
              #(
                evaluation.then(
                  evaluation.await(resume_interpreter(value, env, k)),
                  resume,
                ),
                state,
                True,
              )
            }

            Error(reason) ->
              system.Done(#(
                resume(Error(#(reason, meta, env, k))),
                state,
                produced,
              ))
          }
        break.UndefinedReference(reference) -> {
          use #(result, state) <- system.map(lookup(
            reference,
            meta.origin,
            state,
          ))
          case result {
            Ok(value) -> #(
              evaluation.then(
                evaluation.await(resume_interpreter(value, env, k)),
                resume,
              ),
              state,
              produced,
            )
            Error(resolution) ->
              case resolution {
                Failed(reason) -> #(
                  resume(Error(#(reason, meta, env, k))),
                  state,
                  produced,
                )
                Inner(debug) -> #(resume(Error(debug)), state, produced)
              }
          }
        }

        _ ->
          system.Done(#(resume(Error(#(reason, meta, env, k))), state, produced))
      })
      produced_loop(outcome, state, produced, resume_interpreter)
    }
  }
}

fn update(state: State) -> system.Effect(State) {
  let #(cache, effects) = cache.flush(state.cache)
  case effects {
    [] -> system.Done(State(..state, cache:))
    _ -> {
      use applicable <- system.then(
        system.traverse(effects, do_effect(_, state)),
      )
      let cache = list.fold(applicable, cache, apply)
      update(State(..state, cache:))
    }
  }
}

fn do_effect(
  action: cache.Action,
  state: State,
) -> system.Effect(cache.ActionCompleted) {
  case action {
    cache.FetchModule(cid) -> fetch_module(cid, state)
    cache.PullPackages(_) ->
      cache.compute(
        action,
        state.origin,
        fn(request) { system.Fetch(request, _) },
        fn(algorithm, bytes) { system.Hash(algorithm, bytes, _) },
      )(system.Done)
  }
}

/// A module fetch is store-first, exactly like the first hop of a reference
/// lookup: a block verified on disk answers, and only a miss goes to the hub.
/// This is what lets a bundle's closure - the dependencies the root module's
/// own references name - resolve from the store it landed in, offline and
/// with no hub copy.
fn fetch_module(
  cid: v1.Cid,
  state: State,
) -> system.Effect(cache.ActionCompleted) {
  case state.store {
    None -> hub_fetch_module(cid, state)
    Some(block_store) -> {
      use contents <- system.then(store.get(block_store, cid))
      case contents {
        store.Found(bytes) -> {
          use verified <- system.then(verify_store_block(cid, bytes))
          system.Done(cache.FetchModuleCompleted(cid, verified))
        }
        store.Missing ->
          case state.offline {
            True ->
              system.Done(cache.FetchModuleCompleted(
                cid,
                Error(
                  "the module "
                  <> v1.to_string(cid)
                  <> " is not on disk, and an offline run performs no fetch; land it with `eyg add`",
                ),
              ))
            False -> hub_fetch_module(cid, state)
          }
        store.Corrupt(reason) ->
          system.Done(cache.FetchModuleCompleted(cid, Error(reason)))
      }
    }
  }
}

fn hub_fetch_module(
  cid: v1.Cid,
  state: State,
) -> system.Effect(cache.ActionCompleted) {
  cache.compute(
    cache.FetchModule(cid),
    state.origin,
    fn(request) { system.Fetch(request, _) },
    fn(algorithm, bytes) { system.Hash(algorithm, bytes, _) },
  )(system.Done)
}

/// Send queued cache actions without waiting for all of them to complete.
pub fn flush(
  state: State,
  wrap: fn(cache.ActionCompleted) -> message,
) -> #(State, List(system.Effect(message))) {
  let #(cache, actions) = cache.flush(state.cache)
  let effects =
    list.map(actions, fn(action) { system.map(do_effect(action, state), wrap) })
  #(State(..state, cache:), effects)
}

pub fn apply(
  cache: Cache(source.Location),
  update: cache.ActionCompleted,
) -> Cache(source.Location) {
  case update {
    cache.FetchModuleCompleted(cid, _) -> {
      let #(cache, _done) =
        cache.update(cache, update, fn(_) {
          source.Location(source.Content(cid), source.Json)
        })
      cache
    }
    cache.PullPackagesCompleted(result) -> {
      let #(cache, _done) = cache.pull_packages_completed(cache, result)
      cache
    }
  }
}

/// lookup a reference from the hub. 
/// 
/// This function returns an effect that is complete when all lookups are done.
/// A new state is returned as references can have further dependencies
pub fn lookup(
  reference: ir.Reference,
  origin: source.Origin,
  state: State,
) -> system.Effect(#(Result(Value, Resolution), State)) {
  case reference {
    ir.Content(cid) -> hub_value(lookup_reference(cid, state))
    ir.Package(package) -> hub_value(lookup_package(package, state))
    ir.Version(package, version) ->
      hub_value(lookup_version(package, version, state))
    ir.Pinned(release) -> hub_value(lookup_pinned(release, state))
    ir.Relative(location:) ->
      lookup_relative(location, origin, state, lookup_at)
  }
}

/// A hub lookup fails without a position of its own: its reason becomes a
/// `Failed` resolution for the caller to pair.
fn hub_value(
  in: system.Effect(#(Result(Module, Reason), State)),
) -> system.Effect(#(Result(Value, Resolution), State)) {
  use #(result, state) <- system.map(in)
  #(
    result.map(result, fn(module) { module.value })
      |> result.map_error(Failed),
    state,
  )
}

fn lookup_at(reference, meta: source.Location, state) {
  lookup(reference, meta.origin, state)
}

pub fn take_type(in: system.Effect(#(Result(Module, _), State)), errors) {
  use #(result, state) <- system.map(in)
  #(
    result.map(result, fn(module) { module.type_ }) |> result.replace_error(Nil),
    state,
    errors,
  )
}

pub fn lookup_reference(
  cid: v1.Cid,
  state: State,
) -> system.Effect(#(Result(Module, Reason), State)) {
  // The store first: a block that is already verified on disk is served from
  // there, and only a miss goes to the hub. The store is data, not a cache -
  // what `eyg add` landed is the only copy when a bundle never comes back.
  case state.store {
    None -> lookup_reference_from_hub(cid, state)
    Some(block_store) -> {
      use contents <- system.then(store.get(block_store, cid))
      case contents {
        store.Missing -> lookup_reference_from_hub(cid, state)
        store.Corrupt(reason) ->
          // A corrupt block is an error, never a silent fall-through to the
          // hub: the store is data, and poisoning it is not a network miss.
          system.Done(#(Error(abort(reason)), state))
        store.Found(bytes) -> lookup_reference_from_store(cid, bytes, state)
      }
    }
  }
}

fn lookup_reference_from_store(
  cid: v1.Cid,
  bytes: BitArray,
  state: State,
) -> system.Effect(#(Result(Module, Reason), State)) {
  use verified <- system.then(verify_store_block(cid, bytes))
  case verified {
    Error(reason) -> system.Done(#(Error(abort(reason)), state))
    Ok(decoded) -> inject_from_store(cid, decoded, state)
  }
}

/// A store block is verified before it is trusted: the bytes must hash to
/// the name they are stored under, and they must be a term in the codec
/// grammar. The same check guards a block the cache queues mid-evaluation -
/// a bundle's dependency is verified by the bytes it lands under, whoever
/// asks for it.
fn verify_store_block(
  cid: v1.Cid,
  bytes: BitArray,
) -> system.Effect(Result(ir.Node(Nil), String)) {
  // Tag-bound hash check (§6.3): the bytes must hash to the CID under
  // the codec the CID itself carries. The decode check below stays
  // dag-json only, because this path only ever answers module
  // lookups; attachment bytes are fetched raw by
  // `store.lookup_attachment`, never decoded here.
  use calculation <- system.then(store.cid_of_bytes_with_code(
    cid.content_type,
    bytes,
  ))
  case calculation {
    Error(reason) -> system.Done(Error(reason))
    Ok(calculated) ->
      case v1.to_string(calculated) == v1.to_string(cid) {
        False ->
          system.Done(Error(
            "the store block for "
            <> v1.to_string(cid)
            <> " does not hash to its name",
          ))
        True ->
          case json.parse_bits(bytes, dag_json.decoder(Nil)) {
            Error(_) ->
              system.Done(Error(
                "the store block for "
                <> v1.to_string(cid)
                <> " is not a term in the codec grammar",
              ))
            Ok(decoded) -> system.Done(Ok(decoded))
          }
      }
  }
}

fn inject_from_store(
  cid: v1.Cid,
  decoded: ir.Node(Nil),
  state: State,
) -> system.Effect(#(Result(Module, Reason), State)) {
  // The same completion the hub path produces, from the store's bytes: the
  // cache evaluates the module and cascades its dependencies exactly as a
  // fetch would.
  let #(cache, _resolutions) =
    cache.update(
      state.cache,
      cache.FetchModuleCompleted(cid, Ok(decoded)),
      fn(_) { source.Location(source.Content(cid), source.Json) },
    )
  // The module's own references can be content references the store already
  // carries - a bundle's closure. Flushing the queued fetches resolves them
  // from the store (do_effect is store-first) before the module is concluded.
  use state <- system.then(update(State(..state, cache:)))
  case cache.module(state.cache, cid) {
    cache.Available(module) -> system.Done(#(Ok(module), state))
    cache.Unavailable(reason) -> system.Done(#(Error(reason), state))
    cache.Unknown ->
      system.Done(#(
        Error(abort(
          "the store block for "
          <> v1.to_string(cid)
          <> " could not be evaluated (the module itself or one of its dependencies could not be resolved)",
        )),
        state,
      ))
  }
}

fn lookup_reference_from_hub(
  cid: v1.Cid,
  state: State,
) -> system.Effect(#(Result(Module, Reason), State)) {
  case state.offline {
    True ->
      system.Done(#(
        Error(abort(
          "the module "
          <> v1.to_string(cid)
          <> " is not on disk, and an offline run performs no fetch; land it with `eyg add`",
        )),
        state,
      ))
    False -> {
      // A pulled release does not fetch its module, so ask for the one being read.
      let cache = cache.fetch(state.cache, cid)
      use state <- system.map(update(State(..state, cache:)))
      let result = case cache.module(state.cache, cid) {
        cache.Available(module) -> Ok(module)
        cache.Unavailable(reason) -> Error(reason)
        cache.Unknown -> {
          abort(
            simple_debug.abort_fetch_prefix
            <> v1.to_string(cid)
            <> " (the module itself or one of its dependencies could not be fetched from "
            <> "$EYG_ORIGIN)",
          )
          |> Error()
        }
      }
      #(result, state)
    }
  }
}

/// The module CID the hub resolves a package name to - the value `eyg lock`
/// pins with provenance "hub".
pub fn resolve_package_cid(
  package: String,
  state: State,
) -> system.Effect(#(Result(v1.Cid, Reason), State)) {
  case state.offline {
    True ->
      system.Done(#(
        Error(abort(
          "the package @"
          <> package
          <> " is not recorded locally, and an offline run performs no pull; land it with `eyg add`",
        )),
        state,
      ))
    False -> {
      let cache = cache.pull(state.cache)
      use state <- system.then(update(State(..state, cache:)))
      case cache.package(state.cache, package) {
        Ok(cache.Entry(module:, ..)) -> system.Done(#(Ok(module), state))
        Error(Nil) ->
          system.Done(#(
            Error(break.UndefinedReference(ir.Package(package))),
            state,
          ))
      }
    }
  }
}

/// The module CID the hub resolves a versioned name (`@packet:version`) to —
/// the value `eyg lock` pins for a named instance entry (§5.3), with the
/// provenance "hub". The elaborate pass never calls this: named entries are
/// resolved here, at lock time, and the pass reads the pin.
pub fn resolve_version_cid(
  package: String,
  version: Int,
  state: State,
) -> system.Effect(#(Result(v1.Cid, Reason), State)) {
  case state.offline {
    True ->
      system.Done(#(
        Error(abort(
          "the version @"
          <> package
          <> ":"
          <> int.to_string(version)
          <> " is not recorded locally, and an offline run performs no pull; land it with `eyg add`",
        )),
        state,
      ))
    False -> {
      let cache = cache.pull(state.cache)
      use state <- system.then(update(State(..state, cache:)))
      case cache.unbound_release(state.cache, package, version) {
        Ok(cid) -> system.Done(#(Ok(cid), state))
        Error(Nil) ->
          system.Done(#(
            Error(break.UndefinedReference(ir.Version(package, version))),
            state,
          ))
      }
    }
  }
}

pub fn lookup_package(
  package: String,
  state: State,
) -> system.Effect(#(Result(Module, Reason), State)) {
  // Lock tier: a name pinned in the project lockfile resolves to the pinned
  // CID - store first, hub after - without consulting records or the hub
  // for the name. A name the lockfile does not pin falls through.
  case state.lock {
    Some(locked) ->
      case lock.get(locked, package) {
        Some(cid) -> lookup_reference(cid, state)
        None -> lookup_package_unpinned(package, state)
      }
    None -> lookup_package_unpinned(package, state)
  }
}

fn lookup_package_unpinned(
  package: String,
  state: State,
) -> system.Effect(#(Result(Module, Reason), State)) {
  // Local tier: a record in the local registry resolves the name without a
  // hub round trip. A miss falls through to the hub pull, unchanged.
  case state.records {
    None -> lookup_package_from_hub(package, state)
    Some(registry) -> {
      use maybe <- system.then(records.get(registry, package))
      case maybe {
        Some(record) ->
          // The record names the module; the module resolves through the
          // same path any CID does - store first, hub after.
          lookup_reference(record.module, state)
        None -> lookup_package_from_hub(package, state)
      }
    }
  }
}

fn lookup_package_from_hub(
  package: String,
  state: State,
) -> system.Effect(#(Result(Module, Reason), State)) {
  case state.offline {
    True ->
      system.Done(#(
        Error(abort(
          "the package @"
          <> package
          <> " is not recorded locally, and an offline run performs no pull; land it with `eyg add`",
        )),
        state,
      ))
    False -> {
      let cache = cache.pull(state.cache)
      use state <- system.then(update(State(..state, cache:)))
      case cache.package(state.cache, package) {
        Ok(cache.Entry(module:, ..)) -> lookup_reference(module, state)
        Error(Nil) ->
          system.Done(#(
            Error(break.UndefinedReference(ir.Package(package))),
            state,
          ))
      }
    }
  }
}

pub fn lookup_version(
  package: String,
  version: Int,
  state: State,
) -> system.Effect(#(Result(Module, Reason), State)) {
  case state.offline {
    True ->
      system.Done(#(
        Error(abort(
          "the version @"
          <> package
          <> ":"
          <> int.to_string(version)
          <> " is hub-only, and an offline run performs no pull",
        )),
        state,
      ))
    False -> {
      let cache = cache.pull(state.cache)
      use state <- system.then(update(State(..state, cache:)))
      case cache.unbound_release(state.cache, package, version) {
        Ok(module) -> lookup_reference(module, state)
        Error(Nil) ->
          system.Done(#(
            Error(break.UndefinedReference(ir.Version(package, version))),
            state,
          ))
      }
    }
  }
}

pub fn lookup_pinned(
  release: ir.Release,
  state: State,
) -> system.Effect(#(Result(Module, Reason), State)) {
  case state.offline {
    True ->
      system.Done(#(
        Error(abort(
          "the pinned release @"
          <> release.package
          <> ":"
          <> int.to_string(release.version)
          <> " is hub-only, and an offline run performs no pull",
        )),
        state,
      ))
    False -> {
      let cache = cache.pull(state.cache)
      use state <- system.then(update(State(..state, cache:)))

      case cache.release(state.cache, release) {
        cache.Available(resolved) -> lookup_reference(resolved, state)
        cache.Unknown ->
          system.Done(#(
            Error(abort(simple_debug.abort_package_prefix <> release.package)),
            state,
          ))
        cache.Unavailable(Nil) ->
          system.Done(#(
            Error(break.UndefinedReference(ir.Pinned(release:))),
            state,
          ))
      }
    }
  }
}

// used to handle cases where the runtime aborts the program
fn abort(reason: String) -> break.Reason(m, c) {
  break.UnhandledEffect("Abort", v.String(reason))
}

/// Evaluate a file module, using the supplied lookup for its dependencies.
///
/// A failure inside the module keeps its own position and stack: the module
/// is the source the reader can open, and the report blames the failure,
/// not the import that reached it.
pub fn lookup_relative(
  location: String,
  origin: source.Origin,
  state: State,
  lookup: fn(ir.Reference, source.Location, State) ->
    system.Effect(#(Result(Value, Resolution), State)),
) -> system.Effect(#(Result(Value, Resolution), State)) {
  use resolved <- system.then(source_io.resolve_filepath(origin, location))

  case resolved {
    Ok(path) -> {
      use code <- system.then(system.read_file(path))
      case code {
        Ok(code) ->
          case source.parse(code, source.Host(path:)) {
            Ok(source) -> {
              use #(result, state) <- system.then(pure_loop_with_lookup(
                expression.execute(source, []),
                state,
                lookup,
              ))
              case result {
                Ok(value) -> system.Done(#(Ok(value), state))
                Error(debug) -> system.Done(#(Error(Inner(debug)), state))
              }
            }
            Error(reason) ->
              system.Done(#(
                Error(
                  Failed(abort(
                    simple_debug.abort_parse_prefix
                    <> location
                    <> " "
                    <> string.replace(reason, "\n", " "),
                  )),
                ),
                state,
              ))
          }
        Error(_reason) ->
          system.Done(#(
            Error(Failed(abort(simple_debug.abort_read_prefix <> location))),
            state,
          ))
      }
    }
    Error(_) ->
      system.Done(#(
        Error(Failed(break.UndefinedReference(ir.Relative(location:)))),
        state,
      ))
  }
}

pub fn pure_loop(
  return: Result(Value, Debug),
  state: State,
) -> system.Effect(#(Result(Value, Debug), State)) {
  pure_loop_with_lookup(return, state, lookup_at)
}

fn pure_loop_with_lookup(
  return: Result(Value, Debug),
  state: State,
  lookup: fn(ir.Reference, source.Location, State) ->
    system.Effect(#(Result(Value, Resolution), State)),
) -> system.Effect(#(Result(Value, Debug), State)) {
  case return {
    Ok(return) -> system.Done(#(Ok(return), state))
    Error(#(reason, meta, env, k)) ->
      case reason {
        break.UndefinedReference(reference) -> {
          use value, state <- try_await(
            lookup(reference, meta, state),
            meta,
            env,
            k,
          )
          pure_loop_with_lookup(expression.resume(value, env, k), state, lookup)
        }
        _ -> system.Done(#(Error(#(reason, meta, env, k)), state))
      }
  }
}

/// One frame of the runtime stack trace - the failing expression's
/// meta (with `arg: None`) plus every closure or continuation call recorded by a
/// Trace frame on the continuation stack (with `arg: Some(value)`).
pub type Frame {
  Frame(location: source.Location, arg: Option(Value))
}

/// A runtime failure in the shared shape.
///
/// The failing expression is first, then every `Trace` frame on the
/// continuation stack - innermost first, so a failure inside a published module
/// still lists the user's call that reached it in order. The deepest frame whose
/// origin is a user-code origin (i.e. not `Content` or `Release`) is the primary
/// site: the one the reader can act on. Frames the tool has no text for are
/// marked as such by their mapping, not dropped.
pub fn diagnose(
  reason: Reason,
  location: source.Location,
  stack: Stack,
  cwd: String,
) -> diagnostic.Diagnostic {
  let frames = [Frame(location, None), ..collect_traces(stack, [])]
  let focus = find_focus(frames, 0)
  diagnostic.Diagnostic(
    stage: diagnostic.Run,
    severity: diagnostic.Error,
    message: simple_debug.describe(reason),
    cause: simple_debug.cause(reason),
    hint: Some(simple_debug.hint(reason)),
    sites: list.index_map(frames, fn(frame, index) {
      frame_site(frame, focus == Some(index), cwd)
    }),
  )
}

/// A runtime failure as the text a user sees.
pub fn render_error(
  reason: Reason,
  location: source.Location,
  stack: Stack,
  cwd: String,
) -> String {
  diagnose(reason, location, stack, cwd)
  |> list.wrap
  |> diagnostic.render
}

fn collect_traces(stack: Stack, acc: List(Frame)) -> List(Frame) {
  case stack {
    state.Empty -> list.reverse(acc)
    state.Stack(state.Trace(arg, _), meta, rest) ->
      collect_traces(rest, [Frame(meta, Some(arg)), ..acc])
    state.Stack(_, _, rest) -> collect_traces(rest, acc)
  }
}

/// Index of the deepest frame written by the user (i.e. backed by a
/// file, the REPL, inline code, or stdin).
fn find_focus(frames: List(Frame), i: Int) -> Option(Int) {
  case frames {
    [] -> None
    [Frame(source.Location(origin, _), _), ..rest] ->
      case origin {
        source.Content(_) | source.Release(..) -> find_focus(rest, i + 1)
        _ -> Some(i)
      }
  }
}

fn frame_site(frame: Frame, is_focus: Bool, cwd: String) -> diagnostic.Site {
  let Frame(source.Location(origin, content), arg) = frame
  let role = case is_focus {
    True -> diagnostic.Primary
    False -> diagnostic.Frame
  }
  let detail = case arg {
    Some(value) -> Some(simple_debug.inspect(value))
    None -> None
  }
  case content {
    source.Text(code:, span:) ->
      diagnostic.Site(
        role:,
        label: source.origin_label(origin, cwd),
        code:,
        span:,
        mapping: diagnostic.Text,
        detail:,
      )
    // A frame from published IR names a module; the tool has no text under its
    // span to excerpt.
    source.Json ->
      diagnostic.Site(
        role:,
        label: source.origin_label(origin, cwd),
        code: "",
        span: #(0, 0),
        mapping: diagnostic.NoText,
        detail:,
      )
  }
}
