//// Compiling a program, and saying what this runtime cannot compile.
////
//// `capability.unsupported` runs on the parsed tree, before `compiler.to_js`
//// erases the meta for codegen. That is the only moment the positions the reader
//// typed are still attached to the nodes, so a construct with no shape in the
//// backend is reported at the bytes it appears in rather than crashing the
//// compiler (`E1`), and an effect the compiled runtime does not perform is named
//// before it reaches the host as a raw JavaScript failure (`E2`) or silently
//// returns a stub value (`E3`).
////
//// Nothing is emitted when the check fails: standard output stays empty and the
//// report travels on the one channel, in whichever encoding was asked for.
////
//// References are resolved before the capability check, by inlining the module
//// each one names (`eyg/cli/internal/inline`): the backend renders a
//// `Reference` as a break, so a compile that reaches codegen with a reference
//// still in the tree emits a program that throws. The resolved tree is what
//// both the capability check and codegen see.
////
//// `--refs <file>` makes the compile hermetic: content references resolve from
//// the refs file alone, and a CID it does not carry is a refusal. `--offline`
//// forbids every network fetch: a CID that is not on disk is named, not fetched.

import eyg/cli/diagnostics
import eyg/cli/internal/config
import eyg/cli/internal/contract
import eyg/cli/internal/inline
import eyg/cli/internal/opt_in
import eyg/cli/report
import eyg/compiler
import eyg/compiler/capability
import eyg/compiler/js
import eyg/ir/tree as ir
import filepath
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import loam/records
import loam/source as source_io
import loam/store
import loam/system
import touch_grass/source

pub fn execute(
  input: source.Input,
  config: config.Config,
  format: report.Format,
  refs: Option(String),
  offline: Bool,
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
  use refs_map <- system.then(load_refs(refs))
  use refs_map <- system.try(refs_map)
  // A relative import resolves against the importing module's directory; a
  // source without a file resolves against the working directory.
  let dir = case node.1.origin {
    source.Host(path:) -> filepath.directory_name(path)
    source.Inline | source.Content(..) | source.Release(..) -> cwd
  }
  let visited = case input {
    source.File(path) -> [path]
    _ -> []
  }
  let sources =
    inline.Sources(
      refs: refs_map,
      store: Some(store.open(config.dirs)),
      records: Some(records.open(config.dirs)),
      // Offline, or a hermetic refs map: the hub is not consulted.
      client: case offline {
        True -> None
        False -> Some(config.client)
      },
    )
  use node <- system.then(inline.resolve(node, dir, visited, sources))
  use node <- system.try(node)
  opt_in.with_classes(node, cwd, config, fn(program) {
    let refused =
      diagnostics.from_capability(capability.unsupported(program), cwd)
    use Nil <- report.halt_on(refused, format)
    // The same declaration the checker used. The backend needs it too: a granted
    // name is only meaningful in the emitted JavaScript if the emitted JavaScript
    // says where the function comes from.
    use grant <- system.then(contract.declare(config))
    use #(_grant, foreign) <- system.try(grant)
    let emitted =
      list.map(foreign, fn(function) {
        js.Foreign(
          name: function.name,
          export: function.export,
          module: function.module,
          arity: function.arity,
        )
      })
    use Nil <- system.then(
      system.stdout(compiler.to_js_with(
        program,
        dict.new(),
        js.basic(),
        emitted,
      )),
    )
    system.Done(Ok(0))
  })
}

/// The refs file, read and verified, or nothing.
///
/// The map is keyed by the CID's string form; every entry re-hashes to its
/// key before the resolver is handed it (recompute-on-read, as the block
/// store does for its own blocks).
fn load_refs(
  refs: Option(String),
) -> system.Effect(Result(Option(dict.Dict(String, ir.Node(Nil))), String)) {
  case refs {
    None -> system.Done(Ok(None))
    Some(path) -> {
      use contents <- system.then(system.read_file(path))
      case contents {
        Error(_) ->
          system.Done(Error("the refs file " <> path <> " could not be read"))
        Ok(contents) ->
          system.Done(result.map(inline.parse_refs_file(contents), Some))
      }
    }
  }
}
