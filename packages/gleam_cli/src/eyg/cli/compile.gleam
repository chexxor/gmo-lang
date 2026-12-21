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
////
//// The emitted JavaScript is cached (M5.5): a cache hit - the resolved
//// program's CID, the compiler and backend versions, the target, the contract
//// CID and the foreign set all equal - emits the stored bytes without running
//// codegen again. The cache lives under the platform cache directory, verifies
//// against its own CID on every read, and is always safe to delete.

import eyg/cli/diagnostics
import eyg/cli/internal/config
import eyg/cli/internal/contract
import eyg/cli/internal/inline
import eyg/cli/internal/opt_in
import eyg/cli/report
import eyg/compiler
import eyg/compiler/capability
import eyg/compiler/js
import eyg/compiler/version
import eyg/ir/cid
import eyg/ir/link as link_failure
import eyg/ir/tree as ir
import eyg/parser
import filepath
import gleam/crypto
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import loam/compile_cache
import loam/link
import loam/records
import loam/source as source_io
import loam/store
import loam/system
import midas/continuation.{return}
import multiformats/cid/v1
import touch_grass/source

pub fn execute(
  input: source.Input,
  config: config.Config,
  format: report.Format,
  refs: Option(String),
  offline: Bool,
) -> system.Effect(Result(Int, String)) {
  execute_with_options(
    input,
    config,
    format,
    refs,
    offline,
    js.Options(module: False, uncurried: False),
    [],
    [],
  )
}

pub fn execute_with_options(
  input: source.Input,
  config: config.Config,
  format: report.Format,
  refs: Option(String),
  offline: Bool,
  options: js.Options,
  answers: List(#(String, String)),
  externs: List(#(String, String, String, Int)),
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
  // Link externs before inlining: the declaration table is a property of
  // the source the author wrote, not of the resolved tree. A refusal
  // travels as words on the one channel, exit 1, stdout empty - the same
  // shape `eyg run` gives its link failures. With no answers at all,
  // behaviour is unchanged except that a module declaring externs now
  // refuses here instead of rendering a NotImplemented break.
  case declares_externs(code) {
    False ->
      compile_linked(
        cwd,
        input,
        config,
        format,
        refs,
        offline,
        options,
        node,
        externs,
      )
    True ->
      case
        link.plan_compile(code, source.input_origin(input), answers, externs)
      {
        Ok(filled) ->
          compile_linked(
            cwd,
            input,
            config,
            format,
            refs,
            offline,
            options,
            filled,
            externs,
          )
        Error(link.Unreadable(message)) -> {
          use Nil <- report.write(report.words(message), format)
          system.Done(Ok(1))
        }
        Error(link.Refused(failure)) -> {
          use Nil <- report.write(
            report.words(link_failure.report(failure)),
            format,
          )
          system.Done(Ok(1))
        }
        Error(link.EvaluationFailed(_)) ->
          panic as "link.plan_compile does not evaluate; no evaluation failure can reach the CLI"
      }
  }
}

/// Whether the source declares any `extern`. A grammar failure here is
/// not a link question (the diagnostic parse above already reported
/// it), so it falls through to the ordinary compile path.
fn declares_externs(code: String) -> Bool {
  case parser.block_with_declarations_from_string(code) {
    Ok(#(_, declarations, _)) -> declarations != []
    Error(_) -> False
  }
}

/// The compile tail after linking: inline, capability-check the filled
/// IR, and emit. `externs` are the foreign answers whose bindings join
/// the contract's foreign set in the emitted JavaScript.
fn compile_linked(
  cwd: String,
  input: source.Input,
  config: config.Config,
  format: report.Format,
  refs: Option(String),
  offline: Bool,
  options: js.Options,
  node: ir.Node(source.Location),
  externs: List(#(String, String, String, Int)),
) -> system.Effect(Result(Int, String)) {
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
    // The contract's own address, for the compile cache key (M5.5). declare
    // derives the grant from the contract, so the same CID yields the same
    // grant; resolving again here keeps the shared API untouched.
    use resolution <- system.then(contract.resolve(
      cwd,
      config.opt_in.contract,
      store.open(config.dirs),
    ))
    use resolution <- system.try(resolution)
    let contract_cid = case resolution {
      contract.Resolution(_, cid) -> Some(cid)
      contract.Default -> None
    }
    // The contract's foreign set plus the extern foreign answers, as the
    // one list codegen sees. The cache digest covers both, so a compile
    // with a different extern set never serves another's bytes.
    let emitted_foreign =
      list.append(
        list.map(foreign, fn(function) {
          js.Foreign(
            name: function.name,
            export: function.export,
            module: function.module,
            arity: function.arity,
          )
        }),
        list.map(externs, fn(entry) {
          js.Foreign(
            name: entry.0,
            export: entry.2,
            module: entry.1,
            arity: entry.3,
          )
        }),
      )
    let cache = compile_cache.open(config.dirs)
    let key =
      compile_cache.Key(
        program: program_cid(program),
        compiler: version.version,
        target: version.target,
        contract: contract_cid,
        foreign: foreign_digest(emitted_foreign),
        backend: version.backend_version,
      )
    use hit <- system.then(fetch_cached(cache, key, options))
    case hit {
      Ok(cached) -> {
        use Nil <- system.then(system.stdout(cached))
        system.Done(Ok(0))
      }
      Error(Nil) -> {
        let js_text =
          compiler.to_js_with_options(
            program,
            dict.new(),
            js.basic(),
            emitted_foreign,
            options,
          )
        // Best effort: a cache that cannot be written does not fail the
        // compile that fills it.
        use _ <- system.then(case options.module || options.uncurried {
          True -> system.Done(Ok(Nil))
          False -> compile_cache.store(cache, key, js_text)
        })
        use Nil <- system.then(system.stdout(js_text))
        system.Done(Ok(0))
      }
    }
  })
}

/// A non-default codegen option (module / uncurried) is not part of the
/// cache key, so such compiles skip the cache rather than risk serving
/// default bytes for a module-shaped request.
fn fetch_cached(
  cache: compile_cache.Cache,
  key: compile_cache.Key,
  options: js.Options,
) -> system.Effect(Result(String, Nil)) {
  case options.module || options.uncurried {
    True -> system.Done(Error(Nil))
    False -> compile_cache.fetch(cache, key)
  }
}

/// The compile cache key's program component: the CID of the canonical
/// (annotation-cleared) tree codegen receives. Positions do not affect the
/// emitted JavaScript, so they are not part of the key; every inlined
/// dependency and relative import is covered by content.
fn program_cid(program) -> v1.Cid {
  cid.from_tree(ir.clear_annotation(program), fn(bytes) {
    return(crypto.hash(crypto.Sha256, bytes))
  })(fn(calculated) { calculated })
}

/// The canonical digest of the foreign set: sorted by name, one entry per
/// line. The binding table stays out of the hash (research response 9): the
/// entries carry name, export, module and arity, never binding contents.
fn foreign_digest(foreign: List(js.Foreign)) -> String {
  foreign
  |> list.sort(fn(a, b) { string.compare(a.name, b.name) })
  |> list.map(fn(function) {
    function.name
    <> "/"
    <> function.export
    <> "/"
    <> function.module
    <> "/"
    <> int.to_string(function.arity)
  })
  |> string.join("\n")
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
