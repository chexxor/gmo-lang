import eyg/interpreter/expression
import eyg/interpreter/simple_debug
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
