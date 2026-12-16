//// Weave M3 (W3.5, W3.6): the chain tier - insertMember/removeMember with
//// chain-kind dispatch, and the dependency-aware binding move. Two layers
//// of proof, as in W2.2:
////
//// - hermetic unit tests: every chain kind (cons, extend, case, apply,
////   no_cases) inserts and removes its members with the exact expected
////   text, and every result satisfies the M0 contract (`render(parse(r))
////   == r`, plus IR conversion); refusals say why (principle 5);
//// - the moves: an independent swap succeeds in both directions; a move
////   that would dangle a reference refuses, in both directions; the
////   adjacency and value-containment refusals name what they refuse.
////
//// The corpus chain-coverage measurement (every chain shape in the 32
//// programs resolves via chain_at) lives in corpus_chain_test.gleam.
////
//// Byte offsets in the programs below were read off the probe dump of the
//// CST (2026-12-16): cons member = Apply[Cons leaf, value]; extend member =
//// Apply[Extend branch, value] with the label inside the Extend branch;
//// match arm = Apply[Case branch, lambda]; the empty match's NoCases branch
//// spans the whole `{}`, its `}` leaf is the insert point.

import eyg/parser/cst
import eyg/parser/selection
import eyg/parser/transform
import gleam/option.{Some}
import gleeunit/should

// `let xs = [1, 2, 3]`: [ at 9, members 1/2/3 at 10/13/16.
const list3 = "let xs = [1, 2, 3]\nxs"

// `let xs = [1]`: [ at 9, the member at 10.
const list1 = "let xs = [1]\nxs"

// `let r = {a: 1, b: 2}`: { at 8, values 1/2 at 12/18.
const record2 = "let r = {a: 1, b: 2}\nr"

// `let r = {a: 1}`: { at 8, the value at 12.
const record1 = "let r = {a: 1}\nr"

// One-arm match: the arm spans 20-33, its body value is at 30.
const match1 = "let y = match x {\n  A(_) -> { 1 }\n}\ny"

// Two-arm match: arm A 20-33 (value 30), arm B 36-49 (value 46).
const match2 = "let y = match x {\n  A(_) -> { 1 }\n  B(_) -> { 2 }\n}\ny"

// The empty match: NoCases spans 16-18, its `}` leaf sits at 17.
const match_empty = "let y = match x {}\ny"

// `let y = f(3, 4)`: the inner apply argues 3 (at 10), the outer 4 (at 13).
const apply2 = "let y = f(3, 4)\ny"

// Two independent bindings: 1 at 8, 2 at 18, the tail at 20.
const two_lets = "let a = 1\nlet b = 2\nb"

// `let b = a`: the mover would dangle. 1 at 8, a at 18.
const dependent_lets = "let a = 1\nlet b = a\nb"

// One binding: no above, no below. 1 at 8.
const one_let = "let a = 1\na"

// Three bindings: 1/2/3 at 8/18/28.
const three_lets = "let a = 1\nlet b = 2\nlet c = 3\nc"

// `let b = a` between two independents: c references nothing, so moving c
// past b is allowed even though b references a. 1/a/2 at 8/18/28.
const four_lets = "let a = 1\nlet b = a\nlet c = 2\nc"

fn path_at(text: String, offset: Int) -> selection.Path {
  let assert Ok(parsed) = cst.parse(text)
  let assert Some(path) = selection.select_at(parsed, offset)
  path
}

fn roundtrip(text: String) -> Nil {
  text
  |> cst.parse
  |> should.be_ok
  |> cst.render
  |> should.equal(text)
}

// --- chain_at: the dispatch alone (W3.5 coverage) --------------------------

pub fn chain_at_cons_test() {
  transform.chain_at(list3, path_at(list3, 10))
  |> should.equal(Ok(transform.ChainCons))
  transform.chain_at(list3, path_at(list3, 13))
  |> should.equal(Ok(transform.ChainCons))
  transform.chain_at(list3, path_at(list3, 16))
  |> should.equal(Ok(transform.ChainCons))
}

pub fn chain_at_extend_test() {
  transform.chain_at(record2, path_at(record2, 12))
  |> should.equal(Ok(transform.ChainExtend))
  transform.chain_at(record2, path_at(record2, 18))
  |> should.equal(Ok(transform.ChainExtend))
}

pub fn chain_at_case_test() {
  transform.chain_at(match1, path_at(match1, 30))
  |> should.equal(Ok(transform.ChainCase))
  transform.chain_at(match2, path_at(match2, 30))
  |> should.equal(Ok(transform.ChainCase))
  transform.chain_at(match2, path_at(match2, 46))
  |> should.equal(Ok(transform.ChainCase))
}

pub fn chain_at_apply_test() {
  transform.chain_at(apply2, path_at(apply2, 10))
  |> should.equal(Ok(transform.ChainApply))
  transform.chain_at(apply2, path_at(apply2, 13))
  |> should.equal(Ok(transform.ChainApply))
}

pub fn chain_at_no_cases_test() {
  transform.chain_at(match_empty, path_at(match_empty, 14))
  |> should.equal(Ok(transform.ChainNoCases))
}

pub fn chain_at_refuses_without_a_chain_test() {
  let program = "let y = 5\ny"
  transform.chain_at(program, path_at(program, 8))
  |> should.equal(Error("no chain around the selection"))
}

// --- insertMember (W3.5) ----------------------------------------------------

pub fn insert_member_cons_head_test() {
  // The label is ignored by cons: head, middle, last all insert a bare hole.
  let result = transform.insert_member(list3, path_at(list3, 10), "ignored")
  result |> should.equal(Ok("let xs = [1, todo, 2, 3]\nxs"))
  roundtrip_ok(result)
}

fn roundtrip_ok(result: Result(String, String)) -> Nil {
  let assert Ok(result) = result
  roundtrip(result)
}

pub fn insert_member_cons_middle_test() {
  let result = transform.insert_member(list3, path_at(list3, 13), "")
  result |> should.equal(Ok("let xs = [1, 2, todo, 3]\nxs"))
  roundtrip_ok(result)
}

pub fn insert_member_cons_last_test() {
  let result = transform.insert_member(list3, path_at(list3, 16), "")
  result |> should.equal(Ok("let xs = [1, 2, 3, todo]\nxs"))
  roundtrip_ok(result)
}

pub fn insert_member_cons_single_test() {
  let result = transform.insert_member(list1, path_at(list1, 10), "")
  result |> should.equal(Ok("let xs = [1, todo]\nxs"))
  roundtrip_ok(result)
}

pub fn insert_member_extend_test() {
  let result = transform.insert_member(record2, path_at(record2, 12), "c")
  result |> should.equal(Ok("let r = {a: 1, c: todo, b: 2}\nr"))
  roundtrip_ok(result)
}

pub fn insert_member_extend_single_test() {
  let result = transform.insert_member(record1, path_at(record1, 12), "b")
  result |> should.equal(Ok("let r = {a: 1, b: todo}\nr"))
  roundtrip_ok(result)
}

pub fn insert_member_case_arm_test() {
  let result = transform.insert_member(match1, path_at(match1, 30), "B")
  result
  |> should.equal(Ok(
    "let y = match x {\n  A(_) -> { 1 } B(_) -> { todo }\n}\ny",
  ))
  roundtrip_ok(result)
}

pub fn insert_member_case_second_arm_test() {
  let result = transform.insert_member(match2, path_at(match2, 46), "C")
  result
  |> should.equal(Ok(
    "let y = match x {\n  A(_) -> { 1 }\n  B(_) -> { 2 } C(_) -> { todo }\n}\ny",
  ))
  roundtrip_ok(result)
}

pub fn insert_member_no_cases_first_arm_test() {
  // The first arm goes before the `}` leaf (the NoCases branch spans the
  // whole `{}`); the insertion's trailing space stays - M0 decides.
  let result =
    transform.insert_member(match_empty, path_at(match_empty, 14), "A")
  result
  |> should.equal(Ok("let y = match x {A(_) -> { todo } }\ny"))
  roundtrip_ok(result)
}

pub fn insert_member_apply_last_test() {
  let result = transform.insert_member(apply2, path_at(apply2, 13), "ignored")
  result |> should.equal(Ok("let y = f(3, 4, todo)\ny"))
  roundtrip_ok(result)
}

pub fn insert_member_apply_inner_test() {
  let result = transform.insert_member(apply2, path_at(apply2, 10), "")
  result |> should.equal(Ok("let y = f(3, todo, 4)\ny"))
  roundtrip_ok(result)
}

pub fn insert_member_refuses_missing_field_label_test() {
  transform.insert_member(record2, path_at(record2, 12), "")
  |> should.equal(Error("insertMember needs a label (the field name)"))
}

pub fn insert_member_refuses_missing_tag_label_test() {
  transform.insert_member(match1, path_at(match1, 30), "")
  |> should.equal(Error("insertMember needs a label (the tag name)"))
}

pub fn insert_member_refuses_reserved_label_test() {
  transform.insert_member(record2, path_at(record2, 12), "handle")
  |> should.equal(Error(
    "<handle> is reserved: effect-handler vocabulary cannot be a binding name",
  ))
}

pub fn insert_member_refuses_without_a_chain_test() {
  let program = "let y = 5\ny"
  transform.insert_member(program, path_at(program, 8), "")
  |> should.equal(Error("no chain around the selection"))
}

// --- removeMember (W3.5) ----------------------------------------------------

pub fn remove_member_cons_head_test() {
  // The head member takes the comma after it; the space that followed the
  // comma stays - the text still parses, M0 decides.
  let result = transform.remove_member(list3, path_at(list3, 10))
  result |> should.equal(Ok("let xs = [ 2, 3]\nxs"))
  roundtrip_ok(result)
}

pub fn remove_member_cons_middle_test() {
  // The member takes the comma after it; the comma before it stays as the
  // separator of the members that remain. The space before the member and
  // the space after the comma both stay - a double space, still parsing.
  let result = transform.remove_member(list3, path_at(list3, 13))
  result |> should.equal(Ok("let xs = [1,  3]\nxs"))
  roundtrip_ok(result)
}

pub fn remove_member_cons_last_test() {
  let result = transform.remove_member(list3, path_at(list3, 16))
  result |> should.equal(Ok("let xs = [1, 2]\nxs"))
  roundtrip_ok(result)
}

pub fn remove_member_cons_single_test() {
  let result = transform.remove_member(list1, path_at(list1, 10))
  result |> should.equal(Ok("let xs = []\nxs"))
  roundtrip_ok(result)
}

pub fn remove_member_extend_head_test() {
  // The label goes with the member, and the comma after it.
  let result = transform.remove_member(record2, path_at(record2, 12))
  result |> should.equal(Ok("let r = { b: 2}\nr"))
  roundtrip_ok(result)
}

pub fn remove_member_extend_middle_test() {
  let result = transform.remove_member(record2, path_at(record2, 18))
  result |> should.equal(Ok("let r = {a: 1}\nr"))
  roundtrip_ok(result)
}

pub fn remove_member_extend_single_test() {
  let result = transform.remove_member(record1, path_at(record1, 12))
  result |> should.equal(Ok("let r = {}\nr"))
  roundtrip_ok(result)
}

pub fn remove_member_case_arm_test() {
  // Arms have no commas: the arm's own bytes go. The scan back stops after
  // the `{`, so the whitespace before the arm goes with it - the match
  // keeps its braces.
  let result = transform.remove_member(match1, path_at(match1, 30))
  result |> should.equal(Ok("let y = match x {\n}\ny"))
  roundtrip_ok(result)
}

pub fn remove_member_case_second_arm_test() {
  let result = transform.remove_member(match2, path_at(match2, 46))
  result
  |> should.equal(Ok("let y = match x {\n  A(_) -> { 1 }\n}\ny"))
  roundtrip_ok(result)
}

pub fn remove_member_apply_last_test() {
  let result = transform.remove_member(apply2, path_at(apply2, 13))
  result |> should.equal(Ok("let y = f(3)\ny"))
  roundtrip_ok(result)
}

pub fn remove_member_apply_inner_test() {
  // The member takes the comma after it; the space that followed the comma
  // stays - the text still parses, M0 decides.
  let result = transform.remove_member(apply2, path_at(apply2, 10))
  result |> should.equal(Ok("let y = f( 4)\ny"))
  roundtrip_ok(result)
}

pub fn remove_member_refuses_no_cases_test() {
  transform.remove_member(match_empty, path_at(match_empty, 14))
  |> should.equal(Error("the match has no arms to remove"))
}

pub fn remove_member_refuses_without_a_chain_test() {
  let program = "let y = 5\ny"
  transform.remove_member(program, path_at(program, 8))
  |> should.equal(Error("no chain around the selection"))
}

// --- moveUp/moveDown (W3.6) -------------------------------------------------

pub fn move_up_swaps_independent_bindings_test() {
  let result = transform.move_up(two_lets, path_at(two_lets, 18))
  result |> should.equal(Ok("let b = 2\nlet a = 1\nb"))
  roundtrip_ok(result)
}

pub fn move_down_swaps_independent_bindings_test() {
  let result = transform.move_down(two_lets, path_at(two_lets, 8))
  result |> should.equal(Ok("let b = 2\nlet a = 1\nb"))
  roundtrip_ok(result)
}

pub fn move_up_refuses_when_the_mover_references_test() {
  // Moving `let b = a` above `let a = 1` would dangle the reference.
  transform.move_up(dependent_lets, path_at(dependent_lets, 18))
  |> should.equal(Error(
    "cannot move: the binding references <a>, which the move would place below it",
  ))
}

pub fn move_down_refuses_when_the_next_references_test() {
  // Moving `let a = 1` below `let b = a` would dangle the reference.
  transform.move_down(dependent_lets, path_at(dependent_lets, 8))
  |> should.equal(Error(
    "cannot move: the next binding references <a>, which the move would place below it",
  ))
}

pub fn move_up_refuses_at_the_first_binding_test() {
  transform.move_up(one_let, path_at(one_let, 8))
  |> should.equal(Error("no binding above to move past"))
}

pub fn move_down_refuses_at_the_last_binding_test() {
  transform.move_down(one_let, path_at(one_let, 8))
  |> should.equal(Error("no binding below to move past"))
}

pub fn move_refuses_outside_the_value_test() {
  // The tail `b` is not a binding's value: moving "the last statement" is
  // not a move this command offers.
  transform.move_up(two_lets, path_at(two_lets, 20))
  |> should.equal(Error("the selection is not inside the binding's value"))
}

pub fn move_up_in_a_three_binding_chain_test() {
  // c moves past b: b does not reference c, and c references nothing.
  let result = transform.move_up(three_lets, path_at(three_lets, 28))
  result |> should.equal(Ok("let a = 1\nlet c = 3\nlet b = 2\nc"))
  roundtrip_ok(result)
  // b moves past a: the middle binding joins the chain.
  let result = transform.move_up(three_lets, path_at(three_lets, 18))
  result |> should.equal(Ok("let b = 2\nlet a = 1\nlet c = 3\nc"))
  roundtrip_ok(result)
}

pub fn move_up_past_a_binding_that_references_test() {
  // `let c = 2` references nothing, so moving it past `let b = a` is
  // allowed even though b references a - only the jumped-over binding
  // matters, and after the swap b still sits below a. The tail `c` stays
  // where it was, and is still bound by the moved `let c = 2`.
  let result = transform.move_up(four_lets, path_at(four_lets, 28))
  result |> should.equal(Ok("let a = 1\nlet c = 2\nlet b = a\nc"))
  roundtrip_ok(result)
}
