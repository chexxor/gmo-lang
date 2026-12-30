import eyg/interpreter/expression
import eyg/interpreter/simple_debug
import gleam/string
import gleeunit
import seq/pipeline

pub fn main() {
  gleeunit.main()
}

/// Compile a source and run it through `eyg_interpreter`, returning
/// the printed value exactly as the JavaScript `run` command prints it.
fn expect(source: String, expected: String) -> Nil {
  case run(source) == expected {
    True -> Nil
    False -> panic as { "expected " <> expected <> ", got " <> run(source) }
  }
}

fn run(source: String) -> String {
  case pipeline.compile(source) {
    Ok(node) ->
      case expression.execute(node, []) {
        Ok(value) -> simple_debug.inspect(value)
        Error(#(reason, _, _, _)) ->
          panic as { "runtime error: " <> simple_debug.describe(reason) }
      }
    Error(_e) -> panic as "compile error"
  }
}

pub fn recursive_let_function_test() {
  // Regression: EYG-IR `let` is strict and non-recursive, so a
  // self-reference in the value must be lowered through a fixpoint.
  expect(
    "let f: Int -> Int = fn(n: Int): Int { if n < 1 then 0 else 1 + f(n - 1) }; f(3)",
    "3",
  )
}

pub fn recursive_let_codata_value_test() {
  // Regression: the same fixpoint encoding must work for a plain
  // value (a codata literal) whose methods mention the binding.
  expect(
    "codata Stream { head(): Int, tail(): Stream }\n"
      <> "let s: Stream = Stream { head = fn(): Int { 7 }, tail = fn(): Stream { s } };\n"
      <> "s.head()",
    "7",
  )
}

pub fn if_and_less_than_test() {
  // Regression: `int_compare` yields an ordering tag, not a Bool;
  // `<` must fold it, and `if` handlers must be functions.
  expect("if 1 < 2 then 10 else 20", "10")
  expect("if 2 < 1 then 10 else 20", "20")
}

pub fn todos_app_runs_test() {
  // examples/todos.seq end to end: one pending todo.
  let source = case pipeline.compile(todo_source()) {
    Ok(_) -> todo_source()
    Error(_e) -> panic as "todos failed to compile"
  }
  expect(source, "1")
}

fn todo_source() -> String {
  // Kept in sync with examples/todos.seq (see examples_test).
  "data Todo { Pending(Str), Done(Str) }\n"
  <> "\n"
  <> "codata Todos {\n"
  <> "  head(): Todo,\n"
  <> "  tail(): Todos,\n"
  <> "  is_nil(): Bool,\n"
  <> "}\n"
  <> "\n"
  <> "codata Logger { log(msg: Str): Unit }\n"
  <> "codata Store {\n"
  <> "  add(t: Todo, todos: Todos): Todos,\n"
  <> "  complete(title: Str, todos: Todos): Todos,\n"
  <> "  pending(todos: Todos): Todos,\n"
  <> "  pending_count(): Int,\n"
  <> "}\n"
  <> "\n"
  <> "let nil: Todos = Todos {\n"
  <> "  head = fn(): Todo { Pending(\"\") },\n"
  <> "  tail = fn(): Todos { nil },\n"
  <> "  is_nil = fn(): Bool { true },\n"
  <> "};\n"
  <> "\n"
  <> "let cons: Todo -> Todos -> Todos = fn(t: Todo, rest: Todos): Todos {\n"
  <> "  Todos {\n"
  <> "    head = fn(): Todo { t },\n"
  <> "    tail = fn(): Todos { rest },\n"
  <> "    is_nil = fn(): Bool { false },\n"
  <> "  }\n"
  <> "};\n"
  <> "\n"
  <> "let count: Todos -> Int = fn(todos: Todos): Int {\n"
  <> "  if todos.is_nil() then 0 else 1 + count(todos.tail())\n"
  <> "};\n"
  <> "\n"
  <> "let pending: Todos -> Todos = fn(todos: Todos): Todos {\n"
  <> "  if todos.is_nil() then nil\n"
  <> "  else\n"
  <> "    case (todos.head()) {\n"
  <> "      Pending(_) => cons(todos.head(), pending(todos.tail())),\n"
  <> "      Done(_) => pending(todos.tail())\n"
  <> "    }\n"
  <> "};\n"
  <> "\n"
  <> "let complete: Str -> Todos -> Todos = fn(title: Str, todos: Todos): Todos {\n"
  <> "  if todos.is_nil() then nil\n"
  <> "  else\n"
  <> "    case (todos.head()) {\n"
  <> "      Pending(t) =>\n"
  <> "        if t == title then cons(Done(t), complete(title, todos.tail()))\n"
  <> "        else cons(Pending(t), complete(title, todos.tail())),\n"
  <> "      Done(t) => cons(Done(t), complete(title, todos.tail()))\n"
  <> "    }\n"
  <> "};\n"
  <> "\n"
  <> "let initial: Todos = cons(Pending(\"buy milk\"), cons(Done(\"write docs\"), nil));\n"
  <> "\n"
  <> "let store: Store = Store {\n"
  <> "  add = fn(t: Todo, todos: Todos): Todos { cons(t, todos) },\n"
  <> "  complete = fn(title: Str, todos: Todos): Todos { complete(title, todos) },\n"
  <> "  pending = fn(todos: Todos): Todos { pending(todos) },\n"
  <> "  pending_count = fn(): Int { count(pending(initial)) },\n"
  <> "};\n"
  <> "\n"
  <> "with log: Logger = Logger { log = fn(msg: Str): Unit { unit } } do\n"
  <> "  with s: Store = store do s.pending_count()\n"
}

/// Compile a source that must fail checking, and assert the error
/// message names the expected class.
fn panic_with(message: String) -> Nil {
  panic as message
}

fn expect_check_error(source: String, needle: String) -> Nil {
  case pipeline.compile(source) {
    Error(pipeline.CheckError(message)) ->
      case string.contains(message, needle) {
        True -> Nil
        False ->
          panic_with(
            "expected check error containing " <> needle <> ", got: " <> message,
          )
      }
    Error(_) -> panic_with("expected a check error, got a parse error")
    Ok(_) ->
      panic_with("expected check error containing " <> needle <> ", compiled")
  }
}

pub fn string_concat_test() {
  // `<>` dispatches through the primitive Semigroup[Str] instance.
  expect("\"a\" <> \"b\"", "\"ab\"")
  expect("\"a\" <> \"b\" <> \"c\"", "\"abc\"")
}

pub fn int_arithmetic_dispatch_test() {
  // `+`, `*` dispatch through Semiring[Int]; `-` through Ring[Int].
  expect("2 * 3 + 4", "10")
  expect("10 - 3", "7")
  expect("2 + 3", "5")
}

pub fn user_semigroup_instance_test() {
  // A user instance on a data type, with the inner `+` dispatching
  // through the primitive Semiring[Int] instance.
  expect(
    "data Num { N(Int) }\n"
      <> "instance Semigroup<Num> {\n"
      <> "  append = fn(a: Num, b: Num): Num {\n"
      <> "    case a { N(x) => case b { N(y) => N(x + y) } }\n"
      <> "  }\n"
      <> "}\n"
      <> "case N(1) <> N(2) { N(z) => z }",
    "3",
  )
}

pub fn instance_dependency_order_test() {
  // The Box instance's body dispatches `<>` through the Num
  // instance, so the Num dictionary must be bound first even
  // though the declarations appear Box-first in source.
  expect(
    "data Num { N(Int) }\n"
      <> "data Box { Of(Num) }\n"
      <> "instance Semigroup<Box> {\n"
      <> "  append = fn(a: Box, b: Box): Box {\n"
      <> "    case a { Of(p) => case b { Of(q) => Of(p <> q) } }\n"
      <> "  }\n"
      <> "}\n"
      <> "instance Semigroup<Num> {\n"
      <> "  append = fn(a: Num, b: Num): Num {\n"
      <> "    case a { N(x) => case b { N(y) => N(x + y) } }\n"
      <> "  }\n"
      <> "}\n"
      <> "case Of(N(1)) <> Of(N(2)) { Of(p) => case p { N(z) => z } }",
    "3",
  )
}

pub fn monoid_instance_serves_semigroup_dispatch_test() {
  // Subsumption at dispatch: a Monoid dictionary carries
  // `append`, so one Monoid instance satisfies `<>`.
  expect(
    "data Num { N(Int) }\n"
      <> "instance Monoid<Num> { empty = fn(): Num { N(0) }, append = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x + y) } } } }\n"
      <> "case N(1) <> N(2) { N(z) => z }",
    "3",
  )
}

pub fn exact_semigroup_instance_wins_over_monoid_test() {
  // When both a Semigroup and a Monoid instance exist for the
  // type, the exact class match is used, not the subclass
  // fallback (the two `append`s disagree on purpose).
  expect(
    "data Num { N(Int) }\n"
      <> "instance Monoid<Num> { empty = fn(): Num { N(0) }, append = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(100 + x + y) } } } }\n"
      <> "instance Semigroup<Num> { append = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x * y) } } } }\n"
      <> "case N(3) <> N(4) { N(z) => z }",
    "12",
  )
}

pub fn ring_instance_serves_semiring_dispatch_test() {
  // The second subsumption edge: a Ring instance answers `+`.
  expect(
    "data Num { N(Int) }\n"
      <> "instance Ring<Num> { add = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x + y) } } }, mul = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x * y) } } }, zero = fn(): Num { N(0) }, one = fn(): Num { N(1) }, sub = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x - y) } } } }\n"
      <> "case N(3) + N(4) { N(z) => z }",
    "7",
  )
}

pub fn monoid_instance_does_not_serve_semiring_test() {
  // Monoid is not a subclass of Semiring: no fallback there.
  expect_check_error(
    "data Num { N(Int) }\n"
      <> "instance Monoid<Num> { empty = fn(): Num { N(0) }, append = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x + y) } } } }\n"
      <> "case N(3) + N(4) { N(z) => z }",
    "Semiring",
  )
}

pub fn missing_instance_error_test() {
  // No Semigroup instance for a bare data type: the error names the
  // missing class instead of silently falling back.
  expect_check_error("data Num { N(Int) }\nN(1) <> N(2)", "Semigroup")
}

pub fn foreign_handle_is_opaque_test() {
  // A foreign handle has no fields: only host methods may touch it.
  expect_check_error(
    "foreign Handle\n"
      <> "host Host { make(): Handle }\n"
      <> "let h: Handle = Host.make(); h.field",
    "opaque",
  )
}

pub fn foreign_handle_wrong_type_error_test() {
  // A host method taking one foreign type rejects another.
  expect_check_error(
    "foreign A\n"
      <> "foreign B\n"
      <> "host Host { make_a(): A, read_a(h: A): Int }\n"
      <> "host Other { make_b(): B }\n"
      <> "let b: B = Other.make_b(); Host.read_a(b)",
    "type mismatch",
  )
}

pub fn duplicate_host_method_error_test() {
  // Every host method flattens onto one __seq_host record, so two
  // hosts may not claim the same method name.
  expect_check_error(
    "foreign A\n"
      <> "foreign B\n"
      <> "host One { make(): A }\n"
      <> "host Two { make(): B }\n"
      <> "1",
    "duplicate host method",
  )
}
