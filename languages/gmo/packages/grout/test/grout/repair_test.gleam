//// The V3 suite (grout.md §8 V3): the repair layer's unit tests, the P5
//// sweep (every corpus position: clear idempotent, clear→refill the
//// identity, remove_member results grout-idempotent and projectable,
//// refusals counted by class), the P2 fuzz (10,000 random action sequences
//// over {move, expand, shrink, insert-char, delete, wrap, insertMember},
//// each final state projectable, round-tripping — I4 — and `classify`
//// returning), the draft §6 worked-example table re-cut to EYG shapes, and
//// the surface end-to-end (Delete/RemoveMember through `commands.apply`
//// and the key bindings).
////
//// The P5 sweep's universe (review N5): the 32-program corpus — small,
//// medium and realistic at EVERY position, large every 64th (the tier cap
//// V1's finding-v precedent set; recorded in the Review entry). The P2
//// fuzz's universe: the fuzz generator over 5,000 empty-root sequences and
//// 5,000 corpus-seeded ones (non-large programs only — cost), LCG-seeded
//// (Park–Miller, deterministic), length 10–49.
////
//// The fuzz checks I4 at runtime (parse(to_text(doc)) == doc, spans aside);
//// I1 is proven by the type (the IR constructors are total over Expression),
//// I5 is inherited from LR2 (injectivity over `to_text`), and I2's sidecar
//// does not exist in grout yet (the hole-id budget in §4 is V1's and was
//// not spent) — all three are recorded, not re-checked. Kill rule: a
//// violation of I4 at any final state, or a P5 failure at any corpus
//// position, stops the milestone (the tylr model does not port).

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
  type Command, CommitToken, Delete, Expand, InsertMember, KeyChar, KeyDelete,
  KeyEnter, KeyRemoveMember, KeyWrap, MoveNext, MovePrevious, RemoveMember,
  Shrink, State, TypeChar, Wrap, apply, run_script,
}
import grout/corpus_snapshot.{programs}
import grout/create.{
  type MemberKind, type Refusal, type WrapKind, MemberArgument, MemberList,
  MemberMatch, MemberRecord, WrapApplyArg, WrapApplyFun, WrapLambda, WrapLet,
  WrapList, WrapMatch, WrapRecord, insert_integer, insert_member, insert_string,
  insert_variable, seed, wrap,
}
import grout/cursor.{Sel, classify}
import grout/history
import grout/projection.{project}
import grout/repair
import grout/shards.{type Shard}
import holes/document as holes

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

/// IR equality, spans aside — the V0 differential's own comparison.
fn ir_text(node: ir.Node(Nil)) -> String {
  dag_json.to_string(node)
}

/// The corpus program's IR: parse → to_ir (spans aside).
fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn ok_doc(value: Result(ir.Node(Nil), Refusal)) -> ir.Node(Nil) {
  case value {
    Ok(doc) -> doc
    Error(refusal) -> {
      io.println("unexpected refusal: " <> describe(refusal))
      should.equal(1, 0)
      seed()
    }
  }
}

fn describe(refusal: Refusal) -> String {
  case refusal {
    create.Inherent(what) -> what
    create.MissingAction(what) -> what
  }
}

fn int_node(value: Int) -> ir.Node(Nil) {
  #(ir.Integer(value), Nil)
}

fn str_node(value: String) -> ir.Node(Nil) {
  #(ir.String(value), Nil)
}

fn var_node(label: String) -> ir.Node(Nil) {
  #(ir.Variable(label), Nil)
}

/// The record `{k1: v1, k2: v2}`: `App(App(Extend k1, v1), App(App(Extend k2, v2), Empty))`.
fn record2(
  k1: String,
  v1: ir.Node(Nil),
  k2: String,
  v2: ir.Node(Nil),
) -> ir.Node(Nil) {
  let member1 = #(ir.Apply(#(ir.Extend(k1), Nil), v1), Nil)
  let member2 = #(ir.Apply(#(ir.Extend(k2), Nil), v2), Nil)
  let rest = #(ir.Apply(member2, #(ir.Empty, Nil)), Nil)
  #(ir.Apply(member1, rest), Nil)
}

/// The record `{k: v}`: one extend member terminated by Empty.
fn record1(k: String, v: ir.Node(Nil)) -> ir.Node(Nil) {
  #(ir.Apply(#(ir.Apply(#(ir.Extend(k), Nil), v), Nil), #(ir.Empty, Nil)), Nil)
}

/// The cons chain over `elements`: members `App(Cons, e)` down to `Tail` —
/// the same fold `create.rebuild_spine` runs, so the expected shapes and the
/// built ones cannot drift apart.
fn cons_chain(elements: List(ir.Node(Nil))) -> ir.Node(Nil) {
  list.fold(list.reverse(elements), #(ir.Tail, Nil), fn(acc, element) {
    #(ir.Apply(#(ir.Apply(#(ir.Cons, Nil), element), Nil), acc), Nil)
  })
}

fn cons_int(values: List(Int)) -> ir.Node(Nil) {
  cons_chain(list.map(values, int_node))
}

/// The list `[1, 2, 3]`: a Cons chain down to `Tail`.
fn list3() -> ir.Node(Nil) {
  cons_int([1, 2, 3])
}

/// The two-clause match chain `match { Ok -> 1; Error -> 2 }`.
fn match2() -> ir.Node(Nil) {
  let clause2 = #(ir.Apply(#(ir.Case("Error"), Nil), int_node(2)), Nil)
  let clause1 = #(ir.Apply(#(ir.Case("Ok"), Nil), int_node(1)), Nil)
  let rest = #(ir.Apply(clause2, #(ir.NoCases, Nil)), Nil)
  #(ir.Apply(clause1, rest), Nil)
}

/// The call spine `f(1, 2)`.
fn call2() -> ir.Node(Nil) {
  let inner = #(ir.Apply(var_node("f"), int_node(1)), Nil)
  #(ir.Apply(inner, int_node(2)), Nil)
}

/// The tier of a corpus program, from its name's first segment.
fn tier_of(name: String) -> String {
  case string.split(name, "/") {
    [tier, ..] -> tier
    _ -> ""
  }
}

// ---------------------------------------------------------------------------
// unit tests — the repair layer
// ---------------------------------------------------------------------------

pub fn repair_unit_test() {
  let record = record2("a", int_node(1), "b", int_node(2))

  // clear: a member's value becomes Vacant in place; the spine stays intact
  // (the N2 rule — a vacated slot holds Vacant IN the slot).
  repair.clear(record, [0, 1])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(record2("a", ir.vacant(), "b", int_node(2))))

  // clear at the root: the document becomes the seed again.
  repair.clear(record, [])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(ir.vacant()))

  // clear is idempotent: clearing a cleared node replaces Vacant with
  // Vacant — the document is unchanged.
  let assert Ok(cleared) = repair.clear(record, [0, 1])
  repair.clear(cleared, [0, 1])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(cleared))

  // remove_member: a record loses a member and rebuilds.
  repair.remove_member(record, [0])
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Extend("b"), Nil), int_node(2)), Nil), #(
        ir.Empty,
        Nil,
      )),
      Nil,
    )),
  )

  repair.remove_member(record, [1, 0])
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Extend("a"), Nil), int_node(1)), Nil), #(
        ir.Empty,
        Nil,
      )),
      Nil,
    )),
  )

  // The sole member's removal collapses the record to Empty.
  let sole_record = #(
    ir.Apply(#(ir.Apply(#(ir.Extend("a"), Nil), int_node(1)), Nil), #(
      ir.Empty,
      Nil,
    )),
    Nil,
  )
  repair.remove_member(sole_record, [0])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Empty, Nil)))

  // A list loses a member; the sole member's removal collapses to Empty —
  // NOT a bare Tail (a Tail alone is a spread tail, not `[]`).
  repair.remove_member(list3(), [0])
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Cons, Nil), int_node(2)), Nil), #(
        ir.Apply(#(ir.Apply(#(ir.Cons, Nil), int_node(3)), Nil), #(ir.Tail, Nil)),
        Nil,
      )),
      Nil,
    )),
  )
  let list1 = #(
    ir.Apply(#(ir.Apply(#(ir.Cons, Nil), int_node(1)), Nil), #(ir.Tail, Nil)),
    Nil,
  )
  repair.remove_member(list1, [0])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Empty, Nil)))

  // A match chain loses a clause; the sole clause's removal collapses to
  // NoCases.
  repair.remove_member(match2(), [0])
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Case("Error"), Nil), int_node(2)), Nil), #(
        ir.NoCases,
        Nil,
      )),
      Nil,
    )),
  )
  repair.remove_member(
    #(
      ir.Apply(#(ir.Apply(#(ir.Case("Ok"), Nil), int_node(1)), Nil), #(
        ir.NoCases,
        Nil,
      )),
      Nil,
    ),
    [0],
  )
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.NoCases, Nil)))

  // A subject match (App(chain, subject) — the chain rides in the FUNC
  // position): a clause leaves, the subject — a sibling of the members —
  // rides along untouched.
  let subject_match =
    corpus_ir(
      "match !list_pop(items) {\n  Ok(result) -> { result.head }\n  Error(_) -> { 0 }\n}",
    )
  let assert Ok(error_clause) = holes.node_at(subject_match, [0, 1, 0])
  let assert Ok(subject) = holes.node_at(subject_match, [1])
  repair.remove_member(subject_match, [0, 0])
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(error_clause, #(ir.NoCases, Nil)), Nil), subject),
      Nil,
    )),
  )

  // A call spine loses an argument — either end (the whole-spine count, not
  // the remaining list's length, decides the `f()` class).
  repair.remove_member(call2(), [0, 1])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Apply(var_node("f"), int_node(2)), Nil)))
  repair.remove_member(call2(), [1])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Apply(var_node("f"), int_node(1)), Nil)))

  // The `f()` class: the sole argument's removal refuses.
  should_be_inherent(
    repair.remove_member(#(ir.Apply(var_node("f"), int_node(1)), Nil), [1]),
    "f()",
  )

  // The empty-match class: NoCases has no arms to remove.
  should_be_inherent(repair.remove_member(#(ir.NoCases, Nil), []), "no arms")

  // A field access is not a chain (W3.5's paren dispatch rule).
  let field = #(ir.Apply(#(ir.Select("y"), Nil), var_node("x")), Nil)
  should_be_inherent(repair.remove_member(field, [1]), "not a chain member")

  // A call whose callee is a field access (list.filter(f, x)): the receiver
  // is NOT an argument; the two arguments are removable, either one.
  let filter_call = #(
    ir.Apply(
      #(
        ir.Apply(
          #(ir.Apply(#(ir.Select("filter"), Nil), var_node("list")), Nil),
          var_node("f"),
        ),
        Nil,
      ),
      var_node("x"),
    ),
    Nil,
  )
  let filter_inner = #(
    ir.Apply(#(ir.Select("filter"), Nil), var_node("list")),
    Nil,
  )
  repair.remove_member(filter_call, [0, 1])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Apply(filter_inner, var_node("x")), Nil)))
  repair.remove_member(filter_call, [1])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Apply(filter_inner, var_node("f")), Nil)))

  // A spread-tailed list ([1, ..t]) is not a chain: removal refuses rather
  // than producing a malformed App(Cons, x).
  let spread = #(
    ir.Apply(#(ir.Apply(#(ir.Cons, Nil), int_node(1)), Nil), var_node("t")),
    Nil,
  )
  should_be_inherent(repair.remove_member(spread, [0]), "not a chain member")

  // The innermost member wins: a chain inside a record member value is
  // reached by descending the non-chain nodes above it.
  let nested = #(
    ir.Apply(#(ir.Apply(#(ir.Extend("a"), Nil), list3()), Nil), #(ir.Empty, Nil)),
    Nil,
  )
  repair.remove_member(nested, [0, 1, 0])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(record1("a", cons_int([2, 3]))))

  // grout: the identity on well-formed documents and a fixed point over
  // edited ones (P5's claim, at unit scale).
  ir_text(repair.grout(record)) |> should.equal(ir_text(record))
  ir_text(repair.grout(cleared)) |> should.equal(ir_text(cleared))
  let assert Ok(removed) = repair.remove_member(record, [0])
  ir_text(repair.grout(repair.grout(removed)))
  |> should.equal(ir_text(repair.grout(removed)))
  ir_text(repair.grout(removed)) |> should.equal(ir_text(removed))

  // A vacated terminator (a spine whose Empty was cleared) is a fixed point
  // too: grout re-terminates only spines whose kind and terminator disagree
  // in a way it can rebuild; a vacated slot is left as the surgery left it.
  let vacated_terminator = #(
    ir.Apply(#(ir.Apply(#(ir.Extend("a"), Nil), int_node(1)), Nil), ir.vacant()),
    Nil,
  )
  ir_text(repair.grout(repair.grout(vacated_terminator)))
  |> should.equal(ir_text(repair.grout(vacated_terminator)))

  Nil
}

fn should_be_inherent(value: Result(a, Refusal), fragment: String) {
  case value {
    Ok(_) -> should.equal(1, 0)
    Error(refusal) ->
      describe(refusal) |> string.contains(fragment) |> should.equal(True)
  }
}

// ---------------------------------------------------------------------------
// P5 — the sweep over every corpus position
// ---------------------------------------------------------------------------

pub fn p5_sweep_test() {
  let results = list.map(programs, fn(entry) { sweep_one(entry) })
  let totals =
    list.fold(results, #(0, 0, 0, 0, 0), fn(acc, result) {
      let #(
        positions,
        refusals,
        p5_failures,
        project_failures,
        identity_failures,
      ) = acc
      #(
        positions + result.positions,
        refusals + result.refusals,
        p5_failures + result.p5_failures,
        project_failures + result.project_failures,
        identity_failures + result.identity_failures,
      )
    })

  io.println("V3 P5 sweep over all " <> int.to_string(list.length(programs)))
  list.each(results, fn(result) {
    io.println(
      "  "
      <> result.name
      <> ": positions="
      <> int.to_string(result.positions)
      <> " refusals="
      <> int.to_string(result.refusals),
    )
  })
  io.println(
    "  totals: positions="
    <> int.to_string(totals.0)
    <> " refusals="
    <> int.to_string(totals.1)
    <> " P5 failures="
    <> int.to_string(totals.2)
    <> " project failures="
    <> int.to_string(totals.3)
    <> " grout-identity failures="
    <> int.to_string(totals.4),
  )

  // The kill rule: P5 is the grouter's idempotence AT EVERY CORRESPONDING
  // POSITION; a failure stops the milestone.
  totals.2 |> should.equal(0)
  totals.3 |> should.equal(0)
  // The recorded finding, asserted: grout is the identity on every state the
  // surgery produces (stronger than idempotence).
  totals.4 |> should.equal(0)
  Nil
}

type SweepOne {
  SweepOne(
    name: String,
    positions: Int,
    refusals: Int,
    p5_failures: Int,
    project_failures: Int,
    identity_failures: Int,
  )
}

fn sweep_one(entry: #(String, String)) -> SweepOne {
  let #(name, source) = entry
  let doc = corpus_ir(source)
  let all = holes.all_paths(doc)
  // The tier cap: small/medium/realistic every position, large every 64th.
  let paths = case tier_of(name) {
    "large" -> every_nth(all, 64)
    _ -> all
  }

  // grout is the identity on the corpus state itself.
  let identity_failures = case ir_text(repair.grout(doc)) == ir_text(doc) {
    True -> 0
    False -> 1
  }

  let counts =
    list.fold(paths, #(0, 0, 0, 0, 0), fn(acc, path) {
      let #(
        positions,
        refusals,
        p5_failures,
        project_failures,
        edit_identity_failures,
      ) = acc
      let positions = positions + 1
      let original = case holes.node_at(doc, path) {
        Ok(node) -> node
        Error(_) -> ir.vacant()
      }
      // clear idempotent + clear→refill the identity.
      let counts = case repair.clear(doc, path) {
        Error(_) -> #(
          positions,
          refusals + 1,
          p5_failures,
          project_failures,
          edit_identity_failures,
        )
        Ok(cleared) ->
          case repair.clear(cleared, path) {
            Error(_) -> #(
              positions,
              refusals + 1,
              p5_failures + 1,
              project_failures,
              edit_identity_failures,
            )
            Ok(twice) ->
              case ir_text(twice) == ir_text(cleared) {
                False -> #(
                  positions,
                  refusals,
                  p5_failures + 1,
                  project_failures,
                  edit_identity_failures,
                )
                True ->
                  case holes.fill(cleared, path, original) {
                    Error(_) -> #(
                      positions,
                      refusals,
                      p5_failures + 1,
                      project_failures,
                      edit_identity_failures,
                    )
                    Ok(refilled) ->
                      case ir_text(refilled) == ir_text(doc) {
                        True -> #(
                          positions,
                          refusals,
                          p5_failures,
                          project_failures,
                          edit_identity_failures,
                        )
                        False -> #(
                          positions,
                          refusals,
                          p5_failures + 1,
                          project_failures,
                          edit_identity_failures,
                        )
                      }
                  }
              }
          }
      }
      let #(
        positions,
        refusals,
        p5_failures,
        project_failures,
        edit_identity_failures,
      ) = counts
      // remove_member: results grout-idempotent, grout-identity, projectable.
      case repair.remove_member(doc, path) {
        Error(_) -> #(
          positions,
          refusals + 1,
          p5_failures,
          project_failures,
          edit_identity_failures,
        )
        Ok(result) -> {
          let p5_failures = case
            ir_text(repair.grout(repair.grout(result)))
            == ir_text(repair.grout(result))
          {
            True -> p5_failures
            False -> p5_failures + 1
          }
          let edit_identity_failures = case
            ir_text(repair.grout(result)) == ir_text(result)
          {
            True -> edit_identity_failures
            False -> {
              edit_identity_failures + 1
            }
          }
          let project_failures = case project(result) {
            Ok(_) -> project_failures
            Error(projection.Unrepresentable(what, where)) -> {
              io.println(
                "  PROJECT REFUSED "
                <> name
                <> " edit="
                <> path_debug(path)
                <> " where="
                <> path_debug(where)
                <> ": "
                <> what,
              )
              project_failures + 1
            }
          }
          #(
            positions,
            refusals,
            p5_failures,
            project_failures,
            edit_identity_failures,
          )
        }
      }
    })

  SweepOne(
    name: name,
    positions: counts.0,
    refusals: counts.1,
    p5_failures: counts.2,
    project_failures: counts.3,
    identity_failures: identity_failures + counts.4,
  )
}

/// Every n-th item, the first included.
fn every_nth(items: List(a), n: Int) -> List(a) {
  every_nth_go(items, n, n, [])
}

fn every_nth_go(
  items: List(a),
  n: Int,
  remaining: Int,
  acc: List(a),
) -> List(a) {
  case items {
    [] -> list.reverse(acc)
    [item, ..rest] ->
      case remaining {
        0 -> every_nth_go(rest, n, n, [item, ..acc])
        _ -> every_nth_go(rest, n, remaining - 1, acc)
      }
  }
}

// ---------------------------------------------------------------------------
// P2 — the fuzz: 10,000 random action sequences
// ---------------------------------------------------------------------------

/// A fuzz violation: one sequence whose final state broke a checked property.
type FuzzViolation {
  FuzzViolation(sequence: Int, seed: Int, kind: String, detail: String)
}

pub fn p2_fuzz_test() {
  let seed_programs =
    list.filter(programs, fn(entry) { tier_of(entry.0) != "large" })
  let violations = fuzz_all(seed_programs)

  io.println("V3 P2 fuzz: 10,000 random action sequences")
  io.println(
    "  action set: move, expand, shrink, insert-char, delete, wrap, insertMember",
  )
  io.println(
    "  5,000 from the empty root hole, 5,000 corpus-seeded (non-large)",
  )
  io.println("  violations: " <> int.to_string(list.length(violations)))
  list.take(violations, 10)
  |> list.each(fn(violation) {
    io.println(
      "  seq "
      <> int.to_string(violation.sequence)
      <> " seed "
      <> int.to_string(violation.seed)
      <> ": "
      <> violation.kind
      <> " — "
      <> violation.detail,
    )
  })
  io.println("  (refusals were counted and continued over, not failures)")

  // The kill rule: a fuzz state violating I1–I5 (checked here as I4 at
  // runtime) stops the milestone — the tylr model does not port.
  list.length(violations) |> should.equal(0)
  Nil
}

fn fuzz_all(seed_programs: List(#(String, String))) -> List(FuzzViolation) {
  fuzz_go(seed_programs, 0, 10_000, [])
}

fn fuzz_go(
  seed_programs: List(#(String, String)),
  sequence: Int,
  remaining: Int,
  violations: List(FuzzViolation),
) -> List(FuzzViolation) {
  case remaining {
    0 -> list.reverse(violations)
    _ -> {
      let seed = 12_345 + sequence * 7919
      // The first 5,000 sequences start from the empty root hole; the rest
      // from a corpus document (non-large, round-robin).
      let #(doc, name) = case sequence < 5000 {
        True -> #(create.seed(), "seed")
        False ->
          case nth(seed_programs, pick(seed, list.length(seed_programs))) {
            Some(#(program_name, source)) -> #(corpus_ir(source), program_name)
            None -> #(create.seed(), "seed")
          }
      }
      let sequence_violations = fuzz_one(sequence, seed, name, doc)
      fuzz_go(
        seed_programs,
        sequence + 1,
        remaining - 1,
        list.append(sequence_violations, violations),
      )
    }
  }
}

fn fuzz_one(
  sequence: Int,
  seed: Int,
  name: String,
  doc: ir.Node(Nil),
) -> List(FuzzViolation) {
  let #(length, actions) = fuzz_sequence(seed)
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
    list.fold(actions, #(start, 0), fn(acc, cmd) {
      let #(state, count) = acc
      case apply(state, cmd) {
        Ok(next) -> #(next, count)
        Error(_refusal) -> #(state, count + 1)
      }
    })

  // The final state: projectable, round-tripping (I4), classify returning.
  case project(final_state.doc) {
    Error(_) -> [
      FuzzViolation(
        sequence: sequence,
        seed: seed,
        kind: "projection refused (" <> name <> ")",
        detail: "after " <> int.to_string(length) <> " keys",
      ),
    ]
    Ok(projected) ->
      case cst.parse(projected.text) {
        Error(_) -> [
          FuzzViolation(
            sequence: sequence,
            seed: seed,
            kind: "text will not parse (" <> name <> ")",
            detail: string.slice(projected.text, 0, 80),
          ),
        ]
        Ok(parsed) ->
          case cst.to_ir(parsed) {
            None -> [
              FuzzViolation(
                sequence: sequence,
                seed: seed,
                kind: "no IR (" <> name <> ")",
                detail: string.slice(projected.text, 0, 80),
              ),
            ]
            Some(rebuilt) ->
              case
                ir_text(ir.clear_annotation(rebuilt))
                == ir_text(final_state.doc)
              {
                True -> {
                  // classify returns over every state (total over its inputs).
                  let _classification =
                    classify(projected.text, projected.shards, final_state.sel)
                  []
                }
                False -> [
                  FuzzViolation(
                    sequence: sequence,
                    seed: seed,
                    kind: "I4: parse(to_text) != doc (" <> name <> ")",
                    detail: string.slice(projected.text, 0, 80),
                  ),
                ]
              }
          }
      }
  }
}

/// The sequence's length (10–49) and its actions, from the LCG.
fn fuzz_sequence(seed: Int) -> #(Int, List(Command)) {
  let first = lcg_next(seed)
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
          // move: next or previous shard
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
          // insert-char: a typed character, then the token commit (§6b)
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
          // wrap: a kind and its label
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
          // insertMember: a chain kind and its label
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

// -- the generator: Park–Miller LCG -------------------------------------------

/// The next LCG state: m = 2^31 - 1, a = 48271 — full period, and the
/// product stays under 2^53, so the JavaScript target's doubles are exact.
fn lcg_next(state: Int) -> Int {
  case int.modulo(state * 48_271, by: 2_147_483_647) {
    Ok(value) -> value
    Error(Nil) -> 1
  }
}

/// The state modulo `n` (the divisor is always positive, so always Ok).
fn pick(state: Int, n: Int) -> Int {
  case int.modulo(state, by: n) {
    Ok(value) -> value
    Error(Nil) -> 0
  }
}

// ---------------------------------------------------------------------------
// the acceptance: the draft §6 worked-example table, re-cut to EYG shapes
// ---------------------------------------------------------------------------

pub fn worked_example_test() {
  let empty_seed = create.seed()

  // The empty-document row: V2's seed.
  ir_text(empty_seed) |> should.equal(ir_text(ir.vacant()))
  repair.clear(empty_seed, [])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(ir.vacant()))
  ir_text(repair.grout(empty_seed)) |> should.equal(ir_text(ir.vacant()))
  case project(empty_seed) {
    Ok(projected) -> projected.text |> should.equal("todo")
    Error(_) -> should.equal(1, 0)
  }

  // The f(4) row: the apply spine.
  let assert Ok(f_leaf) = insert_variable(empty_seed, [], "f")
  let assert Ok(f_wrapped) = wrap(f_leaf, [], WrapApplyFun, "")
  let assert Ok(f_applied) = insert_integer(f_wrapped, [1], 4)
  ir_text(f_applied)
  |> should.equal(ir_text(#(ir.Apply(var_node("f"), int_node(4)), Nil)))
  // clear the argument: Vacant in place, the spine intact.
  repair.clear(f_applied, [1])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Apply(var_node("f"), ir.vacant()), Nil)))
  // remove the sole argument: the `f()` class refuses.
  should_be_inherent(repair.remove_member(f_applied, [1]), "f()")

  // The [1, 2, 3] row: the cons chain.
  let assert Ok(list_wrapped) = wrap(empty_seed, [], WrapList, "")
  let assert Ok(list1) = insert_integer(list_wrapped, [0, 1], 1)
  let assert Ok(list1_more) = insert_member(list1, [], MemberList, "")
  let assert Ok(list2) = insert_integer(list1_more, [1, 0, 1], 2)
  let assert Ok(list2_more) = insert_member(list2, [], MemberList, "")
  let assert Ok(cons_chain_doc) = insert_integer(list2_more, [1, 1, 0, 1], 3)
  ir_text(cons_chain_doc) |> should.equal(ir_text(list3()))
  // clear the middle element's value: Vacant in place.
  repair.clear(cons_chain_doc, [1, 0, 1])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(cons_chain([int_node(1), ir.vacant(), int_node(3)])))
  // remove the middle element: the chain shrinks.
  repair.remove_member(cons_chain_doc, [1, 0])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(cons_int([1, 3])))

  // The {name: "A", age: 31} row: the extend chain.
  let assert Ok(record_wrapped) = wrap(empty_seed, [], WrapRecord, "name")
  let assert Ok(record1) = insert_string(record_wrapped, [0, 1], "A")
  let assert Ok(record1_more) = insert_member(record1, [], MemberRecord, "age")
  let assert Ok(extend_chain) = insert_integer(record1_more, [1, 0, 1], 31)
  ir_text(extend_chain)
  |> should.equal(ir_text(record2("name", str_node("A"), "age", int_node(31))))
  // clear the age value: Vacant in place.
  repair.clear(extend_chain, [1, 0, 1])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(record2("name", str_node("A"), "age", ir.vacant())))
  // remove the age member: the record shrinks to {name: "A"}.
  repair.remove_member(extend_chain, [1, 0])
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Extend("name"), Nil), str_node("A")), Nil), #(
        ir.Empty,
        Nil,
      )),
      Nil,
    )),
  )
  // remove the last member too: the record collapses to Empty.
  let assert Ok(name_only) = repair.remove_member(extend_chain, [0])
  repair.remove_member(name_only, [0])
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Empty, Nil)))

  Nil
}

// ---------------------------------------------------------------------------
// the surface: Delete and RemoveMember end-to-end
// ---------------------------------------------------------------------------

pub fn surface_test() {
  // Delete through the key bindings: build {name: "A"}, delete the value.
  let delete_script = [
    KeyWrap(WrapRecord, "name"),
    KeyChar("\""),
    KeyChar("A"),
    KeyChar("\""),
    KeyEnter,
    KeyDelete,
  ]
  let assert Ok(after_delete) = run_script(delete_script)
  case project(after_delete.doc) {
    Ok(projected) -> projected.text |> should.equal("{name: todo}")
    Error(_) -> should.equal(1, 0)
  }

  // RemoveMember through the key bindings: the sole member's removal
  // collapses the record to Empty.
  let remove_script = [
    KeyWrap(WrapRecord, "name"),
    KeyChar("\""),
    KeyChar("A"),
    KeyChar("\""),
    KeyEnter,
    KeyRemoveMember,
  ]
  let assert Ok(after_remove) = run_script(remove_script)
  case project(after_remove.doc) {
    Ok(projected) -> projected.text |> should.equal("{}")
    Error(_) -> should.equal(1, 0)
  }

  // The `f()` class at the surface: removing f(4)'s only argument refuses.
  let refusal_script = [
    KeyChar("f"),
    KeyEnter,
    KeyWrap(WrapApplyFun, ""),
    KeyChar("4"),
    KeyEnter,
    KeyRemoveMember,
  ]
  case run_script(refusal_script) {
    Ok(_) -> should.equal(1, 0)
    Error(refusal) ->
      describe(refusal) |> string.contains("f()") |> should.equal(True)
  }

  // The command surface directly: a cursor placed on a member's value.
  let record = record2("name", str_node("A"), "age", int_node(31))
  let assert Ok(projected) = project(record)
  let value_index = shard_index_of(projected.shards, [1, 0, 1])
  let state =
    State(
      doc: record,
      sel: Sel(anchor: value_index, focus: value_index),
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
  case apply(state, Delete) {
    Ok(after) ->
      case project(after.doc) {
        Ok(projected_after) ->
          projected_after.text |> should.equal("{name: \"A\", age: todo}")
        Error(_) -> should.equal(1, 0)
      }
    Error(_) -> should.equal(1, 0)
  }
  case apply(state, RemoveMember) {
    Ok(after) ->
      case project(after.doc) {
        Ok(projected_after) ->
          projected_after.text |> should.equal("{name: \"A\"}")
        Error(_) -> should.equal(1, 0)
      }
    Error(_) -> should.equal(1, 0)
  }

  Nil
}

/// The index of the shard whose path is exactly `path`, or 0 when none.
fn shard_index_of(shards: List(Shard), path: List(Int)) -> Int {
  shard_index_go(shards, path, 0)
}

fn shard_index_go(shards: List(Shard), path: List(Int), index: Int) -> Int {
  case shards {
    [] -> 0
    [shard, ..rest] ->
      case shard.path == path {
        True -> index
        False -> shard_index_go(rest, path, index + 1)
      }
  }
}

/// The item at `index`, or None when the list is too short.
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

fn path_debug(path: List(Int)) -> String {
  case path {
    [] -> "[]"
    _ ->
      "["
      <> list.fold(path, "", fn(acc, step) { acc <> int.to_string(step) <> "," })
      <> "]"
  }
}
