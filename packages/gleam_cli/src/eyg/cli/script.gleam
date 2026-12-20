import eyg/cli/internal/arguments as cli_arguments
import eyg/cli/internal/config
import eyg/cli/internal/opt_in
import eyg/cli/internal/project_lock
import eyg/cli/report
import eyg/hub/cache
import eyg/interpreter/break
import eyg/interpreter/cast
import eyg/interpreter/state
import eyg/ir/tree as ir
import eyg/parser/diagnostic
import gleam/option.{type Option, None, Some}
import loam/execute
import loam/lock
import loam/records
import loam/source as source_io
import loam/store
import loam/system
import touch_grass/source

pub fn execute(
  input: source.Input,
  arguments: List(String),
  config: config.Config,
  format: report.Format,
) -> system.Effect(Result(Int, String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, input))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  // A syntax error is a diagnostic like every other failure: it names the file
  // and the bytes, and it goes on the channel.
  use node <- report.try_parse(
    source.parse_diagnostic_with(code, input, cwd, opt_in.blocks(config.opt_in)),
    format,
  )
  // The project lockfile beside the source, when there is one (M1.75): a
  // name pinned in it resolves through the pinned CID, records and the hub
  // only after.
  use lock_result <- system.then(project_lock.load(node, cwd))
  case lock_result {
    Error(reason) -> system.Done(Error(reason))
    Ok(locked) -> run_script(node, arguments, config, format, cwd, locked)
  }
}

fn run_script(
  source: ir.Node(source.Location),
  arguments: List(String),
  config: config.Config,
  format: report.Format,
  cwd: String,
  locked: Option(lock.Lockfile),
) -> system.Effect(Result(Int, String)) {
  opt_in.with_classes(source, cwd, config, fn(source) {
    let state =
      execute.State(
        config.client.origin,
        cache.empty(),
        store: Some(store.open(config.dirs)),
        records: Some(records.open(config.dirs)),
        offline: False,
        lock: locked,
      )
    // The synthetic `.script(arguments)` wrapper carries the user source's
    // location so any error here is rendered against the actual source.
    let user_meta = source.1
    let source = cli_arguments.wrap_call(source, arguments, user_meta)

    use #(result, _) <- system.then(execute.block(source, [], state))
    case result {
      Ok(#(Some(exit_code), _)) ->
        case cast.as_integer(exit_code) {
          Ok(exit_code) -> system.Done(Ok(exit_code))
          Error(reason) -> {
            use Nil <- report.write(
              report.diagnostics([
                execute.diagnose(reason, user_meta, state.Empty, cwd),
              ]),
              format,
            )
            system.Done(Ok(1))
          }
        }
      Ok(#(None, _)) -> system.Done(Ok(0))
      Error(#(reason, location, _, k)) -> {
        let diagnostic =
          execute.diagnose(reason, location, k, cwd)
          |> script_missing_field_hint(reason)
        use Nil <- report.write(report.diagnostics([diagnostic]), format)
        system.Done(Ok(1))
      }
    }
  })
}

/// `eyg script` runs a module's `script` field: a plain program that
/// evaluates to a bare record has no such field, and the generic
/// MissingField hint does not say so. Name the contract and the plain
/// runner instead.
fn script_missing_field_hint(
  diagnostic: diagnostic.Diagnostic,
  reason: state.Reason(source.Location),
) -> diagnostic.Diagnostic {
  case reason {
    break.MissingField("script", _) ->
      diagnostic.Diagnostic(
        ..diagnostic,
        hint: Some(
          "a script module is a record with a `script` field of type (List(String)) -> Int; for a plain program, use `eyg run` instead",
        ),
      )
    _ -> diagnostic
  }
}
