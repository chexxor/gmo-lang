//// M4 publish strip (`docs/world/proposed/macros-via-packets.md`):
//// replace well-formed transformer lets in the top-level `let`
//// spine so the inference gate sees a plain-IR view of a
//// macro-bearing module. Storage is untouched — only the checked
//// tree is rewritten, and macro imports stay bare `#cid`.
////
//// A stripped transformer is replaced, at the same spine
//// position, by an arity-matched pass-through function
//// `(a0) -> { (a1) -> { ... -> a0 } }`. Dropping the let outright
//// would leave this module's own macro invocations undefined in
//// the checked view; the pass-through keeps every invocation
//// type-checking (arguments included) and lets a later core
//// definition shadow the name exactly as it shadows the
//// transformer.
////
//// The validation replicates
//// `eyg/analysis/macro_/expand.gleam:decode_transformer` because
//// this package resolves `eyg_analysis` from hex, which does not
//// ship the `macro_` pass. `Ok(Some(arity))` means the let is a
//// well-formed transformer; `Ok(None)` means an ordinary let;
//// `Error` means a record carrying a `transformer` field that is
//// not well-formed — rejected rather than passed through as an
//// ordinary record value.

import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/type_/binding
import eyg/analysis/type_/binding/error
import eyg/hub/schema
import eyg/ir/car
import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/dict
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import hub/cid
import hub/modules/bundle
import hub/modules/data
import hub/packages/data as packages
import hub/server/context.{type Context}
import hub/web/utils
import multiformats/cid/v1
import pog
import wisp

const max_upload = 500_000

pub fn share(
  request: Request(wisp.Connection),
  context: Context,
) -> Response(wisp.Body) {
  let request = wisp.set_max_body_size(request, max_upload)
  case utils.content_type(request) {
    Ok("application/json") -> share_module(request, context)
    Ok("application/vnd.ipld.car") -> share_bundle(request, context)
    _ ->
      wisp.unsupported_media_type(accept: ["application/json", car.content_type])
  }
}

fn share_module(
  request: Request(wisp.Connection),
  context: Context,
) -> Response(wisp.Body) {
  use source_text <- wisp.require_string_body(request)
  use source <- utils.do_decode(source_text, dag_json.decoder(Nil))
  let root = cid.from_tree(source)
  process_bundle(#(#(root, source), []), context, uploaded_by(request))
}

fn share_bundle(
  request: Request(wisp.Connection),
  context: Context,
) -> Response(wisp.Body) {
  use body <- wisp.require_bit_array_body(request)
  case car.decode(body) {
    Ok(file) ->
      case bundle.from_car(file) {
        Ok(bundle) -> process_bundle(bundle, context, uploaded_by(request))
        Error(reason) -> utils.api_reason(422, reason)
      }
    Error(reason) -> utils.api_reason(400, reason)
  }
}

fn process_bundle(bundle, context: Context, ip) {
  let #(#(cid, source), deps) = bundle
  let modules = list.reverse([#(cid, source), ..deps])
  case check_all(modules, empty(), context.db) {
    Ok(Nil) -> {
      use _ <- utils.db_result(pog.execute(
        data.insert_bundle(modules, ip),
        context.db,
      ))

      wisp.ok()
      |> wisp.json_body(json.to_string(schema.share_response_encode(cid)))
    }
    Error(Unsound(_)) -> utils.api_reason(422, "unsound")
    Error(MalformedTransformer(reason)) -> utils.api_reason(422, reason)
    Error(LookupFailed(_)) -> utils.api_reason(503, "db unavailable")
  }
}

type CheckError {
  Unsound(List(#(Nil, error.Reason)))
  MalformedTransformer(String)
  LookupFailed(pog.QueryError)
}

fn check_all(modules, cache: Cache, db) {
  case modules {
    [] -> Ok(Nil)
    [#(cid, source), ..rest] -> {
      case check_single(source, cache, db) {
        Ok(#(type_, cache)) -> {
          let modules = dict.insert(cache.modules, cid, Ok(type_))
          let cache = Cache(..cache, modules:)
          check_all(rest, cache, db)
        }
        Error(reason) -> Error(reason)
      }
    }
  }
}

fn check_single(
  source: ir.Node(Nil),
  cache: Cache,
  db: pog.Connection,
) -> Result(#(binding.Poly, Cache), CheckError) {
  // M4: the gate sees a plain-IR view of the module; storage
  // keeps the raw tree (see `checked_view`).
  case checked_view(source) {
    Error(reason) -> Error(MalformedTransformer(reason))
    Ok(checked) -> do_check(checked, cache, db)
  }
}

fn do_check(
  source: ir.Node(Nil),
  cache: Cache,
  db: pog.Connection,
) -> Result(#(binding.Poly, Cache), CheckError) {
  let analysis =
    infer.pure()
    |> infer.check(source)
    |> resolve_check(cache, db)
  case analysis {
    Ok(#(analysis, cache)) ->
      case infer.all_errors(analysis) {
        [] -> Ok(#(infer.poly_type(analysis), cache))
        errors -> Error(Unsound(errors))
      }
    Error(reason) -> Error(LookupFailed(reason))
  }
}

fn uploaded_by(request: Request(wisp.Connection)) -> String {
  request.get_header(request, "x-forwarded-for")
  |> result.unwrap("0.0.0.0")
  |> string.split(",")
  |> list.last
  |> result.map(string.trim)
  |> result.unwrap("0.0.0.0")
}

type Cache {
  Cache(
    modules: dict.Dict(v1.Cid, Result(binding.Poly, Nil)),
    releases: dict.Dict(ir.Release, Result(binding.Poly, Nil)),
  )
}

fn empty() {
  Cache(dict.new(), dict.new())
}

fn resolve_check(
  step: infer.Step(infer.Analysis(Nil)),
  cache: Cache,
  db: pog.Connection,
) -> Result(#(infer.Analysis(Nil), Cache), pog.QueryError) {
  case step {
    infer.Done(analysis) -> Ok(#(analysis, cache))
    infer.Lookup(ir.Content(cid), resume) -> {
      use #(result, cache) <- result.try(resolve_module(cid, cache, db))
      resolve_check(resume(result), cache, db)
    }
    infer.Lookup(ir.Package(..), resume) ->
      resolve_check(resume(Error(Nil)), cache, db)
    infer.Lookup(ir.Version(..), resume) ->
      resolve_check(resume(Error(Nil)), cache, db)
    infer.Lookup(ir.Pinned(release:), resume) -> {
      use #(result, cache) <- result.try(resolve_release(release, cache, db))
      resolve_check(resume(result), cache, db)
    }
    infer.Lookup(ir.Relative(..), resume) ->
      resolve_check(resume(Error(Nil)), cache, db)
  }
}

fn resolve_release(
  release: ir.Release,
  cache: Cache,
  db: pog.Connection,
) -> Result(#(Result(binding.Poly, Nil), Cache), pog.QueryError) {
  let Cache(releases:, ..) = cache

  case dict.get(releases, release) {
    Ok(cid) -> Ok(#(cid, cache))
    Error(_) -> {
      let query = packages.get_release(release.package, release.version)
      use #(found, cache) <- result.try(case pog.execute(query, db) {
        Ok(pog.Returned(rows: [found], ..)) -> {
          let cid = release.module
          case v1.to_string(cid) == found.module {
            True -> resolve_module(cid, cache, db)
            False -> Ok(#(Error(Nil), cache))
          }
        }
        Ok(pog.Returned(rows: [], ..)) -> Ok(#(Error(Nil), cache))
        Ok(pog.Returned(rows: _, ..)) -> Ok(#(Error(Nil), cache))
        Error(reason) -> Error(reason)
      })
      let releases = dict.insert(cache.releases, release, found)
      let cache = Cache(..cache, releases:)
      Ok(#(found, cache))
    }
  }
}

fn resolve_module(
  cid: v1.Cid,
  cache: Cache,
  db: pog.Connection,
) -> Result(#(Result(binding.Poly, Nil), Cache), pog.QueryError) {
  case dict.get(cache.modules, cid) {
    Ok(result) -> Ok(#(result, cache))
    Error(_) -> {
      let query = data.get(v1.to_string(cid))
      use #(found, cache) <- result.try(case pog.execute(query, db) {
        Ok(pog.Returned(rows: [module], ..)) -> {
          case json.parse(module.source, dag_json.decoder(Nil)) {
            Ok(source) ->
              // M4: stored modules were stripped before the
              // gate at publish time, but strip again here so a
              // dependent resolves the same plain-IR type. A
              // malformed transformer can only reach storage
              // via a direct DB insert; fail closed by making
              // the dependency unresolvable rather than
              // type-checking against a transformer-laden tree.
              case checked_view(source) {
                Error(_) -> Ok(#(Error(Nil), cache))
                Ok(checked) -> {
                  use #(analysis, cache) <- result.try(
                    infer.pure()
                    |> infer.check(checked)
                    |> resolve_check(cache, db),
                  )
                  // We assume no errors in loaded module
                  let type_ = infer.poly_type(analysis)
                  Ok(#(Ok(type_), cache))
                }
              }
            Error(json.UnableToDecode(errors)) ->
              Error(pog.UnexpectedResultType(errors))
            // Other errors should not be possible as the value was stored in a JSON column.
            Error(_) -> Error(pog.UnexpectedResultType([]))
          }
        }
        Ok(pog.Returned(rows: [], ..)) -> Ok(#(Error(Nil), cache))
        Ok(pog.Returned(rows: _, ..)) -> Ok(#(Error(Nil), cache))
        Error(reason) -> Error(reason)
      })
      let modules = dict.insert(cache.modules, cid, found)
      let cache = Cache(..cache, modules:)
      Ok(#(found, cache))
    }
  }
}

pub fn get(cid: String, context: Context) -> Response(wisp.Body) {
  use _cid <- decode_cid(cid)
  case pog.execute(data.get(cid), context.db) {
    Ok(pog.Returned(rows: [module], ..)) ->
      wisp.ok()
      |> wisp.json_body(module.source)
    Ok(pog.Returned(rows: [], ..)) -> wisp.no_content()
    Ok(_) -> wisp.internal_server_error()
    Error(_reason) -> wisp.response(503)
  }
}

/// The plain-IR view of a module for the gate: transformers
/// replaced by fresh-named pass-throughs, macro invocation
/// heads rewritten onto them, then — only when a transformer
/// was actually stripped — top-level lets that became
/// unreachable pruned (see `prune_unreachable_top_level`).
///
/// The head rewrite matters when a core definition shadows
/// the transformer name below it (`add_macros.gmo`: the
/// transformer `add` is arity 2, the core `add` below it is
/// arity 3 and needs a dictionary). Expansion matches call
/// sites by name before shadowing, so `add(1, 2)` is an
/// invocation; without the rewrite the checked view would
/// resolve it to the core and reject a sound macro module.
fn checked_view(source: ir.Node(Nil)) -> Result(ir.Node(Nil), String) {
  case strip_transformers(source) {
    Error(reason) -> Error(reason)
    Ok(#(stripped, renames)) ->
      case renames {
        [] -> Ok(stripped)
        _ -> {
          let rewritten = rewrite_macro_calls(stripped, renames, [])
          Ok(prune_unreachable_top_level(rewritten))
        }
      }
  }
}

/// Rewrite every `Apply` chain headed by a stripped
/// transformer name onto its fresh-named pass-through,
/// mirroring expansion's by-name matching. A non-function
/// binder of the same name shadows the transformer, as in
/// `macro_expand.expand_node`'s `shadowed`.
fn rewrite_macro_calls(
  node: ir.Node(Nil),
  renames: List(#(String, String)),
  shadowed: List(String),
) -> ir.Node(Nil) {
  case node {
    #(ir.Lambda(label, body), meta) -> #(
      ir.Lambda(label, rewrite_macro_calls(body, renames, shadowed)),
      meta,
    )
    #(ir.Let(label, definition, body), meta) -> {
      let definition = rewrite_macro_calls(definition, renames, shadowed)
      let shadowed = case definition {
        #(ir.Lambda(_, _), _) -> shadowed
        _ -> [label, ..shadowed]
      }
      #(
        ir.Let(label, definition, rewrite_macro_calls(body, renames, shadowed)),
        meta,
      )
    }
    #(ir.Apply(_func, _argument), meta) -> {
      let #(head, spine) = split_apply(node)
      let head = rewrite_head(head, renames, shadowed)
      rebuild_apply(head, spine, renames, shadowed, meta)
    }
    _ -> node
  }
}

fn rewrite_head(
  head: ir.Node(Nil),
  renames: List(#(String, String)),
  shadowed: List(String),
) -> ir.Node(Nil) {
  case head {
    #(ir.Variable(name), meta) ->
      case list.any(shadowed, fn(binder) { binder == name }) {
        True -> head
        False ->
          case list.find(renames, fn(pair) { pair.0 == name }) {
            Ok(#(_, fresh)) -> #(ir.Variable(fresh), meta)
            Error(Nil) -> head
          }
      }
    _ -> head
  }
}

/// Split an Apply chain into its head and the list of
/// arguments, outermost first.
fn split_apply(node: ir.Node(Nil)) -> #(ir.Node(Nil), List(ir.Node(Nil))) {
  case node {
    #(ir.Apply(func, argument), _) -> {
      let #(head, spine) = split_apply(func)
      #(head, [argument, ..spine])
    }
    _ -> #(node, [])
  }
}

/// Rebuild an Apply chain from a rewritten head, rewriting
/// each argument as it goes.
fn rebuild_apply(
  head: ir.Node(Nil),
  spine: List(ir.Node(Nil)),
  renames: List(#(String, String)),
  shadowed: List(String),
  meta,
) -> ir.Node(Nil) {
  case spine {
    [] -> head
    [argument, ..rest] ->
      rebuild_apply(
        #(
          ir.Apply(
            rebuild_apply(head, rest, renames, shadowed, meta),
            rewrite_macro_calls(argument, renames, shadowed),
          ),
          meta,
        ),
        [],
        renames,
        shadowed,
        meta,
      )
  }
}

/// Drop top-level lets no longer reachable from the tail
/// expression. Mirrors `macro_expand.prune_unreachable_top_level`
/// (gleam_cli) for the hub gate, which cannot import it: after
/// stripping, helpers used solely inside transformer bodies
/// become dead code, and such helpers commonly build nested
/// `Apply` chains by recursion, which inference rejects with
/// `Recursive` even though the program evaluates fine — the
/// helper never runs again, so dropping it before inference
/// changes no behaviour. Callers prune only when stripping
/// actually replaced something; macro-free programs keep every
/// binding, dead or not.
fn prune_unreachable_top_level(tree: ir.Node(Nil)) -> ir.Node(Nil) {
  let #(bindings, tail) = collect_spine(tree)
  prune_spine(tree, 0, needed_from_tail(bindings, tail))
}

/// Indices of the bindings in the transitive free-variable
/// closure of the tail expression, resolving each free
/// variable to the most recent preceding binding.
fn needed_from_tail(bindings, tail: ir.Node(Nil)) -> List(Int) {
  let free = ir.free_variables(tail, [])
  list.fold(free, [], fn(acc, name) {
    case resolve_preceding(bindings, list.length(bindings), name) {
      Some(found) ->
        case list.contains(acc, found) {
          True -> acc
          False -> needed_transitively(bindings, found, [found, ..acc])
        }
      None -> acc
    }
  })
}

fn needed_transitively(bindings, index: Int, acc: List(Int)) -> List(Int) {
  let free = binding_at_from(bindings, index).1 |> ir.free_variables([])
  list.fold(free, acc, fn(acc, name) {
    case resolve_preceding(bindings, index, name) {
      Some(found) ->
        case list.contains(acc, found) {
          True -> acc
          False -> needed_transitively(bindings, found, [found, ..acc])
        }
      None -> acc
    }
  })
}

fn binding_at_from(bindings, index: Int) -> #(String, ir.Node(Nil)) {
  case bindings {
    [] -> panic as "binding index out of range"
    [first, ..rest] ->
      case index == 0 {
        True -> first
        False -> binding_at_from(rest, index - 1)
      }
  }
}

fn resolve_preceding(bindings, index: Int, name: String) -> Option(Int) {
  resolve_preceding_from(bindings, index - 1, name)
}

fn resolve_preceding_from(bindings, index: Int, name: String) -> Option(Int) {
  case index < 0 {
    True -> None
    False ->
      case binding_at_from(bindings, index).0 == name {
        True -> Some(index)
        False -> resolve_preceding_from(bindings, index - 1, name)
      }
  }
}

fn prune_spine(
  tree: ir.Node(Nil),
  index: Int,
  needed: List(Int),
) -> ir.Node(Nil) {
  case tree {
    #(ir.Let(label, definition, body), meta) ->
      case list.contains(needed, index) {
        True -> #(
          ir.Let(label, definition, prune_spine(body, index + 1, needed)),
          meta,
        )
        False -> prune_spine(body, index + 1, needed)
      }
    _ -> tree
  }
}

/// The top-level `let` spine of a tree, in source order, plus
/// the remainder after the last top-level `let`.
fn collect_spine(
  tree: ir.Node(Nil),
) -> #(List(#(String, ir.Node(Nil))), ir.Node(Nil)) {
  case tree {
    #(ir.Let(label, definition, body), _meta) -> {
      let #(rest, remainder) = collect_spine(body)
      #([#(label, definition), ..rest], remainder)
    }
    _ -> #([], tree)
  }
}

/// Strip well-formed transformer lets, replacing each with a
/// fresh-named pass-through at the same spine position, and
/// returning the `(original, fresh)` pairs for the head
/// rewrite. The fresh name is `__m4_macro_<label>`; a module
/// that already binds that name is not expected in the wild.
fn strip_transformers(
  node: ir.Node(Nil),
) -> Result(#(ir.Node(Nil), List(#(String, String))), String) {
  case node {
    #(ir.Let(label, definition, body), meta) ->
      case decode_transformer(label, definition) {
        Error(reason) -> Error(reason)
        Ok(Some(arity)) -> {
          let fresh = "__m4_macro_" <> label
          use #(stripped, renames) <- result.try(strip_transformers(body))
          Ok(
            #(#(ir.Let(fresh, pass_through(arity), stripped), meta), [
              #(label, fresh),
              ..renames
            ]),
          )
        }
        Ok(None) -> {
          use #(stripped, renames) <- result.try(strip_transformers(body))
          Ok(#(#(ir.Let(label, definition, stripped), meta), renames))
        }
      }
    _ -> Ok(#(node, []))
  }
}

/// The arity-matched pass-through that stands in for a stripped
/// transformer in the checked view: binds `arity` arguments and
/// returns the first.
fn pass_through(arity) {
  pass_through_from(0, arity)
}

fn pass_through_from(index, arity) {
  let name = "__m4_arg_" <> int.to_string(index)
  case arity - index == 1 {
    True -> ir.lambda(name, ir.variable(name))
    False -> ir.lambda(name, pass_through_from(index + 1, arity))
  }
}

fn decode_transformer(
  label: String,
  value: ir.Node(Nil),
) -> Result(Option(Int), String) {
  case decode_record(value) {
    None -> Ok(None)
    Some(fields) ->
      case lookup(fields, "transformer") {
        None -> Ok(None)
        Some(lambda_node) ->
          case lambda_node {
            #(ir.Lambda(_, _), _) ->
              case contains_effect(lambda_node) {
                True ->
                  Error(
                    "transformer `"
                    <> label
                    <> "` body performs an effect; transformer bodies run at expansion time and must be effect-free",
                  )
                False ->
                  case lookup(fields, "effects") {
                    None ->
                      Error(
                        "transformer `"
                        <> label
                        <> "` is missing its `effects` field",
                      )
                    Some(effects) ->
                      case is_empty_list(effects) {
                        True -> Ok(Some(lambda_arity(lambda_node)))
                        False ->
                          Error(
                            "transformer `"
                            <> label
                            <> "` declares effects; only effects: [] is supported",
                          )
                      }
                  }
              }
            _ -> Error("transformer `" <> label <> "` should be a lambda")
          }
      }
  }
}

/// Count the binders of a (already validated) transformer lambda.
fn lambda_arity(node: ir.Node(Nil)) -> Int {
  case node {
    #(ir.Lambda(_, body), _) -> 1 + lambda_arity(body)
    _ -> 0
  }
}

/// Whether a transformer body contains a `Perform` or `Handle`
/// node anywhere: §3.1 bans effects in code the host evaluates
/// at expansion time. Every other expression constructor is a
/// leaf, so this walk covers the whole tree.
fn contains_effect(node: ir.Node(Nil)) -> Bool {
  case node {
    #(ir.Perform(_), _) | #(ir.Handle(_), _) -> True
    #(ir.Lambda(_, body), _) -> contains_effect(body)
    #(ir.Apply(func, argument), _) ->
      contains_effect(func) || contains_effect(argument)
    #(ir.Let(_, definition, body), _) ->
      contains_effect(definition) || contains_effect(body)
    _ -> False
  }
}

fn is_empty_list(node: ir.Node(Nil)) -> Bool {
  case node {
    #(ir.Tail, _) -> True
    _ -> False
  }
}

/// Decode a record literal: an `Apply(Apply(Extend(label),
/// value), rest)` chain on an `Empty` base, as the parser
/// desugars `{label: value, ...}`.
fn decode_record(node: ir.Node(Nil)) -> Option(List(#(String, ir.Node(Nil)))) {
  case node {
    #(ir.Empty, _) -> Some([])
    #(ir.Apply(func, rest), _) ->
      case func {
        #(ir.Apply(#(ir.Extend(label), _), value), _) ->
          case decode_record(rest) {
            Some(rest_fields) -> Some([#(label, value), ..rest_fields])
            None -> None
          }
        _ -> None
      }
    _ -> None
  }
}

fn lookup(
  fields: List(#(String, ir.Node(Nil))),
  name: String,
) -> Option(ir.Node(Nil)) {
  case fields {
    [] -> None
    [#(field, value), ..rest] ->
      case field == name {
        True -> Some(value)
        False -> lookup(rest, name)
      }
  }
}

fn decode_cid(cid, then) {
  case v1.from_string(cid) {
    Ok(#(cid, <<>>)) -> then(cid)
    _ -> wisp.bad_request("invalid CID")
  }
}
