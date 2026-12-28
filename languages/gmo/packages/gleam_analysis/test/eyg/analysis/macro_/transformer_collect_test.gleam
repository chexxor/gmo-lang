import eyg/analysis/macro_/expand
import eyg/ir/tree as ir
import gleam/list
import gleam/string
import gleeunit/should

fn var(name: String) -> ir.Node(Int) {
  #(ir.Variable(name), 0)
}

fn record(fields: List(#(String, ir.Node(Int)))) -> ir.Node(Int) {
  list_fold_record(fields, #(ir.Empty, 0))
}

fn list_fold_record(
  fields: List(#(String, ir.Node(Int))),
  acc: ir.Node(Int),
) -> ir.Node(Int) {
  case fields {
    [] -> acc
    [#(label, value), ..rest] ->
      list_fold_record(rest, #(
        ir.Apply(#(ir.Apply(#(ir.Extend(label), 0), value), 0), acc),
        0,
      ))
  }
}

fn let_(
  label: String,
  definition: ir.Node(Int),
  body: ir.Node(Int),
) -> ir.Node(Int) {
  #(ir.Let(label, definition, body), 0)
}

fn transformer_record(
  body: ir.Node(Int),
  extra: List(#(String, ir.Node(Int))),
) -> ir.Node(Int) {
  record([#("transformer", body), #("effects", #(ir.Tail, 0)), ..extra])
}

fn identity_lambda() -> ir.Node(Int) {
  #(ir.Lambda("form", var("form")), 0)
}

pub fn collects_and_strips_transformer_when_enabled_test() {
  let tree =
    let_("add", transformer_record(identity_lambda(), []), #(ir.Integer(1), 0))
  let assert Ok(#(entries, stripped)) = expand.collect_transformers(tree, True)
  should.equal(entries, [
    expand.TransformerEntry(expand.Transformer(
      name: "add",
      body: identity_lambda(),
      at: 0,
    )),
  ])
  should.equal(stripped, #(ir.Integer(1), 0))
}

pub fn strips_transformer_when_disabled_test() {
  let tree =
    let_("add", transformer_record(identity_lambda(), []), #(ir.Integer(1), 0))
  let assert Ok(#(entries, stripped)) = expand.collect_transformers(tree, False)
  should.equal(list.length(entries), 1)
  should.equal(stripped, #(ir.Integer(1), 0))
}

pub fn ordinary_let_untouched_test() {
  let tree = let_("x", #(ir.Integer(1), 0), var("x"))
  should.equal(
    expand.collect_transformers(tree, True),
    Ok(#([expand.HelperEntry("x", #(ir.Integer(1), 0))], tree)),
  )
}

pub fn missing_effects_fails_when_enabled_test() {
  let tree =
    let_("add", record([#("transformer", identity_lambda())]), #(
      ir.Integer(1),
      0,
    ))
  let assert Error(expand.Failure(_, reason)) =
    expand.collect_transformers(tree, True)
  should.be_true(string.contains(reason, "missing its `effects` field"))
}

pub fn missing_effects_passes_through_when_disabled_test() {
  let tree =
    let_("add", record([#("transformer", identity_lambda())]), #(
      ir.Integer(1),
      0,
    ))
  should.equal(expand.collect_transformers(tree, False), Ok(#([], tree)))
}

pub fn non_lambda_transformer_fails_when_enabled_test() {
  let tree =
    let_("add", transformer_record(#(ir.Integer(1), 0), []), #(ir.Integer(1), 0))
  let assert Error(expand.Failure(_, reason)) =
    expand.collect_transformers(tree, True)
  should.be_true(string.contains(reason, "should be a lambda"))
}

pub fn non_empty_effects_fails_test() {
  let cons_list = #(
    ir.Apply(#(ir.Apply(#(ir.Cons, 0), var("StandardOut")), 0), #(ir.Tail, 0)),
    0,
  )
  let tree =
    let_(
      "add",
      transformer_record(identity_lambda(), [])
        |> replace_effects(cons_list),
      #(ir.Integer(1), 0),
    )
  let assert Error(expand.Failure(_, reason)) =
    expand.collect_transformers(tree, True)
  should.be_true(string.contains(reason, "declares effects"))
}

fn replace_effects(
  _record: ir.Node(Int),
  effects: ir.Node(Int),
) -> ir.Node(Int) {
  record([#("transformer", identity_lambda()), #("effects", effects)])
}

pub fn duplicate_labels_last_wins_in_source_order_test() {
  let first = #(ir.Lambda("a", var("a")), 0)
  let second = #(ir.Lambda("b", var("b")), 0)
  let tree =
    let_(
      "add",
      transformer_record(first, []),
      let_("add", transformer_record(second, []), #(ir.Integer(1), 0)),
    )
  let assert Ok(#(entries, _stripped)) = expand.collect_transformers(tree, True)
  should.equal(
    list.filter_map(entries, fn(entry) {
      case entry {
        expand.TransformerEntry(t) -> Ok(t.body)
        expand.HelperEntry(..) -> Error(Nil)
      }
    }),
    [first, second],
  )
}
