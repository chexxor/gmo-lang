//// Weave M3 (W3.5): the chain-dispatch coverage measurement. The contract:
//// every chain shape in the corpus - cons, extend, case, apply spines and
//// the empty match - resolves via `chain_at`, and every insert/remove on a
//// chain member either holds the M0 contract or refuses with a reason.
////
//// The oracle is a top-down scan of the CST: every Apply whose first
//// expression child is a Cons/Extend/Case branch is a member; an Apply with
//// a `(` leaf and no member head is an apply-spine node whose last
//// expression child is the argument; a match-keyword Apply with a DIRECT
//// NoCases child is the empty match. For every member found, the test
//// selects at the member's anchor and requires `chain_at` to answer - a
//// shape the dispatch cannot see is a failure, not a skip. The scan is
//// independent of the dispatch's own walk-up: the root-path bug the unit
//// tests caught (a root-level node's parent is the empty path, which
//// `expand` also spells "exhausted") is exactly the class this catches.
////
//// Innermost wins: a member whose value is itself a chain (a list holding
//// `f(1)`) resolves to the INNER chain - the recorded kind says so. That
//// is the dispatch's contract, measured, not hidden.
////
//// Position in chain (head/middle/last) is NOT measured: the dispatch does
//// not expose the member index, and deriving it would duplicate the walk.
//// The kind counts are the evidence; the Review entry records the gap.
////
//// Tier caps bound the re-parse cost (every operation re-parses; a large
//// parse costs 50-70 ms - W1.3): small tier every member, medium and
//// realistic eight, large two. The caps are a cost bound, not a coverage
//// doubt - the W2.2 precedent.

import eyg/ir/tree as ir
import eyg/parser/corpus_snapshot
import eyg/parser/cst
import eyg/parser/selection
import eyg/parser/token as t
import eyg/parser/transform
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleeunit/should

/// One chain member found by the scan: the kind the dispatch should answer
/// with at the anchor, and the anchor byte (the member value's start; for a
/// case arm the arm's own start; for the empty match the `match` keyword).
pub type Member {
  Member(kind: transform.ChainKind, anchor: Int)
}

/// The per-program counters.
pub type ChainCounters {
  ChainCounters(
    members: Int,
    resolved: Int,
    cons: Int,
    extend: Int,
    arms: Int,
    apply: Int,
    no_cases: Int,
    insert_ok: Int,
    insert_refused: Int,
    remove_ok: Int,
    remove_refused: Int,
    failures: List(String),
  )
}

/// One member's check: the chain_at answer, the failures it produced (empty
/// when the member resolved and both operations held the contract), and the
/// two operation outcomes.
pub type MemberCheck {
  MemberCheck(
    kind_result: Result(transform.ChainKind, String),
    failures: List(String),
    insert_ok: Bool,
    remove_ok: Bool,
  )
}

pub fn corpus_chain_coverage_test() {
  let total = list.length(corpus_snapshot.corpus)
  let results =
    list.map(corpus_snapshot.corpus, fn(entry) {
      check_program(entry.path, entry.text, tier_cap(entry.path))
    })

  let failures =
    list.flatten(list.map(results, fn(counters) { counters.failures }))
  let sum = fn(field: fn(ChainCounters) -> Int) -> Int {
    list.fold(results, 0, fn(acc, counters) { int.add(acc, field(counters)) })
  }

  io.println(
    "weave W3.5 chain coverage: "
    <> int.to_string(total)
    <> " programs, "
    <> int.to_string(sum(fn(c) { c.members }))
    <> " chain members found, "
    <> int.to_string(sum(fn(c) { c.resolved }))
    <> " resolved by chain_at (cons "
    <> int.to_string(sum(fn(c) { c.cons }))
    <> ", extend "
    <> int.to_string(sum(fn(c) { c.extend }))
    <> ", case "
    <> int.to_string(sum(fn(c) { c.arms }))
    <> ", apply "
    <> int.to_string(sum(fn(c) { c.apply }))
    <> ", no_cases "
    <> int.to_string(sum(fn(c) { c.no_cases }))
    <> "); insert ok/refused "
    <> int.to_string(sum(fn(c) { c.insert_ok }))
    <> "/"
    <> int.to_string(sum(fn(c) { c.insert_refused }))
    <> ", remove ok/refused "
    <> int.to_string(sum(fn(c) { c.remove_ok }))
    <> "/"
    <> int.to_string(sum(fn(c) { c.remove_refused }))
    <> "; every result either holds the M0 contract or refuses with a reason",
  )
  list.each(failures, fn(failure) { io.println("weave W3.5: " <> failure) })
  failures |> should.equal([])
}

fn tier_cap(path: String) -> Int {
  case path {
    // Full coverage: a small program holds at most 31 IR objects.
    "small/" <> _ -> 0
    // Sampled: every operation re-parses, and a large parse is 50-70 ms
    // (W1.3); two members keep the test inside its budget.
    "large/" <> _ -> 2
    _ -> 8
  }
}

fn check_program(name: String, text: String, cap: Int) -> ChainCounters {
  case cst.parse(text) {
    Error(_) ->
      ChainCounters(
        members: 0,
        resolved: 0,
        cons: 0,
        extend: 0,
        arms: 0,
        apply: 0,
        no_cases: 0,
        insert_ok: 0,
        insert_refused: 0,
        remove_ok: 0,
        remove_refused: 0,
        failures: [name <> ": parse failure"],
      )
    Ok(parsed) -> {
      let all_members = collect_members(parsed)
      let members = case cap {
        0 -> all_members
        _ -> list.take(all_members, cap)
      }
      let checked =
        list.map(members, fn(member) { check_member(name, text, member) })
      let failures =
        list.flatten(list.map(checked, fn(check) { check.failures }))
      ChainCounters(
        members: list.length(members),
        resolved: list.fold(checked, 0, fn(acc, check) {
          case check.kind_result {
            Ok(_) -> int.add(acc, 1)
            Error(_) -> acc
          }
        }),
        cons: count_kind(checked, transform.ChainCons),
        extend: count_kind(checked, transform.ChainExtend),
        arms: count_kind(checked, transform.ChainCase),
        apply: count_kind(checked, transform.ChainApply),
        no_cases: count_kind(checked, transform.ChainNoCases),
        insert_ok: count_outcome(checked, fn(check) { check.insert_ok }),
        insert_refused: count_outcome(checked, fn(check) { !check.insert_ok }),
        remove_ok: count_outcome(checked, fn(check) { check.remove_ok }),
        remove_refused: count_outcome(checked, fn(check) { !check.remove_ok }),
        failures: failures,
      )
    }
  }
}

fn check_member(name: String, text: String, member: Member) -> MemberCheck {
  case selection.select_at(assert_ok(cst.parse(text)), member.anchor) {
    None ->
      MemberCheck(
        kind_result: Error("no node at the member anchor"),
        failures: [name <> ": no node at the member anchor"],
        insert_ok: False,
        remove_ok: False,
      )
    Some(path) -> {
      let kind_result = transform.chain_at(text, path)
      let failures = case kind_result {
        Error(reason) -> [
          name <> ": chain_at refused at a member anchor: " <> reason,
        ]
        Ok(_) -> []
      }
      let insert =
        check_operation(
          name,
          "insert",
          transform.insert_member(text, path, label_for(member.kind)),
        )
      let remove =
        check_operation(name, "remove", transform.remove_member(text, path))
      MemberCheck(
        kind_result: kind_result,
        failures: list.append(failures, list.append(insert.1, remove.1)),
        insert_ok: insert.0,
        remove_ok: remove.0,
      )
    }
  }
}

/// One operation's result: whether it held the contract (Ok plus M0) or
/// refused with a reason, and the failure lines it produced.
fn check_operation(
  name: String,
  operation: String,
  result: Result(String, String),
) -> #(Bool, List(String)) {
  case result {
    Ok(text) ->
      case m0_contract(text) {
        True -> #(True, [])
        False -> #(False, [
          name <> ": " <> operation <> " broke the M0 contract",
        ])
      }
    Error(reason) ->
      case reason {
        "" -> #(False, [
          name <> ": an " <> operation <> " refusal gave no reason",
        ])
        _ -> #(False, [])
      }
  }
}

fn assert_ok(result: Result(a, b)) -> a {
  let assert Ok(value) = result
  value
}

/// The insert label per kind: cons and apply ignore it; extend takes a field
/// name, case and no_cases a tag name. A name that collides with an existing
/// field or tag is fine - the result either parses (M0 is parse, not type
/// check) or refuses with a reason; both are honest.
fn label_for(kind: transform.ChainKind) -> String {
  case kind {
    transform.ChainCons | transform.ChainApply -> ""
    transform.ChainExtend -> "q"
    transform.ChainCase | transform.ChainNoCases -> "Tq"
  }
}

fn count_kind(checked: List(MemberCheck), kind: transform.ChainKind) -> Int {
  list.fold(checked, 0, fn(acc, check) {
    case check.kind_result {
      Ok(resolved) if resolved == kind -> int.add(acc, 1)
      _ -> acc
    }
  })
}

fn count_outcome(
  checked: List(MemberCheck),
  predicate: fn(MemberCheck) -> Bool,
) -> Int {
  list.fold(checked, 0, fn(acc, check) {
    case predicate(check) {
      True -> int.add(acc, 1)
      False -> acc
    }
  })
}

// --- the top-down scan ------------------------------------------------------

fn collect_members(parsed: cst.Cst) -> List(Member) {
  list.fold(parsed.nodes, [], fn(acc, node) { collect_walk(node, acc) })
}

fn collect_walk(node: cst.Node, acc: List(Member)) -> List(Member) {
  case node {
    cst.Leaf(span: _, token: _) -> acc
    cst.Branch(node: #(expression, span), children: children) ->
      list.append(
        classify_member(expression, span, children),
        list.fold(children, acc, fn(acc, child) { collect_walk(child, acc) }),
      )
  }
}

fn classify_member(
  expression: ir.Expression(#(Int, Int)),
  span: #(Int, Int),
  children: List(cst.Node),
) -> List(Member) {
  case expression {
    ir.Apply(func: _, argument: _) -> {
      let exprs = expression_children(children)
      case exprs {
        [cst.Branch(node: #(ir.Cons, _), children: _), value, ..] -> [
          Member(kind: transform.ChainCons, anchor: start_of(value)),
        ]
        [cst.Branch(node: #(ir.Extend(label: _), _), children: _), value, ..] -> [
          Member(kind: transform.ChainExtend, anchor: start_of(value)),
        ]
        [cst.Branch(node: #(ir.Case(label: _), _), children: _), ..] -> [
          Member(kind: transform.ChainCase, anchor: span.0),
        ]
        _ ->
          case has_match_keyword(children) {
            True ->
              case has_direct_no_cases(exprs) {
                True -> [Member(kind: transform.ChainNoCases, anchor: span.0)]
                False -> []
              }
            False ->
              case has_paren(children) {
                True ->
                  case list.reverse(exprs) {
                    [value, ..] -> [
                      Member(
                        kind: transform.ChainApply,
                        anchor: start_of(value),
                      ),
                    ]
                    [] -> []
                  }
                False -> []
              }
          }
      }
    }
    _ -> []
  }
}

fn start_of(node: cst.Node) -> Int {
  case node {
    cst.Leaf(span: #(start, _), token: _) -> start
    cst.Branch(node: #(_expression, #(start, _)), children: _) -> start
  }
}

fn expression_children(children: List(cst.Node)) -> List(cst.Node) {
  list.filter(children, fn(child) {
    case child {
      cst.Leaf(span: _, token: _) -> False
      cst.Branch(node: _, children: _) -> True
    }
  })
}

fn has_match_keyword(children: List(cst.Node)) -> Bool {
  list.any(children, fn(child) {
    case child {
      cst.Leaf(span: _, token: t.Match) -> True
      _ -> False
    }
  })
}

fn has_direct_no_cases(exprs: List(cst.Node)) -> Bool {
  list.any(exprs, fn(expr) {
    case expr {
      cst.Branch(node: #(ir.NoCases, _), children: _) -> True
      _ -> False
    }
  })
}

/// A call's spines carry `(` on the innermost apply and `)` on the outer
/// ones; list and record grouping wrappers carry neither - their brackets
/// live inside the member and tail nodes.
fn has_paren(children: List(cst.Node)) -> Bool {
  list.any(children, fn(child) {
    case child {
      cst.Leaf(span: _, token: t.LeftParen) -> True
      cst.Leaf(span: _, token: t.RightParen) -> True
      _ -> False
    }
  })
}

// --- the M0 contract ---------------------------------------------------------

fn m0_contract(text: String) -> Bool {
  case cst.parse(text) {
    Error(_) -> False
    Ok(parsed) ->
      case cst.render(parsed) == text {
        False -> False
        True ->
          case cst.to_ir(parsed) {
            Some(_) -> True
            None -> False
          }
      }
  }
}
