//// TEMPORARY PROBE — evidence for the V3 kill-rule escalation (see STATE.md).
////
//// Classifies the I4a class: the fuzz states whose projected text DOES NOT
//// PARSE (the research agent's "182"). The goal is the cause: printer-sentinel
//// text (a printer bug, fixable with zero grammar) versus a genuine shape the
//// surface grammar cannot express (a grammar gap). It dumps each violating
//// text (flattened) together with the doc's outer IR shape.
////
//// State generation reproduces the P2 fuzz exactly (verified: the pairwise
//// probe's I4 re-count matched the fuzz's 1477).

import eyg/ir/dag_json
import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/dict
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import grout/commands.{
  type Command, CommitToken, Delete, Expand, InsertMember, MoveNext,
  MovePrevious, Shrink, State, TypeChar, Wrap, apply,
}
import grout/corpus_snapshot.{programs}
import grout/create.{
  type MemberKind, type WrapKind, MemberArgument, MemberList, MemberMatch,
  MemberRecord, WrapApplyArg, WrapApplyFun, WrapLambda, WrapLet, WrapList,
  WrapMatch, WrapRecord, seed,
}
import grout/cursor.{Sel}
import grout/history
import grout/projection.{project}

pub fn i4a_classify_probe_test() {
  let seed_programs =
    list.filter(programs, fn(entry) { tier_of(entry.0) != "large" })
  let states = collect_states(seed_programs, 0, 10_000, [])

  // The I4a class: projected, but the text does not parse.
  let violations =
    list.filter_map(states, fn(entry) {
      let #(sequence, name, doc) = entry
      case project(doc) {
        Error(_) -> Error(Nil)
        Ok(projected) ->
          case cst.parse(projected.text) {
            Error(_) -> Ok(#(sequence, name, projected.text, doc))
            Ok(_) -> Error(Nil)
          }
      }
    })

  io.println("I4a classification probe — states whose text will not parse")
  io.println(
    "  count: "
    <> int.to_string(list.length(violations))
    <> " (fuzz reported 182)",
  )
  io.println("  ---- dump: seq | name | text | outer IR ----")
  list.each(violations, fn(entry) {
    let #(sequence, name, text, doc) = entry
    io.println(
      "  "
      <> int.to_string(sequence)
      <> " | "
      <> name
      <> " | "
      <> flatten(text)
      <> " | "
      <> string.slice(ir_text(doc), 0, 150),
    )
  })

  // The 182 parse failures are closed: the `in` let-delimiter (grammar), the
  // constructor-tag refusal (create) and the subject grouping (projection).
  // This assert is the regression guard — it fails if any parsefail returns.
  list.length(violations) |> should.equal(0)
  Nil
}

/// Make a projected text one line: newlines become `⏎`.
fn flatten(text: String) -> String {
  string.replace(text, "\n", "⏎")
}

/// IR equality/comparison string, spans aside.
fn ir_text(node: ir.Node(Nil)) -> String {
  dag_json.to_string(node)
}

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn tier_of(name: String) -> String {
  case string.split(name, "/") {
    [tier, ..] -> tier
    _ -> ""
  }
}

fn nth(items: List(a), index: Int) -> Option(a) {
  case items {
    [] -> None
    [first, ..rest] ->
      case index {
        0 -> Some(first)
        _ -> nth(rest, index - 1)
      }
  }
}

// -- the fuzz generator, copied verbatim from repair_test.gleam ----------------

fn collect_states(
  seed_programs: List(#(String, String)),
  sequence: Int,
  remaining: Int,
  acc: List(#(Int, String, ir.Node(Nil))),
) -> List(#(Int, String, ir.Node(Nil))) {
  case remaining {
    0 -> list.reverse(acc)
    _ -> {
      let sequence_seed = 12_345 + sequence * 7919
      let #(doc, name) = case sequence < 5000 {
        True -> #(seed(), "seed")
        False ->
          case
            nth(seed_programs, pick(sequence_seed, list.length(seed_programs)))
          {
            Some(#(program_name, source)) -> #(corpus_ir(source), program_name)
            None -> #(seed(), "seed")
          }
      }
      let final_doc = run_sequence(doc, sequence_seed)
      collect_states(seed_programs, sequence + 1, remaining - 1, [
        #(sequence, name, final_doc),
        ..acc
      ])
    }
  }
}

fn run_sequence(doc: ir.Node(Nil), sequence_seed: Int) -> ir.Node(Nil) {
  let #(_length, actions) = fuzz_sequence(sequence_seed)
  let start =
    State(
      doc: doc,
      sel: Sel(anchor: 0, focus: 0),
      token: "",
      backpack: None,
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  let #(final_state, _refusals) =
    list.fold(actions, #(start, 0), fn(state_acc, cmd) {
      let #(state, count) = state_acc
      case apply(state, cmd) {
        Ok(next) -> #(next, count)
        Error(_refusal) -> #(state, count + 1)
      }
    })
  final_state.doc
}

fn fuzz_sequence(sequence_seed: Int) -> #(Int, List(Command)) {
  let first = lcg_next(sequence_seed)
  let length = 10 + pick(first, 40)
  #(length, actions_from(first, length, []))
}

fn actions_from(state: Int, count: Int, acc: List(Command)) -> List(Command) {
  case count {
    0 -> list.reverse(acc)
    _ -> {
      let after_roll = lcg_next(state)
      case pick(after_roll, 7) {
        0 -> {
          let after_move = lcg_next(after_roll)
          let cmd = case pick(after_move, 2) {
            0 -> MoveNext
            _ -> MovePrevious
          }
          actions_from(lcg_next(after_move), count - 1, [cmd, ..acc])
        }
        1 -> actions_from(lcg_next(after_roll), count - 1, [Expand, ..acc])
        2 -> actions_from(lcg_next(after_roll), count - 1, [Shrink, ..acc])
        3 -> {
          let after_char = lcg_next(after_roll)
          let ch = char_at(pick(after_char, 7))
          actions_from(lcg_next(after_char), count - 1, [
            TypeChar(ch),
            CommitToken,
            ..acc
          ])
        }
        4 -> actions_from(lcg_next(after_roll), count - 1, [Delete, ..acc])
        5 -> {
          let after_kind = lcg_next(after_roll)
          let kind = wrap_kind_at(pick(after_kind, 7))
          let after_label = lcg_next(after_kind)
          let label = label_at(pick(after_label, 4))
          actions_from(lcg_next(after_label), count - 1, [
            Wrap(kind, label),
            ..acc
          ])
        }
        _ -> {
          let after_kind = lcg_next(after_roll)
          let kind = member_kind_at(pick(after_kind, 4))
          let after_label = lcg_next(after_kind)
          let label = label_at(pick(after_label, 4))
          actions_from(lcg_next(after_label), count - 1, [
            InsertMember(kind, label),
            ..acc
          ])
        }
      }
    }
  }
}

fn char_at(index: Int) -> String {
  case index {
    0 -> "a"
    1 -> "b"
    2 -> "z"
    3 -> "0"
    4 -> "1"
    5 -> "_"
    _ -> "x"
  }
}

fn wrap_kind_at(index: Int) -> WrapKind {
  case index {
    0 -> WrapLambda
    1 -> WrapLet
    2 -> WrapApplyFun
    3 -> WrapApplyArg
    4 -> WrapRecord
    5 -> WrapList
    _ -> WrapMatch
  }
}

fn member_kind_at(index: Int) -> MemberKind {
  case index {
    0 -> MemberRecord
    1 -> MemberList
    2 -> MemberMatch
    _ -> MemberArgument
  }
}

fn label_at(index: Int) -> String {
  case index {
    0 -> "x"
    1 -> "f"
    2 -> "name"
    _ -> "y"
  }
}

fn lcg_next(state: Int) -> Int {
  case int.modulo(state * 48_271, by: 2_147_483_647) {
    Ok(value) -> value
    Error(Nil) -> 1
  }
}

fn pick(state: Int, n: Int) -> Int {
  case int.modulo(state, by: n) {
    Ok(value) -> value
    Error(Nil) -> 0
  }
}
