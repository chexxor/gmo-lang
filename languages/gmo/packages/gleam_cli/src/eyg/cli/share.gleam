import eyg/cli/check
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/hub/cache
import eyg/ir/cid
import eyg/ir/dag_json
import eyg/ir/tree as ir
import filepath
import gleam/crypto
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import loam/source as source_io
import loam/system
import midas/continuation.{type Continuation as K, return, then}
import multiformats/cid/v1
import touch_grass/file_system
import touch_grass/source

pub fn execute(
  input: source.Input,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  use cid <- system.then(upload(input, config))
  use cid <- system.try(cid)
  use Nil <- system.then(system.stdout(v1.to_string(cid)))
  system.Done(Ok(0))
}

/// Parse a module as the share path does: the ordinary expression parse
/// first, falling back to the block parse (a let/extern-only chain
/// parses to a `Vacant`-tailed tree) so transformer-only modules are
/// accepted. A genuinely broken module keeps the expression parse's
/// diagnostic.
pub fn parse_module(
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

/// Upload a module and its local imports, returning the bundled root CID.
pub fn upload(
  input: source.Input,
  config: config.Config,
) -> system.Effect(Result(v1.Cid, String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, input))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  use source <- system.try(source.parse_input(code, input))
  // TODO deduplicate this between other cli commands
  let #(dir, path) = case source.1.origin {
    source.Host(path:) -> #(filepath.directory_name(path), path)
    // source without a file resolves imports against the working directory.
    source.Inline -> #(cwd, "")
    source.Content(..) -> #(cwd, "")
    source.Release(..) -> #(cwd, "")
  }
  use bundle <- system.then(load(dir, path, source, cache.empty()))
  let bundle =
    result.map_error(bundle, fn(error) {
      case error {
        UnknownReference(reference) ->
          "unknown reference: " <> ir.reference_to_string(reference)
        FreeName(name) -> "free name: " <> name
      }
    })
  use bundle <- system.try(bundle)
  client.share_bundle(bundle, config.client)
}

fn halt(reason) {
  fn(_) { system.Done(Error(reason)) }
}

fn read_file(path) {
  system.ReadFile(path, _)
}

fn hash_sha256(bytes) {
  return(crypto.hash(crypto.Sha256, bytes))
}

// continuation based below

/// Why a load halted: an import the closure cannot resolve locally, or a
/// free name in a module — a variable with no `let`/lambda binding it. A free
/// name is always a typo, so the publish gate is to reject it, fail-closed and
/// offline: `share`, `pack` and `cid` all load through here, and none of them
/// elaborates or consults the hub to decide.
pub type LoadError {
  UnknownReference(ir.Reference)
  FreeName(String)
}

pub fn load(directory, path, source, cache) {
  do_load(directory, source, cache, [path], dict.new(), [], [])(fn(out) {
    let #(module, _loaded, dependencies, _sources) = out
    system.Done(Ok(#(module, dependencies)))
  })
}

/// `load`, plus the user-written text of every dependency block it
/// rewrote, keyed by the block's CID - the input `eyg bundle
/// --with-source` turns into `eyg/source/1` / `eyg/sourcemap/1`
/// attachments. The entry's own text is the caller's (it read it
/// first); this returns only the closure's.
pub fn load_with_sources(directory, path, source, cache) {
  do_load(directory, source, cache, [path], dict.new(), [], [])(fn(out) {
    let #(module, _loaded, dependencies, sources) = out
    system.Done(Ok(#(module, dependencies, sources)))
  })
}

/// Can't pass in halt as a parameter and have it's return type generic
/// Instead halt needs to return Never and use the polymorphic never.
pub type Never {
  Never(Never)
}

pub fn never(_: Never) -> a {
  panic as "will never be called."
}

fn do_load(
  directory: String,
  source: ir.Node(source.Location),
  cache: cache.Cache(c),
  visited: List(String),
  loaded: dict.Dict(String, v1.Cid),
  acc: List(#(v1.Cid, BitArray)),
  sources: List(#(v1.Cid, String)),
) -> K(system.Effect(_), _) {
  case ir.free_variables(source, []) {
    [] ->
      do_load_checked(directory, source, cache, visited, loaded, acc, sources)
    [name, ..] -> halt(FreeName(name))
  }
}

fn do_load_checked(
  directory: String,
  source: ir.Node(source.Location),
  cache: cache.Cache(c),
  visited: List(String),
  loaded: dict.Dict(String, v1.Cid),
  acc: List(#(v1.Cid, BitArray)),
  sources: List(#(v1.Cid, String)),
) -> K(system.Effect(_), _) {
  use #(_replaced, source) <- then(pin_k(source, cache, halt))
  use #(#(loaded, acc, sources), source) <- then(
    ir.rewrite_with(source, #(loaded, acc, sources), fn(state, node) {
      let #(loaded, acc, sources) = state
      let #(exp, meta) = node
      case exp {
        ir.Reference(ir.Relative(location:)) -> {
          case file_system.resolve_path(Some(directory), location) {
            Ok(path) ->
              case dict.get(loaded, path) {
                Ok(cid) ->
                  return(#(
                    #(loaded, acc, sources),
                    #(ir.Reference(ir.Content(cid)), meta),
                  ))
                Error(Nil) ->
                  case check.cycle_check(visited, path) {
                    Ok(Nil) -> {
                      use code <- then(read_file(path))
                      case code {
                        Ok(code) ->
                          case source.parse_input(code, source.File(location)) {
                            Ok(dependency) -> {
                              use #(#(cid, block), loaded, acc, inner_sources) <- then(
                                do_load(
                                  filepath.directory_name(path),
                                  dependency,
                                  cache,
                                  [path, ..visited],
                                  loaded,
                                  acc,
                                  sources,
                                ),
                              )
                              let loaded = dict.insert(loaded, path, cid)
                              let acc = case list.key_find(acc, cid) {
                                Ok(_) -> acc
                                Error(_) -> [#(cid, block), ..acc]
                              }
                              let sources = [
                                #(cid, code),
                                ..list.filter(
                                  inner_sources,
                                  fn(entry: #(v1.Cid, String)) {
                                    v1.to_string(entry.0) != v1.to_string(cid)
                                  },
                                )
                              ]
                              return(#(
                                #(loaded, acc, sources),
                                #(ir.Reference(ir.Content(cid)), meta),
                              ))
                            }
                            Error(_) ->
                              halt(UnknownReference(ir.Relative(path)))
                          }
                        Error(_) -> halt(UnknownReference(ir.Relative(path)))
                      }
                    }
                    Error(_) -> halt(UnknownReference(ir.Relative(path)))
                  }
              }
            Error(_) -> halt(UnknownReference(ir.Relative(location:)))
          }
        }
        _ -> return(#(#(loaded, acc, sources), #(exp, meta)))
      }
    }),
  )
  let block = dag_json.to_block(source)
  use cid <- then(cid.from_block(block, hash_sha256))
  return(#(#(cid, block), loaded, acc, sources))
}

// fn pin(source, cache) -> system.Effect(Result(_, _)) {
//   pin_k(source, cache, fn(reason) { fn(_) { system.Done(Error(reason)) } })(
//     fn(value) { system.Done(Ok(value)) },
//   )
// }

// try pin could return list of meta, result(new, failure)
fn pin_k(
  source: ir.Node(a),
  cache: cache.Cache(_),
  halt: fn(LoadError) -> K(t, _),
) -> K(t, #(List(#(a, ir.Release)), #(ir.Expression(a), a))) {
  ir.pin(source, fn(package, version) {
    case version {
      Some(version) ->
        case cache.unbound_release(cache, package, version) {
          Ok(module) ->
            ir.Release(package:, version:, module:)
            |> continuation.return()
          Error(Nil) -> halt(UnknownReference(ir.Version(package:, version:)))
        }
      None -> {
        case cache.package(cache, package) {
          Ok(cache.Entry(version:, module:, ..)) ->
            ir.Release(package:, version:, module:)
            |> continuation.return()
          Error(Nil) -> halt(UnknownReference(ir.Package(package)))
        }
      }
    }
  })
}
