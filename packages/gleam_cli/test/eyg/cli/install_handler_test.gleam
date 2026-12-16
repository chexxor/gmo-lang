//// Weave W3.8 gate: the install-handler command produces a document whose
//// effect row shrank - asserted via the checker itself, the document the
//// surgery produces being the document the checker sees. The mirror half:
//// perform-call GROWS the row, the same assertion in the other direction.
////
//// The context is the one the LSP diagnostics build: the computer harness's
//// effect surface, the extern declarations of the document. A hand-built
//// program stands in for the corpus - no corpus program performs an effect
//// (the W3.8 sampling recorded it), and the effect surface is the one the
//// editor reader meets.

import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/type_/isomorphic as t
import eyg/cli/check
import eyg/ir/tree as ir
import eyg/parser/cst
import eyg/parser/location
import eyg/parser/selection
import eyg/parser/transform
import gleam/list
import gleam/option.{type Option, None, Some}
import gleeunit/should
import loam/platform/computer
import touch_grass/interface

// `let f = (_) -> { perform StandardOut("x") }\nf`: the perform application
// at bytes 16..40, the lambda's row naming StandardOut.
const effectful_program = "let f = (_) -> { perform StandardOut(\"x\") }\nf"

// `let f = (_) -> { "x" }\nf`: no effect; the string at bytes 16..19.
const plain_program = "let f = (_) -> { \"x\" }\nf"

pub fn install_handler_shrinks_the_effect_row_test() {
  let assert Ok(parsed) = cst.parse(effectful_program)
  let path = path_at(parsed, 17, 41)
  // Before: the lambda's effect row names StandardOut.
  let before = row_labels(effectful_program, parsed)
  list.contains(before, "StandardOut") |> should.be_true()
  // The surgery: Ok, and the M0 contract has already decided the result.
  let assert Ok(result) =
    transform.install_handler(effectful_program, path, "StandardOut")
  result
  |> should.equal(
    "let f = (_) -> { handle StandardOut(todo, (_) -> { perform StandardOut(\"x\") }) }\nf",
  )
  // After: the row has shrunk - the handler consumed the label. The todo
  // handler leaves the lift/reply flexible (recorded: the row still shrinks
  // with a hole in the handler slot).
  let assert Ok(reparsed) = cst.parse(result)
  let after = row_labels(result, reparsed)
  list.contains(after, "StandardOut") |> should.be_false()
}

pub fn perform_call_grows_the_effect_row_test() {
  let assert Ok(parsed) = cst.parse(plain_program)
  let path = path_at(parsed, 17, 20)
  // Before: no effect in the row.
  let before = row_labels(plain_program, parsed)
  list.contains(before, "StandardOut") |> should.be_false()
  // The surgery: the selection becomes the perform.
  let assert Ok(result) =
    transform.perform_call(plain_program, path, "StandardOut")
  result |> should.equal("let f = (_) -> { perform StandardOut(\"x\") }\nf")
  // After: the row names the effect the perform added.
  let assert Ok(reparsed) = cst.parse(result)
  let after = row_labels(result, reparsed)
  list.contains(after, "StandardOut") |> should.be_true()
}

/// The path of the node whose span is exactly the given byte range - the
/// surgery target the adapter's selection would hold.
fn path_at(parsed: cst.Cst, start: Int, end: Int) -> selection.Path {
  let assert Ok(path) =
    list.find(selection.all_paths(parsed), fn(candidate) {
      selection.span_at(parsed, candidate) == Some(#(start, end))
    })
  path
}

/// The effect row of the program's lambda, through the checker itself: the
/// same context the LSP diagnostics build (the computer's effect surface,
/// the extern declarations). The lambda is the first lambda in the tree -
/// both programs bind exactly one.
fn row_labels(text: String, parsed: cst.Cst) -> List(String) {
  let assert Some(tree) = cst.to_ir(parsed)
  let context =
    infer.pure()
    |> infer.with_effects(interface.types(computer.effects()))
    |> infer.with_declarations(check.extern_declarations(text))
  let assert infer.Done(analysis) = infer.check(context, tree)
  let assert Some(lambda) = first_lambda(tree)
  let assert Ok(info) = infer.info_at(analysis, lambda.1)
  effect_row_labels(info.type_)
}

fn first_lambda(
  node: ir.Node(location.Span),
) -> Option(ir.Node(location.Span)) {
  let #(exp, _meta) = node
  case exp {
    ir.Lambda(_parameter, _body) -> Some(node)
    ir.Let(_label, definition, body) ->
      case first_lambda(definition) {
        Some(found) -> Some(found)
        None -> first_lambda(body)
      }
    ir.Apply(func, argument) ->
      case first_lambda(func) {
        Some(found) -> Some(found)
        None -> first_lambda(argument)
      }
    _ -> None
  }
}

/// The labels in a type's effect row: the middle of the Fun is the row (the
/// checker's own shape), the row is the EffectExtend chain to the Empty
/// tail. The depth cap is defence against a pathological row.
fn effect_row_labels(type_: t.Type(Int)) -> List(String) {
  do_effect_row_labels(type_, 0)
}

fn do_effect_row_labels(type_: t.Type(Int), depth: Int) -> List(String) {
  case depth > 256 {
    True -> []
    False ->
      case type_ {
        t.EffectExtend(label, _lift, rest) -> [
          label,
          ..do_effect_row_labels(rest, depth + 1)
        ]
        t.Fun(_argument, eff, _return) -> do_effect_row_labels(eff, depth + 1)
        _ -> []
      }
  }
}
