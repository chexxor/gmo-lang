//// The opt-in switch, kept in one place.
////
//// `--classes <table>` is the only way to turn the two experiments on: the
//// class-dictionary pass that rewrites a class name into the dictionary chosen for
//// it, and the `"""` string blocks the lexer reads only while the pass is on. A
//// program that does not name the flag is lexed, parsed, checked and run exactly as
//// it was before the flag existed.
////
//// The pass used here is the pass `eyg elaborate` runs, so the command that prints a
//// rewrite and the commands that act on one read the same code. When the pass fails,
//// the command prints the same `error:`/`hint:` pairs `elaborate` prints and exits 1
//// without running anything: a half-rewritten program is not a program.

import eyg/analysis/class_/canonical
import eyg/analysis/class_/elaborate
import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/macro_/expand
import eyg/analysis/type_/binding
import eyg/analysis/type_/binding/debug
import eyg/analysis/type_/binding/error
import eyg/cli/internal/class_table
import eyg/cli/internal/config
import eyg/cli/internal/macro_expand
import eyg/cli/internal/project_lock
import eyg/hub/cache
import eyg/ir/dag_json
import eyg/ir/tree as ir
import eyg/parser/location
import filepath
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import loam/execute
import loam/lock
import loam/platform/computer
import loam/source as source_io
import loam/store
import loam/system
import multiformats/cid/v1
import touch_grass/interface
import touch_grass/source

/// The lexer accepts `"""` string blocks only under the flag.
pub fn blocks(opt_in: config.OptIn) -> Bool {
  opt_in.classes != None
}

/// The macro-expansion phase, as the commands compose it: the
/// program arrives already parsed, and the rest of the command runs
/// on the expanded tree. Macros are always on in the gmo binary:
/// there is no flag, and no flag-off view. Expansion runs upstream
/// of `with_classes`: a macro-introduced binding is an ordinary
/// binding by the time the class pass sees the tree. A pass that
/// cannot expand prints its failures and the command exits 1
/// without running anything: a half-expanded program is not a
/// program.
pub fn with_macros(
  tree: ir.Node(source.Location),
  cwd: String,
  config: config.Config,
  then: fn(ir.Node(source.Location)) -> system.Effect(Result(Int, String)),
) -> system.Effect(Result(Int, String)) {
  use transformers <- system.then(resolve_imported_transformers(
    tree,
    cwd,
    config,
  ))
  case transformers {
    Error(reasons) -> print_expansion_failures(reasons, then, tree)
    Ok(transformers) ->
      case macro_expand.expand_transformers(tree, transformers, False) {
        Ok(expanded) -> then(expanded)
        Error(failures) ->
          print_expansion_failures(
            list.map(failures, fn(failure) { failure.reason }),
            then,
            tree,
          )
      }
  }
}

fn print_expansion_failures(
  reasons: List(String),
  _then: fn(ir.Node(source.Location)) -> system.Effect(Result(Int, String)),
  _tree: ir.Node(source.Location),
) -> system.Effect(Result(Int, String)) {
  use Nil <- system.then(
    list.map(reasons, fn(reason) { system.stdout("error: " <> reason <> "\n") })
    |> system.each(),
  )
  system.Done(Error(""))
}

/// The top-level `let` bindings whose value is a published
/// reference: candidate imported transformers.
fn macro_imports(node: ir.Node(source.Location)) -> List(elaborate.External) {
  case node {
    #(ir.Let(label, #(ir.Reference(reference), _), body), _) ->
      list_prepend(
        elaborate.External(name: label, reference:),
        macro_imports(body),
      )
    _ -> []
  }
}

/// Resolve imported transformers offline: CID-pinned from the
/// local store, or read from a relative file. Named entries are
/// pinned through the lockfile, and a miss is a named failure,
/// never a hub fetch. Store blocks decode with a `Content`
/// meta so transformer bodies carry the origin they came from,
/// and are collected unconditionally.
fn resolve_imported_transformers(
  tree: ir.Node(source.Location),
  cwd: String,
  config: config.Config,
) -> system.Effect(
  Result(List(expand.MacroEntry(source.Location)), List(String)),
) {
  // Expansion is unconditional, so every bare-reference `let`
  // is a candidate here - including ordinary package imports
  // (`let {assert, expect} = @aok`, `let pantry = @pantry`,
  // `let helper = @helper`). Only `Content`, `Pinned` and
  // `Relative` references are macro imports; `Package` and
  // `Version` references are ordinary imports, left for the
  // normal pipeline, which lockfile-gates them itself.
  // Treating a named import as a transformer would refuse
  // every bare `@package` call in the language.
  let imports =
    list.filter(macro_imports(tree), fn(external) {
      case external.reference {
        ir.Content(_) | ir.Pinned(_) | ir.Relative(_) -> True
        _ -> False
      }
    })
  case imports {
    [] -> system.Done(Ok([]))
    _ -> {
      // Relative imports resolve from the directory of the file
      // that contains them, falling back to the working
      // directory for inline code.
      let base_dir = case tree {
        #(_, source.Location(origin: source.Host(path), ..)) ->
          filepath.directory_name(path)
        _ -> cwd
      }
      let block_store = store.open(config.dirs)
      use locked <- system.then(project_lock.load(tree, cwd))
      let locked = case locked {
        Ok(maybe) -> maybe
        Error(_) -> None
      }
      let state =
        execute.State(
          config.client.origin,
          cache.empty(),
          store: Some(block_store),
          records: None,
          offline: True,
          lock: None,
        )
      let #(pinned, _state) = pin_named_instances(imports, locked, state)
      resolve_imported_transformers_from(
        pinned,
        block_store,
        [],
        base_dir,
        config,
      )
    }
  }
}

fn resolve_imported_transformers_from(
  externals: List(elaborate.External),
  block_store: store.Store,
  acc: List(expand.MacroEntry(source.Location)),
  base_dir: String,
  config: config.Config,
) -> system.Effect(
  Result(List(expand.MacroEntry(source.Location)), List(String)),
) {
  case externals {
    [] -> system.Done(Ok(acc))
    [first, ..rest] ->
      case first.reference {
        ir.Content(cid) -> {
          use transformers <- system.then(fetch_macro_transformers(
            cid,
            block_store,
            first.name,
          ))
          case transformers {
            Ok(transformers) ->
              resolve_imported_transformers_from(
                rest,
                block_store,
                list_append(acc, transformers),
                base_dir,
                config,
              )
            Error(reasons) -> system.Done(Error(reasons))
          }
        }
        ir.Pinned(release) -> {
          use transformers <- system.then(fetch_macro_transformers(
            release.module,
            block_store,
            first.name,
          ))
          case transformers {
            Ok(transformers) ->
              resolve_imported_transformers_from(
                rest,
                block_store,
                list_append(acc, transformers),
                base_dir,
                config,
              )
            Error(reasons) -> system.Done(Error(reasons))
          }
        }
        // A relative import is read from the local file
        // system: its transformers (and, transitively, the
        // relative imports above them) join the expansion.
        ir.Relative(location) -> {
          use transformers <- system.then(
            fetch_relative_transformers(
              location,
              base_dir,
              first.name,
              config,
              [],
            ),
          )
          case transformers {
            Ok(transformers) ->
              resolve_imported_transformers_from(
                rest,
                block_store,
                list_append(acc, transformers),
                base_dir,
                config,
              )
            Error(reasons) -> system.Done(Error(reasons))
          }
        }
        // A named import (`@package` or `@package:version`) the
        // lockfile did not pin is a transformer import the host
        // cannot verify: refuse it by name rather than fetching
        // or executing it.
        ir.Package(_) | ir.Version(..) ->
          system.Done(
            Error([
              "macro import "
              <> first.name
              <> " is not pinned; run eyg add or eyg lock first",
            ]),
          )
      }
  }
}

/// Collect the transformers of a relatively imported file,
/// following its own relative imports transitively. `visited`
/// guards against cycles: a file already collected contributes
/// nothing twice.
fn fetch_relative_transformers(
  location: String,
  base_dir: String,
  name: String,
  config: config.Config,
  visited: List(String),
) -> system.Effect(
  Result(List(expand.MacroEntry(source.Location)), List(String)),
) {
  let path = case filepath.is_absolute(location) {
    True -> location
    False -> filepath.join(base_dir, location)
  }
  case list.contains(visited, path) {
    True -> system.Done(Ok([]))
    False -> {
      let visited = [path, ..visited]
      use code <- system.then(source_io.read_input(source.File(path)))
      case code {
        Error(_) ->
          system.Done(
            Error([
              "macro import "
              <> name
              <> " at "
              <> location
              <> " could not be read",
            ]),
          )
        Ok(code) -> {
          let input = source.File(path)
          case parse_imported_module(code, input, blocks(config.opt_in)) {
            Error(reason) ->
              system.Done(
                Error([
                  "macro import "
                  <> name
                  <> " at "
                  <> location
                  <> ": "
                  <> reason,
                ]),
              )
            Ok(node) -> {
              use nested <- system.then(fetch_nested_relative_transformers(
                node,
                filepath.directory_name(path),
                config,
                visited,
              ))
              case nested {
                Error(reasons) -> system.Done(Error(reasons))
                Ok(nested) ->
                  case expand.collect_transformers(node, True) {
                    // The home module's spine travels with its
                    // transformers, in source order, so a helper
                    // written above its transformer checks and
                    // evaluates in the importing program.
                    Ok(#(entries, _)) ->
                      system.Done(Ok(list_append(nested, entries)))
                    Error(failure) -> system.Done(Error([failure.reason]))
                  }
              }
            }
          }
        }
      }
    }
  }
}

fn fetch_nested_relative_transformers(
  node: ir.Node(source.Location),
  base_dir: String,
  config: config.Config,
  visited: List(String),
) -> system.Effect(
  Result(List(expand.MacroEntry(source.Location)), List(String)),
) {
  let relatives =
    list.filter(macro_imports(node), fn(external) {
      case external.reference {
        ir.Relative(_) -> True
        _ -> False
      }
    })
  fetch_relative_list(relatives, base_dir, config, visited, [])
}

fn fetch_relative_list(
  externals: List(elaborate.External),
  base_dir: String,
  config: config.Config,
  visited: List(String),
  acc: List(expand.MacroEntry(source.Location)),
) -> system.Effect(
  Result(List(expand.MacroEntry(source.Location)), List(String)),
) {
  case externals {
    [] -> system.Done(Ok(acc))
    [first, ..rest] ->
      case first.reference {
        ir.Relative(location) -> {
          use found <- system.then(fetch_relative_transformers(
            location,
            base_dir,
            first.name,
            config,
            visited,
          ))
          case found {
            Ok(found) ->
              fetch_relative_list(
                rest,
                base_dir,
                config,
                visited,
                list_append(acc, found),
              )
            Error(reasons) -> system.Done(Error(reasons))
          }
        }
        _ -> fetch_relative_list(rest, base_dir, config, visited, acc)
      }
  }
}

/// Parse an imported module the way the share path does: the
/// ordinary expression parse first, falling back to the block
/// parse so transformer-only modules are accepted.
fn parse_imported_module(
  code: String,
  input: source.Input,
  blocks: Bool,
) -> Result(ir.Node(source.Location), String) {
  case source.parse_input_with(code, input, blocks) {
    Ok(node) -> Ok(node)
    Error(reason) ->
      case source.parse_input_block_with(code, input, blocks) {
        Ok(node) -> Ok(node)
        Error(_) -> Error(reason)
      }
  }
}

fn fetch_macro_transformers(
  cid: v1.Cid,
  block_store: store.Store,
  name: String,
) -> system.Effect(
  Result(List(expand.MacroEntry(source.Location)), List(String)),
) {
  use contents <- system.then(store.get(block_store, cid))
  case contents {
    store.Missing ->
      system.Done(
        Error([
          "macro import "
          <> name
          <> " is not in the local store; run eyg add first",
        ]),
      )
    store.Corrupt(reason) -> system.Done(Error([reason]))
    store.Found(bytes) ->
      case
        json.parse_bits(
          bytes,
          dag_json.decoder(source.Location(
            origin: source.Content(cid),
            source: source.Json,
          )),
        )
      {
        Error(_) ->
          system.Done(
            Error([
              "macro import " <> name <> " is not a term in the codec grammar",
            ]),
          )
        Ok(node) ->
          case expand.collect_transformers(node, True) {
            // The home module's spine travels with its
            // transformers, in source order, so a helper
            // written above its transformer checks and
            // evaluates in the importing program.
            Ok(#(entries, _)) -> system.Done(Ok(entries))
            Error(failure) -> system.Done(Error([failure.reason]))
          }
      }
  }
}

fn list_prepend(a: a, list: List(a)) -> List(a) {
  [a, ..list]
}

fn list_append(a: List(a), b: List(a)) -> List(a) {
  case a {
    [] -> b
    [first, ..rest] -> list_prepend(first, list_append(rest, b))
  }
}

/// The class pass, as the commands compose it: the program arrives already parsed -
/// the diagnostic channel owns the parse step, so a syntax error is a positioned
/// diagnostic and not words from here - and the rest of the command runs on the
/// rewritten tree when a class table was given, on the tree as it stands when it was
/// not.
///
/// A table the command cannot read is plain words, the same the caller sends on the
/// channel for any boundary failure. A pass that cannot fill every hole prints the
/// same `error:`/`hint:` pairs `elaborate` prints and the command exits 1 without
/// running anything: a half-rewritten program is not a program.
pub fn with_classes(
  tree: ir.Node(source.Location),
  cwd: String,
  config: config.Config,
  then: fn(ir.Node(source.Location)) -> system.Effect(Result(Int, String)),
) -> system.Effect(Result(Int, String)) {
  case config.opt_in.classes {
    None -> then(tree)
    Some(table) -> {
      use decoded <- system.then(read_table(table, cwd))
      case decoded {
        Error(message) -> system.Done(Error(message))
        Ok(#(classes, instances, table_cid)) -> {
          use pass <- system.then(elaborate_tree(
            classes,
            instances,
            config,
            tree,
            table_cid,
            cwd,
          ))
          case pass {
            Ok(#(rewritten, _, _)) -> then(rewritten)
            Error(failures) -> {
              use Nil <- system.then(
                list.map(failures, fn(failure) { failure_lines(failure) })
                |> list.flatten
                |> list.map(system.stdout)
                |> system.each(),
              )
              system.Done(Error(""))
            }
          }
        }
      }
    }
  }
}

/// Read the class table the caller named: the classes it declares and the canonical
/// instances it points at. A table the command cannot read is a plain string error, the
/// same words `elaborate` prints for a bad table.
/// The decoded table plus the CID of the exact bytes it was read from: the
/// `--classes` override is a build input, and a lockfile or attestation
/// records this CID beside the pins it resolved (§5.3).
pub fn read_table(
  table: source.Input,
  cwd: String,
) -> system.Effect(
  Result(#(List(canonical.Class), List(elaborate.External), v1.Cid), String),
) {
  use table <- system.try(source.normalize_input(cwd, table))
  use table_code <- system.then(source_io.read_input(table))
  use table_code <- system.try(table_code)
  use classes <- system.try(class_table.decode_table(table_code))
  use instances <- system.try(class_table.decode_instances(table_code))
  use table_cid <- system.then(
    store.cid_of_bytes(bit_array.from_string(table_code)),
  )
  use table_cid <- system.try(table_cid)
  system.Done(Ok(#(classes, instances, table_cid)))
}

/// Elaborate with the table already decoded, looking up the type of every published
/// instance the table names. The result is the rewritten program and the dictionary
/// chosen for each hole, or the reasons the program could not be rewritten.
/// The table CID travels with the result so a caller can record the
/// `--classes` override as a build input (§5.3). Elaboration itself is
/// offline: names (`@packet:version`) are pinned at `add`/lock time, and
/// the pass resolves only what the local store already carries — a miss is
/// a named failure, never a hub fetch. A named entry is pinned through the
/// lockfile beside the entry (`eyg lock` resolved it); the pass types only
/// `Content`/`Pinned` externals by CID, so a pinned entry is rewritten to
/// its resolved CID here, before the pass runs.
pub fn elaborate_tree(
  classes: List(canonical.Class),
  instances: List(elaborate.External),
  config: config.Config,
  tree: ir.Node(source.Location),
  table_cid: v1.Cid,
  cwd: String,
) -> system.Effect(
  Result(
    #(ir.Node(source.Location), List(elaborate.Selection), v1.Cid),
    List(elaborate.Failure(source.Location)),
  ),
) {
  let context =
    infer.pure() |> infer.with_effects(interface.types(computer.effects()))
  let state =
    execute.State(
      config.client.origin,
      cache.empty(),
      // The local store is a fetch mechanism, not discovery: `lookup_reference`
      // consults it before the hub, so a published instance already landed
      // locally resolves offline. The store is opened here, once, for the
      // whole pass.
      store: Some(store.open(config.dirs)),
      records: None,
      offline: True,
      lock: None,
    )
  use locked <- system.then(project_lock.load(tree, cwd))
  let locked = case locked {
    Ok(maybe) -> maybe
    // A malformed lockfile beside the entry is a refusal at `eyg lock` /
    // `eyg check` time; here it simply means no named entry is pinned, so
    // the pass reports it as missing rather than fetching.
    Error(_) -> None
  }
  let #(instances, state) = pin_named_instances(instances, locked, state)
  use references <- system.then(instance_types(instances, state, dict.new()))
  system.Done(
    result.map(
      elaborate.elaborate(tree, classes, context, references, instances),
      fn(pair) { #(pair.0, pair.1, table_cid) },
    ),
  )
}

/// Rewrite every `Version` external the lockfile pins to the `Content` CID
/// it resolved. An unpinned named entry stays named, and the pass reports
/// it as a missing reference — elaboration never fetches to pin it.
fn pin_named_instances(
  instances: List(elaborate.External),
  locked: Option(lock.Lockfile),
  state: execute.State,
) -> #(List(elaborate.External), execute.State) {
  let #(state, pinned) =
    list.map_fold(instances, state, fn(state, instance) {
      case instance.reference, locked {
        ir.Version(package, version), Some(lockfile) ->
          case lock.get_version(lockfile, package, version) {
            Some(cid) -> #(
              state,
              elaborate.External(
                name: instance.name,
                reference: ir.Content(cid),
              ),
            )
            None -> #(state, instance)
          }
        _, _ -> #(state, instance)
      }
    })
  #(pinned, state)
}

/// The types of the published instances, in the form the pass and inference both read:
/// the dictionary keyed by content id that `j.check_with_references` answers lookups
/// from. A reference the hub cannot answer is left out rather than guessed at, and the
/// pass then reports it as a missing reference - the same words a program hears when it
/// imports a module that is not there.
fn instance_types(
  instances: List(elaborate.External),
  state: execute.State,
  found: Dict(v1.Cid, binding.Poly),
) -> system.Effect(Dict(v1.Cid, binding.Poly)) {
  case instances {
    [] -> system.Done(found)
    [first, ..rest] ->
      case first.reference {
        ir.Content(cid) ->
          case dict.has_key(found, cid) {
            True -> instance_types(rest, state, found)
            False -> {
              use #(result, state) <- system.then(execute.lookup_reference(
                cid,
                state,
              ))
              let found = case result {
                Ok(module) -> dict.insert(found, cid, module.type_)
                Error(_) -> found
              }
              instance_types(rest, state, found)
            }
          }
        // A named (`@packet:version`) entry is pinned to a `Content` CID at
        // `add`/lock time, before elaboration; the pass types only `Content`
        // and `Pinned` externals by CID, and this pass runs offline, so an
        // entry still named here is left out and the pass reports it as a
        // missing reference — never a hub fetch at elaborate time.
        _ -> instance_types(rest, state, found)
      }
  }
}

/// The dictionary chosen for one hole: the class, the head of the type the program pins
/// at the hole, and the instance that fills it - a binding of the program, or the
/// published module it was rewritten to reference.
pub fn selection_line(selection: elaborate.Selection) -> String {
  selection.class
  <> " "
  <> selection.head
  <> " -> "
  <> selection.instance
  <> case selection.origin {
    elaborate.InScope -> ""
    elaborate.Published(reference) -> " " <> reference_text(reference)
  }
}

/// The same spelling of a reference `debug` uses in an error message, so a selection
/// line and a report name the same module the same way.
fn reference_text(reference: ir.Reference) -> String {
  case reference {
    ir.Content(cid) -> "#" <> v1.to_string(cid)
    ir.Package(package) -> "@" <> package
    ir.Version(package, version) ->
      "@" <> package <> ":" <> int.to_string(version)
    ir.Pinned(release) ->
      "@"
      <> release.package
      <> ":"
      <> int.to_string(release.version)
      <> ":"
      <> v1.to_string(release.module)
    ir.Relative(location) -> location
  }
}

/// One pass failure as the lines a caller reads. `Unresolved` carries the location
/// inference wrote the error at, so it renders with a code span; every other failure is
/// about a class entry or a selection, which inference never located, so it renders bare.
pub fn failure_lines(
  failure: elaborate.Failure(source.Location),
) -> List(String) {
  case failure {
    elaborate.Unresolved(errors:) -> list.map(errors, render_inference_error)
    _ ->
      list.map(elaborate.to_reason(failure), fn(reason) {
        "error: "
        <> debug.render_reason(reason)
        <> "\n"
        <> "hint: "
        <> debug.hint(reason)
      })
  }
}

fn render_inference_error(error: #(source.Location, error.Reason)) -> String {
  // The same rendering `check` gives an inference error, so a class hole that the pass
  // cannot fill reads like any other type error in the source. The parser no longer
  // carries a general error renderer - the diagnostic channel owns those - so the
  // error, the hint and the source context are assembled here from the same walk the
  // renderer used to call.
  let #(at, reason) = error
  let lines = [
    "error: " <> debug.render_reason(reason),
    "hint: " <> debug.hint(reason),
  ]
  let code = source.code(at)
  let span = source.span(at)
  let context = case span {
    #(0, 0) -> []
    _ -> ["", ..location.source_context(code, span)]
  }
  string.join(list.append(lines, context), "\n")
}
