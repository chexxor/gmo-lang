//// Reference resolution for compile: inline every reference into its module
//// tree before `compiler.to_js` runs.
////
//// The compiler consumes a tree with no `Reference` left in it: the JS backend
//// renders a reference as a break (`UnsupportedExpression: "Reference"`), and
//// there is no substitution mechanism in the toolchain to take its place. A
//// module's top level is an expression - a chain of lets with a tail - so
//// splicing the dependency's tree into the position of the reference that
//// names it is type-correct, and the `ir.alpha` step of the existing compile
//// pipeline renames every binder with a fresh name, so a spliced subtree
//// cannot capture the importer's variables.
////
//// Where a reference resolves from, in order:
////
//// - a relative path: the file system, beside the importing module;
//// - a content CID: the refs file when one was given (hermetic: the map is
////   the only source), else the block store, else the hub. Every block that
////   arrives is verified - re-hashed to the name it answers to - before it
////   is spliced (recompute-on-read).
//// - a package name: the local record registry, then the content path for
////   the CID the record carries.
//// - a pinned release: the release's own module CID, through the content
////   path.
//// - a version reference: refused. A record carries one module and no
////   version, so `@name:version` has nothing local to resolve against.
////
//// The resolution walks the tree in the same continuation style as the
//// loader in `eyg/cli/share`, one module at a time, with the visited list
//// that turns a cycle into a refusal instead of a non-terminating walk.

import eyg/cli/internal/client
import eyg/cli/internal/resolve
import eyg/ir/cid
import eyg/ir/dag_json
import eyg/ir/tree as ir
import filepath
import gleam/crypto
import gleam/dict
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import loam/records
import loam/store
import loam/system
import midas/continuation.{type Continuation as K, return, then}
import multiformats/cid/v1
import touch_grass/file_system
import touch_grass/source

/// Where a reference may resolve from.
///
/// `refs` is the hermetic source: when it is `Some`, content references
/// resolve from that map alone - a CID the map does not carry is a refusal,
/// never a fall-through to the store or the hub. `client` is `None` when the
/// compile is offline: no network fetch happens, and a CID that is not on
/// disk is named as such.
pub type Sources {
  Sources(
    refs: Option(dict.Dict(String, ir.Node(Nil))),
    store: Option(store.Store),
    records: Option(records.Registry),
    client: Option(client.Client),
  )
}

/// Resolve every reference in `node` by inlining the module it names.
///
/// `directory` is where a relative import resolves against - the directory of
/// the importing module - and `visited` starts with the entry module's own
/// path so that an import of an ancestor is caught as a cycle.
pub fn resolve(
  node: ir.Node(source.Location),
  directory: String,
  visited: List(String),
  sources: Sources,
) -> system.Effect(Result(ir.Node(source.Location), String)) {
  do_resolve(node, directory, visited, sources)(fn(resolved) {
    system.Done(Ok(resolved))
  })
}

/// The refs file: a JSON map of a CID's string form to the module's block in
/// the codec grammar.
///
/// Every entry is verified before the map is handed to the resolver: the key
/// must be a CID that round-trips, and the block must hash to that CID. A
/// refs file is data like the block store, and a poisoned entry is caught
/// here rather than spliced into the output.
pub fn parse_refs_file(
  contents: String,
) -> Result(dict.Dict(String, ir.Node(Nil)), String) {
  case json.parse(contents, refs_decoder()) {
    Error(_) ->
      Error("the refs file is not a JSON map of a CID to a module block")
    Ok(raw) ->
      list.try_map(dict.to_list(raw), fn(entry) { verify_entry(entry) })
      |> result.map(dict.from_list)
  }
}

fn refs_decoder() {
  decode.dict(decode.string, dag_json.decoder(Nil))
}

fn verify_entry(
  entry: #(String, ir.Node(Nil)),
) -> Result(#(String, ir.Node(Nil)), String) {
  let #(text, block) = entry
  case v1.from_string(text) {
    Error(_) -> Error("the refs file key " <> text <> " is not a CID")
    Ok(#(cid, <<>>)) ->
      case cid_hashes_to(cid, block) {
        True -> Ok(#(text, block))
        False ->
          Error(
            "the refs file entry for " <> text <> " does not hash to its name",
          )
      }
    Ok(_) -> Error("the refs file key " <> text <> " is not a CID")
  }
}

/// The hash `cid.from_block` expects, as a pure continuation: `crypto.hash`
/// is a pure function, so the continuation just wraps its digest.
fn hash_sha256(bytes: BitArray) {
  return(crypto.hash(crypto.Sha256, bytes))
}

/// Does the block's canonical encoding hash to the CID it answers to?
fn cid_hashes_to(cid: v1.Cid, block: ir.Node(Nil)) -> Bool {
  let bytes = dag_json.to_block(block)
  // Pure: `crypto.hash` computes the digest and the continuation returns it,
  // so `from_block` rebuilds the CID without performing an effect.
  cid.from_block(bytes, hash_sha256)(fn(calculated) {
    v1.to_string(calculated) == v1.to_string(cid)
  })
}

fn halt(reason: String) {
  fn(_) { system.Done(Error(reason)) }
}

fn read_file(path: String) {
  system.ReadFile(path, _)
}

/// An effect lifted into the walk: the resolver composes effects through
/// continuations, and the host effects (the store, the hub client, the record
/// registry) arrive as `system.Effect` values. `system.then` is the bind; the
/// resume it hands back is the continuation's next step.
fn lift(effect: system.Effect(a)) -> K(system.Effect(_), a) {
  fn(resume) { system.then(effect, resume) }
}

fn do_resolve(
  node: ir.Node(source.Location),
  directory: String,
  visited: List(String),
  sources: Sources,
) -> K(system.Effect(_), ir.Node(source.Location)) {
  use #(_ctx, resolved) <- then(
    ir.rewrite_with(node, #(directory, visited, sources), fn(ctx, node_) {
      let #(directory, visited, sources) = ctx
      let #(exp, meta) = node_
      case exp {
        ir.Reference(reference:) -> {
          use outcome <- then(resolve_reference(
            reference,
            meta,
            directory,
            visited,
            sources,
          ))
          case outcome {
            Ok(inlined) -> return(#(#(directory, visited, sources), inlined))
            Error(reason) -> halt(reason)
          }
        }
        _ -> return(#(#(directory, visited, sources), #(exp, meta)))
      }
    }),
  )
  return(resolved)
}

fn resolve_reference(
  reference: ir.Reference,
  meta: source.Location,
  directory: String,
  visited: List(String),
  sources: Sources,
) -> K(system.Effect(_), Result(ir.Node(source.Location), String)) {
  case reference {
    ir.Relative(location:) ->
      resolve_relative(location, directory, visited, sources)
    ir.Content(cid:) -> resolve_content(cid, meta, sources)
    ir.Pinned(release:) -> resolve_content(release.module, meta, sources)
    ir.Package(package:) -> resolve_package(package, meta, sources)
    ir.Version(package:, version:) ->
      halt(
        "compile cannot resolve @"
        <> package
        <> ":"
        <> int.to_string(version)
        <> ": a record carries one module and no version; record the module or reference it by CID",
      )
  }
}

fn resolve_relative(
  location: String,
  directory: String,
  visited: List(String),
  sources: Sources,
) -> K(system.Effect(_), Result(ir.Node(source.Location), String)) {
  case file_system.resolve_path(Some(directory), location) {
    Error(_) ->
      halt(
        "the import " <> location <> " cannot be resolved from " <> directory,
      )
    Ok(path) ->
      case resolve.cycle_check(visited, path) {
        Error(_) ->
          halt(
            "the import "
            <> path
            <> " forms a cycle; a module cannot import a module that imports it",
          )
        Ok(Nil) -> {
          use code <- then(read_file(path))
          case code {
            Error(_) -> halt("the import " <> path <> " could not be read")
            Ok(code) ->
              case source.parse_input(code, source.File(path)) {
                Error(_) ->
                  halt("the import " <> path <> " could not be parsed")
                Ok(dependency) -> {
                  use inlined <- then(do_resolve(
                    dependency,
                    filepath.directory_name(path),
                    [path, ..visited],
                    sources,
                  ))
                  return(Ok(inlined))
                }
              }
          }
        }
      }
  }
}

fn resolve_content(
  cid: v1.Cid,
  meta: source.Location,
  sources: Sources,
) -> K(system.Effect(_), Result(ir.Node(source.Location), String)) {
  let text = v1.to_string(cid)
  case sources.refs {
    Some(refs) ->
      case dict.get(refs, text) {
        Error(Nil) ->
          halt(
            "the refs file has no entry for "
            <> text
            <> "; a compile given a refs file resolves content references from it alone",
          )
        Ok(block) -> return(Ok(splice(block, meta)))
      }
    None -> from_store_or_hub(cid, meta, sources)
  }
}

fn from_store_or_hub(
  cid: v1.Cid,
  meta: source.Location,
  sources: Sources,
) -> K(system.Effect(_), Result(ir.Node(source.Location), String)) {
  let text = v1.to_string(cid)
  case sources.store {
    Some(block_store) -> {
      use found <- then(lift(store.get(block_store, cid)))
      case found {
        store.Found(bytes) ->
          case json.parse_bits(bytes, dag_json.decoder(Nil)) {
            Error(_) ->
              halt(
                "the store block for "
                <> text
                <> " is not a term in the codec grammar",
              )
            Ok(block) -> return(Ok(splice(block, meta)))
          }
        store.Corrupt(reason) -> halt(reason)
        store.Missing -> from_hub(cid, meta, sources)
      }
    }
    None -> from_hub(cid, meta, sources)
  }
}

fn from_hub(
  cid: v1.Cid,
  meta: source.Location,
  sources: Sources,
) -> K(system.Effect(_), Result(ir.Node(source.Location), String)) {
  let text = v1.to_string(cid)
  case sources.client {
    None ->
      halt(
        "there is no block for "
        <> text
        <> " on disk, and an offline compile performs no fetch; land it with `eyg add` or give a refs file",
      )
    Some(hub_client) -> {
      use fetched <- then(lift(client.get_module(cid, hub_client)))
      case fetched {
        Error(reason) -> halt(reason)
        Ok(block) -> return(Ok(splice(block, meta)))
      }
    }
  }
}

fn resolve_package(
  package: String,
  meta: source.Location,
  sources: Sources,
) -> K(system.Effect(_), Result(ir.Node(source.Location), String)) {
  case sources.records {
    None -> halt("the name @" <> package <> " was given no record registry")
    Some(registry) -> {
      use record <- then(lift(records.get(registry, package)))
      case record {
        None ->
          halt(
            "there is no record for @"
            <> package
            <> "; land the cultivar with `eyg add` or reference the module by CID",
          )
        Some(record) -> resolve_content(record.module, meta, sources)
      }
    }
  }
}

/// A decoded block spliced in place of a reference: the block carries no
/// position of its own, so it takes the reference's location - the place the
/// reader typed - and diagnostics on the spliced tree blame those bytes.
fn splice(block: ir.Node(Nil), meta: source.Location) {
  ir.map_annotation(block, fn(_) { meta })
}
