//// The V2 suite (grout.md §8 V2): the construction layer's unit tests, the
//// keystroke-script acceptance (build `small/06_let_block` from the empty
//// root hole, keystrokes only, no mouse, no corpus — the text parses to the
//// corpus IR, the LR10 direction), and the buildability sweep over all 32
//// programs with every refusal classified (review N5: the missing-action
//// class must be EMPTY).
////
//// The sweep's builder is test scaffolding: it is driven by the target IR,
//// decomposing each program into the action set's own steps and EXECUTING
//// them (not merely enumerating them), then checking the built document
//// round-trips: project → text → parse → to_ir, IR-equal to the corpus parse
//// through `dag_json.to_string` (spans aside — the V0 differential's own
//// equality). A program whose shape has no producer is a MISSING-ACTION
//// refusal; a shape the language itself has no slot for is INHERENT. The
//// shape inventory the rules cover was read off the corpus IR on 2026-12-18:
//// Let/Lambda/Apply (spine and chain), Variable/Integer/String/Builtin/
//// Reference, Vacant/Empty/NoCases, record/list/match spines (including the
//// spread tail), field access, tagged values, record updates. Two shapes the
//// first pass of the inventory missed, both read off the IR the same day: the
//// ELSE-TERMINATED match chain (eight programs carry it — the else
//// expression IS the chain's bottom, no `NoCases` under it, so `insert_else`
//// swaps the terminator as the spread swaps `Tail`), and the CALL WHOSE CALLEE
//// IS A FIELD ACCESS (`list.filter(f, x)` — a call spine whose head is
//// `Sel(..)`, dispatched on the outermost node, not the leftmost head). There
//// is no Binary node in the corpus (the infix programs use builtins), so no
//// binary producer is needed — and none is claimed.
////
//// The acceptance script is hardcoded (no corpus consulted while building —
//// the corpus enters only the final equality check, which IS the acceptance
//// criterion). Its keystroke count is printed for the V6 metric and asserted
//// against the script length.
//// F-G1 (V7 closure, 2026-12-19): a second record member inserts from
//// the cursor the first member leaves — the shard path names a member, not
//// the spine root, so `insert_member` climbs to the chain root; the cursor
//// then lands on the new hole and the build completes.
//// F-G1 at the action layer: `insert_member` from a member's value path
//// climbs to the spine root instead of refusing.
//// F-G2 (V7 closure, 2026-12-19): a match wrap's bare `App(NoCases,
//// subject)` grows a branch from the cursor the wrap leaves, and `else`
//// then applies — leaving a fillable hole.

import eyg/ir/dag_json
import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleeunit/should
import grout/commands.{
  type Key, KeyChar, KeyElse, KeyEmpty, KeyEnter, KeyExpand, KeyInteger,
  KeyMember, KeyString, KeyTab, KeyWrap, run_script,
}
import grout/corpus_snapshot.{programs}
import grout/create.{
  type Refusal, insert_member, insert_spread, seed, wrap_kind_name,
}
import grout/projection.{project}

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

/// IR equality, spans aside — the V0 differential's own comparison.
fn ir_text(node: ir.Node(Nil)) -> String {
  dag_json.to_string(node)
}

/// The corpus program's IR: parse → to_ir (spans and all; dag_json ignores
/// them).
fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn program(name: String) -> String {
  let assert Ok(#(_n, source)) =
    list.find(programs, fn(entry) { entry.0 == name })
  source
}

// ---------------------------------------------------------------------------
// unit tests — the action set
// ---------------------------------------------------------------------------

pub fn match_tag_refusal_test() {
  // A match tag is a constructor: the grammar's clause rule reads an
  // Uppername in tag position (`Ok(n) -> …`), so a lowercase label could never
  // parse back. The action refuses it instead of creating a document the
  // projection cannot render — the language's own boundary, an `Inherent`
  // refusal (the V2 pass criterion's classification).
  case create.insert_member(#(ir.NoCases, Nil), [], create.MemberMatch, "ok") {
    Error(create.Inherent(_)) -> Nil
    _ -> panic as "expected an Inherent refusal for a lowercase tag"
  }

  // An empty label has no constructor name either.
  case create.insert_member(#(ir.NoCases, Nil), [], create.MemberMatch, "") {
    Error(create.Inherent(_)) -> Nil
    _ -> panic as "expected an Inherent refusal for an empty tag"
  }

  // An uppercase tag lands: the refusal is about the first grapheme's case.
  create.insert_member(#(ir.NoCases, Nil), [], create.MemberMatch, "Ok")
  |> ok_doc()
  Nil
}

pub fn create_unit_test() {
  // The seed: the empty root hole.
  seed() |> ir_text |> should.equal(ir_text(#(ir.Vacant, Nil)))

  // wrap: the seven kinds, as document shapes (the corpus's own).
  let root = seed()
  create.wrap(root, [], create.WrapLambda, "x")
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Lambda("x", ir.vacant()), Nil)))

  create.wrap(root, [], create.WrapLet, "f")
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Let("f", ir.vacant(), ir.vacant()), Nil)))

  create.wrap(root, [], create.WrapApplyFun, "")
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Apply(ir.vacant(), ir.vacant()), Nil)))

  create.wrap(root, [], create.WrapApplyArg, "")
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Apply(ir.vacant(), ir.vacant()), Nil)))

  create.wrap(root, [], create.WrapRecord, "name")
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Extend("name"), Nil), ir.vacant()), Nil), #(
        ir.Empty,
        Nil,
      )),
      Nil,
    )),
  )

  create.wrap(root, [], create.WrapList, "")
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Cons, Nil), ir.vacant()), Nil), #(ir.Tail, Nil)),
      Nil,
    )),
  )

  create.wrap(root, [], create.WrapMatch, "")
  |> ok_doc()
  |> ir_text
  |> should.equal(ir_text(#(ir.Apply(#(ir.NoCases, Nil), ir.vacant()), Nil)))

  // wrap_kind_name: the wire names, in step with gleam_parser.
  wrap_kind_name(create.WrapLambda) |> should.equal("lambda")
  wrap_kind_name(create.WrapList) |> should.equal("list")
  wrap_kind_name(create.WrapRecord) |> should.equal("record")
  wrap_kind_name(create.WrapLet) |> should.equal("let")
  wrap_kind_name(create.WrapApplyFun) |> should.equal("apply_fun")
  wrap_kind_name(create.WrapApplyArg) |> should.equal("apply_arg")
  wrap_kind_name(create.WrapMatch) |> should.equal("match")

  // insert_member: record, list, match, argument — on the shapes the corpus
  // carries.
  let record = #(
    ir.Apply(#(ir.Apply(#(ir.Extend("a"), Nil), int_node(1)), Nil), #(
      ir.Empty,
      Nil,
    )),
    Nil,
  )
  create.insert_member(record, [], create.MemberRecord, "b")
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Extend("a"), Nil), int_node(1)), Nil), #(
        ir.Apply(#(ir.Apply(#(ir.Extend("b"), Nil), ir.vacant()), Nil), #(
          ir.Empty,
          Nil,
        )),
        Nil,
      )),
      Nil,
    )),
  )

  let list_doc = #(
    ir.Apply(#(ir.Apply(#(ir.Cons, Nil), int_node(1)), Nil), #(ir.Tail, Nil)),
    Nil,
  )
  create.insert_member(list_doc, [], create.MemberList, "")
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Cons, Nil), int_node(1)), Nil), #(
        ir.Apply(#(ir.Apply(#(ir.Cons, Nil), ir.vacant()), Nil), #(ir.Tail, Nil)),
        Nil,
      )),
      Nil,
    )),
  )

  // The match chain: a clause appends before NoCases; a bare empty chain is
  // the NoCases leaf; a subject match appends into the chain part.
  create.insert_member(#(ir.NoCases, Nil), [], create.MemberMatch, "Ok")
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Case("Ok"), Nil), ir.vacant()), Nil), #(
        ir.NoCases,
        Nil,
      )),
      Nil,
    )),
  )

  create.insert_member(
    #(
      ir.Apply(#(ir.Apply(#(ir.Case("Ok"), Nil), int_node(1)), Nil), #(
        ir.NoCases,
        Nil,
      )),
      Nil,
    ),
    [],
    create.MemberMatch,
    "Error",
  )
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Case("Ok"), Nil), int_node(1)), Nil), #(
        ir.Apply(#(ir.Apply(#(ir.Case("Error"), Nil), ir.vacant()), Nil), #(
          ir.NoCases,
          Nil,
        )),
        Nil,
      )),
      Nil,
    )),
  )

  // A plain call spine: an argument appends.
  let call = #(
    ir.Apply(
      #(ir.Apply(#(ir.Variable("f"), Nil), int_node(1)), Nil),
      int_node(2),
    ),
    Nil,
  )
  create.insert_member(call, [], create.MemberArgument, "")
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(
        #(
          ir.Apply(
            #(ir.Apply(#(ir.Variable("f"), Nil), int_node(1)), Nil),
            int_node(2),
          ),
          Nil,
        ),
        ir.vacant(),
      ),
      Nil,
    )),
  )

  // insert_sibling: a list spine appends an element; a fixed-arity node
  // refuses, and the refusal is recorded (the finding, not hidden).
  create.insert_sibling(list_doc, [], "")
  |> ok_doc()
  |> ir_text
  |> fn(text) { text == ir_text(list_doc) }
  |> should.equal(False)

  create.insert_sibling(#(ir.Let("a", int_node(1), int_node(2)), Nil), [], "")
  |> should_be_inherent("fixed-arity")

  // A record spine appends a field through the sibling insert too.
  create.insert_sibling(record, [], "zz")
  |> ok_doc()
  |> ir_text
  |> fn(text) { text == ir_text(record) }
  |> should.equal(False)

  // abstract: extract-let — the term is bound and referenced in its place.
  create.abstract(
    #(ir.Apply(#(ir.Variable("f"), Nil), int_node(1)), Nil),
    [],
    "g",
  )
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Let("g", #(ir.Apply(#(ir.Variable("f"), Nil), int_node(1)), Nil), #(
        ir.Variable("g"),
        Nil,
      )),
      Nil,
    )),
  )
  // abstract refuses a hole.
  create.abstract(seed(), [], "g") |> should_be_inherent("already a hole")

  // split: hollow out — the constructor stays, the children become holes.
  case create.split(#(ir.Let("a", int_node(1), int_node(2)), Nil), []) {
    Ok(#(split_doc, _snippet)) ->
      split_doc
      |> ir_text
      |> should.equal(ir_text(#(ir.Let("a", ir.vacant(), ir.vacant()), Nil)))
    Error(refusal) -> should.equal(describe(refusal), "unexpected refusal")
  }
  // split refuses a leaf.
  create.split(int_node(1), []) |> should_be_inherent("leaf")

  // The leaf family.
  create.insert_variable(seed(), [], "x") |> ok_ir_is(var_node("x"))
  create.insert_integer(seed(), [], -3) |> ok_ir_is(int_node(-3))
  create.insert_string(seed(), [], "a\nb") |> ok_ir_is(str_node("a\nb"))
  create.insert_builtin(seed(), [], "int_add")
  |> ok_ir_is(#(ir.Builtin("int_add"), Nil))
  create.insert_hole(seed(), []) |> ok_ir_is(ir.vacant())
  create.insert_empty(seed(), []) |> ok_ir_is(#(ir.Empty, Nil))
  create.insert_no_cases(seed(), []) |> ok_ir_is(#(ir.NoCases, Nil))
  create.insert_tagged(seed(), [], "True")
  |> ok_ir_is(#(ir.Apply(#(ir.Tag("True"), Nil), ir.vacant()), Nil))
  create.insert_field_access(seed(), [], "name")
  |> ok_ir_is(#(ir.Apply(#(ir.Select("name"), Nil), ir.vacant()), Nil))
  create.insert_overwrite(seed(), [], "age")
  |> ok_ir_is(#(
    ir.Apply(
      #(ir.Apply(#(ir.Overwrite("age"), Nil), ir.vacant()), Nil),
      ir.vacant(),
    ),
    Nil,
  ))
  create.insert_reference(seed(), [], "pkg/index.eyg.json")
  |> ok_ir_is(#(ir.Reference(ir.Relative(location: "pkg/index.eyg.json")), Nil))

  // insert_spread: the list tail becomes a hole.
  insert_spread(list_doc, [])
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Cons, Nil), int_node(1)), Nil), ir.vacant()),
      Nil,
    )),
  )
  // insert_spread refuses a non-list spine.
  insert_spread(record, []) |> should_be_inherent("spine")

  // insert_else: the match chain's NoCases terminator becomes a hole — the
  // else expression takes its place (the corpus's else-terminated chains).
  let match_chain = #(
    ir.Apply(#(ir.Apply(#(ir.Case("Ok"), Nil), ir.vacant()), Nil), #(
      ir.NoCases,
      Nil,
    )),
    Nil,
  )
  create.insert_else(match_chain, [])
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(
        #(ir.Apply(#(ir.Case("Ok"), Nil), ir.vacant()), Nil),
        ir.vacant(),
      ),
      Nil,
    )),
  )
  // insert_else refuses a non-match spine.
  create.insert_else(list_doc, []) |> should_be_inherent("spine")

  // Leaf producers refuse a non-hole.
  create.insert_variable(int_node(1), [], "x")
  |> should_be_inherent("not a hole")

  Nil
}

pub fn wrap_in_string_test() {
  // Hazel's `wrap_quote`: a bare leaf becomes a string of its surface
  // text — variable/tag name, or integer digits.
  create.wrap_in_string(var_node("Hazel"), []) |> ok_ir_is(str_node("Hazel"))
  create.wrap_in_string(#(ir.Tag("True"), Nil), [])
  |> ok_ir_is(str_node("True"))
  create.wrap_in_string(int_node(30), []) |> ok_ir_is(str_node("30"))
  // Already quoted, a hole, or a compound node: refused, not re-wrapped.
  create.wrap_in_string(str_node("Hazel"), []) |> should_be_inherent("non-leaf")
  create.wrap_in_string(ir.vacant(), []) |> should_be_inherent("non-leaf")
}

pub fn token_replace_and_leaf_token_text_test() {
  // token_replace lexes like token_commit but lands on a leaf, and
  // may change its kind; leaf_token_text seeds the edit from it.
  create.leaf_token_text(int_node(42), []) |> should.equal(Ok("42"))
  create.leaf_token_text(str_node("Hazel"), []) |> should.equal(Ok("\"Hazel\""))
  create.leaf_token_text(var_node("count"), []) |> should.equal(Ok("count"))
  create.leaf_token_text(#(ir.Builtin("int_add"), Nil), [])
  |> should.equal(Ok("!int_add"))
  create.leaf_token_text(ir.vacant(), []) |> should_be_inherent("not a leaf")
  create.token_replace(int_node(42), [], "423") |> ok_ir_is(int_node(423))
  create.token_replace(int_node(42), [], "\"42\"") |> ok_ir_is(str_node("42"))
  create.token_replace(var_node("count"), [], "9count")
  |> should_be_inherent("token shape")
  create.token_replace(ir.vacant(), [], "42") |> ok_ir_is(int_node(42))
}

pub fn token_commit_test() {
  // digits → Integer; a signed token → Integer.
  create.token_commit(seed(), [], "12") |> ok_ir_is(int_node(12))
  create.token_commit(seed(), [], "-3") |> ok_ir_is(int_node(-3))
  // a quoted token → String, the projection's five escapes inverted.
  create.token_commit(seed(), [], "\"hello\"")
  |> ok_ir_is(str_node("hello"))
  create.token_commit(seed(), [], "\"a\\nb\"")
  |> ok_ir_is(str_node("a\nb"))
  create.token_commit(seed(), [], "\"a\\\"b\"")
  |> ok_ir_is(str_node("a\"b"))
  create.token_commit(seed(), [], "\"a\\\\b\"")
  |> ok_ir_is(str_node("a\\b"))
  create.token_commit(seed(), [], "\"a\\rb\"")
  |> ok_ir_is(str_node("a\rb"))
  create.token_commit(seed(), [], "\"a\\tb\"")
  |> ok_ir_is(str_node("a\tb"))
  // `!name` → Builtin.
  create.token_commit(seed(), [], "!int_add")
  |> ok_ir_is(#(ir.Builtin("int_add"), Nil))
  // `todo` → Vacant: the parser's own desugaring.
  create.token_commit(seed(), [], "todo") |> ok_ir_is(ir.vacant())
  // anything else with an identifier shape → Variable.
  create.token_commit(seed(), [], "x") |> ok_ir_is(var_node("x"))
  create.token_commit(seed(), [], "parts_head_2")
  |> ok_ir_is(var_node("parts_head_2"))
  // refusals, with reasons.
  create.token_commit(seed(), [], "") |> should_be_inherent("nothing")
  create.token_commit(seed(), [], "!") |> should_be_inherent("builtin")
  create.token_commit(seed(), [], "a b") |> should_be_inherent("token shape")
  create.token_commit(int_node(1), [], "x")
  |> should_be_inherent("not a hole")
  Nil
}

// ---------------------------------------------------------------------------
// the acceptance: build small/06_let_block from the empty root hole
// ---------------------------------------------------------------------------

/// The keystroke script (grout.md §8 V2's acceptance): `let f = (x) -> { let
/// y = !int_add(x, 1); !int_multiply(y, y) } f(4)` from the empty root hole —
/// keystrokes only, no mouse, no corpus. The frozen V1 motions carry the
/// navigation (Tab between holes, ArrowUp to the enclosing spine); the wrap
/// family builds the structure; the §6b typing rule commits every leaf. The
/// script is the interaction regression net: its keys are the frozen map plus
/// the V2 insert bindings recorded in the Review entry.
///
/// The corpus call spine nests through the FUNC position — `!int_add(x, 1)` is
/// `((int_add x) 1)` — and `WrapApplyFun` nests through the ARGUMENT position
/// (the node becomes the callee, the fresh hole the argument). So a builtin
/// is typed first, and each further argument selects the whole spine (Expand —
/// the selection's LCP names the spine node, the one path that wraps it whole)
/// and wraps it. That is the script's shape.
fn acceptance_script() -> List(Key) {
  [
    // let f = ... : the root hole becomes the let, the cursor lands on the
    // definition hole.
    KeyWrap(create.WrapLet, "f"),
    // (x) -> ... : the lambda, the cursor lands on the body hole.
    KeyWrap(create.WrapLambda, "x"),
    // let y = ... : the inner let, the cursor lands on its definition hole.
    KeyWrap(create.WrapLet, "y"),
    // !int_add: the builtin leaf first, then the spine wraps it twice.
    KeyChar("!"),
    KeyChar("i"),
    KeyChar("n"),
    KeyChar("t"),
    KeyChar("_"),
    KeyChar("a"),
    KeyChar("d"),
    KeyChar("d"),
    KeyEnter,
    // (int_add _)
    KeyWrap(create.WrapApplyFun, ""),
    KeyChar("x"),
    KeyEnter,
    // ((int_add x) _)
    KeyExpand,
    KeyWrap(create.WrapApplyFun, ""),
    KeyChar("1"),
    KeyEnter,
    // Tab to the inner let's body hole; !int_multiply(y, y), the same shape.
    KeyTab,
    KeyChar("!"),
    KeyChar("i"),
    KeyChar("n"),
    KeyChar("t"),
    KeyChar("_"),
    KeyChar("m"),
    KeyChar("u"),
    KeyChar("l"),
    KeyChar("t"),
    KeyChar("i"),
    KeyChar("p"),
    KeyChar("l"),
    KeyChar("y"),
    KeyEnter,
    KeyWrap(create.WrapApplyFun, ""),
    KeyChar("y"),
    KeyEnter,
    KeyExpand,
    KeyWrap(create.WrapApplyFun, ""),
    KeyChar("y"),
    KeyEnter,
    // Tab to the outer let's body hole; f(4) — one argument, one wrap.
    KeyTab,
    KeyChar("f"),
    KeyEnter,
    KeyWrap(create.WrapApplyFun, ""),
    KeyChar("4"),
    KeyEnter,
  ]
}

pub fn acceptance_let_block_test() {
  let source = program("small/06_let_block")
  let script = acceptance_script()

  // The build: keystrokes only, from the empty root hole.
  let assert Ok(built) = run_script(script)

  // No hole left: the program is complete.
  count_holes(built.doc) |> should.equal(0)

  // The LR10 direction: the built document's text parses to the corpus IR.
  let assert Ok(projected) = project(built.doc)
  let assert Ok(parsed) = cst.parse(projected.text)
  let assert Some(rebuilt) = cst.to_ir(parsed)
  ir_text(ir.clear_annotation(rebuilt))
  |> should.equal(ir_text(corpus_ir(source)))

  // The keystroke count: the V6 metric, recorded (and asserted against the
  // script, so the number cannot drift silently).
  let keys = list.length(script)
  keys |> should.equal(47)
  io.println("V2 acceptance: small/06_let_block built from the empty root hole")
  io.println("  keystrokes: " <> int_text(keys))
  io.println("  projected text: " <> projected.text)
  Nil
}

// ---------------------------------------------------------------------------
// the buildability sweep: all 32, refusals classified (review N5)
// ---------------------------------------------------------------------------

pub fn buildability_sweep_test() {
  let entries = programs
  let results = list.map(entries, fn(entry) { sweep_one(entry) })

  let built = list.filter(results, fn(r) { r.status == "built" })
  let missing = list.filter(results, fn(r) { r.status == "missing-action" })
  let inherent = list.filter(results, fn(r) { r.status == "inherent" })

  io.println(
    "V2 buildability sweep over all " <> int_text(list.length(entries)),
  )
  list.each(results, fn(r) {
    io.println("  " <> r.name <> ": " <> r.status <> reason_suffix(r.reason))
  })
  io.println(
    "  totals: built="
    <> int_text(list.length(built))
    <> " missing-action="
    <> int_text(list.length(missing))
    <> " inherent="
    <> int_text(list.length(inherent)),
  )

  // The pass criterion (review N5): the missing-action class is EMPTY.
  list.length(missing) |> should.equal(0)
  // And every program that built, built to the corpus IR (the sweep executes,
  // not enumerates: each built document round-trips).
  list.length(built) |> should.equal(list.length(entries))
  Nil
}

type SweepResult {
  SweepResult(name: String, status: String, reason: String)
}

fn sweep_one(entry: #(String, String)) -> SweepResult {
  let #(name, source) = entry
  let target = corpus_ir(source)
  case build(target, seed(), []) {
    Error(create.MissingAction(what)) ->
      SweepResult(name: name, status: "missing-action", reason: what)
    Error(create.Inherent(what)) ->
      SweepResult(name: name, status: "inherent", reason: what)
    Ok(built) ->
      case project(built) {
        Error(_) ->
          SweepResult(
            name: name,
            status: "inherent",
            reason: "projection refused",
          )
        Ok(projected) ->
          case cst.parse(projected.text) {
            Error(_) ->
              SweepResult(
                name: name,
                status: "inherent",
                reason: "text will not parse",
              )
            Ok(parsed) ->
              case cst.to_ir(parsed) {
                None ->
                  SweepResult(name: name, status: "inherent", reason: "no IR")
                Some(rebuilt) ->
                  case
                    ir_text(ir.clear_annotation(rebuilt)) == ir_text(target)
                  {
                    True -> SweepResult(name: name, status: "built", reason: "")
                    False ->
                      SweepResult(
                        name: name,
                        status: "inherent",
                        reason: "built document is not the corpus IR",
                      )
                  }
              }
          }
      }
  }
}

// ---------------------------------------------------------------------------
// the builder — test scaffolding driven by the target IR
// ---------------------------------------------------------------------------

/// Build `target` at `path` of `doc` with the action set alone: every step is
/// a `create` action at a position the previous step established. A shape with
/// no producer is a MissingAction refusal; an action that refuses where the
/// builder expected it to land is an Inherent refusal (a builder bug — the
/// sweep records it, it does not hide it).
fn build(
  target: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  let #(exp, _) = target
  case exp {
    ir.Variable(label) -> create.insert_variable(doc, path, label)
    ir.Integer(value) -> create.insert_integer(doc, path, value)
    ir.String(value) -> create.insert_string(doc, path, value)
    ir.Builtin(identifier) -> create.insert_builtin(doc, path, identifier)
    ir.Vacant -> create.insert_hole(doc, path)
    ir.Empty -> create.insert_empty(doc, path)
    ir.NoCases -> create.insert_no_cases(doc, path)
    ir.Reference(reference) ->
      case reference {
        ir.Relative(location: location) ->
          create.insert_reference(doc, path, location)
        _ -> Error(create.MissingAction(what: "a non-relative reference"))
      }
    ir.Let(label, definition, body) -> {
      use doc <- result.try(create.wrap(doc, path, create.WrapLet, label))
      use doc <- result.try(build(definition, doc, list.append(path, [0])))
      build(body, doc, list.append(path, [1]))
    }
    ir.Lambda(label, body) -> {
      use doc <- result.try(create.wrap(doc, path, create.WrapLambda, label))
      build(body, doc, list.append(path, [0]))
    }
    ir.Apply(_, _) -> build_app(target, doc, path)
    _ -> Error(create.MissingAction(what: standalone_shape(exp)))
  }
}

/// The Apply dispatch: chain spines (record/list/match) build as spines. The
/// marker shapes dispatch on the OUTERMOST node, not the leftmost head: a
/// field access is `App(Sel(..), receiver)` — the callee position IS the
/// marker — while `list.filter(f, x)` is a CALL whose callee is a field
/// access (`App(App(Sel(..), receiver), ..)`): the head_of dispatch once sent
/// it to the select builder and dropped the receiver and the arguments (the
/// realistic/01 finding). A call spine recurses into its func, which reaches
/// the marker builder one level down.
fn build_app(
  target: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  case create.chain_kind(target) {
    create.ChainRecord -> build_record_spine(target, doc, path)
    create.ChainList -> build_list_spine(target, doc, path)
    create.ChainMatch -> build_match(target, doc, path)
    create.ChainApply ->
      case target {
        #(ir.Apply(#(ir.Select(label), _), _), _) ->
          build_select_spine(target, doc, path, label)
        #(ir.Apply(#(ir.Tag(label), _), _), _) ->
          build_tagged_spine(target, doc, path, label)
        #(ir.Apply(func, _), _) ->
          case func {
            #(ir.Apply(#(ir.Overwrite(label), _), _), _) ->
              build_overwrite_spine(target, doc, path, label)
            _ -> build_call_spine(target, doc, path)
          }
        // build_app is called only on Apply nodes; the fallback keeps the
        // case exhaustive over the expression vocabulary.
        _ -> build_call_spine(target, doc, path)
      }
  }
}

/// A plain call spine: `App(f, a)` — wrap the hole as a call (the hole becomes
/// the callee, the argument is a fresh hole), then build both sides.
fn build_call_spine(
  target: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  case target {
    #(ir.Apply(func, argument), _) -> {
      use doc <- result.try(create.wrap(doc, path, create.WrapApplyFun, ""))
      use doc <- result.try(build(func, doc, list.append(path, [0])))
      build(argument, doc, list.append(path, [1]))
    }
    _ -> Error(create.Inherent(what: "not a call spine"))
  }
}

/// A record spine: `{a: 1, b: 2}` — wrap the first field, then append the
/// rest; each member's value hole sits at `[1]^(i-1) ++ [0, 1]`.
fn build_record_spine(
  target: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  case go_record_spine(target, []) {
    Some(#([], _)) -> Error(create.MissingAction(what: "an empty record spine"))
    Some(#([first, ..rest], tail)) ->
      case first {
        #(ir.Apply(#(ir.Extend(label), _), value), _) -> {
          use doc <- result.try(create.wrap(doc, path, create.WrapRecord, label))
          use doc <- result.try(build(value, doc, list.append(path, [0, 1])))
          use doc <- result.try(go_record_rest(rest, doc, path, 1))
          case tail {
            #(ir.Empty, _) -> Ok(doc)
            _ -> {
              // A spread record: the tail is the spread expression, not
              // `Empty`. Swap the terminator for a hole and build the
              // spread into it.
              use doc <- result.try(create.insert_record_spread(doc, path))
              build(
                tail,
                doc,
                list.append(path, list.append(repeat1(list.length(rest)), [1])),
              )
            }
          }
        }
        _ ->
          Error(create.Inherent(
            what: "a record spine whose first member is not a field",
          ))
      }
    None -> Error(create.MissingAction(what: "a record-shaped spine"))
  }
}

fn go_record_rest(
  members: List(ir.Node(Nil)),
  doc: ir.Node(Nil),
  path: List(Int),
  depth: Int,
) -> Result(ir.Node(Nil), Refusal) {
  case members {
    [] -> Ok(doc)
    [member, ..rest] ->
      case member {
        #(ir.Apply(#(ir.Extend(label), _), value), _) -> {
          use doc <- result.try(create.insert_member(
            doc,
            path,
            create.MemberRecord,
            label,
          ))
          use doc <- result.try(build(
            value,
            doc,
            list.append(path, list.append(repeat1(depth), [0, 1])),
          ))
          go_record_rest(rest, doc, path, depth + 1)
        }
        _ ->
          Error(create.Inherent(what: "a record spine with a non-field member"))
      }
  }
}

/// A list spine: `[1, 2, ..tail]` — wrap the first element, append the rest;
/// the tail is either `Tail` (the literal's own terminator) or the spread's
/// expression (the spread replaces the terminator with a hole).
fn build_list_spine(
  target: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  case go_list_spine(target, []) {
    Some(#(values, tail)) -> {
      use doc <- result.try(create.wrap(doc, path, create.WrapList, ""))
      case values {
        [] -> Error(create.MissingAction(what: "an empty list spine"))
        [first, ..rest] -> {
          use doc <- result.try(build(first, doc, list.append(path, [0, 1])))
          use doc <- result.try(go_list_rest(rest, doc, path, 1))
          case tail {
            #(ir.Tail, _) -> Ok(doc)
            _ -> {
              use doc <- result.try(create.insert_spread(doc, path))
              build(
                tail,
                doc,
                list.append(
                  path,
                  list.append(repeat1(list.length(values) - 1), [1]),
                ),
              )
            }
          }
        }
      }
    }
    None -> Error(create.MissingAction(what: "a list-shaped spine"))
  }
}

fn go_list_rest(
  values: List(ir.Node(Nil)),
  doc: ir.Node(Nil),
  path: List(Int),
  depth: Int,
) -> Result(ir.Node(Nil), Refusal) {
  case values {
    [] -> Ok(doc)
    [value, ..rest] -> {
      use doc <- result.try(create.insert_member(
        doc,
        path,
        create.MemberList,
        "",
      ))
      use doc <- result.try(build(
        value,
        doc,
        list.append(path, list.append(repeat1(depth), [0, 1])),
      ))
      go_list_rest(rest, doc, path, depth + 1)
    }
  }
}

/// A match: the bare clause chain (NoCases- or else-terminated) or the subject
/// form (`App(chain, subject)` — the arms go into the chain part). The chain
/// walk collects clause members down the FUNC spine; what stops it is the
/// bottom — the `NoCases` terminator, or the else expression (the corpus's
/// else-terminated chains carry no `NoCases` at all: the else IS the bottom).
fn build_match(
  target: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  let #(clauses, bottom) = go_match_chain(target, [])
  case clauses {
    [] ->
      case target {
        // The bare empty chain: the NoCases leaf itself.
        #(ir.NoCases, _) -> create.insert_no_cases(doc, path)
        // The subject match: `App(chain, subject)` — the chain part holds the
        // clauses (and possibly the else), the subject sits at the argument.
        #(ir.Apply(func, argument), _) -> {
          let #(chain_clauses, chain_bottom) = go_match_chain(func, [])
          use doc <- result.try(create.wrap(doc, path, create.WrapMatch, ""))
          use doc <- result.try(go_match_bare(
            chain_clauses,
            doc,
            list.append(path, [0]),
            0,
          ))
          use doc <- result.try(match_else(
            chain_clauses,
            chain_bottom,
            doc,
            list.append(path, [0]),
          ))
          build(argument, doc, list.append(path, [1]))
        }
        _ -> Error(create.MissingAction(what: "a match node"))
      }
    // A bare chain: clauses down the FUNC spine, the bottom at the argument
    // spine's end — NoCases, or the else expression.
    _ -> {
      use doc <- result.try(create.insert_no_cases(doc, path))
      use doc <- result.try(go_match_bare(clauses, doc, path, 0))
      match_else(clauses, bottom, doc, path)
    }
  }
}

/// The chain's bottom after its clauses: the `NoCases` terminator stays; any
/// other bottom is the else expression — `insert_else` swaps the terminator
/// for a hole at the spine's end, and the else body is built there. The hole
/// sits `repeat1(n)` steps down the argument spine for n clauses (the
/// terminator's own position), so at the chain root it is the root itself.
fn match_else(
  clauses: List(ir.Node(Nil)),
  bottom: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), Refusal) {
  case bottom {
    #(ir.NoCases, _) -> Ok(doc)
    else_body -> {
      use doc <- result.try(create.insert_else(doc, path))
      build(else_body, doc, list.append(path, repeat1(list.length(clauses))))
    }
  }
}

/// Walk a match chain from the top: while the FUNC position is a clause member
/// (`App(Case(..), ..)`), collect it and descend the ARGUMENT. What stops the
/// walk is returned with the clauses — the `NoCases` terminator or the else
/// expression. The walk always answers; the caller decides whether the node
/// was a chain at all (a subject match stops immediately — its topmost FUNC
/// is the chain part, not a clause).
fn go_match_chain(
  node: ir.Node(Nil),
  acc: List(ir.Node(Nil)),
) -> #(List(ir.Node(Nil)), ir.Node(Nil)) {
  case node {
    #(ir.Apply(func, argument), _) ->
      case func {
        #(ir.Apply(#(ir.Case(_), _), _), _) ->
          go_match_chain(argument, [func, ..acc])
        _ -> #(list.reverse(acc), node)
      }
    _ -> #(list.reverse(acc), node)
  }
}

fn go_match_bare(
  clauses: List(ir.Node(Nil)),
  doc: ir.Node(Nil),
  path: List(Int),
  depth: Int,
) -> Result(ir.Node(Nil), Refusal) {
  case clauses {
    [] -> Ok(doc)
    [clause, ..rest] ->
      case clause {
        #(ir.Apply(#(ir.Case(label), _), body), _) -> {
          use doc <- result.try(create.insert_member(
            doc,
            path,
            create.MemberMatch,
            label,
          ))
          use doc <- result.try(build(
            body,
            doc,
            list.append(path, list.append(repeat1(depth), [0, 1])),
          ))
          go_match_bare(rest, doc, path, depth + 1)
        }
        _ ->
          Error(create.Inherent(what: "a match chain with a non-clause member"))
      }
  }
}

/// A record update: `{..base, label: value}` is
/// `App(App(Ovw(label), value), base)` — insert_overwrite makes the shape, the
/// two holes take the value and the base.
fn build_overwrite_spine(
  target: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  case target {
    #(ir.Apply(func, argument), _) ->
      case func {
        #(ir.Apply(#(ir.Overwrite(_), _), value), _) -> {
          use doc <- result.try(create.insert_overwrite(doc, path, label))
          use doc <- result.try(build(value, doc, list.append(path, [0, 1])))
          build(argument, doc, list.append(path, [1]))
        }
        _ -> Error(create.Inherent(what: "not an overwrite spine"))
      }
    _ -> Error(create.Inherent(what: "not an overwrite spine"))
  }
}

/// A field access: `user.name` is `App(Sel(name), Var(user))` —
/// insert_field_access makes the shape, the hole takes the receiver.
fn build_select_spine(
  target: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  case target {
    #(ir.Apply(_, argument), _) -> {
      use doc <- result.try(create.insert_field_access(doc, path, label))
      build(argument, doc, list.append(path, [1]))
    }
    _ -> Error(create.Inherent(what: "not a field access"))
  }
}

/// A tagged value: `True({})` is `App(Tag(True), Empty)` — insert_tagged makes
/// the shape, the hole takes the argument.
fn build_tagged_spine(
  target: ir.Node(Nil),
  doc: ir.Node(Nil),
  path: List(Int),
  label: String,
) -> Result(ir.Node(Nil), Refusal) {
  case target {
    #(ir.Apply(_, argument), _) -> {
      use doc <- result.try(create.insert_tagged(doc, path, label))
      build(argument, doc, list.append(path, [1]))
    }
    _ -> Error(create.Inherent(what: "not a tagged value"))
  }
}

// -- spine walks (the builder's own, over the target) ------------------------

/// Peel a record chain down the argument position: the members in order
/// and the bottom — `Empty` for a plain record, the spread expression
/// for a spread record (`{a: 1, ..base}` is an `Extend` chain over the
/// spread on this branch, not an `Overwrite` chain).
fn go_record_spine(
  node: ir.Node(Nil),
  acc: List(ir.Node(Nil)),
) -> Option(#(List(ir.Node(Nil)), ir.Node(Nil))) {
  case node {
    #(ir.Apply(func, argument), _) -> go_record_spine(argument, [func, ..acc])
    _ -> Some(#(list.reverse(acc), node))
  }
}

fn go_list_spine(
  node: ir.Node(Nil),
  acc: List(ir.Node(Nil)),
) -> Option(#(List(ir.Node(Nil)), ir.Node(Nil))) {
  case node {
    #(ir.Apply(func, argument), _) ->
      case func {
        #(ir.Apply(#(ir.Cons, _), value), _) ->
          go_list_spine(argument, list.append(acc, [value]))
        _ -> Some(#(acc, node))
      }
    _ -> Some(#(acc, node))
  }
}

fn repeat1(n: Int) -> List(Int) {
  list.repeat(1, n)
}

fn standalone_shape(exp: ir.Expression(Nil)) -> String {
  case exp {
    ir.Extend(_) -> "a bare record marker"
    ir.Select(_) -> "a bare field marker"
    ir.Overwrite(_) -> "a bare overwrite marker"
    ir.Case(_) -> "a bare case marker"
    ir.Tag(_) -> "a bare tag marker"
    ir.Cons -> "a bare Cons marker"
    ir.Tail -> "a bare Tail marker"
    ir.Binary(_) -> "a binary node"
    ir.Perform(_) -> "a perform"
    ir.Handle(_) -> "a handle"
    _ -> "a node shape the action set does not produce"
  }
}

// ---------------------------------------------------------------------------
// small assertions and node builders
// ---------------------------------------------------------------------------

fn ok_doc(value: Result(ir.Node(Nil), Refusal)) -> ir.Node(Nil) {
  case value {
    Ok(doc) -> doc
    Error(refusal) -> {
      io.println("unexpected refusal: " <> describe(refusal))
      should.equal(1, 0)
      // Unreachable: the assertion above fails the test first.
      seed()
    }
  }
}

fn ok_ir_is(value: Result(ir.Node(Nil), Refusal), expected: ir.Node(Nil)) {
  ir_text(ok_doc(value)) |> should.equal(ir_text(expected))
}

fn should_be_inherent(value: Result(a, Refusal), fragment: String) {
  case value {
    Ok(_) -> should.equal(1, 0)
    Error(refusal) ->
      describe(refusal) |> string.contains(fragment) |> should.equal(True)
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

fn var_node(label: String) -> ir.Node(Nil) {
  #(ir.Variable(label), Nil)
}

fn str_node(value: String) -> ir.Node(Nil) {
  #(ir.String(value), Nil)
}

fn count_holes(doc: ir.Node(Nil)) -> Int {
  let #(exp, _) = doc
  let own = case exp {
    ir.Vacant -> 1
    _ -> 0
  }
  own
  + list.fold(ir.children(doc), 0, fn(acc, child) { acc + count_holes(child) })
}

fn int_text(value: Int) -> String {
  int.to_string(value)
}

pub fn fg1_second_record_member_test() {
  let script = [
    KeyEmpty,
    KeyMember(create.MemberRecord, "name"),
    KeyString("A"),
    KeyMember(create.MemberRecord, "age"),
    KeyInteger(31),
  ]
  let assert Ok(built) = run_script(script)
  count_holes(built.doc) |> should.equal(0)
  let assert Ok(projected) = project(built.doc)
  projected.text |> should.equal("{name: \"A\", age: 31}")
}

pub fn fg1_insert_member_from_value_path_test() {
  let record = #(
    ir.Apply(#(ir.Apply(#(ir.Extend("a"), Nil), int_node(1)), Nil), #(
      ir.Empty,
      Nil,
    )),
    Nil,
  )
  // [0, 1] is the member's value — no shard path names the root [] once a
  // member exists, so the direct spine edit refused before the climb.
  insert_member(record, [0, 1], create.MemberRecord, "b")
  |> ok_doc()
  |> ir_text
  |> should.equal(
    ir_text(#(
      ir.Apply(#(ir.Apply(#(ir.Extend("a"), Nil), int_node(1)), Nil), #(
        ir.Apply(#(ir.Apply(#(ir.Extend("b"), Nil), ir.vacant()), Nil), #(
          ir.Empty,
          Nil,
        )),
        Nil,
      )),
      Nil,
    )),
  )
}

pub fn fg2_match_wrap_branch_and_else_test() {
  let script = [
    KeyInteger(42),
    KeyWrap(create.WrapMatch, "Value"),
    KeyMember(create.MemberMatch, "Ok"),
    KeyInteger(1),
    KeyElse,
  ]
  let assert Ok(built) = run_script(script)
  count_holes(built.doc) |> should.equal(1)
  let assert Ok(projected) = project(built.doc)
  projected.text
  |> should.equal("match 42 {\n  Ok 1\n  | todo\n}")
}

fn reason_suffix(reason: String) -> String {
  case reason {
    "" -> ""
    _ -> " (" <> reason <> ")"
  }
}
