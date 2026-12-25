//// Run the class-dictionary elaboration pass over a program and print what it did.
////
//// This is the command whose whole job is the pass. `run`, `eval`, `check`, `compile`,
//// `parse` and `script` also run it, but only when the caller gives them a class table
//// with `--classes <table>`; without the flag they never touch it. Everything that runs
//// the pass goes through `eyg/cli/internal/opt_in.gleam`, so there is one implementation
//// and one switch. It takes the class
//// table as data (`eyg/cli/internal/class_table`) because the language has no
//// surface syntax for declaring a class, and prints the rewritten program as the
//// same IR JSON `eyg parse` prints, because that is the format the rewrite works
//// in and the only one this package can emit without inventing a printer.
////
//// What is printed, in order:
////
//// - one line per hole, in the order the pass walks the program:
////   `<class> <head> -> <instance>`;
//// - the rewritten program as IR JSON, one line, exactly what `dag_json` writes for
////   the tree the pass returned;
//// - on failure, one `error:`/`hint:` pair per class hole that could not be filled,
////   and no rewrite: the pass refuses to insert a partial selection set, and so does
////   this command, which exits 1.
////
//// Reports carry no source position except for the inference errors of the pass'
//// second check (`Unresolved`), which carry the location inference wrote them at, so
//// those render with the code span like any other analysis error.
////
//// The instances a class table names are fetched from the hub, so the pass checks a
//// published dictionary against the type inference will give it - the two read the same
//// table. What is still not done here: a program that `import`s a module is inferred
//// with only those instances in the reference table, because the pass does not run the
//// lookup loop `eyg check` does. That is a limit of the command, not of the pass, which
//// takes the same dictionary `check` builds.

import eyg/cli/internal/config
import eyg/cli/internal/opt_in
import eyg/cli/report
import eyg/ir/dag_json
import gleam/json
import gleam/list
import gleam/string
import loam/source as source_io
import loam/system
import touch_grass/source

pub fn execute(
  input: source.Input,
  table: source.Input,
  config: config.Config,
  format: report.Format,
) -> system.Effect(Result(Int, String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, input))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  // This command *is* the pass, so the blocks the pass reads are always on here.
  use tree <- system.try(source.parse_input_with(code, input, True))
  use table <- system.then(opt_in.read_table(table, cwd))
  case table {
    Error(message) -> Error(message) |> system.Done()
    Ok(#(classes, instances, table_cid)) -> {
      use pass <- system.then(opt_in.elaborate_tree(
        classes,
        instances,
        config,
        tree,
        table_cid,
        cwd,
      ))
      case pass {
        Error(failures) -> {
          let lines = list.map(failures, opt_in.failure_lines) |> list.flatten
          case format {
            report.Json -> {
              // The machine form is one report on standard error, like every
              // other command's failure; text mode keeps the lines on
              // standard output, as the tests pin.
              use Nil <- report.write(
                report.words(string.join(lines, "\n")),
                format,
              )
              Error("") |> system.Done()
            }
            _ -> {
              use Nil <- system.then(
                list.map(lines, system.stdout) |> system.each(),
              )
              Error("") |> system.Done()
            }
          }
        }
        Ok(#(rewritten, selections, _table_cid)) -> {
          use Nil <- system.then(
            list.map(selections, opt_in.selection_line)
            |> list.map(system.stdout)
            |> system.each(),
          )
          use Nil <- system.then(
            system.stdout(json.to_string(dag_json.to_data_model(rewritten))),
          )
          Ok(0) |> system.Done()
        }
      }
    }
  }
}
