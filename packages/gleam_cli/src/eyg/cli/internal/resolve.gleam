//// The lookup loop and the reference table, in one place: the machinery
//// `eyg check` walks its imports with, and the table `--classes` elaboration
//// answers its references from (H10).
////
//// `eyg check` type-checks a program whose imports are modules: inference
//// raises a `Lookup` for every reference, and the loop below answers it
//// through the lookup ladder - the lock tier, the record registry, the hub -
//// and for a relative import, the file system: read, parse, check the
//// dependency the same way, with a cycle guard. This module is that loop, so
//// the elaboration pass and the checker read imports through one
//// implementation.
////
//// `reference_table` is the pass' half: the elaboration pass is pure, so it
//// cannot walk the loop itself - the caller resolves every reference the
//// program and the class table name, and hands the pass the answers as a
//// `j.RefTable`. A reference the ladder cannot answer is left out rather than
//// guessed at: the pass then reports it as a missing reference, the same
//// words a program hears when an import is not there.
////
//// This module imports neither `eyg/cli/check` nor `eyg/cli/internal/opt_in`
//// (Gleam carries no import cycles): the checker and the opt-in switch both
//// call in here.

import eyg/analysis/class_/elaborate
import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/type_/binding.{type Mono, type Poly}
import eyg/ir/tree as ir
import filepath
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{Some}
import loam/execute
import loam/system
import multiformats/cid/v1
import touch_grass/file_system
import touch_grass/source

/// Check `step`, answering every `Lookup` through the lookup ladder: content
/// ids, package names, versions and pinned releases resolve through
/// `execute`, a relative import through the file system - read, parse, and
/// checked the same way, recursively, with the cycle guard. The errors of the
/// walk accumulate in `errors`; the resolved type of every reference travels
/// on the step.
pub fn check_loop(
  step: infer.Step(infer.Analysis(source.Location)),
  context: infer.Context,
  directory: String,
  state: execute.State,
  errors: List(infer.Report(source.Location)),
  visited: List(String),
) -> system.Effect(#(Poly, Mono, _, _)) {
  case step {
    infer.Done(analysis) ->
      system.Done(#(
        infer.poly_type(analysis),
        infer.type_(analysis),
        list.append(errors, infer.all_reports(analysis)),
        analysis,
      ))
    infer.Lookup(reference:, resume:) -> {
      use #(type_, state, errors) <- system.then(case reference {
        ir.Content(cid:) ->
          execute.take_type(execute.lookup_reference(cid, state), errors)
        ir.Package(package:) ->
          execute.take_type(execute.lookup_package(package, state), errors)
        ir.Version(package:, version:) ->
          execute.take_type(
            execute.lookup_version(package, version, state),
            errors,
          )
        ir.Pinned(release:) ->
          execute.take_type(execute.lookup_pinned(release, state), errors)
        ir.Relative(location:) ->
          case file_system.resolve_path(Some(directory), location) {
            Ok(path) ->
              case cycle_check(visited, path) {
                Ok(Nil) -> {
                  use code <- system.then(system.read_file(path))
                  case code {
                    Ok(code) ->
                      case source.parse_input(code, source.File(location)) {
                        Ok(dependency) -> {
                          let check =
                            check_loop(
                              infer.check(context, dependency),
                              context,
                              filepath.directory_name(path),
                              state,
                              errors,
                              [path, ..visited],
                            )
                          use #(poly, _type_, errors, _) <- system.map(check)
                          #(Ok(poly), state, errors)
                        }
                        Error(_reason) ->
                          system.Done(#(Error(Nil), state, errors))
                      }
                    Error(_reason) -> system.Done(#(Error(Nil), state, errors))
                  }
                }
                Error(_cycle) -> system.Done(#(Error(Nil), state, errors))
              }

            Error(_reason) -> system.Done(#(Error(Nil), state, errors))
          }
      })
      type_
      |> resume()
      |> check_loop(context, directory, state, errors, visited)
    }
  }
}

/// The path cycle guard: a module cannot import a module that imports it.
/// `visited` is the list of module paths the walk is inside of, innermost
/// first.
pub fn cycle_check(visited, path) {
  do_cycle_check(visited, path, [])
}

fn do_cycle_check(visited, path, acc) {
  case visited {
    [] -> Ok(Nil)
    [parent, ..] if parent == path -> Error([path, ..acc])
    [parent, ..rest] -> do_cycle_check(rest, path, [parent, ..acc])
  }
}

/// The reference table the elaboration pass answers lookups from: every
/// reference the class table names and every reference the program writes,
/// resolved through the lookup ladder - the answers `check_loop` gives - and
/// keyed the way the pass answers them. Content and pinned references are
/// keyed by content id; names, versions and relative imports by the canonical
/// spelling `ir.reference_to_string` gives them, the spelling the reports name
/// references by. A reference the ladder cannot answer is left out rather than
/// guessed at: the pass reports it as a missing reference, which is the true
/// statement when the import is not there, and a report - not a guess - when
/// the hub cannot be reached.
pub fn reference_table(
  instances: List(elaborate.External),
  tree: ir.Node(source.Location),
  cwd: String,
  state: execute.State,
) -> system.Effect(infer.RefTable) {
  let references = ir.list_references(tree)
  let directory = case tree.1.origin {
    source.Host(path:) -> filepath.directory_name(path)
    // A source without a file resolves imports against the working directory,
    // the way `check_from` does.
    _ -> cwd
  }
  let visited = case tree.1.origin {
    source.Host(path:) -> [path]
    _ -> []
  }
  use #(by_cid, state) <- system.then(instance_types(
    instances,
    state,
    dict.new(),
  ))
  use #(by_cid, by_reference) <- system.then(reference_facts(
    references,
    directory,
    visited,
    state,
    by_cid,
    dict.new(),
  ))
  system.Done(infer.RefTable(by_cid:, by_reference:))
}

/// The types of the references a program's source writes, resolved one by
/// one through the ladder. Each answer is keyed the way the pass answers it:
/// content and pinned by content id, the rest by the reference's canonical
/// spelling. An answer the ladder does not give is skipped - the reference is
/// simply not in the table, and the pass reports it.
fn reference_facts(
  references: List(ir.Reference),
  directory: String,
  visited: List(String),
  state: execute.State,
  by_cid: Dict(v1.Cid, Poly),
  by_reference: Dict(String, Poly),
) -> system.Effect(#(Dict(v1.Cid, Poly), Dict(String, Poly))) {
  case references {
    [] -> system.Done(#(by_cid, by_reference))
    [reference, ..rest] -> {
      use #(by_cid, by_reference, state) <- system.then(reference_fact(
        reference,
        directory,
        visited,
        state,
        by_cid,
        by_reference,
      ))
      reference_facts(rest, directory, visited, state, by_cid, by_reference)
    }
  }
}

fn reference_fact(
  reference: ir.Reference,
  directory: String,
  visited: List(String),
  state: execute.State,
  by_cid: Dict(v1.Cid, Poly),
  by_reference: Dict(String, Poly),
) -> system.Effect(#(Dict(v1.Cid, Poly), Dict(String, Poly), execute.State)) {
  case reference {
    ir.Content(cid:) -> {
      use #(type_, state, _errors) <- system.then(
        execute.take_type(execute.lookup_reference(cid, state), []),
      )
      system.Done(case type_ {
        Ok(poly) -> #(dict.insert(by_cid, cid, poly), by_reference, state)
        Error(Nil) -> #(by_cid, by_reference, state)
      })
    }
    ir.Pinned(release:) -> {
      use #(type_, state, _errors) <- system.then(
        execute.take_type(execute.lookup_pinned(release, state), []),
      )
      system.Done(case type_ {
        Ok(poly) -> #(
          dict.insert(by_cid, release.module, poly),
          by_reference,
          state,
        )
        Error(Nil) -> #(by_cid, by_reference, state)
      })
    }
    ir.Package(package:) -> {
      use #(type_, state, _errors) <- system.then(
        execute.take_type(execute.lookup_package(package, state), []),
      )
      system.Done(case type_ {
        Ok(poly) -> #(
          by_cid,
          dict.insert(by_reference, ir.reference_to_string(reference), poly),
          state,
        )
        Error(Nil) -> #(by_cid, by_reference, state)
      })
    }
    ir.Version(package:, version:) -> {
      use #(type_, state, _errors) <- system.then(
        execute.take_type(execute.lookup_version(package, version, state), []),
      )
      system.Done(case type_ {
        Ok(poly) -> #(
          by_cid,
          dict.insert(by_reference, ir.reference_to_string(reference), poly),
          state,
        )
        Error(Nil) -> #(by_cid, by_reference, state)
      })
    }
    ir.Relative(location:) -> {
      case file_system.resolve_path(Some(directory), location) {
        Ok(path) ->
          case cycle_check(visited, path) {
            Ok(Nil) -> {
              use code <- system.then(system.read_file(path))
              case code {
                Ok(code) ->
                  case source.parse_input(code, source.File(location)) {
                    Ok(dependency) -> {
                      // The dependency is checked in a pure context, the way
                      // `check_from` checks imports: an imported module has no
                      // top-level effects of its own to admit.
                      let check =
                        check_loop(
                          infer.check(infer.pure(), dependency),
                          infer.pure(),
                          filepath.directory_name(path),
                          state,
                          [],
                          [path, ..visited],
                        )
                      use #(type_, _mono, _errors, _analysis) <- system.map(
                        check,
                      )
                      #(
                        by_cid,
                        dict.insert(by_reference, location, type_),
                        state,
                      )
                    }
                    Error(_reason) ->
                      system.Done(#(by_cid, by_reference, state))
                  }
                Error(_reason) -> system.Done(#(by_cid, by_reference, state))
              }
            }
            Error(_cycle) -> system.Done(#(by_cid, by_reference, state))
          }

        Error(_reason) -> system.Done(#(by_cid, by_reference, state))
      }
    }
  }
}

/// The types of the published instances a class table names, keyed by content
/// id - the dictionary the pass and inference both read. A reference the hub
/// cannot answer is left out rather than guessed at, and the pass then reports
/// it as a missing reference.
fn instance_types(
  instances: List(elaborate.External),
  state: execute.State,
  found: Dict(v1.Cid, Poly),
) -> system.Effect(#(Dict(v1.Cid, Poly), execute.State)) {
  case instances {
    [] -> system.Done(#(found, state))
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
        // The decoder only produces content references, so this branch is the pass'
        // API reached from another caller, not a table the command wrote.
        _ -> instance_types(rest, state, found)
      }
  }
}
