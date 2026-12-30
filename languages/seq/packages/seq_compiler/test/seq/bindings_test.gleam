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
        ast.CodataDecl(name: "Todos", params: [], methods: [
          ast.Method(name: "head", args: [], ret: ast.TCodata("Todo")),
          ast.Method(name: "tail", args: [], ret: ast.TCodata("Todos")),
          ast.Method(name: "is_nil", args: [], ret: ast.TBool),
        ]),
        ast.CodataDecl(name: "Todo", params: [], methods: [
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
    "codata Store { set(flag: Bool, n: Int): Bool }\nlet s: Store = Store { set = (flag: Bool, n: Int): Bool -> { flag } }\n\ns\n"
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
    "data Filter { All, Active, Completed }\ndata Box { Mk(Int) }\nFilter.All\n"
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
/// A linked-list codata gets a generated, lazily memoized `nil` —
/// its self-referential tail cannot go through `make` — and a
/// `fromArray` chain builder over it.
pub fn renders_list_nil_and_from_array_test() {
  let source =
    "codata Todo { id(): Int, title(): Str, completed(): Bool }\ncodata Todos { head(): Todo, tail(): Todos, is_nil(): Bool }\n1\n"
  case emit_js.emit_bindings(source) {
    Error(_) -> panic as { "unexpected bindings error" }
    Ok(text) -> {
      assert string.contains(text, "nil: (() => {")
      assert string.contains(
        text,
        "head: () => Todo.make({id: 0, title: \"\", completed: false}),",
      )
      assert string.contains(text, "tail: () => nil,")
      assert string.contains(text, "is_nil: () => box(true),")
      assert string.contains(text, "fromArray: (items) => items.reduceRight(")
      assert string.contains(text, "Todos.nil())")
    }
  }
}

@target(javascript)
/// Every zero-argument, JSON-able codata gets a codec: primitives
/// pass through, no-argument data types cross as names, and lists
/// as arrays. Types with arguments (Store) get none.
pub fn renders_json_codec_test() {
  let source =
    "data Filter { All, Active, Completed }\ncodata Todo { id(): Int, title(): Str, completed(): Bool }\ncodata Todos { head(): Todo, tail(): Todos, is_nil(): Bool }\ncodata State { todos(): Todos, next_id(): Int, filter(): Filter }\ncodata Store { add(title: Str, state: State): State }\nFilter.All\n"
  case emit_js.emit_bindings(source) {
    Error(_) -> panic as { "unexpected bindings error" }
    Ok(text) -> {
      assert string.contains(
        text,
        "toJson: (self) => ({\n    id: Todo.id(self)",
      )
      assert string.contains(text, "filter: Filter.toName(State.filter(self))")
      assert string.contains(
        text,
        "toJson: (self) => Todos.toArray(self).map((item) => Todo.toJson(item))",
      )
      assert string.contains(
        text,
        "if (!Number.isSafeInteger(next_id)) return null",
      )
      assert string.contains(text, "const todos = Todos.fromJson(data.todos)")
      assert string.contains(
        text,
        "try { filter = Filter.fromName(data.filter) } catch { return null }",
      )
      assert string.contains(text, "return State.make({\n    todos: todos,")
      // Store has arguments, so it gets no codec.
      let store_block = case string.split_once(text, "export const Store = {") {
        Ok(#(_, rest)) ->
          case string.split_once(rest, "\nexport const") {
            Ok(#(block, _)) -> block
            Error(_) -> rest
          }
        Error(_) -> ""
      }
      assert store_block != ""
      assert !string.contains(store_block, "toJson")
    }
  }
}

@target(javascript)
/// Every codata type gains `bind`: methods as plain multi-argument
/// functions closed over the receiver, with the same boxing and
/// unboxing as the uncurried accessors.
pub fn renders_bind_test() {
  let source =
    "codata Store { set(flag: Bool, n: Int): Bool, count(): Int }\nlet s: Store = Store { set = (flag: Bool, n: Int): Bool -> { flag }, count = (_): Int -> { 0 } }\n\ns\n"
  case emit_js.emit_bindings(source) {
    Error(_) -> panic as { "unexpected bindings error" }
    Ok(text) -> {
      assert string.contains(
        text,
        "bind: (self) => ({\n    set: (flag, n) => unbox(self.set(box(flag))(n)),",
      )
      assert string.contains(text, "count: () => self.count({})")
    }
  }
}

@target(javascript)
/// A broken program reports as Error, never as half-written bindings.
pub fn rejects_broken_source_test() {
  case emit_js.emit_bindings("let x = \n\n") {
    Ok(_) -> panic as { "expected an error" }
    Error(_) -> Nil
  }
}

@target(javascript)
/// The `__seq_host` declaration file: methods flatten onto one
/// record, arities stay curried, zero-argument methods take the
/// dummy `void`, and foreign handles (and other named types) are
/// opaque branded interfaces.
pub fn renders_host_dts_test() {
  let source =
    "foreign Counter\nhost CounterApi { make(): Counter, read(c: Counter): Int, add(c: Counter, n: Int): Counter }\nlet c: Counter = CounterApi.make()\n CounterApi.read(c)"
  case emit_js.emit_host_dts(source) {
    Error(_) -> panic as { "unexpected host dts error" }
    Ok(text) -> {
      assert string.contains(text, "export interface Counter {")
      assert string.contains(text, "readonly [__seq_foreign]: never;")
      assert string.contains(text, "export interface SeqHost {")
      assert string.contains(text, "make: (unit: void) => Counter;")
      assert string.contains(text, "read: (c: Counter) => number;")
      assert string.contains(
        text,
        "add: (c: Counter) => (n: number) => Counter;",
      )
      assert string.contains(text, "__seq_host: SeqHost;")
    }
  }
}

@target(javascript)
/// A program without `host` declarations still emits a file, just
/// without a `__seq_host` augmentation.
pub fn renders_host_dts_without_hosts_test() {
  case emit_js.emit_host_dts("1\n") {
    Error(_) -> panic as { "unexpected host dts error" }
    Ok(text) -> {
      assert string.contains(text, "No `host` declarations")
      assert !string.contains(text, "SeqHost")
    }
  }
}

@target(javascript)
/// List-typed host parameters and results render as `Array<...>`
/// in the generated .d.ts (the ts_ty TList case).
pub fn renders_host_dts_with_lists_test() {
  let source =
    "foreign Counter\nhost CounterApi { make(): Counter, batch(items: [Int], c: Counter): [Int] }\nlet c: Counter = CounterApi.make()\n CounterApi.batch([1], c)"
  case emit_js.emit_host_dts(source) {
    Error(_) -> panic as { "unexpected host dts error" }
    Ok(text) -> {
      assert string.contains(
        text,
        "batch: (items: Array<number>) => (c: Counter) => Array<number>;",
      )
    }
  }
}

@target(javascript)
/// A broken program reports as Error, never as half-written declarations.
pub fn rejects_broken_source_dts_test() {
  case emit_js.emit_host_dts("let x = \n\n") {
    Ok(_) -> panic as { "expected an error" }
    Error(_) -> Nil
  }
}
