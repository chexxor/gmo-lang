//// `eyg lock`: pin what a program's `@name` references resolve to.
////
//// The lockfile (M1.75, spec `eyg/lock/1`) records the root CIDs of the
//// direct `@name` references a source makes, each with the provenance that
//// vouched for the resolution: `"local"` (the record registry) or `"hub"`
//// (the hub's latest release). The transitive closure is not recorded: a
//// pinned root's own references are content-addressed and verify themselves
//// on read.
////
//// Three forms:
////
//// - `eyg lock <src>` resolves every direct `@name` reference and writes
////   `eyg.lock` beside the source (cwd for an inline source). A name that
////   cannot be resolved is named and NOTHING is written - a lockfile is
////   written whole or not at all. Before writing, the closure is checked
////   for coherence (H9): a package the closure names as two different CIDs
////   is an ambiguous closure, and the lock refuses it. The solver stays
////   parked - detection is the half that landed.
//// - `eyg lock --verify <src>` re-resolves and diffs against the lockfile
////   beside the source: drift (a pin that no longer resolves to the pinned
////   CID), missing (a reference the lockfile does not pin) and stale (a pin
////   the source no longer references) each fail the run with exit 1. A local
////   pin whose record was re-pointed to a different CID is refused as a
////   re-point (H9): the record-pin check reads the record the pin vouched
////   by, not just the CIDs.
//// - `eyg lock --merge <base> <ours> <theirs>` is the git merge driver: the
////   union of ours and theirs by name, written to ours; a name both sides
////   pin to different CIDs is a conflict, named and exited non-zero. v1 has
////   no deletions and no updates, so the base is read - a lockfile that does
////   not parse is a broken merge state - and not consulted.

import eyg/analysis/class_/elaborate
import eyg/cli/internal/config
import eyg/cli/internal/opt_in
import eyg/cli/report
import eyg/hub/cache
import eyg/interpreter/simple_debug
import eyg/ir/dag_json
import eyg/ir/tree as ir
import filepath
import gleam/dict
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import loam/execute
import loam/lock
import loam/records
import loam/source as source_io
import loam/store
import loam/system
import multiformats/cid/v1
import touch_grass/source

/// `eyg lock <src>`: write the lockfile beside the source.
pub fn execute(
  input: source.Input,
  config: config.Config,
  format: report.Format,
) -> system.Effect(Result(Int, String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, input))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  use parsed <- report.try_parse(
    source.parse_diagnostic(code, input, cwd),
    format,
  )
  let names = package_names(parsed)
  let pinned = pinned_pins(parsed)
  use resolved <- system.then(resolve_all(names, config))
  case resolved {
    Error(failures) -> system.Done(Error(string.join(failures, "\n")))
    Ok(entries) -> {
      // §5.3: named instance entries in the `--classes` table are resolved
      // here, at lock time, to the CIDs the elaborator will read from the
      // lockfile. A named entry that does not resolve is a failure like any
      // other: nothing is written.
      use named <- system.then(resolve_named_instances(entries, config, cwd))
      case named {
        Error(failures) -> system.Done(Error(string.join(failures, "\n")))
        Ok(entries) ->
          resolve_named_instances_done(entries, pinned, config, input, cwd)
      }
    }
  }
}

fn resolve_named_instances_done(
  entries: List(lock.Entry),
  pinned: List(#(String, v1.Cid)),
  config: config.Config,
  input: source.Input,
  cwd: String,
) -> system.Effect(Result(Int, String)) {
  use coherence <- system.then(closure_coherence(entries, pinned, config))
  case coherence {
    Error(refusals) -> system.Done(Error(string.join(refusals, "\n")))
    Ok(Nil) -> {
      let locked =
        lock.Lockfile(
          entries: dict.from_list(
            list.map(entries, fn(entry) { #(entry.name, entry) }),
          ),
        )
      let path = lock_path(input, cwd)
      use created <- system.then(
        system.create_directory(filepath.directory_name(path)),
      )
      use Nil <- system.try(created)
      use written <- system.then(system.write_file(
        path,
        lock.encode(locked) <> "\n",
      ))
      use Nil <- system.try(written)
      use Nil <- system.then(system.stdout(
        "Locked "
        <> int.to_string(list.length(entries))
        <> " packet"
        <> plural(entries)
        <> " in "
        <> path,
      ))
      system.Done(Ok(0))
    }
  }
}

/// Resolve the `Version` instance entries of the `--classes` table, if one
/// was given, to pinned entries keyed `packet:version`, recording the table
/// CID on each. Content entries are already CIDs and need no pin.
fn resolve_named_instances(
  entries: List(lock.Entry),
  config: config.Config,
  cwd: String,
) -> system.Effect(Result(List(lock.Entry), List(String))) {
  case config.opt_in.classes {
    None -> system.Done(Ok(entries))
    Some(table) -> {
      use decoded <- system.then(opt_in.read_table(table, cwd))
      case decoded {
        Error(message) -> system.Done(Error([message]))
        Ok(#(_classes, instances, table_cid)) ->
          resolve_named_loop(instances, config, table_cid, entries, [])
      }
    }
  }
}

fn resolve_named_loop(
  instances: List(elaborate.External),
  config: config.Config,
  table_cid: v1.Cid,
  entries: List(lock.Entry),
  failures: List(String),
) -> system.Effect(Result(List(lock.Entry), List(String))) {
  case instances {
    [] ->
      case failures {
        [] -> system.Done(Ok(list.reverse(entries)))
        _ -> system.Done(Error(list.reverse(failures)))
      }
    [first, ..rest] ->
      case first.reference {
        ir.Version(package, version) -> {
          let state =
            execute.State(
              config.client.origin,
              cache.empty(),
              store: None,
              records: None,
              offline: False,
              lock: None,
            )
          use #(result, _) <- system.then(execute.resolve_version_cid(
            package,
            version,
            state,
          ))
          case result {
            Ok(cid) ->
              resolve_named_loop(
                rest,
                config,
                table_cid,
                [
                  lock.Entry(
                    name: package <> ":" <> int.to_string(version),
                    cid: cid,
                    record: "hub",
                    iface: None,
                    table: Some(table_cid),
                  ),
                  ..entries
                ],
                failures,
              )
            Error(reason) ->
              resolve_named_loop(rest, config, table_cid, entries, [
                "the instance @"
                  <> package
                  <> ":"
                  <> int.to_string(version)
                  <> " could not be resolved: "
                  <> simple_debug.describe(reason),
                ..failures
              ])
          }
        }
        _ -> resolve_named_loop(rest, config, table_cid, entries, failures)
      }
  }
}

pub fn verify(
  input: source.Input,
  config: config.Config,
  format: report.Format,
) -> system.Effect(Result(Int, String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, input))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  use parsed <- report.try_parse(
    source.parse_diagnostic(code, input, cwd),
    format,
  )
  let names = package_names(parsed)
  let path = lock_path(input, cwd)
  use existing <- system.then(system.read_file(path))
  case existing {
    Error(_) ->
      system.Done(Error(
        "there is no lockfile at " <> path <> "; run `eyg lock` first",
      ))
    Ok(text) ->
      case lock.parse(text) {
        Error(reason) -> system.Done(Error(reason))
        Ok(pinned) -> {
          use resolved <- system.then(resolve_all(names, config))
          case resolved {
            Error(failures) -> system.Done(Error(string.join(failures, "\n")))
            Ok(entries) -> {
              let registry = records.open(config.dirs)
              use moved <- system.then(record_pins_moved(pinned, registry))
              diff(entries, pinned, path, moved)
            }
          }
        }
      }
  }
}

/// `eyg lock --merge <base> <ours> <theirs>`: the git merge driver. The
/// result is written to OURS - the git convention - and the exit says the
/// merge's fate. The base is read and must parse - a base that does not is a
/// broken merge state - but it is not consulted: v1 has no deletions and no
/// updates.
pub fn merge(
  base: String,
  ours: String,
  theirs: String,
) -> system.Effect(Result(Int, String)) {
  use base_text <- system.then(system.read_file(base))
  use base_text <- system.try(base_text)
  use ours_text <- system.then(system.read_file(ours))
  use ours_text <- system.try(ours_text)
  use theirs_text <- system.then(system.read_file(theirs))
  use theirs_text <- system.try(theirs_text)
  // Git hands an empty base when the lockfile was added on both sides of the
  // merge: there is no common ancestor, and v1 does not consult the base
  // anyway - an empty base is not a broken state, it is no state.
  let base_result = case base_text {
    "" -> Ok(lock.empty())
    _ -> lock.parse(base_text)
  }
  case base_result, lock.parse(ours_text), lock.parse(theirs_text) {
    Error(reason), _, _ -> system.Done(Error(reason))
    _, Error(reason), _ -> system.Done(Error(reason))
    _, _, Error(reason) -> system.Done(Error(reason))
    Ok(_), Ok(ours_lock), Ok(theirs_lock) ->
      case lock.merge(ours_lock, theirs_lock) {
        Error(conflict) -> system.Done(Error(conflict))
        Ok(merged) -> {
          use written <- system.then(system.write_file(
            ours,
            lock.encode(merged) <> "\n",
          ))
          use Nil <- system.try(written)
          use Nil <- system.then(system.stdout(
            "Merged the lockfile into " <> ours,
          ))
          system.Done(Ok(0))
        }
      }
  }
}

/// The drift report: every way the lockfile and the source disagree, or the
/// verdict that they do not. One run reports every difference - a lockfile
/// checked one difference at a time is a lockfile re-checked per edit.
/// `moved` carries the record-pin refusals (H9): a local pin whose record
/// now names a different CID is named as a re-point, and the CID-only drift
/// for that name is not also reported - the record is the cause, and the
/// re-point says so.
fn diff(
  entries: List(lock.Entry),
  pinned: lock.Lockfile,
  path: String,
  moved: List(#(String, String, String)),
) -> system.Effect(Result(Int, String)) {
  let moved_names = list.map(moved, fn(pair) { pair.0 })
  let re_points =
    list.map(moved, fn(pair) {
      let #(name, pinned_cid, record_cid) = pair
      "re-point: the record for @"
      <> name
      <> " now names "
      <> record_cid
      <> " under the same token, but the lockfile pins "
      <> pinned_cid
    })
  let drift =
    list.filter_map(entries, fn(entry) {
      case list.contains(moved_names, entry.name) {
        True -> Error(Nil)
        False ->
          case lock.get(pinned, entry.name) {
            Some(cid) ->
              case v1.to_string(cid) == v1.to_string(entry.cid) {
                True -> Error(Nil)
                False ->
                  Ok(
                    "drift: "
                    <> entry.name
                    <> " is pinned to "
                    <> v1.to_string(cid)
                    <> " but resolves to "
                    <> v1.to_string(entry.cid),
                  )
              }
            None -> Error(Nil)
          }
      }
    })
  let missing =
    list.filter_map(entries, fn(entry) {
      case lock.get(pinned, entry.name) {
        None ->
          Ok("missing: " <> entry.name <> " is not pinned in the lockfile")
        _ -> Error(Nil)
      }
    })
  let stale =
    list.filter_map(dict.keys(pinned.entries), fn(name) {
      case list.any(entries, fn(entry) { entry.name == name }) {
        False -> Ok("stale: " <> name <> " is pinned but no longer referenced")
        True -> Error(Nil)
      }
    })
  case list.append(re_points, list.append(drift, list.append(missing, stale))) {
    [] -> {
      use Nil <- system.then(system.stdout(
        "The lockfile at " <> path <> " is current",
      ))
      system.Done(Ok(0))
    }
    [first, ..rest] -> system.Done(Error(string.join([first, ..rest], "\n")))
  }
}

/// The pinned references the source carries: each names its package and the
/// CID its release points at. A pinned reference is a CID the closure names
/// for that package without resolving anything.
fn pinned_pins(tree: ir.Node(source.Location)) -> List(#(String, v1.Cid)) {
  tree
  |> ir.list_references()
  |> list.filter_map(fn(reference) {
    case reference {
      ir.Pinned(release:) -> Ok(#(release.package, release.module))
      _ -> Error(Nil)
    }
  })
}

/// H9 - lock-time coherence detection. The lockfile pins one CID per name; a
/// closure that names the same package as two different CIDs is ambiguous,
/// and the lock refuses it rather than pick a side. The solver stays parked
/// (the plan's T1 trigger is unchanged): detection is the half that landed.
///
/// The naming facts gathered:
/// - every bare name the source references, resolved through the ladder (the
///   entries above);
/// - every pinned reference the source carries - a pinned release names the
///   CID without resolving anything;
/// - every block the resolved roots name, read from the store: their pinned
///   references name CIDs directly, their bare names resolve through the
///   record registry. A transitive bare name with no local record contributes
///   nothing: the lock stays offline, and the hub names one latest release
///   per name anyway.
///
/// The walk follows content references transitively with a visited set (the
/// content graph is acyclic by construction - spec/pkg_format.md "Cycles" -
/// but the walk carries a visited set anyway); a block the store does not
/// carry ends that branch: detection covers what is on disk.
fn closure_coherence(
  entries: List(lock.Entry),
  source_pinned: List(#(String, v1.Cid)),
  config: config.Config,
) -> system.Effect(Result(Nil, List(String))) {
  let registry = records.open(config.dirs)
  let store = store.open(config.dirs)
  let seed =
    list.append(
      list.map(entries, fn(entry) { #(entry.name, entry.cid) }),
      source_pinned,
    )
  let roots = list.map(entries, fn(entry) { entry.cid })
  use facts <- system.then(closure_walk(store, registry, roots, [], seed))
  case ambiguous_naming(facts) {
    [] -> system.Done(Ok(Nil))
    ambiguous ->
      system.Done(
        Error(
          list.map(ambiguous, fn(pair) {
            let #(name, cids) = pair
            "ambiguous: @"
            <> name
            <> " is named as "
            <> string.join(cids, ", ")
            <> " in the closure; the lockfile pins one CID per name"
          }),
        ),
      )
  }
}

fn closure_walk(
  store: store.Store,
  registry: records.Registry,
  queue: List(v1.Cid),
  visited: List(v1.Cid),
  facts: List(#(String, v1.Cid)),
) -> system.Effect(List(#(String, v1.Cid))) {
  case queue {
    [] -> system.Done(facts)
    [cid, ..rest] ->
      case
        list.any(visited, fn(seen) { v1.to_string(seen) == v1.to_string(cid) })
      {
        True -> closure_walk(store, registry, rest, visited, facts)
        False -> {
          use contents <- system.then(store.get(store, cid))
          case contents {
            store.Found(bytes) ->
              case json.parse_bits(bytes, dag_json.decoder(Nil)) {
                Error(_) ->
                  closure_walk(store, registry, rest, [cid, ..visited], facts)
                Ok(node) -> {
                  use #(follow, named) <- system.then(collect_block(
                    node,
                    registry,
                  ))
                  closure_walk(
                    store,
                    registry,
                    list.append(rest, follow),
                    [cid, ..visited],
                    list.append(facts, named),
                  )
                }
              }
            store.Missing ->
              closure_walk(store, registry, rest, [cid, ..visited], facts)
            store.Corrupt(_) ->
              closure_walk(store, registry, rest, [cid, ..visited], facts)
          }
        }
      }
  }
}

/// What one block names: pinned references name their CID directly; bare
/// names resolve through the record registry; content references extend the
/// walk.
fn collect_block(
  node: ir.Node(Nil),
  registry: records.Registry,
) -> system.Effect(#(List(v1.Cid), List(#(String, v1.Cid)))) {
  let references = ir.list_references(node)
  let pinned =
    list.filter_map(references, fn(reference) {
      case reference {
        ir.Pinned(release:) -> Ok(#(release.package, release.module))
        _ -> Error(Nil)
      }
    })
  let follow =
    list.filter_map(references, fn(reference) {
      case reference {
        ir.Content(cid:) -> Ok(cid)
        _ -> Error(Nil)
      }
    })
  use bare <- system.then(bare_record_facts(references, registry))
  system.Done(#(follow, list.append(pinned, bare)))
}

fn bare_record_facts(
  references: List(ir.Reference),
  registry: records.Registry,
) -> system.Effect(List(#(String, v1.Cid))) {
  case references {
    [] -> system.Done([])
    [reference, ..rest] ->
      case reference {
        ir.Package(package:) -> {
          use maybe <- system.then(records.get(registry, package))
          case maybe {
            Some(record) -> {
              use tail <- system.then(bare_record_facts(rest, registry))
              system.Done(list.append([#(package, record.module)], tail))
            }
            None -> bare_record_facts(rest, registry)
          }
        }
        _ -> bare_record_facts(rest, registry)
      }
  }
}

/// The packages whose closure names carry more than one distinct CID: each
/// is a refusal naming the package and every CID it is named as.
fn ambiguous_naming(
  facts: List(#(String, v1.Cid)),
) -> List(#(String, List(String))) {
  let names = facts |> list.map(fn(fact) { fact.0 }) |> list.unique
  list.filter_map(names, fn(name) {
    let cids =
      facts
      |> list.filter(fn(fact) { fact.0 == name })
      |> list.map(fn(fact) { v1.to_string(fact.1) })
      |> list.unique
    case cids {
      [_, _, ..] -> Ok(#(name, cids))
      _ -> Error(Nil)
    }
  })
}

/// H9(b) - the record-pin check. A pin whose provenance is the local record
/// registry is vouched by that record; when the record under that name now
/// names a different CID, the pin is stale at its root - the token was
/// re-pointed. The check reads the record, not just the CIDs: a CID-only
/// diff cannot say which authority moved.
fn record_pins_moved(
  pinned: lock.Lockfile,
  registry: records.Registry,
) -> system.Effect(List(#(String, String, String))) {
  let locals =
    pinned.entries
    |> dict.to_list()
    |> list.filter(fn(pair) { pair.1.record == "local" })
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  moved_loop(locals, registry, [])
}

fn moved_loop(
  pairs: List(#(String, lock.Entry)),
  registry: records.Registry,
  acc: List(#(String, String, String)),
) -> system.Effect(List(#(String, String, String))) {
  case pairs {
    [] -> system.Done(acc)
    [pair, ..rest] -> {
      let #(name, entry) = pair
      use maybe <- system.then(records.get(registry, name))
      case maybe {
        Some(record) ->
          case v1.to_string(record.module) == v1.to_string(entry.cid) {
            True -> moved_loop(rest, registry, acc)
            False ->
              moved_loop(rest, registry, [
                #(name, v1.to_string(entry.cid), v1.to_string(record.module)),
                ..acc
              ])
          }
        None -> moved_loop(rest, registry, acc)
      }
    }
  }
}

/// The bare `@name` references a source makes, sorted and deduplicated: the
/// lockfile records direct entry points only. Version, Pinned, Content and
/// Relative references are not `@name` pins - a Version reference names a
/// release the lockfile does not carry (M3.5's tokens own that), and a
/// Content reference already IS a CID. (`list_references` deduplicates; the
/// sort is what makes the file deterministic.)
fn package_names(source: ir.Node(source.Location)) -> List(String) {
  source
  |> ir.list_references()
  |> list.filter_map(fn(reference) {
    case reference {
      ir.Package(package:) -> Ok(package)
      _ -> Error(Nil)
    }
  })
  |> list.sort(string.compare)
}

/// Every name resolved, or every name that failed. A record resolves the
/// name with the provenance `"local"`; a miss pulls from the hub and records
/// `"hub"`. Failures accumulate so one run names every unresolvable package -
/// and the caller writes nothing when any name failed.
fn resolve_all(
  names: List(String),
  config: config.Config,
) -> system.Effect(Result(List(lock.Entry), List(String))) {
  let registry = records.open(config.dirs)
  resolve_loop(names, registry, config, [], [])
}

fn resolve_loop(
  names: List(String),
  registry: records.Registry,
  config: config.Config,
  entries: List(lock.Entry),
  failures: List(String),
) -> system.Effect(Result(List(lock.Entry), List(String))) {
  case names {
    [] ->
      case failures {
        [] -> system.Done(Ok(list.reverse(entries)))
        [_, ..] -> system.Done(Error(list.reverse(failures)))
      }
    [name, ..rest] -> {
      use maybe <- system.then(records.get(registry, name))
      case maybe {
        Some(record) ->
          resolve_loop(
            rest,
            registry,
            config,
            [
              lock.Entry(
                name: name,
                cid: record.module,
                record: "local",
                iface: None,
                table: None,
              ),
              ..entries
            ],
            failures,
          )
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
          // Each name resolves against a fresh state: the lock records what
          // the name resolves to, and one name's cache is another's business.
          use #(result, _) <- system.then(execute.resolve_package_cid(
            name,
            state,
          ))
          case result {
            Ok(cid) ->
              resolve_loop(
                rest,
                registry,
                config,
                [
                  lock.Entry(
                    name: name,
                    cid: cid,
                    record: "hub",
                    iface: None,
                    table: None,
                  ),
                  ..entries
                ],
                failures,
              )
            Error(reason) ->
              resolve_loop(rest, registry, config, entries, [
                "the packet @"
                  <> name
                  <> " could not be resolved: "
                  <> simple_debug.describe(reason),
                ..failures
              ])
          }
        }
      }
    }
  }
}

/// The lockfile beside the source: a file's directory, the working directory
/// for an inline source.
fn lock_path(input: source.Input, cwd: String) -> String {
  case input {
    source.File(path:) ->
      filepath.join(filepath.directory_name(path), "eyg.lock")
    source.Code(_) | source.Stdin -> filepath.join(cwd, "eyg.lock")
  }
}

fn plural(entries: List(lock.Entry)) -> String {
  case entries {
    [_] -> ""
    _ -> "s"
  }
}
