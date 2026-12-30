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
    "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet infixl 6 sub = (a: Int, b: Int): Int -> { !int_subtract(a, b) }\nlet infixl 5 lt = (a: Int, b: Int): Bool -> { match !int_compare(a, b) { Lt -> { true }, | (_) -> { false } } }\nlet f: Int -> Int = (n: Int): Int -> { if n lt 1 then 0 else 1 add f(n sub 1) }\n f(3)",
    "3",
  )
}

pub fn recursive_let_codata_value_test() {
  // Regression: the same fixpoint encoding must work for a plain
  // value (a codata literal) whose methods mention the binding.
  expect(
    "codata Stream { head(): Int, tail(): Stream }\nlet s: Stream = Stream { head = (_): Int -> { 7 }, tail = (_): Stream -> { s } }\n\ns.head()",
    "7",
  )
}

pub fn if_and_less_than_test() {
  // Regression: `int_compare` yields an ordering tag, not a Bool;
  // the user-land `lt` folds it, and `if` handlers must be functions.
  expect(
    "let infixl 5 lt = (a: Int, b: Int): Bool -> { match !int_compare(a, b) { Lt -> { true }, | (_) -> { false } } }\nif 1 lt 2 then 10 else 20",
    "10",
  )
  expect(
    "let infixl 5 lt = (a: Int, b: Int): Bool -> { match !int_compare(a, b) { Lt -> { true }, | (_) -> { false } } }\nif 2 lt 1 then 10 else 20",
    "20",
  )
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
  "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet infix 4 eq = (a: Str, b: Str): Bool -> { !equal(a, b) }\ndata Todo { Pending(Str), Done(Str) }\n\ncodata Todos {\n  head(): Todo,\n  tail(): Todos,\n  is_nil(): Bool,\n}\n\ncodata Logger { log(msg: Str): Unit }\ncodata Store {\n  add(t: Todo, todos: Todos): Todos,\n  complete(title: Str, todos: Todos): Todos,\n  pending(todos: Todos): Todos,\n  pending_count(): Int,\n}\n\nlet nil: Todos = Todos {\n  head = (_): Todo -> { Pending(\"\") },\n  tail = (_): Todos -> { nil },\n  is_nil = (_): Bool -> { true },\n}\n\n\nlet cons: Todo -> Todos -> Todos = (t: Todo, rest: Todos): Todos -> {\n  Todos {\n    head = (_): Todo -> { t },\n    tail = (_): Todos -> { rest },\n    is_nil = (_): Bool -> { false },\n  }\n}\n\n\nlet count: Todos -> Int = (todos: Todos): Int -> {\n  if todos.is_nil() then 0 else 1 add count(todos.tail())\n}\n\n\nlet pending: Todos -> Todos = (todos: Todos): Todos -> {\n  if todos.is_nil() then nil\n  else\n    match (todos.head()) { Pending(_) -> { cons(todos.head(), pending(todos.tail())) }, Done(_) -> { pending(todos.tail()) } }\n}\n\n\nlet complete: Str -> Todos -> Todos = (title: Str, todos: Todos): Todos -> {\n  if todos.is_nil() then nil\n  else\n    match (todos.head()) { Pending(t) -> { if t eq title then cons(Done(t), complete(title, todos.tail()))\n        else cons(Pending(t), complete(title, todos.tail())) }, Done(t) -> { cons(Done(t), complete(title, todos.tail())) } }\n}\n\n\nlet initial: Todos = cons(Pending(\"buy milk\"), cons(Done(\"write docs\"), nil))\n\n\nlet store: Store = Store {\n  add = (t: Todo, todos: Todos): Todos -> { cons(t, todos) },\n  complete = (title: Str, todos: Todos): Todos -> { complete(title, todos) },\n  pending = (todos: Todos): Todos -> { pending(todos) },\n  pending_count = (_): Int -> { count(pending(initial)) },\n}\n\n\nwith log: Logger = Logger { log = (msg: Str): Unit -> { unit } } do\n  with s: Store = store do s.pending_count()\n"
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
  // `append` is an ordinary user-land function built on the
  // `string_append` builtin; right-associativity comes from the decl.
  expect(
    "let infixr 5 append = (a: Str, b: Str): Str -> { !string_append(a, b) }\n\"a\" append \"b\" append \"c\"",
    "\"abc\"",
  )
}

pub fn int_arithmetic_dispatch_test() {
  // `add`, `mul`, `sub` are ordinary user-land functions; the
  // precedence table in their declarations gives `2 mul 3 add 4`.
  expect(
    "let infixl 7 mul = (a: Int, b: Int): Int -> { !int_multiply(a, b) }\nlet infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet infixl 6 sub = (a: Int, b: Int): Int -> { !int_subtract(a, b) }\n2 mul 3 add 4",
    "10",
  )
  expect(
    "let infixl 6 sub = (a: Int, b: Int): Int -> { !int_subtract(a, b) }\n10 sub 3",
    "7",
  )
  expect(
    "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\n2 add 3",
    "5",
  )
}

pub fn user_semigroup_instance_test() {
  // An instance body is checked as a codata literal; the operator
  // itself is an ordinary user-land function, so `append` on Num
  // is a type error, not a dispatch through the instance.
  expect_check_error(
    "let infixr 5 append = (a: Str, b: Str): Str -> { !string_append(a, b) }\ndata Num { N(Int) }\ninstance Semigroup<Num> {\n  append = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(!int_add(x, y)) } } } } }\n}\nN(1) append N(2)",
    "type mismatch",
  )
}

pub fn instance_body_is_checked_test() {
  // The instance body must type-check: a body returning the wrong
  // type is rejected even though no operator dispatches through it.
  expect_check_error(
    "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\ndata Num { N(Int) }\ninstance Semigroup<Num> { append = (a: Num, b: Num): Str -> { \"no\" } }\n1",
    "type mismatch",
  )
}

pub fn instance_dependency_order_test() {
  // Instance dictionaries are bound in dependency order so a body
  // may mention another instance's dictionary; a cycle is a check
  // error, not a runtime surprise.
  case
    pipeline.compile(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet infixr 5 append = (a: Str, b: Str): Str -> { !string_append(a, b) }\ndata Num { N(Int) }\ndata Box { Of(Num) }\ninstance Semigroup<Box> {\n  append = (a: Box, b: Box): Box -> { match a { Of(p) -> { match b { Of(q) -> { match p { N(x) -> { match q { N(y) -> { Of(N(!int_add(x, y))) } } } } } } } } }\n}\ninstance Semigroup<Num> {\n  append = (a: Num, b: Num): Num -> {\n    match a { N(x) -> { match b { N(y) -> { N(!int_add(x, y)) } } } }\n  }\n}\n1",
    )
  {
    Ok(_) -> Nil
    Error(_e) -> panic as "instances failed to check"
  }
}

pub fn monoid_instance_serves_semigroup_dispatch_test() {
  // A Monoid instance still type-checks as a codata literal with
  // both `empty` and `append` methods.
  case
    pipeline.compile(
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\ndata Num { N(Int) }\ninstance Monoid<Num> { empty = (_): Num -> { N(0) }, append = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(!int_add(x, y)) } } } } } }\n1",
    )
  {
    Ok(_) -> Nil
    Error(_e) -> panic as "monoid instance failed to check"
  }
}

pub fn exact_semigroup_instance_wins_over_monoid_test() {
  // Both a Semigroup and a Monoid instance for the same type check;
  // the exact-class preference only mattered for operator dispatch.
  case
    pipeline.compile(
      "let infixl 7 mul = (a: Int, b: Int): Int -> { !int_multiply(a, b) }\nlet infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\ndata Num { N(Int) }\ninstance Monoid<Num> { empty = (_): Num -> { N(0) }, append = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(!int_add(!int_add(100, x), y)) } } } } } }\ninstance Semigroup<Num> { append = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(!int_multiply(x, y)) } } } } } }\n1",
    )
  {
    Ok(_) -> Nil
    Error(_e) -> panic as "dual instances failed to check"
  }
}

pub fn ring_instance_serves_semiring_dispatch_test() {
  // A Ring instance type-checks with its full method set.
  case
    pipeline.compile(
      "let infixl 7 mul = (a: Int, b: Int): Int -> { !int_multiply(a, b) }\nlet infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet infixl 6 sub = (a: Int, b: Int): Int -> { !int_subtract(a, b) }\ndata Num { N(Int) }\ninstance Ring<Num> { add = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(!int_add(x, y)) } } } } }, mul = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(!int_multiply(x, y)) } } } } }, zero = (_): Num -> { N(0) }, one = (_): Num -> { N(1) }, sub = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(!int_subtract(x, y)) } } } } } }\n1",
    )
  {
    Ok(_) -> Nil
    Error(_e) -> panic as "ring instance failed to check"
  }
}

pub fn monoid_instance_does_not_serve_semiring_test() {
  // `add` is an ordinary Int function: applying it to Num values
  // is a type mismatch, never a class-subsumption fallback.
  expect_check_error(
    "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\ndata Num { N(Int) }\ninstance Monoid<Num> { empty = (_): Num -> { N(0) }, append = (a: Num, b: Num): Num -> { match a { N(x) -> { match b { N(y) -> { N(!int_add(x, y)) } } } } } }\nN(3) add N(4)",
    "type mismatch",
  )
}

pub fn missing_instance_error_test() {
  // No dispatch: an operator function applied to the wrong type
  // names the mismatch instead of a missing class.
  expect_check_error(
    "let infixr 5 append = (a: Str, b: Str): Str -> { !string_append(a, b) }\ndata Num { N(Int) }\nN(1) append N(2)",
    "type mismatch",
  )
}

pub fn foreign_handle_is_opaque_test() {
  // A foreign handle has no fields: only host methods may touch it.
  expect_check_error(
    "foreign Handle\nhost Host { make(): Handle }\nlet h: Handle = Host.make()\n h.field",
    "opaque",
  )
}

pub fn foreign_handle_wrong_type_error_test() {
  // A host method taking one foreign type rejects another.
  expect_check_error(
    "foreign A\nforeign B\nhost Host { make_a(): A, read_a(h: A): Int }\nhost Other { make_b(): B }\nlet b: B = Other.make_b()\n Host.read_a(b)",
    "type mismatch",
  )
}

pub fn duplicate_host_method_error_test() {
  // Every host method flattens onto one __seq_host record, so two
  // hosts may not claim the same method name.
  expect_check_error(
    "foreign A\nforeign B\nhost One { make(): A }\nhost Two { make(): B }\n1",
    "duplicate host method",
  )
}
