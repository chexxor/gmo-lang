import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/json
import gleam/list
import gleeunit
import seq/pipeline

pub fn main() {
  gleeunit.main()
}

/// One example program per feature. The sources here are verbatim copies
/// of the files in `examples/*.seq`; the docs' ```seq fences copy them
/// too, so this test exercises every documented example. If you change
/// a source, change all three places.
///
/// Evaluation is a dag_json round trip: compile, encode the IR to its
/// DAG-JSON data model, decode it back, and require the re-encoded form
/// to be identical. `gleam_interpreter` is JavaScript-target only, so it
/// is impractical as a dev-dependency of a BEAM `gleam test`; the
/// round trip proves the produced IR is well-formed and stable.
pub fn examples_round_trip_test() {
  let examples = [
    #(
      "basics",
      "let infixl 7 mul = (a: Int, b: Int): Int -> { !int_multiply(a, b) }\nlet infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet x: Int = 1 add 2\n x mul 10\n",
    ),
    #("records", "{ x: 1, y: 2 }.y\n"),
    #(
      "data",
      "data Option<T> { Some(T), None }\nmatch Some(7) { Some(x) -> { x }, None -> { 0 } }\n",
    ),
    #(
      "codata",
      "codata Stream { head(): Int, tail(): Stream }\nlet s: Stream = Stream { head = (_): Int -> { 1 }, tail = (_): Stream -> { s } }\n\ns.head()\n",
    ),
    #(
      "effects",
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\ncodata Counter { get(): Int, inc(): Int }\nwith c: Counter = Counter { get = (_): Int -> { 41 add 1 }, inc = (_): Int -> { 42 } } do c.get()\n",
    ),
    #(
      "macros",
      "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nmacro twice(x) = let y: Int = x\n y add y\nlet y: Int = 100\n twice(21)\n",
    ),
    #("todos", todos_source()),
  ]
  list.each(examples, fn(example) {
    let #(name, source) = example
    case pipeline.compile(source) {
      Ok(node) -> {
        let encoded = dag_json.to_data_model(node)
        let decoded = json.parse(json.to_string(encoded), dag_json.decoder(Nil))
        case decoded {
          Ok(back) ->
            case
              json.to_string(dag_json.to_data_model(back))
              == json.to_string(encoded)
            {
              True -> Nil
              False -> panic as { "dag_json round trip changed " <> name }
            }
          Error(_) -> panic as { "dag_json decode failed for " <> name }
        }
      }
      Error(e) ->
        panic as { "example " <> name <> " failed to compile: " <> debug(e) }
    }
  })
  Nil
}

/// The to-do app (examples/todos.seq) must compile to IR that shows
/// all four feature families: data tags, case matching, codata
/// projections, and capability handlers desugared to lets.
pub fn todos_app_structure_test() {
  let source = todos_source()
  let node = case pipeline.compile(source) {
    Ok(n) -> n
    Error(e) -> panic as { "todos app failed to compile: " <> debug(e) }
  }
  let checks = [
    #("Pending tag", fn(exp) { exp == ir.Tag("Pending") }),
    #("Done tag", fn(exp) { exp == ir.Tag("Done") }),
    #("case on Pending", fn(exp) { exp == ir.Case("Pending") }),
    #("case on Done", fn(exp) { exp == ir.Case("Done") }),
    #("if lowers to case on Bool", fn(exp) { exp == ir.Case("False") }),
    #("codata projection head", fn(exp) { exp == ir.Select("head") }),
    #("codata projection tail", fn(exp) { exp == ir.Select("tail") }),
    #("codata projection is_nil", fn(exp) { exp == ir.Select("is_nil") }),
    #("capability desugared to let s", fn(exp) {
      case exp {
        ir.Let("s", _, _) -> True
        _ -> False
      }
    }),
    #("lazy zero-arg method", fn(exp) {
      case exp {
        ir.Lambda("__dummy", _) -> True
        _ -> False
      }
    }),
  ]
  list.each(checks, fn(check) {
    let #(label, pred) = check
    case contains(node, pred) {
      True -> Nil
      False -> panic as { "todos IR missing: " <> label }
    }
  })
}

/// Verbatim copy of examples/todos.seq (the to-do app): codata list,
/// add/complete/pending/pending_count over a Store capability.
fn todos_source() -> String {
  "let infixl 6 add = (a: Int, b: Int): Int -> { !int_add(a, b) }\nlet infix 4 eq = (a: Str, b: Str): Bool -> { !equal(a, b) }\ndata Todo { Pending(Str), Done(Str) }\n\ncodata Todos {\n  head(): Todo,\n  tail(): Todos,\n  is_nil(): Bool,\n}\n\ncodata Logger { log(msg: Str): Unit }\ncodata Store {\n  add(t: Todo, todos: Todos): Todos,\n  complete(title: Str, todos: Todos): Todos,\n  pending(todos: Todos): Todos,\n  pending_count(): Int,\n}\n\nlet nil: Todos = Todos {\n  head = (_): Todo -> { Pending(\"\") },\n  tail = (_): Todos -> { nil },\n  is_nil = (_): Bool -> { true },\n}\n\n\nlet cons: Todo -> Todos -> Todos = (t: Todo, rest: Todos): Todos -> {\n  Todos {\n    head = (_): Todo -> { t },\n    tail = (_): Todos -> { rest },\n    is_nil = (_): Bool -> { false },\n  }\n}\n\n\nlet count: Todos -> Int = (todos: Todos): Int -> {\n  if todos.is_nil() then 0 else 1 add count(todos.tail())\n}\n\n\nlet pending: Todos -> Todos = (todos: Todos): Todos -> {\n  if todos.is_nil() then nil\n  else\n    match (todos.head()) { Pending(_) -> { cons(todos.head(), pending(todos.tail())) }, Done(_) -> { pending(todos.tail()) } }\n}\n\n\nlet complete: Str -> Todos -> Todos = (title: Str, todos: Todos): Todos -> {\n  if todos.is_nil() then nil\n  else\n    match (todos.head()) { Pending(t) -> { if t eq title then cons(Done(t), complete(title, todos.tail()))\n        else cons(Pending(t), complete(title, todos.tail())) }, Done(t) -> { cons(Done(t), complete(title, todos.tail())) } }\n}\n\n\nlet initial: Todos = cons(Pending(\"buy milk\"), cons(Done(\"write docs\"), nil))\n\n\nlet store: Store = Store {\n  add = (t: Todo, todos: Todos): Todos -> { cons(t, todos) },\n  complete = (title: Str, todos: Todos): Todos -> { complete(title, todos) },\n  pending = (todos: Todos): Todos -> { pending(todos) },\n  pending_count = (_): Int -> { count(pending(initial)) },\n}\n\n\nwith log: Logger = Logger { log = (msg: Str): Unit -> { unit } } do\n  with s: Store = store do s.pending_count()\n"
}

fn contains(node: ir.Node(Nil), pred: fn(ir.Expression(Nil)) -> Bool) -> Bool {
  case pred(node.0) {
    True -> True
    False -> list.any(ir.children(node), fn(child) { contains(child, pred) })
  }
}

fn debug(e: pipeline.CompileError) -> String {
  case e {
    pipeline.ParseError(m) -> "parse: " <> m
    pipeline.CheckError(m) -> "check: " <> m
  }
}
