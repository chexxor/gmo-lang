//// Weave M3 (W3.7): the transform table - one answer to "what can I do
//// here", rendered three ways by the host. Two layers of proof, as in the
//// chain tier:
////
//// - hermetic unit tests: the baseline rows are always there, the
////   insertMember/removeMember answers cross-check against `chain_at`
////   itself, refusals say why, and the move dry runs agree with the move
////   commands;
//// - the corpus sampling: for a sampled node of every corpus program the
////   table holds its invariants - the command ids in order, the baseline
////   enabled, enabled-implies-no-reason and the two chain cross-checks -
////   recorded like the W1.4/W3.5 suites.
////
//// The tier caps bound the re-parse cost (every dry run re-parses; a large
//// parse costs 50-70 ms - W1.3): small sixteen, medium and realistic eight,
//// large two. The caps are a cost bound, not a coverage doubt - the W2.2
//// and W3.5 precedents.

import eyg/parser/corpus_snapshot
import eyg/parser/cst
import eyg/parser/selection
import eyg/parser/transform
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{Some}
import gleam/string
import gleeunit/should

// The command ids, in table order - the shared vocabulary the host renders.
const command_ids = [
  "selectNode",
  "selectParent",
  "selectChild",
  "wrap",
  "abstract",
  "clear",
  "insertSibling",
  "addImport",
  "insertMember",
  "removeMember",
  "moveUp",
  "moveDown",
  "installHandler",
  "performCall",
]

const baseline_ids = ["selectNode", "selectParent", "selectChild"]

// `let xs = [1, 2, 3]`: the member `1` at byte 10.
const chain_list3 = "let xs = [1, 2, 3]\nxs"

// `let a = 1\nlet b = 2`: independent bindings; `2` at byte 18.
const two_lets = "let a = 1\nlet b = 2\nb"

// `let a = 1\nlet b = a`: the mover would dangle; `b`'s value at 18.
const dependent_lets = "let a = 1\nlet b = a\nb"

// A plain binding value: no chain around it; `5` at byte 8.
const plain_program = "let x = 5\nx"

fn row(text: String, path: selection.Path, id: String) -> transform.Applicable {
  let assert Ok(found) =
    list.find(transform.applicable(text, path), fn(row) { row.id == id })
  found
}

pub fn applicable_table_shape_test() {
  let assert Ok(parsed) = cst.parse(chain_list3)
  let assert Some(path) = selection.select_at(parsed, 10)
  let table = transform.applicable(chain_list3, path)
  table
  |> list.map(fn(row) { row.id })
  |> should.equal(command_ids)
}

pub fn applicable_baseline_always_enabled_test() {
  // The root path too - the baseline never disappears. The root is its own
  // parent, so `expand([])` is the root path.
  let assert Ok(parsed) = cst.parse(chain_list3)
  list.each(baseline_ids, fn(id) {
    row(chain_list3, [], id).enabled |> should.be_true()
    row(chain_list3, selection.expand([]), id).enabled |> should.be_true()
  })
  // And at a chain member, where surgery is possible.
  let assert Some(path) = selection.select_at(parsed, 10)
  list.each(baseline_ids, fn(id) {
    row(chain_list3, path, id).enabled |> should.be_true()
  })
}

pub fn applicable_chain_cross_check_test() {
  // insertMember/removeMember enabled <=> chain_at resolves (and, for
  // removal, the chain has a member to remove).
  let assert Ok(parsed) = cst.parse(chain_list3)
  let assert Some(path) = selection.select_at(parsed, 10)
  let kind = transform.chain_at(chain_list3, path)
  let insert = row(chain_list3, path, "insertMember")
  let remove = row(chain_list3, path, "removeMember")
  insert.enabled
  |> should.equal(case kind {
    Ok(_) -> True
    Error(_) -> False
  })
  remove.enabled
  |> should.equal(case kind {
    Ok(transform.ChainNoCases) -> False
    Ok(_) -> True
    Error(_) -> False
  })
}

pub fn applicable_refusals_say_why_test() {
  let assert Ok(parsed) = cst.parse(plain_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let insert = row(plain_program, path, "insertMember")
  insert.enabled |> should.be_false()
  insert.reason |> should.equal("no chain around the selection")
  // Every disabled row carries its reason; every enabled row none.
  list.each(transform.applicable(plain_program, path), fn(entry) {
    case entry.enabled {
      True -> entry.reason |> should.equal("")
      False -> string.is_empty(entry.reason) |> should.be_false()
    }
  })
}

pub fn applicable_move_cross_check_test() {
  // The dry runs agree with the move commands themselves.
  let assert Ok(parsed_two) = cst.parse(two_lets)
  let assert Some(path_b) = selection.select_at(parsed_two, 18)
  row(two_lets, path_b, "moveUp").enabled |> should.be_true()
  transform.move_up(two_lets, path_b) |> should.be_ok()
  let assert Ok(parsed_dep) = cst.parse(dependent_lets)
  let assert Some(path_dep) = selection.select_at(parsed_dep, 18)
  let move_up = row(dependent_lets, path_dep, "moveUp")
  move_up.enabled |> should.be_false()
  string.contains(move_up.reason, "references <a>") |> should.be_true()
  let assert Some(path_a) = selection.select_at(parsed_dep, 8)
  let move_down = row(dependent_lets, path_a, "moveDown")
  move_down.enabled |> should.be_false()
  string.contains(move_down.reason, "next binding references <a>")
  |> should.be_true()
}

// --- the corpus sampling ----------------------------------------------------

pub fn applicable_corpus_sampling_test() {
  let results =
    list.map(corpus_snapshot.corpus, fn(entry) {
      sample_program(entry.path, entry.text)
    })
  let failures = list.flatten(list.map(results, fn(pair) { pair.0 }))
  let sampled = list.fold(results, 0, fn(acc, pair) { acc + pair.1 })
  let enabled = list.fold(results, 0, fn(acc, pair) { acc + pair.2 })
  let per_command =
    list.fold(results, [], fn(acc, pair) { merge_counts(acc, pair.3) })
  io.println(
    "weave W3.7 applicable table: "
    <> int.to_string(list.length(corpus_snapshot.corpus))
    <> " programs, "
    <> int.to_string(sampled)
    <> " sampled nodes, "
    <> int.to_string(enabled)
    <> " enabled rows, "
    <> int.to_string(sampled * 14 - enabled)
    <> " disabled rows (each with its reason); the invariants hold",
  )
  // merge_counts keeps command_ids order, so no sort is needed.
  list.each(per_command, fn(pair) {
    io.println(
      "weave W3.7: "
      <> pair.0
      <> " enabled "
      <> int.to_string(pair.1)
      <> ", disabled "
      <> int.to_string(pair.2),
    )
  })
  failures |> should.equal([])
}

/// One program -> #(failures, sampled count, enabled count, per-command
/// counts). The parse must succeed (the corpus round-trips, M0); every
/// sampled node gets the table, and every invariant is a failure label, not
/// an abort.
fn sample_program(
  path: String,
  text: String,
) -> #(List(String), Int, Int, List(#(String, Int, Int))) {
  case cst.parse(text) {
    Error(_) -> {
      #([path <> ": parse failure"], 0, 0, [])
    }
    Ok(parsed) -> {
      let all = selection.all_paths(parsed)
      let cap = tier_cap(path)
      let sampled = case cap {
        0 -> all
        _ -> list.take(all, cap)
      }
      let initial = #([], 0, 0, [])
      let #(failures, count_sampled, count_enabled, counts) =
        list.fold(sampled, initial, fn(acc, node_path) {
          let #(acc_failures, acc_sampled, acc_enabled, acc_counts) = acc
          let table = transform.applicable(text, node_path)
          let label = "[path " <> path_label(node_path) <> "]"
          let failures =
            list.append(
              acc_failures,
              table_failures(path <> label, table, text, node_path),
            )
          let enabled_here =
            list.fold(table, 0, fn(acc, row) {
              case row.enabled {
                True -> acc + 1
                False -> acc
              }
            })
          #(
            failures,
            acc_sampled + 1,
            acc_enabled + enabled_here,
            merge_counts(acc_counts, command_counts(table)),
          )
        })
      #(failures, count_sampled, count_enabled, counts)
    }
  }
}

/// The invariants of one table, as failure labels (empty when they hold).
fn table_failures(
  label: String,
  table: List(transform.Applicable),
  text: String,
  path: selection.Path,
) -> List(String) {
  let checks = [
    #(
      list.map(table, fn(row) { row.id }) == command_ids,
      "command ids out of order",
    ),
    #(
      list.all(baseline_ids, fn(id) { row_of(table, id).enabled }),
      "baseline not enabled",
    ),
    #(
      list.all(table, fn(row) {
        case row.enabled {
          True -> row.reason == ""
          False -> !string.is_empty(row.reason)
        }
      }),
      "enabled/reason shape broken",
    ),
    #(chain_invariants(table, text, path), "chain cross-check broken"),
  ]
  list.flat_map(checks, fn(check) {
    case check.0 {
      True -> []
      False -> [label <> ": " <> check.1]
    }
  })
}

/// The insertMember/removeMember answers against `chain_at` itself - the
/// dispatch the W3.5 measurement covers, now cross-checked at the table.
fn chain_invariants(
  table: List(transform.Applicable),
  text: String,
  path: selection.Path,
) -> Bool {
  let kind = transform.chain_at(text, path)
  let insert = row_of(table, "insertMember")
  let remove = row_of(table, "removeMember")
  let insert_ok =
    insert.enabled
    == case kind {
      Ok(_) -> True
      Error(_) -> False
    }
  let remove_ok =
    remove.enabled
    == case kind {
      Ok(transform.ChainNoCases) -> False
      Ok(_) -> True
      Error(_) -> False
    }
  insert_ok && remove_ok
}

fn row_of(
  table: List(transform.Applicable),
  id: String,
) -> transform.Applicable {
  let assert Ok(found) = list.find(table, fn(row) { row.id == id })
  found
}

fn command_counts(
  table: List(transform.Applicable),
) -> List(#(String, Int, Int)) {
  list.map(table, fn(row) {
    case row.enabled {
      True -> #(row.id, 1, 0)
      False -> #(row.id, 0, 1)
    }
  })
}

fn merge_counts(
  acc: List(#(String, Int, Int)),
  add: List(#(String, Int, Int)),
) -> List(#(String, Int, Int)) {
  list.map(command_ids, fn(id) {
    #(
      id,
      count_of(acc, id, 1) + count_of(add, id, 1),
      count_of(acc, id, 2) + count_of(add, id, 2),
    )
  })
}

fn count_of(counts: List(#(String, Int, Int)), id: String, field: Int) -> Int {
  case list.find(counts, fn(pair) { pair.0 == id }) {
    Ok(#(_, on, off)) ->
      case field {
        1 -> on
        _ -> off
      }
    Error(_) -> 0
  }
}

fn path_label(path: selection.Path) -> String {
  path
  |> list.map(int.to_string)
  |> string.join(with: "/")
}

fn tier_cap(path: String) -> Int {
  case path {
    // Sampled everywhere - the table dry-runs ten surgeries per node.
    "small/" <> _ -> 16
    "large/" <> _ -> 2
    _ -> 8
  }
}
