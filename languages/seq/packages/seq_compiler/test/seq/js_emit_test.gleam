@target(javascript)
import gleam/string
@target(javascript)
import gleeunit
@target(javascript)
import seq_compiler/emit_js

@target(erlang)
/// Emission needs `eyg_compiler`, which is JavaScript-target only;
/// under BEAM the module is a stub so `gleam test` still passes.
pub fn main() {
  Nil
}

@target(javascript)
pub fn main() {
  gleeunit.main()
}

@target(javascript)
/// The emitted file is a self-contained script: one `let` per binding
/// and the program's value as its last expression — the shape a host
/// `eval`s (pure programs carry no effect runtime; only programs
/// that perform effects get the `run(program)` wrapper).
pub fn emits_self_contained_script_test() {
  let source = "let answer: Int = 21 * 2; { answer: answer }\n"
  case emit_js.emit(source) {
    Error(_) -> panic as { "unexpected compile error" }
    Ok(text) -> {
      assert string.contains(text, "let answer$0")
      assert string.ends_with(text, "({answer: answer$0})")
    }
  }
}

@target(javascript)
/// The todos example compiles to JS that names its Store capability
/// methods — the field names a host adapts at the edge.
pub fn emits_todos_example_test() {
  let source =
    "codata Store { add(t: Int, todos: Int): Int }\n"
    <> "let store: Store = Store { add = fn(t: Int, todos: Int): Int { t + todos } };\n"
    <> "store\n"
  case emit_js.emit(source) {
    Error(_) -> panic as { "unexpected compile error" }
    Ok(text) -> {
      assert string.contains(text, "let store$0")
      assert string.ends_with(text, "store$0")
    }
  }
}

@target(javascript)
/// Syntax errors surface as Error, not as half-emitted JavaScript.
pub fn rejects_syntax_error_test() {
  case emit_js.emit("let x = ;\n") {
    Ok(text) -> panic as { "expected an error, got emitted JS: " <> text }
    Error(_) -> Nil
  }
}

@target(javascript)
/// `<>` on Str lowers through the primitive Semigroup[Str]
/// dictionary, whose `append` is the `string_append` builtin: the
/// emitted JavaScript must still name it.
pub fn emits_string_append_for_concat_test() {
  case emit_js.emit("\"a\" <> \"b\"") {
    Error(_) -> panic as "unexpected compile error"
    Ok(text) ->
      case string.contains(text, "string_append") {
        True -> Nil
        False -> panic as "expected string_append in emitted JS"
      }
  }
}

@target(javascript)
/// A user instance compiles to a generated `let` wrapping the
/// main expression, and its method body keeps dispatching through
/// the primitive Semiring[Int] dictionary.
pub fn emits_user_instance_test() {
  let source =
    "data Num { N(Int) }\n"
    <> "instance Semigroup<Num> { append = fn(a: Num, b: Num): Num { case a { N(x) => case b { N(y) => N(x + y) } } } }\n"
    <> "case N(1) <> N(2) { N(z) => z }\n"
  case emit_js.emit(source) {
    Error(_) -> panic as "unexpected compile error"
    Ok(text) ->
      case string.contains(text, "int_add") {
        True -> Nil
        False -> panic as "expected int_add in emitted JS"
      }
  }
}
