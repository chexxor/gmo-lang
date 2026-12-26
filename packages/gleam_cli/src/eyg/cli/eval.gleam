import eyg/cli/internal/config
import eyg/cli/internal/contract
import eyg/cli/internal/opt_in
import eyg/cli/internal/project_lock
import eyg/cli/report
import eyg/hub/cache
import eyg/interpreter/expression
import eyg/interpreter/simple_debug
import eyg/ir/tree as ir
import gleam/option.{type Option, Some}
import loam/execute
import loam/lock
import loam/records
import loam/source as source_io
import loam/store
import loam/system
import touch_grass/source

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
  // A syntax error is a diagnostic like every other failure: it names the file
  // and the bytes, and it goes on the channel.
  use node <- report.try_parse(
    source.parse_diagnostic_with(code, input, cwd, opt_in.blocks(config.opt_in)),
    format,
  )
  // The project lockfile beside the source, when there is one: a name
  // pinned in it resolves through the pinned CID, records and the hub only
  // after.
  use lock_result <- system.then(project_lock.load(node, cwd))
  case lock_result {
    Error(reason) -> system.Done(Error(reason))
    Ok(locked) -> evaluated(node, config, format, cwd, locked)
  }
}

fn evaluated(
  node: ir.Node(source.Location),
  config: config.Config,
  format: report.Format,
  cwd: String,
  locked: Option(lock.Lockfile),
) -> system.Effect(Result(Int, String)) {
  opt_in.with_macros(node, cwd, config, fn(node) {
    opt_in.with_classes(node, cwd, config, fn(program) {
      // The declared boundary is read before the program runs: a name the host never
      // registered is not callable, exactly as a name the contract never granted is
      // not typeable.
      use declared <- system.then(contract.declare(config))
      use _ok <- system.try(declared)

      let state =
        execute.State(
          config.client.origin,
          cache.empty(),
          store: Some(store.open(config.dirs)),
          records: Some(records.open(config.dirs)),
          offline: False,
          lock: locked,
        )
      use #(result, _) <- system.then(execute.pure_loop(
        expression.execute(program, []),
        state,
      ))
      case result {
        Ok(value) -> {
          use Nil <- system.map(system.stdout(simple_debug.inspect(value)))
          Ok(0)
        }
        // A runtime failure is a diagnostic, so it goes to standard error here
        // rather than as a value the CLI entry happens to print.
        Error(#(reason, location, _env, k)) -> {
          use Nil <- report.write(
            report.diagnostics([execute.diagnose(reason, location, k, cwd)]),
            format,
          )
          system.Done(Ok(1))
        }
      }
    })
  })
}
