import eyg/analysis/macro_/syntax_encoding
import eyg/ir/tree as ir
import gleam/dict
import gleam/string
import gleeunit/should
import multiformats/cid/v1
import multiformats/hashes

fn var(name: String) -> ir.Node(Int) {
  #(ir.Variable(name), 0)
}

fn lam(label: String, body: ir.Node(Int)) -> ir.Node(Int) {
  #(ir.Lambda(label, body), 0)
}

fn app(func: ir.Node(Int), argument: ir.Node(Int)) -> ir.Node(Int) {
  #(ir.Apply(func, argument), 0)
}

fn let_(
  label: String,
  definition: ir.Node(Int),
  body: ir.Node(Int),
) -> ir.Node(Int) {
  #(ir.Let(label, definition, body), 0)
}

fn cid(index: Int) -> v1.Cid {
  v1.Cid(
    content_type: 36,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<
      0,
      0,
      0,
      index,
    >>),
  )
}

fn round_trip(node: ir.Node(Int)) -> ir.Node(Int) {
  let assert Ok(decoded) =
    syntax_encoding.decode(syntax_encoding.encode(node), 0, "t")
  decoded
}

pub fn round_trip_every_constructor_test() {
  let cases: List(ir.Node(Int)) = [
    var("x"),
    lam("x", var("x")),
    app(var("f"), var("x")),
    let_("x", #(ir.Integer(1), 0), var("x")),
    #(ir.Binary(<<"ab">>), 0),
    #(ir.Integer(42), 0),
    #(ir.String("hi"), 0),
    #(ir.Tail, 0),
    #(ir.Cons, 0),
    #(ir.Vacant, 0),
    #(ir.Empty, 0),
    #(ir.Extend("x"), 0),
    #(ir.Select("x"), 0),
    #(ir.Overwrite("x"), 0),
    #(ir.Tag("Some"), 0),
    #(ir.Case("Some"), 0),
    #(ir.NoCases, 0),
    #(ir.Perform("StandardOut"), 0),
    #(ir.Handle("Abort"), 0),
    #(ir.Builtin("int_add"), 0),
    #(ir.Reference(ir.Content(cid(1))), 0),
    #(ir.Reference(ir.Package("json")), 0),
    #(ir.Reference(ir.Version("json", 2)), 0),
    #(ir.Reference(ir.Pinned(ir.Release("json", 2, cid(3)))), 0),
    #(ir.Reference(ir.Relative("./x.eyg")), 0),
  ]
  list_each(cases, fn(node) { should.equal(round_trip(node), node) })
}

fn list_each(list: List(a), f: fn(a) -> Nil) -> Nil {
  case list {
    [] -> Nil
    [head, ..rest] -> {
      let _ = f(head)
      list_each(rest, f)
    }
  }
}

pub fn encode_drops_meta_test() {
  let node: ir.Node(Int) = #(ir.Integer(7), 99)
  should.equal(
    syntax_encoding.decode(syntax_encoding.encode(node), 0, "t"),
    Ok(#(ir.Integer(7), 0)),
  )
}

pub fn determinism_same_tree_twice_test() {
  let node = let_("x", #(ir.Integer(1), 0), app(var("f"), var("x")))
  should.equal(syntax_encoding.encode(node), syntax_encoding.encode(node))
}

pub fn identity_round_trip_preserves_plain_binders_test() {
  let node = lam("x", let_("y", var("x"), var("y")))
  should.equal(round_trip(node), node)
}

pub fn extra_field_rejected_test() {
  let encoded =
    syntax_encoding.Record(
      dict.from_list([
        #("tag", syntax_encoding.String("int")),
        #("value", syntax_encoding.Integer(1)),
        #("surprise", syntax_encoding.Integer(2)),
      ]),
    )
  let assert Error(syntax_encoding.Failure(at: 0, reason: reason)) =
    syntax_encoding.decode(encoded, 0, "add")
  string.contains(reason, "transformer `add`") |> should.be_true()
  string.contains(reason, "unexpected `surprise`") |> should.be_true()
}

pub fn missing_field_rejected_test() {
  let encoded =
    syntax_encoding.Record(
      dict.from_list([#("tag", syntax_encoding.String("int"))]),
    )
  let assert Error(syntax_encoding.Failure(_, reason)) =
    syntax_encoding.decode(encoded, 0, "add")
  string.contains(reason, "missing its `value`") |> should.be_true()
}

pub fn wrong_typed_field_rejected_test() {
  let encoded =
    syntax_encoding.Record(
      dict.from_list([
        #("tag", syntax_encoding.String("int")),
        #("value", syntax_encoding.String("one")),
      ]),
    )
  let assert Error(syntax_encoding.Failure(_, reason)) =
    syntax_encoding.decode(encoded, 0, "add")
  string.contains(reason, "should be an integer") |> should.be_true()
}

pub fn bind_binder_rejected_as_tier2_test() {
  let encoded =
    syntax_encoding.Record(
      dict.from_list([
        #("tag", syntax_encoding.String("lambda")),
        #(
          "binder",
          syntax_encoding.Record(
            dict.from_list([#("bind", syntax_encoding.String("tmp"))]),
          ),
        ),
        #(
          "body",
          syntax_encoding.Record(
            dict.from_list([
              #("tag", syntax_encoding.String("var")),
              #("name", syntax_encoding.String("tmp")),
            ]),
          ),
        ),
      ]),
    )
  let assert Error(syntax_encoding.Failure(_, reason)) =
    syntax_encoding.decode(encoded, 0, "introduce_tmp")
  string.contains(reason, "Tier 2") |> should.be_true()
  string.contains(reason, "`{bind") |> should.be_true()
}

pub fn mark_reference_rejected_as_tier2_test() {
  let encoded =
    syntax_encoding.Record(
      dict.from_list([
        #("tag", syntax_encoding.String("var")),
        #("mark", syntax_encoding.String("tmp")),
        #("name", syntax_encoding.String("tmp")),
      ]),
    )
  let assert Error(syntax_encoding.Failure(_, reason)) =
    syntax_encoding.decode(encoded, 0, "introduce_tmp")
  string.contains(reason, "Tier 2") |> should.be_true()
}

pub fn unknown_tag_rejected_test() {
  let encoded =
    syntax_encoding.Record(
      dict.from_list([#("tag", syntax_encoding.String("wat"))]),
    )
  let assert Error(syntax_encoding.Failure(_, reason)) =
    syntax_encoding.decode(encoded, 0, "t")
  string.contains(reason, "unknown syntax tag") |> should.be_true()
}

pub fn unrebuildable_reference_rejected_test() {
  let encoded =
    syntax_encoding.Record(
      dict.from_list([
        #("tag", syntax_encoding.String("reference")),
        #("text", syntax_encoding.String("#not-a-cid")),
      ]),
    )
  let assert Error(syntax_encoding.Failure(_, reason)) =
    syntax_encoding.decode(encoded, 0, "t")
  string.contains(reason, "cannot be rebuilt") |> should.be_true()
}

pub fn introduced_binder_rejected_test() {
  // The returned tree binds `tmp`, which no argument binds.
  let returned = let_("tmp", #(ir.Integer(1), 0), var("tmp"))
  let argument = #(ir.Integer(2), 0)
  let assert Error(syntax_encoding.Failure(_, reason)) =
    syntax_encoding.decode_checked(
      syntax_encoding.encode(returned),
      [syntax_encoding.encode(argument)],
      0,
      "t",
    )
  string.contains(reason, "returned binder `tmp` is introduced")
  |> should.be_true()
}

pub fn coincident_binder_label_accepted_test() {
  // `x` is already a binder in the argument, so reusing it
  // slips through the check (documented over-approximation).
  let returned = let_("x", #(ir.Integer(1), 0), var("x"))
  let argument = lam("x", var("x"))
  should.equal(
    syntax_encoding.decode_checked(
      syntax_encoding.encode(returned),
      [syntax_encoding.encode(argument)],
      0,
      "t",
    ),
    Ok(returned),
  )
}

pub fn copied_binder_accepted_test() {
  let returned = lam("x", var("x"))
  let argument = lam("x", var("x"))
  should.equal(
    syntax_encoding.decode_checked(
      syntax_encoding.encode(returned),
      [syntax_encoding.encode(argument)],
      0,
      "t",
    ),
    Ok(returned),
  )
}
