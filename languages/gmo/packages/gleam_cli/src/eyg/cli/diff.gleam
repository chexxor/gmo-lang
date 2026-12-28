//// `eyg diff` / `eyg show`: the review tooling (W3).
////
//// `eyg diff <cid> <cid>` compares two blocks of one module pair and reports
//// the edits between them **by node path** - the frozen layout grammar of
//// [spec/node_paths.md](../../../../../spec/node_paths.md): literal serialized
//// member names (`"0"`, `"l"`, `"v"`, `"t"`, `"b"`, `"f"`, `"a"`, ...), never
//// derived or pretty names. The 0.3 prototype's `shape()` labels ("let/x")
//// were stand-ins; this walk maps each node shape to the member names its
//// document is written with, per `eyg/ir/dag_json`.
////
//// Three layers of answer, because the node paths alone answer only "where":
////
//// 1. **the changes** - the deep walk, pruned by subtree equality: two
////    subtrees whose canonical JSON encodings are equal are equal subtrees -
////    the same bytes a subtree CID would name, compared before hashing (the
////    pruning contract). Unchanged subtrees stop the walk and are counted,
////    never descended.
//// 2. **the interface delta** - the module's export set (the Extend labels of
////    the record spine at the tail of its let chain, per `ir.record`), the
////    arity of each shared export (the leading nested-Lambda depth - the IR
////    cannot tell a curried parameter from a returned function, and the count
////    is the honest best-effort signature measure), and the declared effect
////    rows (the set of `ir.Perform` labels in the module).
//// 3. **the consumer reach** - with `--consumer <src>`, the sites in the
////    consumer that select each changed export (`Apply(Select(label), _)`;
////    `@pkg.export` parses as `Apply(Select("export"), Reference(Package))`).
////    Which package a selection resolves to is the checker's job, not this
////    tool's: the report names the package the site cites, and stops there.
////
//// `eyg show <cid>` prints the block's IR rendering and the record binding:
//// the local record registry's record whose `module` CID is this block's, or
//// the words that no record binds it.
////
//// The fetch ladder is store-first: `store.get` answers a block the store
//// already carries (verified on read), `Missing` falls to the hub client's
//// CID-verified origin-and-mirrors ladder, and `Corrupt` is a named refusal -
//// a poisoned store never falls through to the hub. Both commands therefore
//// run offline from a store that carries the blocks (the review contract).
////
//// One known reach: a block whose bytes hash to its CID but are not a valid
//// IR document decodes through `dag_json`'s decoder, which has the recorded
//// malformed-input hang (`notes/dag-json-recursive-decoder-hang.md`). Blocks
//// landed by the toolchain are canonical; an adversarial block is the
//// escalated bug's territory, not this command's.

import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/bit_array
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/string
import loam/records
import loam/source as source_io
import loam/store
import loam/system
import multiformats/cid/v1
import touch_grass/source

/// One `eyg diff` invocation: the two CIDs of one module pair, and the
/// optional consumer source whose closure reach the report traces.
pub type Request {
  Request(before: String, after: String, consumer: Option(source.Input))
}

/// One `eyg show` invocation: the CID whose block is rendered.
pub type ShowRequest {
  ShowRequest(cid: String)
}

/// One edit between the two trees: the node path that addresses it, and the
/// canonical JSON of the two subtrees that stand there. The canonical form is
/// structure-only (it drops metadata), so equal strings are equal subtrees.
pub type Change {
  Change(path: String, before: String, after: String)
}

/// A site in a consumer that selects a label: `Apply(Select(label), value)`.
/// The package the cited value names, when the site cites one (`@pkg.field`).
pub type Site {
  Site(label: String, path: String, package: Option(String))
}

/// One module's export: the label, the value it binds, and the node path of
/// the value inside the module's own tree. The spine walks outside-in, so the
/// first export sits at `f/a` and each nested one at another `a` first.
pub type Export(a) {
  Export(label: String, value: ir.Node(a), path: String)
}

/// The interface delta between two trees: what the export set gained and
/// lost, the arity moves of the shared exports, the shared exports whose
/// value subtree changed, and the effect rows gained and lost.
type Delta {
  Delta(
    added: List(String),
    removed: List(String),
    arity: List(#(String, Int, Int)),
    value_changed: List(String),
    effects_added: List(String),
    effects_removed: List(String),
  )
}

// ---------------------------------------------------------------------------
// the commands
// ---------------------------------------------------------------------------

pub fn diff(
  request: Request,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  case v1.from_string(request.before) {
    Error(_) ->
      system.Done(Error(
        "the first argument '" <> request.before <> "' is not a CID",
      ))
    Ok(#(before, _)) ->
      case v1.from_string(request.after) {
        Error(_) ->
          system.Done(Error(
            "the second argument '" <> request.after <> "' is not a CID",
          ))
        Ok(#(after, _)) ->
          // Identical content: CID equality is content equality, and the
          // review has nothing to say about a block compared with itself.
          case v1.to_string(before) == v1.to_string(after) {
            True -> {
              use Nil <- system.then(system.stdout(
                "no changes: both arguments name the same content "
                <> v1.to_string(before),
              ))
              system.Done(Ok(0))
            }
            False -> diff_fetched(before, after, request.consumer, config)
          }
      }
  }
}

fn diff_fetched(
  before: v1.Cid,
  after: v1.Cid,
  consumer: Option(source.Input),
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  use before_tree <- system.then(fetch_block(before, config))
  use before_tree <- system.try(before_tree)
  use after_tree <- system.then(fetch_block(after, config))
  use after_tree <- system.try(after_tree)
  // Different CIDs can still hold the same term - the codec sorts members,
  // but a hand-written block can serialize a term differently. Canonical
  // equality is the content answer.
  case canonical_json(before_tree) == canonical_json(after_tree) {
    True -> {
      use Nil <- system.then(system.stdout(
        "no changes: the two blocks hold the same content",
      ))
      system.Done(Ok(0))
    }
    False -> {
      let #(changes, _visited) = diff_walk(before_tree, after_tree)
      let delta = interface_delta(before_tree, after_tree)
      case consumer {
        None -> finish(changes, delta, None, before, after)
        Some(input) -> {
          use cwd <- system.then(system.cwd())
          use cwd <- system.try(cwd)
          use input <- system.try(source.normalize_input(cwd, input))
          use code <- system.then(source_io.read_input(input))
          use code <- system.try(code)
          case consumer_sites(code, input) {
            Error(reason) -> system.Done(Error(reason))
            Ok(sites) -> finish(changes, delta, Some(sites), before, after)
          }
        }
      }
    }
  }
}

pub fn show(
  request: ShowRequest,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  use #(cid, _) <- system.try(v1.from_string(request.cid))
  use tree <- system.then(fetch_block(cid, config))
  use tree <- system.try(tree)
  use Nil <- system.then(system.stdout(dag_json.to_string(tree)))
  let registry = records.open(config.dirs)
  use all_records <- system.then(records.all(registry))
  let binding = list.find(all_records, fn(record) { record.module == cid })
  use Nil <- system.then(system.stdout(binding_line(binding, cid)))
  system.Done(Ok(0))
}

fn binding_line(binding: Result(records.Record, Nil), cid: v1.Cid) -> String {
  case binding {
    Ok(record) ->
      "record: "
      <> record.name
      <> " (added at "
      <> int.to_string(record.added_at)
      <> ")"
    Error(Nil) -> "no record binds this CID " <> v1.to_string(cid)
  }
}

/// The store first, the hub after. `store.get` verifies the block on read, so
/// a block the store carries answers without a round trip and offline (the
/// review contract); `Corrupt` is a named refusal - a poisoned store never
/// falls through to the hub; `Missing` is the hub client's own CID-verified
/// origin-and-mirrors ladder.
fn fetch_block(
  cid: v1.Cid,
  config: config.Config,
) -> system.Effect(Result(ir.Node(Nil), String)) {
  let the_store = store.open(config.dirs)
  use found <- system.then(store.get(the_store, cid))
  case found {
    store.Found(bytes) ->
      system.Done(case json.parse_bits(bytes, dag_json.decoder(Nil)) {
        Ok(tree) -> Ok(tree)
        Error(_) ->
          Error(
            "the stored block "
            <> v1.to_string(cid)
            <> " does not decode as an IR document",
          )
      })
    store.Missing -> client.get_module(cid, config.client)
    store.Corrupt(reason) ->
      system.Done(Error(
        "the stored block " <> v1.to_string(cid) <> " is corrupt: " <> reason,
      ))
  }
}

/// The consumer's selection sites. A consumer that does not parse is named,
/// not guessed at: the reach section would be a guess over the wrong tree.
fn consumer_sites(
  code: String,
  input: source.Input,
) -> Result(List(Site), String) {
  case source.parse(code, source.input_origin(input)) {
    Ok(consumer) -> Ok(select_sites(consumer))
    Error(reason) -> Error("the consumer source does not parse: " <> reason)
  }
}

// ---------------------------------------------------------------------------
// the diff walk (pure - the pruning contract is tested against these)
// ---------------------------------------------------------------------------

/// The changes between two trees, by node path.
pub fn diff_trees(before: ir.Node(a), after: ir.Node(b)) -> List(Change) {
  diff_walk(before, after).0
}

/// The changes, and the nodes the walk visited. A pruned subtree counts as
/// visited and stops there: the count is the evidence that unchanged
/// subtrees were not descended (contract f).
pub fn diff_walk(
  before: ir.Node(a),
  after: ir.Node(b),
) -> #(List(Change), Int) {
  walk("", before, after)
}

fn walk(
  path: String,
  before: ir.Node(a),
  after: ir.Node(b),
) -> #(List(Change), Int) {
  // Subtree equality: the canonical JSON encoding is structure-only, so two
  // subtrees with equal encodings are the same bytes a subtree CID would
  // name. Pruning on it is conservative in the safe direction - it only stops
  // where the two sides are already known equal.
  case canonical_json(before) == canonical_json(after) {
    True -> #([], 1)
    False -> step(path, before, after)
  }
}

fn step(
  path: String,
  before: ir.Node(a),
  after: ir.Node(b),
) -> #(List(Change), Int) {
  case before.0, after.0 {
    ir.Variable(x), ir.Variable(y) -> leaf(path, x == y, before, after)
    ir.Lambda(x, body_before), ir.Lambda(y, body_after) ->
      case x == y {
        True -> descend(child_path(path, "b"), body_before, body_after)
        False -> changed(path, before, after)
      }
    ir.Apply(func_before, arg_before), ir.Apply(func_after, arg_after) -> {
      let #(func_changes, func_visits) =
        walk(child_path(path, "f"), func_before, func_after)
      let #(arg_changes, arg_visits) =
        walk(child_path(path, "a"), arg_before, arg_after)
      #(list.append(func_changes, arg_changes), func_visits + arg_visits + 1)
    }
    ir.Let(x, value_before, body_before), ir.Let(y, value_after, body_after) ->
      case x == y {
        True -> {
          let #(value_changes, value_visits) =
            walk(child_path(path, "v"), value_before, value_after)
          let #(body_changes, body_visits) =
            walk(child_path(path, "t"), body_before, body_after)
          #(
            list.append(value_changes, body_changes),
            value_visits + body_visits + 1,
          )
        }
        False -> changed(path, before, after)
      }
    ir.Extend(x), ir.Extend(y) -> leaf(path, x == y, before, after)
    ir.Select(x), ir.Select(y) -> leaf(path, x == y, before, after)
    ir.Overwrite(x), ir.Overwrite(y) -> leaf(path, x == y, before, after)
    ir.Tag(x), ir.Tag(y) -> leaf(path, x == y, before, after)
    ir.Case(x), ir.Case(y) -> leaf(path, x == y, before, after)
    ir.Perform(x), ir.Perform(y) -> leaf(path, x == y, before, after)
    ir.Handle(x), ir.Handle(y) -> leaf(path, x == y, before, after)
    ir.Builtin(x), ir.Builtin(y) -> leaf(path, x == y, before, after)
    ir.Binary(one), ir.Binary(other) ->
      leaf(path, bit_array.compare(one, other) == order.Eq, before, after)
    ir.Integer(one), ir.Integer(other) ->
      leaf(path, one == other, before, after)
    ir.String(one), ir.String(other) -> leaf(path, one == other, before, after)
    ir.Reference(one), ir.Reference(other) ->
      leaf(path, reference_equal(one, other), before, after)
    // The shapes that carry no payload reach here only when their canonical
    // encodings differ, which they cannot - but the walk stays total.
    ir.Empty, ir.Empty -> #([], 1)
    ir.Tail, ir.Tail -> #([], 1)
    ir.Cons, ir.Cons -> #([], 1)
    ir.Vacant, ir.Vacant -> #([], 1)
    ir.NoCases, ir.NoCases -> #([], 1)
    // A shape change: the subtree is replaced, and the whole of it is the
    // change. Node paths address positions, not meanings - a position whose
    // node became a different kind of node is one edit at that position.
    _, _ -> changed(path, before, after)
  }
}

fn descend(
  path: String,
  before: ir.Node(a),
  after: ir.Node(b),
) -> #(List(Change), Int) {
  let #(changes, visits) = walk(path, before, after)
  #(changes, visits + 1)
}

fn leaf(
  path: String,
  equal: Bool,
  before: ir.Node(a),
  after: ir.Node(b),
) -> #(List(Change), Int) {
  case equal {
    // Equal leaves are pruned above; the branch exists so the walk is total.
    True -> #([], 1)
    False -> changed(path, before, after)
  }
}

fn changed(
  path: String,
  before: ir.Node(a),
  after: ir.Node(b),
) -> #(List(Change), Int) {
  #(
    [
      Change(
        path:,
        before: canonical_json(before),
        after: canonical_json(after),
      ),
    ],
    1,
  )
}

/// The canonical JSON of a subtree: structure-only, the bytes a subtree CID
/// would name, compared before hashing.
fn canonical_json(tree: ir.Node(a)) -> String {
  json.to_string(dag_json.to_data_model(tree))
}

/// The path of a member one level down: the empty path is the root, and a
/// component joins with a slash - a non-root path has at least one component
/// and there is no empty intermediate component (spec/node_paths.md).
fn child_path(path: String, member: String) -> String {
  case path {
    "" -> member
    _ -> path <> "/" <> member
  }
}

fn reference_equal(one: ir.Reference, other: ir.Reference) -> Bool {
  case one, other {
    ir.Content(one), ir.Content(other) ->
      v1.to_string(one) == v1.to_string(other)
    ir.Package(one), ir.Package(other) -> one == other
    ir.Version(one, one_v), ir.Version(other, other_v) ->
      one == other && one_v == other_v
    ir.Pinned(one), ir.Pinned(other) ->
      one.package == other.package
      && one.version == other.version
      && v1.to_string(one.module) == v1.to_string(other.module)
    ir.Relative(one), ir.Relative(other) -> one == other
    _, _ -> False
  }
}

/// The nodes in a tree, every one counted once. The pruning test reads this
/// against the walk's visit count: a walk that visited every node pruned
/// nothing.
pub fn count_nodes(tree: ir.Node(a)) -> Int {
  let children = case tree.0 {
    ir.Lambda(_, body) -> count_nodes(body)
    ir.Apply(func, arg) -> count_nodes(func) + count_nodes(arg)
    ir.Let(_, value, body) -> count_nodes(value) + count_nodes(body)
    _ -> 0
  }
  1 + children
}

// ---------------------------------------------------------------------------
// the interface
// ---------------------------------------------------------------------------

/// The module's export set: the record spine at the tail of its let chain.
/// A module whose final expression is not an Extend/Apply record spine exports
/// nothing, and the export set is empty - honestly, not approximately.
pub fn module_exports(tree: ir.Node(a)) -> List(Export(a)) {
  spine_exports(final_expression(tree), "", [])
  |> list.reverse
}

fn final_expression(tree: ir.Node(a)) -> ir.Node(a) {
  case tree.0 {
    ir.Let(_, _, body) -> final_expression(body)
    _ -> tree
  }
}

fn spine_exports(
  node: ir.Node(a),
  path: String,
  acc: List(Export(a)),
) -> List(Export(a)) {
  case node.0 {
    ir.Empty -> acc
    ir.Apply(func, arg) ->
      case func.0 {
        ir.Apply(inner, value) ->
          case inner.0 {
            ir.Extend(label) ->
              spine_exports(arg, child_path(path, "a"), [
                Export(
                  label:,
                  value:,
                  path: child_path(child_path(path, "f"), "a"),
                ),
                ..acc
              ])
            _ -> acc
          }
        _ -> acc
      }
    _ -> acc
  }
}

fn export_of(
  exports: List(Export(a)),
  label: String,
) -> Result(Export(a), Nil) {
  list.find(exports, fn(export) { export.label == label })
}

/// The arity of a value: the leading nested-Lambda depth. Curried parameters
/// parse as nested single-arg lambdas; a value that is not a lambda has arity
/// zero. The IR cannot tell a curried parameter from a returned function, and
/// the count is the honest best-effort signature measure - no more.
fn arity(value: ir.Node(a)) -> Int {
  case value.0 {
    ir.Lambda(_, body) -> 1 + arity(body)
    _ -> 0
  }
}

/// The declared effect rows: the set of `ir.Perform` labels in the module.
fn perform_labels(tree: ir.Node(a), acc: List(String)) -> List(String) {
  case tree.0 {
    ir.Lambda(_, body) -> perform_labels(body, acc)
    ir.Apply(func, arg) -> perform_labels(arg, perform_labels(func, acc))
    ir.Let(_, value, body) -> perform_labels(body, perform_labels(value, acc))
    ir.Perform(label) -> [label, ..acc]
    _ -> acc
  }
}

fn interface_delta(before: ir.Node(a), after: ir.Node(a)) -> Delta {
  let exports_before = module_exports(before)
  let exports_after = module_exports(after)
  let labels_before = list.map(exports_before, fn(export) { export.label })
  let labels_after = list.map(exports_after, fn(export) { export.label })
  let added =
    list.filter(labels_after, fn(label) { !list.contains(labels_before, label) })
  let removed =
    list.filter(labels_before, fn(label) { !list.contains(labels_after, label) })
  let shared =
    list.filter(labels_after, fn(label) { list.contains(labels_before, label) })
  let arity_moves =
    list.filter_map(shared, fn(label) {
      arity_move(exports_before, exports_after, label)
    })
  let value_changed =
    list.filter_map(shared, fn(label) {
      value_change(exports_before, exports_after, label)
    })
  let effects_before =
    perform_labels(before, []) |> list.sort(string.compare) |> unique
  let effects_after =
    perform_labels(after, []) |> list.sort(string.compare) |> unique
  Delta(
    added:,
    removed:,
    arity: arity_moves,
    value_changed:,
    effects_added: list.filter(effects_after, fn(label) {
      !list.contains(effects_before, label)
    }),
    effects_removed: list.filter(effects_before, fn(label) {
      !list.contains(effects_after, label)
    }),
  )
}

/// `list.filter_map` keeps the `Ok` of a Result and drops the `Error`, so a
/// shared export whose arity did not move is dropped by returning `Error(Nil)`
/// - the drop is explicit, not a filter after the fact.
fn arity_move(
  exports_before: List(Export(a)),
  exports_after: List(Export(a)),
  label: String,
) -> Result(#(String, Int, Int), Nil) {
  case export_of(exports_before, label), export_of(exports_after, label) {
    Ok(before_export), Ok(after_export) ->
      case arity(before_export.value), arity(after_export.value) {
        n, m if n == m -> Error(Nil)
        n, m -> Ok(#(label, n, m))
      }
    _, _ -> Error(Nil)
  }
}

fn value_change(
  exports_before: List(Export(a)),
  exports_after: List(Export(a)),
  label: String,
) -> Result(String, Nil) {
  case export_of(exports_before, label), export_of(exports_after, label) {
    Ok(before_export), Ok(after_export) ->
      case diff_walk(before_export.value, after_export.value).0 {
        [] -> Error(Nil)
        _ -> Ok(label)
      }
    _, _ -> Error(Nil)
  }
}

/// The labels whose subtrees changed or whose membership changed: the exports
/// the consumer reach traces.
fn changed_labels(delta: Delta) -> List(String) {
  delta.added
  |> list.append(delta.removed)
  |> list.append(delta.value_changed)
}

fn unique(items: List(a)) -> List(a) {
  case items {
    [] -> []
    [first, ..rest] ->
      case rest {
        [next, ..more] if next == first -> unique(more)
        _ -> [first, ..unique(rest)]
      }
  }
}

// ---------------------------------------------------------------------------
// the consumer reach
// ---------------------------------------------------------------------------

/// Every site in a tree that selects a label: `Apply(Select(label), value)`.
/// The site's path addresses the selection expression itself.
pub fn select_sites(tree: ir.Node(a)) -> List(Site) {
  collect_sites(tree, "", [])
}

fn collect_sites(
  tree: ir.Node(a),
  path: String,
  acc: List(Site),
) -> List(Site) {
  case tree.0 {
    ir.Apply(func, arg) -> {
      let acc = case func.0 {
        ir.Select(label) -> [
          Site(label:, path:, package: case arg.0 {
            ir.Reference(ir.Package(package)) -> Some(package)
            _ -> None
          }),
          ..acc
        ]
        _ -> acc
      }
      collect_sites(
        arg,
        child_path(path, "a"),
        collect_sites(func, child_path(path, "f"), acc),
      )
    }
    ir.Lambda(_, body) -> collect_sites(body, child_path(path, "b"), acc)
    ir.Let(_, value, body) ->
      collect_sites(
        body,
        child_path(path, "t"),
        collect_sites(value, child_path(path, "v"), acc),
      )
    _ -> acc
  }
}

// ---------------------------------------------------------------------------
// the report
// ---------------------------------------------------------------------------

fn finish(
  changes: List(Change),
  delta: Delta,
  sites: Option(List(Site)),
  before_cid: v1.Cid,
  after_cid: v1.Cid,
) -> system.Effect(Result(Int, String)) {
  let lines =
    list.flatten([
      ["diff " <> v1.to_string(before_cid) <> " -> " <> v1.to_string(after_cid)],
      list.map(changes, render_change),
      interface_lines(delta),
      case sites {
        None -> []
        Some(sites) -> reach_lines(sites, changed_labels(delta))
      },
    ])
  use Nil <- system.then(system.stdout(string.join(lines, "\n") <> "\n"))
  system.Done(Ok(0))
}

fn render_change(change: Change) -> String {
  "  "
  <> change.path
  <> ": "
  <> shorten(change.before)
  <> " -> "
  <> shorten(change.after)
}

fn interface_lines(delta: Delta) -> List(String) {
  let exports = case delta.added, delta.removed {
    [], [] -> None
    added, removed ->
      Some(
        "  exports: "
        <> string.join(
          list.flatten([
            list.map(added, fn(label) { "+ " <> label }),
            list.map(removed, fn(label) { "- " <> label }),
          ]),
          " ",
        ),
      )
  }
  let arity = case delta.arity {
    [] -> None
    moves ->
      Some(
        list.map(moves, fn(move) {
          "  arity: "
          <> move.0
          <> ": "
          <> int.to_string(move.1)
          <> " -> "
          <> int.to_string(move.2)
        })
        |> string.join("\n"),
      )
  }
  let effects = case delta.effects_added, delta.effects_removed {
    [], [] -> None
    added, removed ->
      Some(
        "  effects: "
        <> string.join(
          list.flatten([
            list.map(added, fn(label) { "+ " <> label }),
            list.map(removed, fn(label) { "- " <> label }),
          ]),
          " ",
        ),
      )
  }
  case exports, arity, effects {
    None, None, None -> ["interface delta: none"]
    _, _, _ ->
      list.flatten([
        ["interface delta"],
        case exports {
          Some(line) -> [line]
          None -> []
        },
        case arity {
          Some(lines) -> string.split(lines, "\n")
          None -> []
        },
        case effects {
          Some(line) -> [line]
          None -> []
        },
      ])
  }
}

fn reach_lines(sites: List(Site), changed: List(String)) -> List(String) {
  case changed {
    [] -> ["consumer reach: no changed export to trace"]
    _ ->
      list.flatten(list.append(
        [["consumer reach"]],
        list.map(changed, fn(label) { site_lines(sites, label) }),
      ))
  }
}

fn site_lines(sites: List(Site), label: String) -> List(String) {
  let matches = list.filter(sites, fn(site) { site.label == label })
  case matches {
    [] -> ["  " <> label <> ": no site in the consumer selects it"]
    _ ->
      list.map(matches, fn(site) {
        "  " <> label <> ": selected at " <> site.path <> package_suffix(site)
      })
  }
}

fn package_suffix(site: Site) -> String {
  case site.package {
    Some(package) -> " (from @" <> package <> ")"
    None -> ""
  }
}

fn shorten(text: String) -> String {
  case string.length(text) {
    length if length > 96 -> string.concat([string.slice(text, 0, 93), "..."])
    _ -> text
  }
}
