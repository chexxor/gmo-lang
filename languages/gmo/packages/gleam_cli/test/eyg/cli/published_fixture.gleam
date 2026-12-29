// The published-form fixture for the package guide tests.
//
// guides/use/writing_tests_with_aok.md and guides/use/json.md name `@aok` and
// `@json`. A fence that names a package resolves it through the lookup
// ladder: lockfile (none in the test config) -> records registry (none) ->
// hub pull. The hub client performs its HTTP through `system.fetch`, and
// the loam sandbox gives a test an injectable network
// (`sandbox.with_network`), so the fixture answers the routes the pull
// path uses and the packages resolve without a network:
//
//   GET /packages/pull?since=N   the first page carries one release entry
//                                per package (json, aok, standard); later
//                                pages are empty - which is what ends the
//                                pull (an entry page would re-arm it);
//   GET /modules/<cid>           the module tree, as the canonical bytes
//                                the store hashes. The client recomputes
//                                the CID from the bytes it parses and
//                                compares, so the body must be the tree
//                                the advertised CID names.
//
// The bodies are PUBLISHED FORMS: a package's relative imports are
// rewritten to content references, the way `eyg share` publishes them
// (`share.do_load` in the CLI). The fixture rebuilds that form with a
// pure walker over `ir.rewrite_with` - the same walker the publish path
// uses - so a fetched module's `import "./encode.eyg"` becomes
// `Content(cid)` and resolves through `/modules/<cid>` instead of a file
// path a CID-origin module does not have.
//
// The standard package comes from `hub_fixture.standard()`; json and aok
// are published here from the repository's own sources. The pull carries
// all three releases, because encode.eyg's pinned `@standard:1:...`
// references resolve through the pull cache: the release entry for
// standard must be in `cache.releases` before encode's module evaluates.

import eyg/cli/helpers
import eyg/cli/hub_fixture
import eyg/hub/publisher
import eyg/ir/dag_json
import eyg/ir/tree as ir
import filepath
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/http/request.{type Request}
import gleam/http/response
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import midas/continuation
import midas/effect
import multiformats/cid/v1
import simplifile
import touch_grass/source
import untethered/ledger/schema as lschema

const json_root = "../../../../eyg_packages/json/index.eyg"

const aok_root = "../../../../eyg_packages/aok/source/index.eyg"

/// What the fixture answers for: every module body the fetch path may ask
/// for, keyed by the CID string the pull advertises, and the first pull
/// page carrying one release entry per package.
pub type Fixture {
  Fixture(modules: Dict(String, BitArray), pull: String)
}

/// A published package: the root module, and every dependency's block the
/// root's tree names by content reference.
type Published {
  Published(
    root_cid: v1.Cid,
    root_block: BitArray,
    dependencies: List(#(v1.Cid, BitArray)),
  )
}

/// The state threaded through the rewrite: the path -> CID memo, the
/// dependency blocks collected so far, and the first error, if any.
type State {
  State(
    loaded: Dict(String, v1.Cid),
    dependencies: List(#(v1.Cid, BitArray)),
    error: Option(String),
  )
}

/// Build the fixture: the standard package plus the published forms of
/// json and aok, and a pull page carrying all three releases.
pub fn packages() -> Result(Fixture, String) {
  let standard = hub_fixture.standard()
  use json <- result.try(publish_root(json_root))
  use aok <- result.try(publish_root(aok_root))
  let modules =
    dict.from_list(list.append(
      [#(v1.to_string(standard.cid), bit_array.from_string(standard.body))],
      list.append(entries(json), entries(aok)),
    ))
  let pull =
    pull_page([
      #(1, "json", json.root_cid),
      #(2, "aok", aok.root_cid),
      #(3, "standard", standard.cid),
    ])
  Ok(Fixture(modules:, pull:))
}

/// The root plus every dependency, as (CID, body) pairs the fixture serves.
fn entries(package: Published) -> List(#(String, BitArray)) {
  list.map(
    list.append([#(package.root_cid, package.root_block)], package.dependencies),
    fn(pair) { #(v1.to_string(pair.0), pair.1) },
  )
}

/// The first pull page: one release entry per package, in the shape the
/// ledger's response decoder expects. The signatory is any string the
/// decoder accepts: nothing on the pull path verifies it, and the fixture
/// is not a publishing tool.
fn pull_page(releases: List(#(Int, String, v1.Cid))) -> String {
  let entries =
    list.map(releases, fn(release) {
      let #(cursor, package, module) = release
      let payload =
        // The signatory is any CID the decoder accepts, as in hub_fixture:
        // nothing on the pull path verifies it, and the fixture is not a
        // publishing tool.
        publisher.first(module, "fixture-key", package, module)
        |> publisher.encode
        |> json.to_string
      lschema.ArchivedEntry(
        cursor:,
        cid: module,
        payload:,
        entity: module,
        sequence: 1,
        previous: None,
        type_: "release",
      )
    })
  json.to_string(lschema.entries_response_encode(entries))
}

/// Answer the fixture's two routes; anything else is a 404. Each request
/// path is recorded in the accumulator, so a test can assert which routes
/// were actually hit.
pub fn network(
  fixture: Fixture,
  request: Request(BitArray),
  log: List(String),
) -> #(Result(response.Response(BitArray), effect.FetchError), List(String)) {
  let answer = case request.path {
    "/packages/pull" ->
      case since(request) {
        0 -> answered(200, fixture.pull)
        _ -> answered(200, "{\"entries\":[]}")
      }
    "/modules/" <> requested ->
      case dict.get(fixture.modules, requested) {
        Ok(body) -> Ok(response.new(200) |> response.set_body(body))
        Error(Nil) -> answered(404, "")
      }
    _ -> answered(404, "")
  }
  #(answer, [request.path, ..log])
}

fn answered(
  status: Int,
  body: String,
) -> Result(response.Response(BitArray), effect.FetchError) {
  Ok(response.new(status) |> response.set_body(bit_array.from_string(body)))
}

/// The pull's `since` parameter: 0 on the first pull (the query is empty -
/// the defaults are left out), the last entry's cursor after that. A page
/// after the fixture's entries is empty, which is what ends the pull.
fn since(request: Request(BitArray)) -> Int {
  case request.query {
    Some(query) ->
      query
      |> string.split("&")
      |> list.filter_map(fn(pair) {
        case string.split(pair, "=") {
          ["since", value] ->
            case int.parse(value) {
              Ok(n) -> Ok(n)
              Error(_) -> Error(Nil)
            }
          _ -> Error(Nil)
        }
      })
      |> list.first
      |> result.unwrap(or: 0)
    None -> 0
  }
}

// ---------------------------------------------------------------------------
// The published form. The algorithm mirrors `share.do_load`: parse, rewrite
// every relative reference to the content reference of its dependency, and
// collect each dependency's canonical block. The difference is that the
// fixture is pure: it reads the repository's own sources with simplifile
// and walks the tree with `ir.rewrite_with` run to completion by the
// identity continuation.
// ---------------------------------------------------------------------------

fn publish_root(path: String) -> Result(Published, String) {
  use code <- result.try(read(path))
  use tree <- result.try(parse(code, path))
  let directory = filepath.directory_name(path)
  let initial = State(loaded: dict.new(), dependencies: [], error: None)
  let #(state, rewritten) =
    ir.rewrite_with(tree, initial, rewrite_reference(directory, [path]))(
      fn(value) { value },
    )
  case state.error {
    Some(reason) -> Error(reason)
    None ->
      Ok(Published(
        root_cid: helpers.cid_from_tree(rewritten),
        root_block: dag_json.to_block(rewritten),
        dependencies: state.dependencies,
      ))
  }
}

/// Publish one dependency and return its (CID, block) with the state
/// carrying the updated memo. The dependency's own block is collected here;
/// the root's block is collected by the caller, as in `share.do_load`.
fn publish_dependency(
  directory: String,
  path: String,
  visited: List(String),
  state: State,
) -> Result(#(v1.Cid, BitArray, State), String) {
  case state.error {
    Some(reason) -> Error(reason)
    None -> {
      use code <- result.try(read(path))
      use tree <- result.try(parse(code, path))
      let #(state, rewritten) =
        ir.rewrite_with(
          tree,
          state,
          rewrite_reference(directory, [path, ..visited]),
        )(fn(value) { value })
      case state.error {
        Some(reason) -> Error(reason)
        None ->
          Ok(#(
            helpers.cid_from_tree(rewritten),
            dag_json.to_block(rewritten),
            state,
          ))
      }
    }
  }
}

/// The rewrite step: a relative reference becomes the content reference of
/// its dependency, published on demand; a package or version reference is
/// an error, because the fixture publishes from sources only - every
/// package reference it cannot resolve here would be a broken published
/// form. Pinned references (encode.eyg's `@standard:1:...`) pass through
/// unchanged: they resolve through the pull cache at run time.
fn rewrite_reference(directory: String, visited: List(String)) {
  fn(state: State, node: #(ir.Expression(source.Location), source.Location)) {
    let #(exp, meta) = node
    case state.error {
      Some(_) -> continuation.return(#(state, node))
      None ->
        case exp {
          ir.Reference(ir.Relative(location:)) ->
            rewrite_relative(directory, visited, state, location, meta)
          ir.Reference(ir.Package(package:)) ->
            continuation.return(#(
              State(
                ..state,
                error: Some(
                  "unpinned package reference @"
                  <> package
                  <> " in a published form",
                ),
              ),
              node,
            ))
          ir.Reference(ir.Version(package:, version:)) ->
            continuation.return(#(
              State(
                ..state,
                error: Some(
                  "versioned package reference @"
                  <> package
                  <> ":"
                  <> int.to_string(version)
                  <> " in a published form",
                ),
              ),
              node,
            ))
          _ -> continuation.return(#(state, node))
        }
    }
  }
}

fn rewrite_relative(
  directory: String,
  visited: List(String),
  state: State,
  location: String,
  meta: source.Location,
) {
  case resolve_dependency(location, directory) {
    Error(_) ->
      continuation.return(#(
        State(..state, error: Some("cannot resolve " <> location)),
        #(ir.Reference(ir.Relative(location:)), meta),
      ))
    Ok(path) ->
      case dict.get(state.loaded, path) {
        Ok(cid) ->
          continuation.return(#(state, #(ir.Reference(ir.Content(cid)), meta)))
        Error(Nil) ->
          case list.any(visited, fn(parent) { parent == path }) {
            True ->
              continuation.return(#(
                State(..state, error: Some("import cycle at " <> path)),
                #(ir.Reference(ir.Relative(location:)), meta),
              ))
            False ->
              case
                publish_dependency(
                  filepath.directory_name(path),
                  path,
                  [path, ..visited],
                  state,
                )
              {
                Error(reason) ->
                  continuation.return(#(
                    State(..state, error: Some(reason)),
                    #(ir.Reference(ir.Relative(location:)), meta),
                  ))
                Ok(#(cid, block, state)) -> {
                  // A dependency shared by two importers is collected once,
                  // keyed by the CID its block hashes to (share.do_load).
                  let dependencies = case
                    list.key_find(state.dependencies, cid)
                  {
                    Ok(_) -> state.dependencies
                    Error(_) -> [#(cid, block), ..state.dependencies]
                  }
                  let state =
                    State(
                      ..state,
                      loaded: dict.insert(state.loaded, path, cid),
                      dependencies:,
                    )
                  continuation.return(#(
                    state,
                    #(ir.Reference(ir.Content(cid)), meta),
                  ))
                }
              }
          }
      }
  }
}

/// Resolve a dependency's location against the importing module's
/// directory. The CLI resolves through `file_system.resolve_path`, which
/// expands `..` segments - and that needs an absolute base. The fixture's
/// roots are repository-relative (the test process's CWD is the package
/// directory), and `filepath.expand` refuses a `..` that climbs past the
/// root of a RELATIVE path, so the fixture joins instead: the OS resolves
/// the joined path against the CWD when it reads, and `to_block` drops
/// node metadata - origin included - so a path spelling never reaches a
/// CID. The memo and the cycle check key on the joined string, stable for
/// one import spelling.
fn resolve_dependency(
  location: String,
  directory: String,
) -> Result(String, Nil) {
  case location {
    "" -> Error(Nil)
    _ ->
      case filepath.is_absolute(location) {
        True -> Ok(location)
        False -> Ok(filepath.join(directory, location))
      }
  }
}

fn read(path: String) -> Result(String, String) {
  case simplifile.read(path) {
    Ok(text) -> Ok(text)
    Error(_) -> Error("cannot read " <> path)
  }
}

fn parse(
  code: String,
  path: String,
) -> Result(ir.Node(source.Location), String) {
  case source.parse(code, source.Host(path:)) {
    Ok(tree) -> Ok(tree)
    Error(reason) -> Error("cannot parse " <> path <> ": " <> reason)
  }
}
