import eyg/ir/tree as ir
import flux/diagnostics
import flux/pipeline
import gleeunit

pub fn main() {
  gleeunit.main()
}

fn expect_ok(source: String) -> ir.Node(Nil) {
  case pipeline.compile(source) {
    Ok(node) -> node
    Error(e) ->
      panic as { "expected compile ok, got: " <> diagnostics.render(e) }
  }
}

fn expect_err(source: String) -> diagnostics.CompileError {
  case pipeline.compile(source) {
    Error(e) -> e
    Ok(_) -> panic as "expected compile error"
  }
}

pub fn literals_lower_to_direct_nodes_test() {
  let node = expect_ok("42")
  assert node.0 == ir.Integer(42)
  let node = expect_ok("\"hi\"")
  assert node.0 == ir.String("hi")
  let node = expect_ok("true")
  assert node.0 == ir.Apply(#(ir.Tag("True"), Nil), #(ir.Empty, Nil))
}

pub fn lambda_and_apply_test() {
  let node = expect_ok("let f = (x) -> { !int_add(x, 1) }; f(41)")
  case node.0 {
    ir.Let("f", _, _) -> Nil
    _other -> panic as "expected Let"
  }
}

fn is_extend_of(node: ir.Expression(Nil), label: String) -> Bool {
  case node {
    ir.Apply(#(ir.Apply(#(ir.Extend(got), Nil), _), _), _) -> got == label
    _ -> False
  }
}

pub fn records_are_extend_chains_test() {
  let node = expect_ok("{w: 1, h: 2}")
  // ir.record extends fields in source order, so the outermost
  // extend is the first field written.
  assert is_extend_of(node.0, "w")
}

pub fn select_lowers_to_get_test() {
  let node = expect_ok("{w: 3}.w")
  assert node.0
    == ir.Apply(#(ir.Select("w"), Nil), ir.record([#("w", ir.integer(3))]))
}

fn is_overwrite_of(node: ir.Expression(Nil), label: String) -> Bool {
  case node {
    ir.Apply(#(ir.Apply(#(ir.Overwrite(got), Nil), _), _), _) -> got == label
    _ -> False
  }
}

pub fn record_update_uses_overwrite_test() {
  let node = expect_ok("{w: 1, ..{w: 2, h: 3}}")
  assert is_overwrite_of(node.0, "w")
}

pub fn ctor_and_match_lower_test() {
  let node = expect_ok("match Some(41) { Some(x) -> { x } | None -> { 0 } }")
  case node.0 {
    ir.Apply(_, _) -> Nil
    _other -> panic as "expected match apply"
  }
}

pub fn perform_lowers_to_perform_node_test() {
  let node =
    expect_ok(
      "eff Console { def log(x: String): Unit } perform Console.log(\"hi\")",
    )
  assert node.0 == ir.Apply(#(ir.Perform("Console.log"), Nil), ir.string("hi"))
}

pub fn unbound_variable_is_a_check_error_test() {
  let e = expect_err("missing_name")
  assert e == diagnostics.CheckError("unbound variable: missing_name")
}

pub fn undeclared_effect_is_a_check_error_test() {
  let e = expect_err("perform Ghost.op()")
  assert e == diagnostics.CheckError("perform of undeclared effect: Ghost")
}

pub fn parametric_def_lowers_to_lambdas_test() {
  // Polymorphism is surface-only: a generic let-def lowers to plain
  // lambdas; type parameters are erased (IR has no type nodes).
  let node = expect_ok("let id[T] = (x: T): T -> { x }; id(41)")
  case node.0 {
    ir.Let("id", _, #(ir.Apply(_, _), Nil)) -> Nil
    _other -> panic as "expected def let around an Apply"
  }
}

pub fn let_def_without_return_type_lowers_the_same_test() {
  // Omitting the return type infers and generalises it; the
  // lowering is the same nested lambdas as the annotated form.
  let node = expect_ok("let inc = (x: Int) -> { !int_add(x, 1) }; inc(41)")
  case node.0 {
    ir.Let("inc", _, #(ir.Apply(_, _), Nil)) -> Nil
    _other -> panic as "expected def let around an Apply"
  }
}

pub fn zero_arg_let_def_uses_underscore_params_test() {
  let node = expect_ok("let answer = (_): Int -> { 42 }; answer")
  case node.0 {
    ir.Let("answer", _, _) -> Nil
    _other -> panic as "expected def let"
  }
}

pub fn let_def_effect_row_parses_between_params_and_arrow_test() {
  let node =
    expect_ok(
      "eff Clock { def now(): Int } let answer = (_): Int \\ {Clock} -> { perform Clock.now() }; answer",
    )
  case node.0 {
    ir.Let("answer", _, _) -> Nil
    _other -> panic as "expected def let"
  }
}

pub fn instance_lowers_to_dictionary_record_test() {
  // Classes are classes-as-records: an instance declaration lowers
  // to a Let binding a record value named `<class>_<head>`.
  let node =
    expect_ok(
      "class Show[T] { def show(x: T): String } instance Show[Int] { show = (x) -> { \"int\" } } \"done\"",
    )
  case node.0 {
    ir.Let("Show_int", _, _) -> Nil
    _other -> panic as "expected instance dictionary let"
  }
}

pub fn parse_error_is_reported_test() {
  let e = expect_err("let = 1")
  case e {
    diagnostics.ParseError(_) -> Nil
    _other -> panic as "expected parse error"
  }
}
