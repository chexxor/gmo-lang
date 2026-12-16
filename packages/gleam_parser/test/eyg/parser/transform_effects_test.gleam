//// Weave M3 (W3.8): the effect pair - `install_handler` and `perform_call`
//// - the two semantic surgeries of the effects surface. Two layers of
//// proof, as in the chain tier:
////
//// - hermetic unit tests: the wrap shapes are exact bytes, the refusals
////   say why (empty label, lowercase label - the parser's `Uppername` rule
////   in the command's own words, nonexistent path), and every Ok result
////   has already passed the M0 contract inside the command;
//// - the corpus sampling: the dry runs over sampled nodes of every corpus
////   program, counted like the W1.4/W3.5/W3.7 suites - the caps bound the
////   re-parse cost (every dry run re-parses), not the coverage.
////
//// The effect-row shrinkage itself is a checker assertion and lives in
//// gleam_cli (test/eyg/cli/install_handler_test.gleam): the surgery's
//// product is only interesting once the type checker has seen it.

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

// `let x = 5\nx`: the value `5` at byte 8.
const plain_program = "let x = 5\nx"

// `let xs = [1, 2, 3]\nxs`: a cons chain, `2` at byte 13.
const chain_list3 = "let xs = [1, 2, 3]\nxs"

// A lambda body: `let f = (x) -> { x }\nf`, the body `x` at byte 17.
const lambda_program = "let f = (x) -> { x }\nf"

pub fn install_handler_wraps_the_selection_test() {
  let assert Ok(parsed) = cst.parse(plain_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let assert Ok(result) =
    transform.install_handler(plain_program, path, "StandardOut")
  // The install pattern of eyg_packages/aok/source/expect.eyg: a handler
  // hole and a continuation that evaluates the selection.
  result
  |> should.equal("let x = handle StandardOut(todo, (_) -> { 5 })\nx")
}

pub fn perform_call_wraps_the_selection_test() {
  let assert Ok(parsed) = cst.parse(plain_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let assert Ok(result) = transform.perform_call(plain_program, path, "Log")
  result |> should.equal("let x = perform Log(5)\nx")
}

pub fn effect_commands_at_a_chain_member_test() {
  // The surgeries work at any node position the M0 contract accepts, not
  // only at a binding value: a chain member takes both wraps.
  let assert Ok(parsed) = cst.parse(chain_list3)
  let assert Some(path) = selection.select_at(parsed, 13)
  transform.install_handler(chain_list3, path, "Random") |> should.be_ok()
  transform.perform_call(chain_list3, path, "Random") |> should.be_ok()
}

pub fn effect_commands_inside_a_lambda_body_test() {
  let assert Ok(parsed) = cst.parse(lambda_program)
  let assert Some(path) = selection.select_at(parsed, 17)
  let assert Ok(result) = transform.install_handler(lambda_program, path, "Now")
  result
  |> should.equal("let f = (x) -> { handle Now(todo, (_) -> { x }) }\nf")
}

pub fn install_handler_refuses_an_empty_label_test() {
  let assert Ok(parsed) = cst.parse(plain_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let assert Error(reason) = transform.install_handler(plain_program, path, "")
  reason |> should.equal("the effect command needs a label: the effect name")
}

pub fn effect_commands_refuse_a_lowercase_label_test() {
  // The parser requires an `Uppername` after `perform`/`handle`; the command
  // says the rule in its own words instead of returning the parse failure.
  let assert Ok(parsed) = cst.parse(plain_program)
  let assert Some(path) = selection.select_at(parsed, 8)
  let assert Error(reason) =
    transform.install_handler(plain_program, path, "standardOut")
  string.contains(reason, "uppercase letter") |> should.be_true()
  let assert Error(reason) = transform.perform_call(plain_program, path, "log")
  string.contains(reason, "uppercase letter") |> should.be_true()
}

pub fn effect_commands_refuse_a_missing_path_test() {
  let assert Error(reason) =
    transform.install_handler(plain_program, [99], "Log")
  reason |> should.equal("the path does not exist in the document")
  let assert Error(reason) = transform.perform_call(plain_program, [99], "Log")
  reason |> should.equal("the path does not exist in the document")
}

// --- the corpus sampling ----------------------------------------------------

pub fn effect_commands_corpus_sampling_test() {
  let results =
    list.map(corpus_snapshot.corpus, fn(entry) {
      sample_program(entry.path, entry.text)
    })
  let failures = list.flatten(list.map(results, fn(pair) { pair.0 }))
  let sampled = list.fold(results, 0, fn(acc, pair) { acc + pair.1 })
  let handler_ok = list.fold(results, 0, fn(acc, pair) { acc + pair.2 })
  let perform_ok = list.fold(results, 0, fn(acc, pair) { acc + pair.3 })
  io.println(
    "weave W3.8 effect surgeries: "
    <> int.to_string(list.length(corpus_snapshot.corpus))
    <> " programs, "
    <> int.to_string(sampled)
    <> " sampled nodes, install-handler Ok "
    <> int.to_string(handler_ok)
    <> ", perform-call Ok "
    <> int.to_string(perform_ok)
    <> "; every Ok result passed the M0 contract inside the command",
  )
  failures |> should.equal([])
}

/// One program -> #(failures, sampled count, install Ok count, perform Ok
/// count). Every refusal is a measurement, not a failure: the M0 contract
/// decides the position, and a dry run that says no is the table's answer.
fn sample_program(
  path: String,
  text: String,
) -> #(List(String), Int, Int, Int) {
  case cst.parse(text) {
    Error(_) -> {
      #([path <> ": parse failure"], 0, 0, 0)
    }
    Ok(parsed) -> {
      let all = selection.all_paths(parsed)
      let sampled = case tier_cap(path) {
        0 -> all
        cap -> list.take(all, cap)
      }
      let #(handler_ok, perform_ok, refusals) =
        list.fold(sampled, #(0, 0, []), fn(acc, node_path) {
          let #(acc_handler, acc_perform, acc_refusals) = acc
          let handler = transform.install_handler(text, node_path, "P")
          let perform = transform.perform_call(text, node_path, "P")
          #(
            case handler {
              Ok(_) -> acc_handler + 1
              Error(_) -> acc_handler
            },
            case perform {
              Ok(_) -> acc_perform + 1
              Error(_) -> acc_perform
            },
            // A refusal that carries no reason is the bug the M0 contract
            // exists to prevent; collect them as failures.
            case handler, perform {
              Error(""), _ -> [
                path <> ": install-handler refusal without reason",
                ..acc_refusals
              ]
              _, Error("") -> [
                path <> ": perform-call refusal without reason",
                ..acc_refusals
              ]
              _, _ -> acc_refusals
            },
          )
        })
      #(refusals, list.length(sampled), handler_ok, perform_ok)
    }
  }
}

fn tier_cap(path: String) -> Int {
  case path {
    // Sampled everywhere - the dry runs re-parse twice per node.
    "small/" <> _ -> 16
    "large/" <> _ -> 2
    _ -> 8
  }
}
