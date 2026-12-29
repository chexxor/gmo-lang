import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit
import grout/seq_surface
import seq/ast

pub fn main() {
  gleeunit.main()
}

fn must_parse(source: String) -> seq_surface.Document {
  case seq_surface.parse(source) {
    Ok(document) -> document
    Error(reason) -> panic as { "parse failed: " <> reason }
  }
}

fn must(
  source: String,
  result: Result(seq_surface.Document, String),
) -> seq_surface.Document {
  case result {
    Ok(document) -> document
    Error(reason) ->
      panic as { "expected " <> source <> ", got error: " <> reason }
  }
}

/// parse(render(parse(src))) must be the same AST up to spans (the
/// canonical text is re-lexed, so spans move), and the text must keep
/// every surface construct the original had.
fn round_trip(source: String) -> Nil {
  let document = must_parse(source)
  let rendered = seq_surface.render(document.program)
  case seq_surface.parse(rendered) {
    Ok(again) -> {
      case strip_spans(again.program) == strip_spans(document.program) {
        True -> Nil
        False -> panic as { "round trip changed the AST:\n" <> rendered }
      }
    }
    Error(reason) ->
      panic as {
        "rendered text does not parse:\n" <> rendered <> "\n" <> reason
      }
  }
}

fn strip_spans(program: ast.Program) -> ast.Program {
  ast.Program(
    decls: list.map(program.decls, fn(decl) {
      case decl {
        ast.DataDecl(..) -> decl
        ast.CodataDecl(..) -> decl
        ast.MacroDecl(name:, params:, body:) ->
          ast.MacroDecl(name:, params:, body: strip_expr(body))
      }
    }),
    main: strip_expr(program.main),
  )
}

fn strip_expr(expr: ast.Expr) -> ast.Expr {
  let zero = ast.Span(start: 0, end: 0)
  case expr {
    ast.IntLit(value:, ..) -> ast.IntLit(value:, span: zero)
    ast.StrLit(value:, ..) -> ast.StrLit(value:, span: zero)
    ast.BoolLit(value:, ..) -> ast.BoolLit(value:, span: zero)
    ast.UnitLit(..) -> ast.UnitLit(span: zero)
    ast.Var(name:, ..) -> ast.Var(name:, span: zero)
    ast.Fn(name:, tparams:, params:, ret:, body:, ..) ->
      ast.Fn(name:, tparams:, params:, ret:, body: strip_expr(body), span: zero)
    ast.Apply(func:, args:, ..) ->
      ast.Apply(
        func: strip_expr(func),
        args: list.map(args, strip_expr),
        span: zero,
      )
    ast.Let(name:, linear:, ty:, value:, body:, ..) ->
      ast.Let(
        name:,
        linear:,
        ty:,
        value: strip_expr(value),
        body: strip_expr(body),
        span: zero,
      )
    ast.If(cond:, then:, else_:, ..) ->
      ast.If(
        cond: strip_expr(cond),
        then: strip_expr(then),
        else_: strip_expr(else_),
        span: zero,
      )
    ast.Case(scrut:, arms:, ..) ->
      ast.Case(
        scrut: strip_expr(scrut),
        arms: list.map(arms, fn(arm) {
          ast.Arm(..arm, body: strip_expr(arm.body))
        }),
        span: zero,
      )
    ast.RecordLit(fields:, ..) ->
      ast.RecordLit(
        fields: list.map(fields, fn(f) { #(f.0, strip_expr(f.1)) }),
        span: zero,
      )
    ast.Select(expr: inner, field:, ..) ->
      ast.Select(expr: strip_expr(inner), field:, span: zero)
    ast.CodataLit(name:, methods:, ..) ->
      ast.CodataLit(
        name:,
        methods: list.map(methods, fn(m) { #(m.0, strip_expr(m.1)) }),
        span: zero,
      )
    ast.CtorLit(label:, arg:, ..) ->
      ast.CtorLit(label:, arg: option.map(arg, strip_expr), span: zero)
    ast.WithCap(name:, ty:, handler:, body:, ..) ->
      ast.WithCap(
        name:,
        ty:,
        handler: strip_expr(handler),
        body: strip_expr(body),
        span: zero,
      )
    ast.Bin(op:, left:, right:, ..) ->
      ast.Bin(op:, left: strip_expr(left), right: strip_expr(right), span: zero)
  }
}

pub fn round_trip_basics_test() {
  round_trip("let x: Int = 1 + 2; x * 10")
}

pub fn round_trip_fn_test() {
  round_trip("fn f(a: Int): Int { a + 1 }")
}

pub fn round_trip_named_generic_fn_test() {
  round_trip("fn id<T>(x: T): T { x }")
}

pub fn round_trip_if_case_test() {
  round_trip(
    "data Option<T> { Some(T), None }\ncase Some(7) { Some(x) => x, None => 0 }",
  )
}

pub fn round_trip_record_and_select_test() {
  // Record types are not surface syntax (TRec arises from checking);
  // record literals and field access round-trip on their own.
  round_trip("let r: Int = 1; { age: r }.age")
}

pub fn round_trip_codata_test() {
  round_trip(
    "codata Counter { next(): Int }\nlet c: Counter = Counter { next = fn(): Int { 1 } }; c.next()",
  )
}

pub fn round_trip_macro_test() {
  round_trip("macro twice(x) = x + x\ntwice(21)")
}

pub fn round_trip_linear_binding_test() {
  round_trip("let linear x: Int = 5; x + x")
}

pub fn round_trip_with_capability_test() {
  round_trip(
    "codata Store { add(x: Int): Int }\nwith store: Store = Store { add = fn(x: Int): Int { x } } do store.add(3)",
  )
}

pub fn round_trip_ctor_without_argument_test() {
  round_trip("data Flag { On, Off }\nOff")
}

pub fn render_keeps_surface_constructs_test() {
  let rendered =
    seq_surface.render(must_parse("let linear x: Int = 5; x").program)
  case string.contains(rendered, "linear") {
    True -> Nil
    False -> panic as "linear annotation was lost in render"
  }
  let rendered =
    seq_surface.render(must_parse("macro m(x) = x + 1\nm(2)").program)
  case string.contains(rendered, "macro") {
    True -> Nil
    False -> panic as "macro declaration was lost in render"
  }
}

pub fn shards_cover_every_node_test() {
  let document = must_parse("let x: Int = 1 + 2; x * 10")
  let paths = list.map(seq_surface.shards(document), fn(shard) { shard.path })
  // Root expr, its Let value, the Bin and its leaves, and the body Bin.
  case list.length(paths) >= 6 {
    True -> Nil
    False -> panic as { "shards too few: " <> string.inspect(paths) }
  }
  case list.contains(paths, [1, 1]) {
    True -> Nil
    False -> panic as "body Bin must be addressed at [1, 1]"
  }
  case list.contains(paths, [1, 0, 0]) {
    True -> Nil
    False -> panic as "value Bin must be addressed at [1, 0, 0]"
  }
}

pub fn select_at_finds_innermost_node_test() {
  let source = "let x: Int = 1 + 2; x * 10"
  let document = must_parse(source)
  // Offset of the `2` inside the value Bin.
  let offset = 17
  // byte offset of the `2`
  case seq_surface.select_at(document, offset) {
    [1, 0, 1] -> Nil
    path -> panic as { "expected [1, 0, 1], got " <> string.inspect(path) }
  }
}

pub fn navigation_parent_and_child_test() {
  let document = must_parse("let x: Int = 1 + 2; x * 10")
  case seq_surface.parent([1, 0, 1]) {
    Some([1, 0]) -> Nil
    _ -> panic as "parent of [1, 0, 1] must be [1, 0]"
  }
  case seq_surface.child(document, [1, 0], 1) {
    Ok(ast.IntLit(value: 2, ..)) -> Nil
    _ -> panic as "child 1 of the value Bin must be IntLit 2"
  }
  case seq_surface.at(document, [1, 9]) {
    Error(_) -> Nil
    Ok(_) -> panic as "out-of-range child must refuse"
  }
}

pub fn insert_binding_creates_typed_hole_test() {
  let document = must_parse("1 + 2")
  let edited =
    must(
      "insert_binding",
      seq_surface.insert_binding(document, [1], "x", ast.TInt, True),
    )
  case seq_surface.holes(edited) {
    [#([1, 0], Some(ast.TInt)), ..] -> Nil
    holes -> panic as { "expected one Int hole: " <> string.inspect(holes) }
  }
  // The linear flag survives the edit cycle textually.
  let rendered = seq_surface.render(edited.program)
  case string.contains(rendered, "let linear x: Int = _") {
    True -> Nil
    False -> panic as { "rendered binding lost its shape: " <> rendered }
  }
  // membrane_at answers the expected type for the hole.
  case seq_surface.membrane_at(edited, [1, 0]) {
    Some(ast.TInt) -> Nil
    _ -> panic as "membrane must answer Int for the hole"
  }
  // fill_hole replaces it, and the document round-trips again.
  let filled =
    must(
      "fill_hole",
      seq_surface.fill_hole(
        edited,
        [1, 0],
        ast.IntLit(42, ast.Span(start: 0, end: 0)),
      ),
    )
  case seq_surface.holes(filled) {
    [] -> Nil
    _ -> panic as "no holes may remain after fill_hole"
  }
  round_trip(rendered)
}

pub fn unwrap_binding_restores_body_test() {
  let document = must_parse("let x: Int = 1; x")
  let edited = must("unwrap", seq_surface.unwrap_binding(document, [1]))
  case edited.program.main {
    ast.Var(name: "x", ..) -> Nil
    _ -> panic as "unwrap must return the body"
  }
}

pub fn unwrap_non_binding_refuses_test() {
  let document = must_parse("1 + 2")
  case seq_surface.unwrap_binding(document, [1]) {
    Error(_) -> Nil
    Ok(_) -> panic as "unwrapping a Bin must refuse"
  }
}

pub fn wrap_fn_preserves_body_test() {
  let document = must_parse("a + b")
  let edited =
    must(
      "wrap_fn",
      seq_surface.wrap_fn(
        document,
        [1],
        Some("add"),
        [#("a", ast.TInt), #("b", ast.TInt)],
        ast.TInt,
      ),
    )
  case edited.program.main {
    ast.Fn(name: Some("add"), body: ast.Bin(..), ..) -> Nil
    _ -> panic as "wrap_fn must produce a named Fn over the body"
  }
}

pub fn membrane_without_annotation_is_none_test() {
  let document = must_parse("_")
  case seq_surface.membrane_at(document, [1]) {
    None -> Nil
    _ -> panic as "a bare hole has no membrane"
  }
}
