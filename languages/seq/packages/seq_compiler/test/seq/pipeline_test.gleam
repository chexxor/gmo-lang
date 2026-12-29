import eyg/ir/tree as ir
import gleam/int
import gleam/list
import gleam/string
import gleeunit
import seq/ast
import seq/pipeline

pub fn main() {
  gleeunit.main()
}

fn compile_ok(source: String) -> ir.Node(Nil) {
  case pipeline.compile(source) {
    Ok(node) -> node
    Error(e) -> {
      let message = "expected compile to succeed: " <> debug_error(e)
      panic as message
    }
  }
}

fn debug_error(e: pipeline.CompileError) -> String {
  case e {
    pipeline.ParseError(m) -> "parse: " <> m
    pipeline.CheckError(m) -> "check: " <> m
  }
}

fn root_is(node: ir.Node(Nil), ctor: fn(ir.Expression(Nil)) -> Bool) -> Bool {
  case node {
    #(exp, _) -> ctor(exp)
  }
}

/// Depth-first search over the IR tree for a node matching `pred`.
fn contains(node: ir.Node(Nil), pred: fn(ir.Expression(Nil)) -> Bool) -> Bool {
  case pred(node.0) {
    True -> True
    False -> list.any(ir.children(node), fn(child) { contains(child, pred) })
  }
}

pub fn literals_test() {
  let node = compile_ok("42")
  case node {
    #(ir.Integer(42), _) -> Nil
    _ -> panic as "expected Integer(42)"
  }
  let node = compile_ok("\"hi\"")
  case node {
    #(ir.String("hi"), _) -> Nil
    _ -> panic as "expected String(hi)"
  }
}

pub fn let_and_add_test() {
  let node = compile_ok("let x: Int = 1 + 2; x * 10")
  // Let("x", Apply(builtin int_add...), ...)
  case node {
    #(ir.Let("x", _, _), _) -> Nil
    _ -> panic as "expected Let"
  }
}

pub fn if_lowers_to_match_test() {
  let node = compile_ok("if true then 1 else 2")
  // `if` is a case on the Bool tag: the IR contains Case("True").
  let has_case =
    contains(node, fn(exp) {
      case exp {
        ir.Case("True") -> True
        _ -> False
      }
    })
  case has_case {
    True -> Nil
    False -> panic as "expected a Case(True) in the lowered if"
  }
}

pub fn record_lowers_to_extend_test() {
  let node = compile_ok("{ x: 1, y: 2 }.y")
  // get(y, record) => Apply(Select("y"), Apply(Extend...))
  let _ = node
  case node {
    #(ir.Apply(#(ir.Select("y"), _), _), _) -> Nil
    _ -> panic as "expected Select(y)"
  }
}

pub fn data_ctor_and_case_test() {
  let node =
    compile_ok(
      "data Option<T> { Some(T), None }\n"
      <> "case Some(7) { Some(x) => x, None => 0 }",
    )
  // match(tagged Some 7, [Some => fn x -> x, ...])
  case node {
    #(ir.Apply(_, _), _) -> Nil
    _ -> panic as "expected match"
  }
  // The scrutinee must be a tagged value.
  let scrutinee = case node {
    #(ir.Apply(_, scrut), _) -> scrut
    _ -> panic as "unreachable"
  }
  case scrutinee {
    #(ir.Apply(#(ir.Tag("Some"), _), _), _) -> Nil
    _ -> panic as "expected Tag(Some)"
  }
}

/// Qualified `Decl.Ctor` literals resolve against their declaration
/// and lower to the short tag, so case arms stay bare.
pub fn qualified_ctor_test() {
  let node =
    compile_ok(
      "data Filter { All, Active }\n"
      <> "case Filter.Active { All => 1, Active => 2 }",
    )
  case node {
    #(ir.Apply(_, _), _) -> Nil
    _ -> panic as "expected match"
  }
  let scrutinee = case node {
    #(ir.Apply(_, scrut), _) -> scrut
    _ -> panic as "unreachable"
  }
  case scrutinee {
    #(ir.Apply(#(ir.Tag("Active"), _), _), _) -> Nil
    _ -> panic as "expected Tag(Active)"
  }
}

pub fn codata_is_record_of_functions_test() {
  let node =
    compile_ok(
      "codata Stream { head(): Int, tail(): Stream }\n"
      <> "let s: Stream = Stream { head = fn(): Int { 1 }, tail = fn(): Stream { s } };\n"
      <> "s.head()",
    )
  // Root is the `let s` binding; the body applies the selected method.
  case node {
    #(ir.Let("s", _, body), _) ->
      case body {
        #(ir.Apply(_, _), _) -> Nil
        _ -> panic as "expected apply of selected method"
      }
    _ -> panic as "expected let-bound codata value"
  }
}

pub fn codata_zero_arg_call_gets_dummy_arg_test() {
  let node =
    compile_ok(
      "codata Stream { head(): Int, tail(): Stream }\n"
      <> "let s: Stream = Stream { head = fn(): Int { 1 }, tail = fn(): Stream { s } };\n"
      <> "s.head()",
    )
  // The zero-arg method was elaborated to a 1-parameter function, so
  // the call site must pass exactly one dummy Unit argument: arity
  // agreement is the whole point of the convention.
  case node {
    #(ir.Let(_, _, body), _) ->
      case body {
        #(ir.Apply(_, arg), _) ->
          case arg {
            #(ir.Empty, _) -> Nil
            _ -> panic as "expected dummy Unit argument at codata call site"
          }
        _ -> panic as "expected apply of selected method"
      }
    _ -> panic as "expected let-bound codata value"
  }
  // And the method itself must be a 1-parameter function named __dummy.
  let has_dummy =
    contains(node, fn(exp) {
      case exp {
        ir.Lambda("__dummy", _) -> True
        _ -> False
      }
    })
  case has_dummy {
    True -> Nil
    False -> panic as "expected __dummy parameter on zero-arg method"
  }
}

pub fn generic_fn_test() {
  let node = compile_ok("let id: T -> T = fn<T>(x: T): T { x }; id(42)")
  case node {
    #(ir.Let("id", _, _), _) -> Nil
    _ -> panic as "expected let-bound generic fn"
  }
}

pub fn capability_handler_is_lexical_let_test() {
  let node =
    compile_ok(
      "codata Counter { get(): Int, inc(): Int }\n"
      <> "with c: Counter = Counter { get = fn(): Int { 41 + 1 }, inc = fn(): Int { 42 } } do c.get()",
    )
  // `with` elaborates to a plain let binding the capability record.
  case node {
    #(ir.Let("c", _, _), _) -> Nil
    _ -> panic as "expected Let for capability binding"
  }
}

pub fn macro_expands_hygienically_test() {
  let node =
    compile_ok(
      "macro twice(x) = let y: Int = x; y + y\nlet y: Int = 100; twice(21)",
    )
  // The macro's internal `let y` and BOTH references in `y + y` must be
  // renamed with a `_m` suffix, so the expansion cannot capture the
  // caller's `let y: Int = 100`. A renamed binder with unrenamed
  // references would compute 100 + 100, not 21 + 21.
  let renamed_uses =
    count(node, fn(exp) {
      case exp {
        ir.Variable("y_m0") -> True
        _ -> False
      }
    })
  let _ = case renamed_uses {
    2 -> Nil
    n ->
      panic as { "expected 2 uses of renamed y_m0, found " <> int.to_string(n) }
  }
  let outer = case node {
    #(ir.Let(name, _, _), _) -> name
    _ -> ""
  }
  case outer {
    "y" -> Nil
    _ -> panic as "caller's let y must keep its name"
  }
  // The macro binder itself must be the renamed one.
  let renamed_binder =
    contains(node, fn(exp) {
      case exp {
        ir.Let(name, _, _) -> string.contains(name, "_m")
        _ -> False
      }
    })
  case renamed_binder {
    True -> Nil
    False -> panic as "expected a hygienically renamed binder"
  }
}

pub fn macro_hygiene_through_binop_test() {
  // Regression: substitution used to stop at the catch-all for Bin,
  // leaving `y + y` unrenamed. Now both operands must be y_m0.
  let node =
    compile_ok(
      "macro twice(x) = let y: Int = x; y + y\nlet y: Int = 100; twice(21)",
    )
  let uses =
    count(node, fn(exp) {
      case exp {
        ir.Variable("y_m0") -> True
        _ -> False
      }
    })
  let _ = case uses {
    2 -> Nil
    n -> panic as { "binop operands not renamed: " <> int.to_string(n) }
  }
}

fn count(node: ir.Node(Nil), pred: fn(ir.Expression(Nil)) -> Bool) -> Int {
  let self_count = case pred(node.0) {
    True -> 1
    False -> 0
  }
  self_count
  + list.fold(ir.children(node), 0, fn(acc, child) { acc + count(child, pred) })
}

pub fn type_mismatch_fails_test() {
  case pipeline.compile("let x: Int = \"no\"; x") {
    Error(pipeline.CheckError(_)) -> Nil
    _ -> panic as "expected CheckError"
  }
}

pub fn unbound_variable_fails_test() {
  case pipeline.compile("missing + 1") {
    Error(pipeline.CheckError(_)) -> Nil
    _ -> panic as "expected CheckError"
  }
}

pub fn linear_double_use_fails_test() {
  case pipeline.compile("let linear x: Int = 1; x + x") {
    Error(pipeline.CheckError(_)) -> Nil
    _ -> panic as "expected CheckError"
  }
}

pub fn linear_single_use_passes_test() {
  let _node = compile_ok("let linear x: Int = 1; x + 2")
  Nil
}

pub fn parse_error_fails_test() {
  case pipeline.compile("let x: Int = ;") {
    Error(pipeline.ParseError(_)) -> Nil
    _ -> panic as "expected ParseError"
  }
}

/// Depth-first search over a surface AST for a node matching `pred`.
fn expr_contains(expr: ast.Expr, pred: fn(ast.Expr) -> Bool) -> Bool {
  case pred(expr) {
    True -> True
    False ->
      list.any(expr_children(expr), fn(child) { expr_contains(child, pred) })
  }
}

fn expr_children(expr: ast.Expr) -> List(ast.Expr) {
  case expr {
    ast.IntLit(..)
    | ast.StrLit(..)
    | ast.BoolLit(..)
    | ast.UnitLit(..)
    | ast.Var(..)
    | ast.CtorLit(..) -> []
    ast.Fn(body:, ..) -> [body]
    ast.Apply(func:, args:, ..) -> [func, ..args]
    ast.Let(value:, body:, ..) -> [value, body]
    ast.If(cond:, then:, else_:, ..) -> [cond, then, else_]
    ast.Case(scrut:, arms:, ..) -> [
      scrut,
      ..list.flat_map(arms, fn(arm) { [arm.body] })
    ]
    ast.RecordLit(fields:, ..) -> list.map(fields, fn(field) { field.1 })
    ast.Select(expr:, ..) -> [expr]
    ast.CodataLit(methods:, ..) -> list.map(methods, fn(method) { method.1 })
    ast.WithCap(handler:, body:, ..) -> [handler, body]
    ast.Bin(left:, right:, ..) -> [left, right]
    ast.BuiltinDict(..) -> []
  }
}

/// Regression: a codata literal's methods must be elaborated in the
/// enclosing env, so a nested zero-argument projection inside a
/// method (`state.todos()`) gets its dummy `Unit` argument — exactly
/// as one in a top-level fn does. Before the fix, CodataLit methods
/// went through wrap_zero_arg unelaborated and `state.todos` emitted
/// as a plain field access, breaking every such method at runtime.
pub fn codata_literal_method_projection_gets_dummy_arg_test() {
  let source =
    "codata Todos { is_nil(): Bool }\n"
    <> "codata State { todos(): Todos }\n"
    <> "codata Store { todos_of(state: State): Todos }\n"
    <> "let store: Store = Store { todos_of = fn(state: State): Todos { state.todos() } };\n"
    <> "store"
  case pipeline.elaborate_stage(source) {
    Error(e) ->
      panic as { "expected elaboration to succeed: " <> debug_error(e) }
    Ok(expr) -> {
      let has_dummy_call =
        expr_contains(expr, fn(e) {
          case e {
            ast.Apply(func:, args:, ..) ->
              case func, args {
                ast.Select(expr: ast.Var("state", _), field: "todos", ..),
                  [ast.UnitLit(_)]
                -> True
                _, _ -> False
              }
            _ -> False
          }
        })
      assert has_dummy_call
    }
  }
}

pub fn root_is_helper_test() {
  let node = compile_ok("1")
  assert root_is(node, fn(e) {
    case e {
      ir.Integer(_) -> True
      _ -> False
    }
  })
}

pub fn concat_parses_as_binop_test() {
  case pipeline.parse_stage("\"a\" <> \"b\"") {
    Ok(ast.Program(
      main: ast.Bin(
        op: ast.Concat,
        left: ast.StrLit("a", _),
        right: ast.StrLit("b", _),
        ..,
      ),
      ..,
    )) -> Nil
    Error(e) -> panic as debug_error(e)
    _ -> panic as "expected Bin(Concat, \"a\", \"b\")"
  }
}

pub fn instance_decl_parses_test() {
  case
    pipeline.parse_stage(
      "data Num { N(Int) }\n"
      <> "instance Semigroup<Num> { append = fn(a: Num, b: Num): Num { a } }\n"
      <> "1",
    )
  {
    Ok(ast.Program(decls:, ..)) ->
      case
        list.any(decls, fn(decl) {
          case decl {
            ast.InstanceDecl(
              class: "Semigroup",
              type_args: [ast.TVar("Num")],
              methods: [#("append", _)],
              ..,
            ) -> True
            _ -> False
          }
        })
      {
        True -> Nil
        False -> panic as "expected an InstanceDecl for Semigroup<Num>"
      }
    Error(e) -> panic as debug_error(e)
  }
}

pub fn concat_lowers_to_string_append_test() {
  // `<>` desugars to a Semigroup dictionary method call; the
  // primitive Str instance lowers to the `string_append` builtin.
  let node = compile_ok("\"a\" <> \"b\"")
  let has_append =
    contains(node, fn(exp) {
      case exp {
        ir.Builtin(identifier:) -> identifier == "string_append"
        _ -> False
      }
    })
  case has_append {
    True -> Nil
    False -> panic as "expected a string_append builtin in the lowered concat"
  }
}

pub fn int_add_lowers_to_builtin_dict_test() {
  // `1 + 2` dispatches through Semiring[Int] and lowers to the
  // primitive dictionary record, which still contains int_add.
  let node = compile_ok("1 + 2")
  let has_add =
    contains(node, fn(exp) {
      case exp {
        ir.Builtin(identifier:) -> identifier == "int_add"
        _ -> False
      }
    })
  case has_add {
    True -> Nil
    False -> panic as "expected an int_add builtin in the lowered add"
  }
}

pub fn foreign_decl_parses_test() {
  case pipeline.parse_stage("foreign Handle\n1") {
    Ok(ast.Program(decls:, ..)) ->
      case decls {
        [ast.ForeignDecl(name: "Handle", ..)] -> Nil
        _ -> panic as "expected one ForeignDecl(Handle)"
      }
    Error(e) -> panic as debug_error(e)
  }
}

pub fn host_decl_parses_test() {
  case
    pipeline.parse_stage(
      "foreign Handle\n"
      <> "host Host { make(): Handle, read(h: Handle): Int }\n"
      <> "1",
    )
  {
    Ok(ast.Program(decls:, ..)) ->
      case decls {
        [
          ast.ForeignDecl(name: "Handle", ..),
          ast.HostDecl(name: "Host", methods:, ..),
        ] ->
          case methods {
            [
              ast.Method(name: "make", args: [], ret: ast.TVar("Handle")),
              ast.Method(
                name: "read",
                args: [#("h", ast.TVar("Handle"))],
                ret: ast.TInt,
              ),
            ] -> Nil
            _ -> panic as "host methods parsed with wrong shape"
          }
        _ -> panic as "expected ForeignDecl + HostDecl"
      }
    Error(e) -> panic as debug_error(e)
  }
}

pub fn host_method_rewrites_to_seq_host_test() {
  // The checker rewrites a host name to the `__seq_host` record
  // constant, so lowering is a plain field access — no new IR node.
  let source =
    "foreign Handle\n"
    <> "host Host { make(): Handle, read(h: Handle): Int }\n"
    <> "let h: Handle = Host.make(); Host.read(h)"
  let node = compile_ok(source)
  let has_host =
    contains(node, fn(exp) {
      case exp {
        ir.Variable(name) -> name == "__seq_host"
        _ -> False
      }
    })
  case has_host {
    True -> Nil
    False -> panic as "expected a __seq_host variable in the lowered program"
  }
}

pub fn host_zero_arg_method_gets_dummy_arg_test() {
  // A zero-argument host method is call-by-name like any codata
  // method: elaboration appends the dummy Unit argument.
  let source =
    "foreign Handle\n" <> "host Host { make(): Handle }\n" <> "Host.make()"
  case pipeline.elaborate_stage(source) {
    Error(e) -> panic as { "expected elaboration: " <> debug_error(e) }
    Ok(expr) -> {
      let has_dummy =
        expr_contains(expr, fn(e) {
          case e {
            ast.Apply(func:, args:, ..) ->
              case func, args {
                ast.Select(expr: ast.Var("__seq_host", _), field: "make", ..),
                  [ast.UnitLit(_)]
                -> True
                _, _ -> False
              }
            _ -> False
          }
        })
      assert has_dummy
    }
  }
}
