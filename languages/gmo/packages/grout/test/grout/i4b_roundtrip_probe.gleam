//// TEMPORARY PROBE — evidence for the V3 kill-rule escalation (see STATE.md).
////
//// Classifies the I4b class: the fuzz states whose projected text DOES parse,
//// but `cst.to_ir(cst.parse(text))` differs from the doc (the fuzz's own I4
//// check: `ir_text(clear_annotation(rebuilt)) == ir_text(doc)`). The fuzzer
//// reported 1477 I4 violations in total; 182 are the parse-failure class
//// (i4a_classify_probe, all grammar gaps); the remainder — expected 1295 —
//// are the silent-misread class this probe classifies.
////
//// The goal is pricing option A (grammar extension) versus a printer-only
//// fix: for each violation, is the doc's IR inexpressible in the current
//// grammar (grammar gap), or did the printer merely render an expressible
//// IR ambiguously (printer bug)? The dump carries, per violation: the
//// flattened text, the doc's and the rebuilt IR's outer tags, and the first
//// string-level difference between the two IR serialisations.
////
//// State generation reproduces the P2 fuzz exactly (same LCG, same seeds).

import eyg/ir/dag_json
import eyg/ir/tree as ir
import eyg/parser.{format_error}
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

type I4Violation {
  I4Violation(
    kind: String,
    sequence: Int,
    name: String,
    text: String,
    doc: ir.Node(Nil),
    rebuilt: Option(ir.Node(Nil)),
    error: String,
  )
}

pub fn i4b_roundtrip_probe_test() {
  let seed_programs =
    list.filter(programs, fn(entry) { tier_of(entry.0) != "large" })
  let states = collect_states(seed_programs, 0, 10_000, [])

  // Every state classified exactly the way the fuzz's I4 check does: four
  // kinds, one per violating state.
  let classified =
    list.filter_map(states, fn(entry) {
      let #(sequence, name, doc) = entry
      case project(doc) {
        Error(_) ->
          Ok(I4Violation(
            kind: "refused",
            sequence: sequence,
            name: name,
            text: "",
            doc: doc,
            rebuilt: None,
            error: "",
          ))
        Ok(projected) ->
          case cst.parse(projected.text) {
            Error(reason) ->
              Ok(I4Violation(
                kind: "parsefail",
                sequence: sequence,
                name: name,
                text: projected.text,
                doc: doc,
                rebuilt: None,
                error: format_error(reason, projected.text),
              ))
            Ok(parsed) ->
              case cst.to_ir(parsed) {
                None ->
                  Ok(I4Violation(
                    kind: "noIR",
                    sequence: sequence,
                    name: name,
                    text: projected.text,
                    doc: doc,
                    rebuilt: None,
                    error: "",
                  ))
                Some(rebuilt) ->
                  case ir_text(ir.clear_annotation(rebuilt)) == ir_text(doc) {
                    True -> Error(Nil)
                    False ->
                      Ok(I4Violation(
                        kind: "mismatch",
                        sequence: sequence,
                        name: name,
                        text: projected.text,
                        doc: doc,
                        rebuilt: Some(ir.clear_annotation(rebuilt)),
                        error: "",
                      ))
                  }
              }
          }
      }
    })

  let count_kind = fn(kind: String) -> Int {
    list.length(
      list.filter(classified, fn(violation) { violation.kind == kind }),
    )
  }
  let refused = count_kind("refused")
  let parsefail = count_kind("parsefail")
  let no_ir = count_kind("noIR")
  let mismatch = count_kind("mismatch")

  io.println("I4b round-trip probe — the fuzz's I4 family, classified")
  io.println(
    "  breakdown: refused="
    <> int.to_string(refused)
    <> " parsefail="
    <> int.to_string(parsefail)
    <> " noIR="
    <> int.to_string(no_ir)
    <> " mismatch="
    <> int.to_string(mismatch)
    <> " total="
    <> int.to_string(list.length(classified))
    <> " (fuzz reported 1477)",
  )

  // The I4b class: projected, the text parses, but the IR it parses to is
  // not the doc's.
  let violations =
    list.filter_map(classified, fn(violation) {
      case violation.rebuilt {
        Some(rebuilt) ->
          Ok(#(
            violation.sequence,
            violation.name,
            violation.text,
            violation.doc,
            rebuilt,
          ))
        None -> Error(Nil)
      }
    })

  // Bucket 1: doc's outer tag x rebuilt's outer tag.
  io.println("  ---- buckets: doc outer tag -> rebuilt outer tag ----")
  let buckets =
    list.fold(violations, [], fn(acc, entry) {
      let #(_, _, _, doc, rebuilt) = entry
      let key = tag_of(doc) <> " -> " <> tag_of(rebuilt)
      [#(key, 1), ..acc]
    })
    |> merge_counts
  list.each(list.sort(buckets, fn(a, b) { int.compare(b.1, a.1) }), fn(entry) {
    let #(key, count) = entry
    io.println("    " <> key <> " : " <> int.to_string(count))
  })

  // Compact dump of every violation.
  io.println(
    "  ---- compact dump: seq | name | text | doc tag | rebuilt tag ----",
  )
  list.each(violations, fn(entry) {
    let #(sequence, name, text, doc, rebuilt) = entry
    io.println(
      "  "
      <> int.to_string(sequence)
      <> " | "
      <> name
      <> " | "
      <> flatten(text)
      <> " | "
      <> tag_of(doc)
      <> " | "
      <> tag_of(rebuilt),
    )
  })

  // Detailed dump of the first 25: the text, both IRs, and the first
  // string-level difference between the two serialisations.
  let detailed = list.take(violations, 25)
  io.println("  ---- detailed dump (first 25) ----")
  list.each(detailed, fn(entry) {
    let #(sequence, name, text, doc, rebuilt) = entry
    let doc_text = ir_text(doc)
    let rebuilt_text = ir_text(rebuilt)
    io.println("  seq " <> int.to_string(sequence) <> " (" <> name <> ")")
    io.println("    text:    " <> flatten(text))
    io.println("    doc:     " <> string.slice(doc_text, 0, 240))
    io.println("    rebuilt: " <> string.slice(rebuilt_text, 0, 240))
    io.println("    diff:    " <> first_diff(doc_text, rebuilt_text))
  })

  // Detailed dump of the first 10 parse failures: the full text, the parse
  // error, and the doc's IR as a readable tree — the shapes the printer's
  // new parens must still parse.
  let parsefail_entries =
    list.take(
      list.filter(classified, fn(violation) { violation.kind == "parsefail" }),
      10,
    )
  io.println("  ---- parsefail detailed dump (first 10) ----")
  list.each(parsefail_entries, fn(violation) {
    let I4Violation(text:, doc:, ..) = violation
    io.println(
      "  seq "
      <> int.to_string(violation.sequence)
      <> " ("
      <> violation.name
      <> ")",
    )
    io.println("    text:  " <> flatten(text))
    io.println("    error: " <> violation.error)
    io.println("    doc:   " <> show_ir(doc, "      ", 0))
  })

  // Converged: the `in` let-delimiter (grammar), the constructor-tag refusal
  // (create) and the subject grouping (projection) closed every I4 family.
  // These asserts are the regression guard — they fail if any violation
  // returns. The pre-fix state was 1295 mismatch + 182 parsefail = 1477.
  list.length(violations) |> should.equal(0)
  parsefail |> should.equal(0)
  list.length(classified) |> should.equal(0)
  Nil
}

/// The doc as a readable tree: one tag per line, children indented. The
/// dag_json serialisation is for equality, not for reading.
fn show_ir(node: ir.Node(Nil), indent: String, depth: Int) -> String {
  let label =
    indent
    <> tag_of(node)
    <> label_detail(node)
    <> case depth {
      0 -> "\n"
      _ -> "\n"
    }
  case depth {
    12 -> label <> indent <> "..."
    _ ->
      list.fold(ir.children(node), label, fn(acc, child) {
        acc <> show_ir(child, indent <> "  ", depth + 1)
      })
  }
}

fn label_detail(node: ir.Node(Nil)) -> String {
  let #(exp, _) = node
  case exp {
    ir.Variable(label) -> " " <> label
    ir.Lambda(label, _) -> " " <> label
    ir.Let(label, _, _) -> " " <> label
    ir.Integer(value) -> " " <> int.to_string(value)
    ir.String(value) -> " " <> string.inspect(value)
    ir.Builtin(identifier) -> " " <> identifier
    ir.Tag(label) -> " " <> label
    ir.Case(label) -> " " <> label
    ir.Extend(label) -> " " <> label
    ir.Select(label) -> " " <> label
    ir.Overwrite(label) -> " " <> label
    ir.Perform(label) -> " " <> label
    ir.Handle(label) -> " " <> label
    _ -> ""
  }
}

/// The outer tag of an IR node, for bucketing.
fn tag_of(node: ir.Node(Nil)) -> String {
  let #(exp, _) = node
  case exp {
    ir.Variable(_) -> "Variable"
    ir.Lambda(_, _) -> "Lambda"
    ir.Apply(_, _) -> "Apply"
    ir.Let(_, _, _) -> "Let"
    ir.Binary(_) -> "Binary"
    ir.Integer(_) -> "Integer"
    ir.String(_) -> "String"
    ir.Tail -> "Tail"
    ir.Cons -> "Cons"
    ir.Vacant -> "Vacant"
    ir.Empty -> "Empty"
    ir.Extend(_) -> "Extend"
    ir.Select(_) -> "Select"
    ir.Overwrite(_) -> "Overwrite"
    ir.Tag(_) -> "Tag"
    ir.Case(_) -> "Case"
    ir.NoCases -> "NoCases"
    ir.Perform(_) -> "Perform"
    ir.Handle(_) -> "Handle"
    ir.Builtin(_) -> "Builtin"
    ir.Reference(_) -> "Reference"
  }
}

/// The first position where two serialisations differ, with context.
fn first_diff(a: String, b: String) -> String {
  let a_length = string.length(a)
  let b_length = string.length(b)
  case diff_walk(a, b, 0, int.min(a_length, b_length)) {
    Ok(index) ->
      "at "
      <> int.to_string(index)
      <> ": ..."
      <> string.slice(a, int.max(0, index - 30), 60)
      <> " ... vs ..."
      <> string.slice(b, int.max(0, index - 30), 60)
      <> " ..."
    Error(Nil) ->
      "lengths differ ("
      <> int.to_string(a_length)
      <> " vs "
      <> int.to_string(b_length)
      <> ")"
  }
}

fn diff_walk(a: String, b: String, index: Int, limit: Int) -> Result(Int, Nil) {
  case index >= limit {
    True -> Error(Nil)
    False ->
      case string.slice(a, index, 1) == string.slice(b, index, 1) {
        True -> diff_walk(a, b, index + 1, limit)
        False -> Ok(index)
      }
  }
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

/// Tally the bucket pairs.
fn merge_counts(pairs: List(#(String, Int))) -> List(#(String, Int)) {
  let sorted = list.sort(pairs, fn(a, b) { string.compare(a.0, b.0) })
  list.fold(sorted, [], fn(acc, pair) {
    case acc {
      [#(key, count), ..rest] if key == pair.0 -> [
        #(key, count + pair.1),
        ..rest
      ]
      _ -> [pair, ..acc]
    }
  })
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
          // A match tag is a constructor (the grammar reads an Uppername in
          // tag position), and the label vocabulary is lowercase for binders
          // and fields — so match members draw the uppercase spelling. Same
          // LCG draw either way; only the label differs.
          let label = case kind {
            MemberMatch -> tag_at(pick(after_label, 4))
            _ -> label_at(pick(after_label, 4))
          }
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

/// The constructor-style spelling of label_at: a match tag opens with an
/// uppercase letter (the grammar's clause rule).
fn tag_at(index: Int) -> String {
  case index {
    0 -> "X"
    1 -> "F"
    2 -> "Name"
    _ -> "Y"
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
