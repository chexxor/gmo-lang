//// T4B: scoped probes read values off the traced entry, keyed by
//// node path. Fixtures: a leaf, a call site, a closure body
//// evaluated once per call, and a hole that breaks the run.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleeunit/should
import grout/commands.{State, ToggleProbe, apply}
import grout/cursor.{Sel}
import grout/history
import grout/probe
import grout/projection.{project}
import grout/shards

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

pub fn probe_leaf_value_test() {
  let doc = corpus_ir("!int_add(1, 2)")
  // `1` is at [0, 1]; `2` at [1].
  should.equal(probe.probe(doc, [0, 1]), ["1"])
  should.equal(probe.probe(doc, [1]), ["2"])
}

pub fn probe_root_let_reports_final_result_test() {
  // The trace records no step for a `let` head, so probing the root
  // reports the program's final result (see probe.gleam).
  let doc = corpus_ir("let x = 5\nx")
  should.equal(probe.probe(doc, []), ["5"])
  should.be_true(list.contains(probe.probe_all(doc), #([], ["5"])))
}

pub fn probe_let_head_reports_definition_value_test() {
  // The trace never steps on a `let` head; probing one reports
  // what its definition produced.
  let doc = corpus_ir("let x = 5\nx")
  should.equal(probe.probe(doc, []), ["5"])
  let doc2 = corpus_ir("let x = 5\nlet y = !int_add(x, 1)\ny")
  should.equal(probe.probe(doc2, [1]), ["6"])
  should.be_true(
    list.any(probe.probe_all(doc2), fn(entry) {
      entry.0 == [1] && list.contains(entry.1, "6")
    }),
  )
}

pub fn probe_call_site_value_test() {
  let doc = corpus_ir("!int_add(1, 2)")
  // The root Apply's produced value is 3 (recorded on the apply
  // step, keyed by the frame meta).
  should.be_true(list.contains(probe.probe(doc, []), "3"))
}

pub fn probe_closure_body_per_evaluation_test() {
  // `let f = (x) -> { !int_add(x, 1) }` then `f(10)` — the variable
  // `x` (path [0, 0, 0, 1]) is evaluated once, with the argument's value.
  let doc = corpus_ir("let f = (x) -> { !int_add(x, 1) }\nf(10)")
  should.equal(probe.probe(doc, [0, 0, 0, 1]), ["10"])
}

pub fn probe_breaking_run_yields_no_values_test() {
  let doc = corpus_ir("!int_add(todo, 1)")
  should.equal(probe.probe(doc, [0, 1]), [])
  should.equal(probe.probe(doc, []), [])
}

pub fn probe_unknown_path_is_empty_test() {
  let doc = corpus_ir("42")
  should.equal(probe.probe(doc, [9, 9]), [])
}

pub fn probe_model_attach_detach_test() {
  let attached =
    probe.attach(
      probe.empty(),
      [0],
      probe.Probe(path: [0], mode: probe.ShowAll),
    )
  should.equal(
    probe.get(attached, [0]),
    Some(probe.Probe(path: [0], mode: probe.ShowAll)),
  )
  should.equal(probe.get(probe.detach(attached, [0]), [0]), None)
}

pub fn probe_toggle_cycle_test() {
  let first = probe.toggle(probe.empty(), [1])
  should.equal(
    probe.get(first, [1]),
    Some(probe.Probe(path: [1], mode: probe.ShowAll)),
  )
  let second = probe.toggle(first, [1])
  should.equal(
    probe.get(second, [1]),
    Some(probe.Probe(path: [1], mode: probe.ShowOne)),
  )
  should.equal(probe.get(probe.toggle(second, [1]), [1]), None)
}

pub fn probe_values_ordinals_twice_called_test() {
  // f called twice: the body variable x is evaluated once per call.
  let doc =
    corpus_ir("let f = (x) -> { !int_add(x, 1) }\n!int_add(f(10), f(20))")
  let samples = probe.probe_values(doc, [0, 0, 0, 1])
  should.equal(samples, [
    probe.ProbeSample(path: [0, 0, 0, 1], ordinal: 0, value: "10"),
    probe.ProbeSample(path: [0, 0, 0, 1], ordinal: 1, value: "20"),
  ])
}

pub fn probe_values_never_called_is_empty_test() {
  // A let-bound definition never evaluated: honest empty, not a guess.
  let doc = corpus_ir("let unused = 99\n42")
  should.equal(probe.probe_values(doc, [0, 0]), [])
}

pub fn toggle_probe_pattern_key_resolves_to_field_test() {
  // Clicking `name` in `let {name, age} = updated` probes the
  // field-extraction binding, not the destructuring head: the
  // extraction Apply is at the head's body child 0, definition 0.
  let doc =
    corpus_ir(
      "let person = {name: \"Alice\", age: 30, city: \"London\", active: True({})}\nlet updated = {age: 31, ..person}\nlet {name, age} = updated",
    )
  let assert Ok(projected) = project(doc)
  let shards = projected.shards
  let name_index =
    list.index_map(shards, fn(shard: shards.Shard, i: Int) { #(i, shard) })
    |> list.find(fn(pair) {
      pair.1.role == shards.Key("name") && pair.1.path == [1, 1]
    })
    |> should.be_ok
    |> fn(pair) { pair.0 }
  let start =
    State(
      doc: doc,
      sel: Sel(anchor: name_index, focus: name_index),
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
  let assert Ok(on) = apply(start, ToggleProbe)
  // The `$` head is the third let: path [1, 1]; its body chain's
  // first binding (name) is at [1, 1, 1], extraction at [1, 1, 1, 0].
  should.equal(
    probe.get(on.probes, [1, 1, 1, 0]),
    Some(probe.Probe(path: [1, 1, 1, 0], mode: probe.ShowAll)),
  )
  should.equal(probe.probe(doc, [1, 1, 1, 0]), ["\"Alice\""])
}

pub fn probe_broken_run_keeps_values_before_break_test() {
  // The user's example ends on a destructuring `let` with no body:
  // the run breaks on the trailing hole, but the bindings above it
  // already produced values, and probing must show them — not
  // discard the whole trace.
  let doc =
    corpus_ir(
      "let person = {name: \"Alice\", age: 30, city: \"London\", active: True({})}\nlet updated = {age: 31, ..person}\nlet {name, age} = updated",
    )
  should.equal(probe.probe(doc, [1, 1, 1, 0]), ["\"Alice\""])
  should.equal(probe.probe(doc, [1, 1, 1, 1, 0]), ["31"])
  should.be_true(
    list.any(probe.probe_all(doc), fn(entry) {
      entry.0 == [1, 1, 1, 0] && entry.1 == ["\"Alice\""]
    }),
  )
  // The root is a `let`, so its probe reports the definition's value
  // (the let fallback), even though the run breaks on the trailing hole.
  should.equal(probe.probe(doc, []), [
    "{active: True({}), age: 30, city: \"London\", name: \"Alice\"}",
  ])
}

pub fn toggle_probe_command_test() {
  let start = commands.initial()
  let assert Ok(on) = commands.apply(start, commands.ToggleProbe)
  should.equal(
    probe.get(on.probes, []),
    Some(probe.Probe(path: [], mode: probe.ShowAll)),
  )
  should.equal(on.doc, start.doc)
}

pub fn probe_render_names_the_path_test() {
  let doc = corpus_ir("!int_add(1, 2)")
  should.equal(
    probe.render([0, 1], probe.probe(doc, [0, 1])),
    "probe [0, 1]:\n  1",
  )
}

pub fn probe_all_groups_by_path_test() {
  let doc = corpus_ir("!int_add(1, 2)")
  let all = probe.probe_all(doc)
  should.be_true(
    list.any(all, fn(entry) { entry.0 == [1] && list.contains(entry.1, "2") }),
  )
  should.be_true(
    list.any(all, fn(entry) { entry.0 == [] && list.contains(entry.1, "3") }),
  )
}
