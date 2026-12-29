//// Unit tests for the projection: hand-built IR shapes (exact text, roles,
//// paths), the parser-built destructuring chain, IR round trips of the
//// hand-built shapes, and the recorded refusal boundaries.
////
//// The corpus-level differential and shard sweep live in `corpus_test`.

import eyg/ir/dag_json
import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import grout/projection.{type ProjectionError, Unrepresentable, project}
import grout/shards.{
  type Role, Arrow, Bang, Bar, Binder, Close, Colon, Dot, Equals, Key,
  KeywordImport, KeywordLet, KeywordMatch, Leaf, Open, Sep, Spread,
  dangling_paths,
}

// ---------------------------------------------------------------------------
// Exact text
// ---------------------------------------------------------------------------

pub fn simple_let_test() {
  assert_text(ir.let_("x", ir.integer(1), ir.variable("x")), "let x = 1\nx")
}

pub fn let_chain_test() {
  let root =
    ir.let_(
      "x",
      ir.integer(5),
      ir.let_(
        "y",
        ir.apply(
          ir.apply(ir.builtin("int_add"), ir.variable("x")),
          ir.integer(3),
        ),
        ir.variable("y"),
      ),
    )
  assert_text(root, "let x = 5\nlet y = !int_add(x, 3)\ny")
}

pub fn record_test() {
  let record =
    ir.apply(
      ir.apply(ir.extend("name"), ir.string("Alice")),
      ir.apply(ir.apply(ir.extend("age"), ir.integer(30)), ir.empty()),
    )
  assert_text(record, "{name: \"Alice\", age: 30}")
}

pub fn empty_record_test() {
  assert_text(ir.empty(), "{}")
}

pub fn empty_list_test() {
  assert_text(ir.tail(), "[]")
}

pub fn empty_match_test() {
  assert_text(ir.nocases(), "match {}")
}

pub fn list_test() {
  let list =
    ir.apply(
      ir.apply(ir.cons(), ir.integer(1)),
      ir.apply(
        ir.apply(ir.cons(), ir.integer(2)),
        ir.apply(ir.apply(ir.cons(), ir.integer(3)), ir.tail()),
      ),
    )
  assert_text(list, "[1, 2, 3]")
}

pub fn list_spread_test() {
  let list = ir.apply(ir.apply(ir.cons(), ir.integer(1)), ir.variable("t"))
  assert_text(list, "[1, ..t]")
}

pub fn record_spread_test() {
  let record =
    ir.apply(ir.apply(ir.overwrite("a"), ir.integer(1)), ir.variable("base"))
  assert_text(record, "{a: 1, ..base}")
}

pub fn field_access_test() {
  assert_text(ir.apply(ir.select("name"), ir.variable("user")), "user.name")
}

pub fn field_access_call_test() {
  // `x.f(y)` - the field access is the spine head, never a call step.
  let root = ir.apply(ir.apply(ir.select("f"), ir.variable("x")), ir.integer(1))
  assert_text(root, "x.f(1)")
}

pub fn call_test() {
  let root =
    ir.apply(ir.apply(ir.variable("add"), ir.integer(1)), ir.integer(2))
  assert_text(root, "add(1, 2)")
}

pub fn builtin_call_test() {
  let root =
    ir.apply(ir.apply(ir.builtin("int_add"), ir.variable("x")), ir.integer(3))
  assert_text(root, "!int_add(x, 3)")
}

pub fn lambda_test() {
  assert_text(ir.lambda("x", ir.variable("x")), "(x) -> { x }")
}

pub fn grouped_lambda_test() {
  let root = ir.lambda("x", ir.lambda("y", ir.variable("x")))
  assert_text(root, "(x, y) -> { x }")
}

pub fn string_escapes_test() {
  let root = ir.string("a\"b\\c\nd\te\rf")
  assert_text(root, "\"a\\\"b\\\\c\\nd\\te\\rf\"")
}

pub fn negative_integer_test() {
  assert_text(ir.integer(-5), "-5")
}

pub fn todo_test() {
  assert_text(ir.vacant(), "todo")
}

pub fn import_test() {
  assert_text(ir.relative("../../somewhere"), "import \"../../somewhere\"")
}

// ---------------------------------------------------------------------------
// Matches: both surface forms
// ---------------------------------------------------------------------------

pub fn match_with_subject_test() {
  let chain = ir.apply(ok_branch(), ir.nocases())
  let root = ir.apply(chain, ir.variable("s"))
  assert_text(root, "match s {\n  Ok(n) -> { n }\n}")
}

pub fn match_without_subject_test() {
  let chain = ir.apply(ok_branch(), ir.nocases())
  assert_text(chain, "match {\n  Ok(n) -> { n }\n}")
}

pub fn match_otherwise_is_a_call_test() {
  // The otherwise branch may be any expression, a call included.
  let otherwise = ir.apply(ir.variable("f"), ir.variable("x"))
  let chain = ir.apply(ok_branch(), otherwise)
  let root = ir.apply(chain, ir.variable("s"))
  assert_text(root, "match s {\n  Ok(n) -> { n }\n  | f(x)\n}")
}

pub fn match_non_lambda_branch_test() {
  // `Ok 5` - a branch that is not a lambda keeps its space, so it can never
  // lex as one name.
  let chain = ir.apply(ir.apply(ir.case_("Ok"), ir.integer(5)), ir.nocases())
  let root = ir.apply(chain, ir.variable("s"))
  assert_text(root, "match s {\n  Ok 5\n}")
}

pub fn match_two_branches_test() {
  let lt_member = ir.apply(ir.case_("Lt"), ir.lambda("_", ir.integer(0)))
  // The parser folds first-in-source outermost: source `Lt then Ok` parses to
  // Apply(member_Lt, Apply(member_Ok, NoCases)), each member one
  // Apply(Case, branch). The projection renders the peeled chain back in
  // source order.
  let chain = ir.apply(lt_member, ir.apply(ok_branch(), ir.nocases()))
  let root = ir.apply(chain, ir.variable("s"))
  assert_text(root, "match s {\n  Lt(_) -> { 0 }\n  Ok(n) -> { n }\n}")
}

// ---------------------------------------------------------------------------
// Destructuring: parser-built (the real desugaring) and hand-built refusals
// ---------------------------------------------------------------------------

pub fn destructuring_let_from_the_parser_test() {
  // The corpus shape: `let {a, b} = value` desugars to a chain of lets over
  // `Variable("$")`; the projection reconstructs the pattern.
  let assert Ok(parsed) = cst.parse("let {a, b} = value\nb")
  let assert Some(original) = cst.to_ir(parsed)
  let root = ir.clear_annotation(original)
  let assert Ok(projected) = project(root)
  projected.text |> should.equal("let {a, b} = value\nb")
}

pub fn destructuring_rename_is_refused_test() {
  // `let {a = x} = value` binds `x` from field `a`: the binder is not the
  // field's own name, so the projection refuses rather than drops the rename.
  let renamed =
    ir.let_("x", ir.apply(ir.select("a"), ir.variable("$")), ir.variable("x"))
  let root = ir.let_("$", ir.variable("value"), renamed)
  expect_refusal(root, "a destructuring rename")
}

pub fn destructuring_lambda_is_refused_test() {
  // A destructuring lambda desugars like a destructuring let; reconstructing
  // one is recorded, not guessed.
  let root = ir.lambda("$", ir.variable("$"))
  expect_refusal(root, "a destructuring lambda")
}

// ---------------------------------------------------------------------------
// Recorded refusal boundaries
// ---------------------------------------------------------------------------

pub fn lone_markers_are_refused_test() {
  expect_refusal(ir.extend("a"), "a record marker alone")
  expect_refusal(ir.cons(), "a list marker alone")
  expect_refusal(ir.case_("T"), "a match marker alone")
  expect_refusal(ir.select("f"), "a field selector alone: f")
  expect_refusal(ir.overwrite("a"), "a spread marker alone")
  expect_refusal(ir.perform("P"), "perform alone")
  expect_refusal(ir.handle("P"), "handle alone")
}

pub fn record_chain_tail_must_be_empty_test() {
  // On this branch the parser builds a spread record as an `Extend` chain
  // over the spread expression, so a record chain whose tail is not `Empty`
  // renders as `{a: 1, ..base}` — the spread form — not a refusal.
  let root =
    ir.apply(ir.apply(ir.extend("a"), ir.integer(1)), ir.variable("base"))
  let assert Ok(projected) = project(root)
  projected.text |> should.equal("{a: 1, ..base}")
}

// ---------------------------------------------------------------------------
// Extern: the IR holds `let x = todo`; the ascription lives in the
// declaration table, not the IR (a recorded V0 finding).
// ---------------------------------------------------------------------------

pub fn extern_desugars_to_a_vacant_let_test() {
  let assert Ok(parsed) =
    cst.parse("extern fetch_name : (Unit) -> String\nfetch_name({})")
  let assert Some(original) = cst.to_ir(parsed)
  let root = ir.clear_annotation(original)
  let assert Ok(projected) = project(root)
  projected.text |> should.equal("let fetch_name = todo\nfetch_name({})")
}

// ---------------------------------------------------------------------------
// Shard roles and paths, and the shard→path round trip
// ---------------------------------------------------------------------------

pub fn record_shard_roles_test() {
  let record = ir.apply(ir.apply(ir.extend("a"), ir.integer(1)), ir.empty())
  let root = ir.let_("x", record, ir.variable("x"))
  let assert Ok(projected) = project(root)
  let observed =
    list.map(projected.shards, fn(shard) {
      #(role_text(shard.role), path_text(shard.path))
    })
  // The record sits at [0] (the let's definition): its chain's delimiters
  // take the outermost marker's path [0,0,0]; the value keeps its own path.
  observed
  |> should.equal([
    #("keyword(let)", ""),
    #("binder(x)", ""),
    #("equals", ""),
    #("open", "0,0,0"),
    #("key(a)", "0,0,0"),
    #("colon", "0,0,0"),
    #("leaf", "0,0,1"),
    #("close", "0,0,0"),
    #("leaf", "1"),
  ])
}

pub fn nested_match_paths_are_not_dangling_test() {
  // The regression test for the path convention: a match nested under a let
  // body must address its Case nodes with root-first paths, not paths that
  // only work at the root.
  let chain = ir.apply(ok_branch(), ir.nocases())
  let match_node = ir.apply(chain, ir.variable("s"))
  let root = ir.let_("m", match_node, ir.variable("m"))
  let assert Ok(projected) = project(root)
  dangling_paths(root, projected.shards) |> should.equal([])
}

pub fn spread_shards_test() {
  // `[a, ..t]`: the comma and the `..` take the tail node's path.
  let list = ir.apply(ir.apply(ir.cons(), ir.variable("a")), ir.variable("t"))
  let assert Ok(projected) = project(list)
  let observed =
    list.map(projected.shards, fn(shard) {
      #(role_text(shard.role), path_text(shard.path))
    })
  observed
  |> should.equal([
    #("open", "0,0"),
    #("leaf", "0,1"),
    #("sep", "1"),
    #("spread", "1"),
    #("leaf", "1"),
    #("close", "0,0"),
  ])
}

pub fn match_tag_shard_paths_test() {
  // The tag is a key at the Case node's path; the subject and the braces
  // take the match node's path.
  let chain = ir.apply(ok_branch(), ir.nocases())
  let root = ir.apply(chain, ir.variable("s"))
  let assert Ok(projected) = project(root)
  let observed =
    list.map(projected.shards, fn(shard) {
      #(role_text(shard.role), path_text(shard.path))
    })
  // match node at []; chain at [0]; member at [0,0]; Case at [0,0,0];
  // branch lambda at [0,0,1]; subject at [1].
  observed
  |> should.equal([
    #("keyword(match)", ""),
    #("leaf", "1"),
    #("open", ""),
    #("key(Ok)", "0,0,0"),
    #("open", "0,0,1"),
    #("binder(n)", "0,0,1"),
    #("close", "0,0,1"),
    #("arrow", "0,0,1"),
    #("open", "0,0,1"),
    #("leaf", "0,0,1,0"),
    #("close", "0,0,1"),
    #("close", ""),
  ])
}

// ---------------------------------------------------------------------------
// IR round trips of the hand-built shapes (text -> IR -> text -> IR)
// ---------------------------------------------------------------------------

pub fn hand_built_shapes_round_trip_test() {
  let shapes = [
    ir.let_("x", ir.integer(1), ir.variable("x")),
    record_two_fields(),
    ir.empty(),
    ir.tail(),
    ir.nocases(),
    list_three_items(),
    list_spread_node(),
    record_spread_node(),
    ir.apply(ir.select("name"), ir.variable("user")),
    ir.apply(ir.apply(ir.variable("add"), ir.integer(1)), ir.integer(2)),
    ir.lambda("x", ir.lambda("y", ir.variable("x"))),
    match_root(),
    match_no_subject(),
    ir.string("a\"b\\c\nd\te\rf"),
    ir.integer(-5),
    ir.vacant(),
    ir.relative("../../somewhere"),
  ]
  let failures =
    list.flat_map(shapes, fn(shape) {
      case ir_round_trip(shape) {
        Ok(Nil) -> []
        Error(message) -> [message]
      }
    })
  failures |> should.equal([])
}

fn ir_round_trip(root: ir.Node(Nil)) -> Result(Nil, String) {
  case project(root) {
    Error(error) -> Error("projection refused: " <> describe_error(error))
    Ok(projected) -> {
      case cst.parse(projected.text) {
        Error(_) -> Error("projected text does not parse: " <> projected.text)
        Ok(parsed) -> {
          case cst.to_ir(parsed) {
            None -> Error("no IR for projected text")
            Some(rebuilt) ->
              case
                dag_json.to_string(ir.clear_annotation(rebuilt))
                == dag_json.to_string(root)
              {
                True -> Ok(Nil)
                False ->
                  Error("IR differs after round trip: " <> projected.text)
              }
          }
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

fn assert_text(root: ir.Node(Nil), expected: String) {
  let assert Ok(projected) = project(root)
  projected.text |> should.equal(expected)
}

fn expect_refusal(root: ir.Node(Nil), what: String) {
  case project(root) {
    Error(Unrepresentable(actual, _path)) -> actual |> should.equal(what)
    Ok(_) -> should.fail()
  }
}

fn role_text(role: Role) -> String {
  case role {
    Open -> "open"
    Close -> "close"
    Sep -> "sep"
    Key(label) -> "key(" <> label <> ")"
    Binder(label) -> "binder(" <> label <> ")"
    Arrow -> "arrow"
    Dot -> "dot"
    Colon -> "colon"
    Spread -> "spread"
    Bang -> "bang"
    Equals -> "equals"
    Bar -> "bar"
    KeywordLet -> "keyword(let)"
    KeywordMatch -> "keyword(match)"
    KeywordImport -> "keyword(import)"
    Leaf -> "leaf"
  }
}

fn path_text(path: List(Int)) -> String {
  list.map(path, fn(step) { int.to_string(step) })
  |> string.join(",")
}

fn describe_error(error: ProjectionError) -> String {
  case error {
    Unrepresentable(what, path) -> what <> " at [" <> path_text(path) <> "]"
  }
}

fn record_two_fields() {
  ir.apply(
    ir.apply(ir.extend("name"), ir.string("Alice")),
    ir.apply(ir.apply(ir.extend("age"), ir.integer(30)), ir.empty()),
  )
}

fn list_three_items() {
  ir.apply(
    ir.apply(ir.cons(), ir.integer(1)),
    ir.apply(
      ir.apply(ir.cons(), ir.integer(2)),
      ir.apply(ir.apply(ir.cons(), ir.integer(3)), ir.tail()),
    ),
  )
}

fn list_spread_node() {
  ir.apply(ir.apply(ir.cons(), ir.variable("a")), ir.variable("t"))
}

fn record_spread_node() {
  // Extend chain over the spread: the shape this branch's parser produces
  // for `{a: 1, ..base}` (the branch parser used `Overwrite` here).
  ir.apply(ir.apply(ir.extend("a"), ir.integer(1)), ir.variable("base"))
}

fn ok_branch() {
  // Ok(n) -> { n }
  ir.apply(ir.case_("Ok"), ir.lambda("n", ir.variable("n")))
}

fn match_root() {
  ir.apply(ir.apply(ok_branch(), ir.nocases()), ir.variable("s"))
}

fn match_no_subject() {
  ir.apply(ok_branch(), ir.nocases())
}
