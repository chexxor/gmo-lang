@target(javascript)
import gleam/string
@target(javascript)
import gleeunit
@target(javascript)
import seq/ast
@target(javascript)
import seq_compiler/bindings
@target(javascript)
import seq_compiler/emit_js

@target(erlang)
/// Bindings need the JavaScript target; under BEAM the module is a
/// stub so `gleam test` still passes.
pub fn main() {
  Nil
}

@target(javascript)
pub fn main() {
  gleeunit.main()
}

@target(javascript)
/// The linked-list codata shape gets a `toArray` walker, zero-argument
/// methods keep their dummy only inside the accessor, and Bool
/// results are unboxed.
pub fn renders_list_codata_test() {
  let program =
    ast.Program(
      decls: [
        ast.CodataDecl(name: "Todos", methods: [
          ast.Method(name: "head", args: [], ret: ast.TCodata("Todo")),
          ast.Method(name: "tail", args: [], ret: ast.TCodata("Todos")),
          ast.Method(name: "is_nil", args: [], ret: ast.TBool),
        ]),
        ast.CodataDecl(name: "Todo", methods: [
          ast.Method(name: "id", args: [], ret: ast.TInt),
          ast.Method(name: "completed", args: [], ret: ast.TBool),
        ]),
      ],
      main: ast.IntLit(1, ast.span(0, 1)),
    )
  let text = bindings.render(program)
  assert string.contains(text, "toArray")
  assert string.contains(text, "unbox(node.is_nil({}))")
  assert string.contains(text, "completed: (self) => unbox(self.completed({}))")
  assert string.contains(text, "id: (self) => self.id({})")
}

@target(javascript)
/// Methods with arguments apply directly — no dummy `{}` — and Bool
/// arguments are boxed on the way in.
pub fn renders_method_arguments_test() {
  let source =
    "codata Store { set(flag: Bool, n: Int): Bool }\n"
    <> "let s: Store = Store { set = fn(flag: Bool, n: Int): Bool { flag } };\n"
    <> "s\n"
  case emit_js.emit_bindings(source) {
    Error(_) -> panic as { "unexpected bindings error" }
    Ok(text) -> {
      assert string.contains(
        text,
        "set: (self, flag, n) => unbox(self.set(box(flag))(n))",
      )
      assert string.contains(text, "const box =")
    }
  }
}

@target(javascript)
/// No-argument data types get name/tag helpers; constructors with an
/// argument become functions.
pub fn renders_data_types_test() {
  let source =
    "data Filter { All, Active, Completed }\n"
    <> "data Box { Mk(Int) }\n"
    <> "Filter.All\n"
  case emit_js.emit_bindings(source) {
    Error(_) -> panic as { "unexpected bindings error" }
    Ok(text) -> {
      assert string.contains(text, "All: {$T: \"All\", $V: {}}")
      assert string.contains(text, "fromName")
      assert string.contains(text, "\"all\": \"All\"")
      assert string.contains(text, "Mk: (value) => ({$T: \"Mk\", $V: value})")
    }
  }
}

@target(javascript)
/// A broken program reports as Error, never as half-written bindings.
pub fn rejects_broken_source_test() {
  case emit_js.emit_bindings("let x = ;\n") {
    Ok(_) -> panic as { "expected an error" }
    Error(_) -> Nil
  }
}
