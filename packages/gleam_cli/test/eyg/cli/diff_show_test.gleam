//// W3 — `eyg diff` / `eyg show`: the review tooling, end to end in the
//// sandbox, plus the pure walk the pruning contract is tested against.
////
//// The plan's contracts, one test each:
////
//// (a) a diff between two CIDs of a known module pair lists exactly the
////     intended edits, addressed by node path - here over a surgical record
////     pair (one integer in one export) and over a compact module pair whose
////     export set grows by one;
//// (b) identical content reports no changes, exit 0;
//// (c) `show` prints a fetched block's record binding if present, says so if
////     absent;
//// (d) both run offline from a store - the sandbox's refused-network default
////     is the offline machine;
//// (e) the diff reports the interface delta (exports / arity / effect rows)
////     and what in the consumer's closure reaches each changed subtree;
//// (f) unchanged subtrees are pruned by subtree equality - the walk's visit
////     count over a wide module with one deep edit stays proportional to the
////     edit, not the module.
////
//// Plus the fetch ladder's named refusals (a word that is not a CID, a block
//// no origin serves) and the argument parsing.
////
//// Well-formed documents throughout: the recorded malformed-input decoder
//// hang (`notes/dag-json-recursive-decoder-hang.md`) is not this suite's to
//// trigger.

import eyg/cli/args
import eyg/cli/diff
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/ir/dag_json
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import loam/os
import loam/sandbox
import loam/store
import loam/system
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin
import touch_grass/source

const now = 1_734_336_000_000

// ---------------------------------------------------------------------------
// fixtures
// ---------------------------------------------------------------------------

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn dirs() -> os.Directories {
  os.Directories(
    config_dir: "/project/.eyg/config",
    cache_dir: "/project/.eyg/cache",
    data_dir: "/project/.eyg/data",
  )
}

fn test_config() -> config.Config {
  config.Config(
    client: client.Client(origin: origin.https("hub.test"), mirrors: []),
    dirs: dirs(),
    styled: False,
    opt_in: config.off,
  )
}

/// The bytes a module written as this source hashes to, and the CID they
/// hash to - the same path `eyg add` lands, so the store's verification runs
/// on the real bytes.
fn module_bytes(code: String) -> #(BitArray, v1.Cid) {
  let assert Ok(parsed) = source.parse(code, source.Inline)
  let bytes = dag_json.to_block(parsed)
  let workflow = {
    use calculated <- system.then(store.cid_of_bytes(bytes))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(calculation), _) =
    sandbox.run(workflow, sandbox.sandbox())
  let assert Ok(cid) = calculation
  #(bytes, cid)
}

/// A project whose store carries the given blocks. The default sandbox
/// refuses every network fetch: this fixture IS the offline machine (the
/// review contract (d)).
fn project(blocks: List(#(v1.Cid, BitArray))) -> sandbox.Sandbox(Nil) {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd("/project")
    |> sandbox.with_now(now)
  list.fold(blocks, sandbox, fn(sb, pair) {
    sandbox.with_file_bits(
      sb,
      "/project/.eyg/data/eyg/blocks/" <> v1.to_string(pair.0),
      pair.1,
    )
  })
}

fn parse(code: String) -> #(BitArray, v1.Cid) {
  module_bytes(code)
}

// ---------------------------------------------------------------------------
// (a) the diff lists exactly the intended edits, by node path
// ---------------------------------------------------------------------------

pub fn the_diff_names_the_single_edit_by_node_path_test() {
  // The surgical pair: one integer inside one export's value. The record
  // `{a: 1, b: 2}` folds left-to-right, so the first field is the outermost
  // spine step and the second export's value sits at `a/f/a` - the edit is
  // one change, at one node path, and nothing else moves.
  let before_code = "{a: 1, b: 2}"
  let after_code = "{a: 1, b: 3}"
  let assert Ok(before_tree) = source.parse(before_code, source.Inline)
  let assert Ok(after_tree) = source.parse(after_code, source.Inline)

  let changes = diff.diff_trees(before_tree, after_tree)
  let assert [change] = changes
  assert change.path == "a/f/a"
  let assert Ok(int_two) = source.parse("2", source.Inline)
  let assert Ok(int_three) = source.parse("3", source.Inline)
  assert change.before == json.to_string(dag_json.to_data_model(int_two))
  assert change.after == json.to_string(dag_json.to_data_model(int_three))

  // And the same answer end to end, over store-carried blocks.
  let #(before_bytes, before_cid) = parse(before_code)
  let #(after_bytes, after_cid) = parse(after_code)
  let sandbox =
    project([#(before_cid, before_bytes), #(after_cid, after_bytes)])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    diff.diff(
      diff.Request(
        before: v1.to_string(before_cid),
        after: v1.to_string(after_cid),
        consumer: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "a/f/a: ")
  assert string.contains(output, "interface delta: none")
}

pub fn the_module_pair_names_the_added_export_and_its_reach_test() {
  // The compact pair: a module whose export set grows by one. The tail of the
  // let chain is where the edit lives: one change, at the tail's node path.
  let before_code = "let double = (x) -> { !int_add(x, x) }\n{double}"
  let after_code =
    "let double = (x) -> { !int_add(x, x) }\n"
    <> "let triple = (x) -> { !int_add(!int_add(x, x), x) }\n"
    <> "{double, triple}"
  let assert Ok(before_tree) = source.parse(before_code, source.Inline)
  let assert Ok(after_tree) = source.parse(after_code, source.Inline)

  let changes = diff.diff_trees(before_tree, after_tree)
  let assert [change] = changes
  assert change.path == "t"

  // The interface delta names the added export, and the consumer that selects
  // it is traced to the site that selects it.
  let #(before_bytes, before_cid) = parse(before_code)
  let #(after_bytes, after_cid) = parse(after_code)
  let sandbox =
    project([#(before_cid, before_bytes), #(after_cid, after_bytes)])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    diff.diff(
      diff.Request(
        before: v1.to_string(before_cid),
        after: v1.to_string(after_cid),
        consumer: Some(source.Code("let m = @edit\nm.triple")),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "exports: + triple")
  assert string.contains(output, "triple: selected at t")
}

// ---------------------------------------------------------------------------
// (b) identical content reports no changes, exit 0
// ---------------------------------------------------------------------------

pub fn identical_content_reports_no_changes_test() {
  let #(bytes, the_cid) = parse("{a: 1}")
  let sandbox = project([#(the_cid, bytes)])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    diff.diff(
      diff.Request(
        before: v1.to_string(the_cid),
        after: v1.to_string(the_cid),
        consumer: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "no changes")
  assert string.contains(output, v1.to_string(the_cid))
}

// ---------------------------------------------------------------------------
// (c) show prints the record binding, or says there is none
// ---------------------------------------------------------------------------

fn record_file(cid: v1.Cid) -> String {
  json.to_string(
    json.object([
      #("spec", json.string("eyg/pkg/1")),
      #("name", json.string("hello")),
      #("module", json.string(v1.to_string(cid))),
      #("trust", json.string("unkeyed")),
      #("added_at", json.int(now)),
    ]),
  )
}

pub fn show_prints_the_record_binding_when_one_exists_test() {
  let #(bytes, the_cid) = parse("{a: 1}")
  let sandbox =
    project([#(the_cid, bytes)])
    |> sandbox.with_files([
      #("/project/.eyg/data/eyg/records/hello.json", record_file(the_cid)),
    ])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    diff.show(diff.ShowRequest(cid: v1.to_string(the_cid)), test_config())
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  // The IR rendering first, then the binding.
  let assert Ok(parsed) = source.parse("{a: 1}", source.Inline)
  assert string.contains(output, dag_json.to_string(parsed))
  assert string.contains(
    output,
    "record: hello (added at " <> int.to_string(now) <> ")",
  )
}

pub fn show_says_when_no_record_binds_the_cid_test() {
  let #(bytes, the_cid) = parse("{a: 1}")
  let sandbox = project([#(the_cid, bytes)])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    diff.show(diff.ShowRequest(cid: v1.to_string(the_cid)), test_config())
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(
    output,
    "no record binds this CID " <> v1.to_string(the_cid),
  )
}

// ---------------------------------------------------------------------------
// (d) both run offline from the store
// ---------------------------------------------------------------------------

pub fn diff_and_show_run_offline_from_the_store_test() {
  // The project fixture IS the offline machine: the default sandbox refuses
  // every fetch, and both commands answer from the store alone.
  let #(before_bytes, before_cid) = parse("{a: 1, b: 2}")
  let #(after_bytes, after_cid) = parse("{a: 1, b: 3}")
  let sandbox =
    project([#(before_cid, before_bytes), #(after_cid, after_bytes)])

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    diff.diff(
      diff.Request(
        before: v1.to_string(before_cid),
        after: v1.to_string(after_cid),
        consumer: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(string.join(sandbox.stdout, "\n"), "a/f/a: ")

  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    diff.show(diff.ShowRequest(cid: v1.to_string(after_cid)), test_config())
    |> sandbox.run(sandbox)
  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "no record binds this CID")
}

// ---------------------------------------------------------------------------
// (e) the interface delta: exports, arity, effect rows
// ---------------------------------------------------------------------------

pub fn the_interface_delta_reports_exports_arity_and_effects_test() {
  // One shared export whose arity moves (a curried parameter - the record
  // binds the lambda itself, since an export that references a let-bound
  // variable carries arity zero), one added export, and one effect row the
  // after side declares and the before side does not.
  let before_code = "{f: (x) -> { x }, g: 1}"
  let after_code =
    "{f: (x) -> { (y) -> { x } }, g: 1,"
    <> " h: (x) -> { perform ReadFile({path: x}) }}"
  let #(before_bytes, before_cid) = parse(before_code)
  let #(after_bytes, after_cid) = parse(after_code)
  let sandbox =
    project([#(before_cid, before_bytes), #(after_cid, after_bytes)])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    diff.diff(
      diff.Request(
        before: v1.to_string(before_cid),
        after: v1.to_string(after_cid),
        consumer: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  assert string.contains(output, "exports: + h")
  assert string.contains(output, "arity: f: 1 -> 2")
  assert string.contains(output, "effects: + ReadFile")
}

pub fn the_consumer_reach_names_the_sites_of_a_changed_export_test() {
  // The reach section: a changed export with a consumer site, and one without.
  let before_code = "{f: (x) -> { x }, g: 1}"
  let after_code =
    "{f: (x) -> { (y) -> { x } }, g: 2,"
    <> " h: (x) -> { perform ReadFile({path: x}) }}"
  let #(before_bytes, before_cid) = parse(before_code)
  let #(after_bytes, after_cid) = parse(after_code)
  let sandbox =
    project([#(before_cid, before_bytes), #(after_cid, after_bytes)])
  let assert #(sandbox.Returned(Ok(0)), sandbox) =
    diff.diff(
      diff.Request(
        before: v1.to_string(before_cid),
        after: v1.to_string(after_cid),
        consumer: Some(source.Code("let f = @edit.f\nlet h = @edit.h\n{f, h}")),
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)

  let output = string.join(sandbox.stdout, "\n")
  // `f` changed arity and `h` was added: both are traced to their sites. `g`
  // changed value too, and the consumer has no site for it - the reach
  // section says so rather than staying silent.
  assert string.contains(output, "f: selected at v")
  assert string.contains(output, "h: selected at t/v")
  assert string.contains(output, "g: no site in the consumer selects it")
}

pub fn the_selection_sites_carry_the_cited_package_test() {
  // Pure: `@edit.triple` cites the package at the site; the report says so.
  let assert Ok(consumer) = source.parse("@edit.triple", source.Inline)
  let sites = diff.select_sites(consumer)
  let assert [site] = sites
  assert site.label == "triple"
  let assert Some(package) = site.package
  assert package == "edit"
}

// ---------------------------------------------------------------------------
// (f) unchanged subtrees are pruned by subtree equality
// ---------------------------------------------------------------------------

pub fn unchanged_subtrees_are_pruned_by_subtree_equality_test() {
  // A wide module: forty lets and a forty-field record, with ONE integer
  // edited deep in the let chain. The walk's visits stay proportional to the
  // edit; the changes are exactly the edited leaf's node path.
  let indexes = down_from(40, [])
  let lets_before =
    list.map(indexes, fn(index) {
      "let v" <> int.to_string(index) <> " = " <> int.to_string(index)
    })
    |> string.join("\n")
  let record_fields =
    list.map(indexes, fn(index) { "v" <> int.to_string(index) })
    |> string.join(", ")
  let before_code = lets_before <> "\n{" <> record_fields <> "}"
  let after_code = string.replace(before_code, "let v7 = 7", "let v7 = 8")

  let assert Ok(before_tree) = source.parse(before_code, source.Inline)
  let assert Ok(after_tree) = source.parse(after_code, source.Inline)

  let total = diff.count_nodes(before_tree)
  let #(changes, visited) = diff.diff_walk(before_tree, after_tree)

  // Exactly one edit: the eighth let's value, seven lets deep.
  let assert [change] = changes
  assert change.path == "t/t/t/t/t/t/t/v"

  // The visit count is the evidence: the walk saw the edited chain and the
  // pruned boundary - far fewer nodes than the module holds. (The 0.3
  // measurement on the real edit pair cut 94% of visited nodes; this is the
  // same mechanism over a wider module.)
  assert visited < total / 2
}

/// [n-1, n-2, ..., 0] in order - the stdlib has no range, and the module the
/// pruning test builds wants the indexes ascending.
fn down_from(limit: Int, acc: List(Int)) -> List(Int) {
  case limit {
    0 -> acc
    _ -> down_from(limit - 1, [limit - 1, ..acc])
  }
}

// ---------------------------------------------------------------------------
// the fetch ladder's named refusals
// ---------------------------------------------------------------------------

pub fn a_word_that_is_not_a_cid_is_named_test() {
  let sandbox = project([])
  let assert #(sandbox.Returned(Error(reason)), _) =
    diff.diff(
      diff.Request(
        before: "not a cid",
        after: v1.to_string(cid(1)),
        consumer: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(reason, "'not a cid' is not a CID")

  let assert #(sandbox.Returned(Error(reason)), _) =
    diff.show(diff.ShowRequest(cid: "not a cid"), test_config())
    |> sandbox.run(sandbox)
  // The CID parser's own words travel up, unchanged.
  assert string.contains(reason, "unsuppoted multibase encoding")
}

pub fn a_block_no_origin_serves_is_a_named_refusal_test() {
  // The store does not carry the block and the network is refused: the
  // client's ladder names every origin it tried, and nothing is guessed.
  let missing = cid(77)
  let sandbox = project([])
  let assert #(sandbox.Returned(Error(reason)), _) =
    diff.diff(
      diff.Request(
        before: v1.to_string(missing),
        after: v1.to_string(cid(78)),
        consumer: None,
      ),
      test_config(),
    )
    |> sandbox.run(sandbox)
  assert string.contains(
    reason,
    "no origin served the module " <> v1.to_string(missing),
  )
}

// ---------------------------------------------------------------------------
// the argument parsing
// ---------------------------------------------------------------------------

pub fn the_args_parse_diff_and_show_test() {
  let #(parsed, _) =
    args.parse(["diff", "cid-a", "cid-b", "--consumer", "-c", "m.f"])
  let assert args.Diff(
    before: "cid-a",
    after: "cid-b",
    consumer: Some(source.Code(code)),
  ) = parsed
  assert code == "m.f"

  let #(parsed, _) = args.parse(["show", "cid-a"])
  let assert args.Show(cid: "cid-a") = parsed

  let #(parsed, _) = args.parse(["diff", "only-one"])
  let assert args.InvalidArguments(_) = parsed

  let #(parsed, _) = args.parse(["diff", "cid-a", "cid-b", "--consumer"])
  let assert args.InvalidArguments(_) = parsed
}
