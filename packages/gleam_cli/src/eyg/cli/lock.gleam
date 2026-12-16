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
////   written whole or not at all.
//// - `eyg lock --verify <src>` re-resolves and diffs against the lockfile
////   beside the source: drift (a pin that no longer resolves to the pinned
////   CID), missing (a reference the lockfile does not pin) and stale (a pin
////   the source no longer references) each fail the run with exit 1.
//// - `eyg lock --merge <base> <ours> <theirs>` is the git merge driver: the
////   union of ours and theirs by name, written to ours; a name both sides
////   pin to different CIDs is a conflict, named and exited non-zero. v1 has
////   no deletions and no updates, so the base is read - a lockfile that does
////   not parse is a broken merge state - and not consulted.

import eyg/cli/internal/config
import eyg/cli/report
import eyg/hub/cache
import eyg/interpreter/simple_debug
import eyg/ir/tree as ir
import filepath
import gleam/dict
import gleam/int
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
  use resolved <- system.then(resolve_all(names, config))
  case resolved {
    Error(failures) -> system.Done(Error(string.join(failures, "\n")))
    Ok(entries) -> {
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
        <> " package"
        <> plural(entries)
        <> " in "
        <> path,
      ))
      system.Done(Ok(0))
    }
  }
}

/// `eyg lock --verify <src>`: re-resolve and diff against the lockfile.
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
            Ok(entries) -> diff(entries, pinned, path)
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
fn diff(
  entries: List(lock.Entry),
  pinned: lock.Lockfile,
  path: String,
) -> system.Effect(Result(Int, String)) {
  let drift =
    list.filter_map(entries, fn(entry) {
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
  case list.append(drift, list.append(missing, stale)) {
    [] -> {
      use Nil <- system.then(system.stdout(
        "The lockfile at " <> path <> " is current",
      ))
      system.Done(Ok(0))
    }
    [first, ..rest] -> system.Done(Error(string.join([first, ..rest], "\n")))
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
              store: Some(store.open(config.dirs)),
              records: Some(registry),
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
                  lock.Entry(name: name, cid: cid, record: "hub", iface: None),
                  ..entries
                ],
                failures,
              )
            Error(reason) ->
              resolve_loop(rest, registry, config, entries, [
                "the package @"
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
