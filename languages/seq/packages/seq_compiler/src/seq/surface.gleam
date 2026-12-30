//// The SEQ surface layer: a structured document model over SEQ
//// source text, sitting beside (not inside) the EYG-IR document
//// model grout works on.
////
//// Why a separate layer: grout's core works on raw EYG IR, and SEQ's
//// lowering erases surface constructs - `linear` annotations, codata
//// values, macros, capability `with` bindings - so editing through
//// lowered IR would silently rewrite the program the user wrote.
//// This module keeps the document as the SEQ surface AST (`seq/ast`,
//// with byte spans from `seq/parser`) and addresses it with the same
//// path conventions as grout's shard layer:
////
////   - `[]`          the program
////   - `[0, i]`     declaration i (data / codata / macro)
////   - `[1, ..]`     the main expression, addressed by `children`
////
//// `children` fixes one child-index order per expression variant
//// (Apply: 0 = func, 1.. = args; Let: 0 = value, 1 = body; If:
//// 0 = cond, 1 = then, 2 = else; Case: 0 = scrut, 1.. = arm bodies;
//// RecordLit: field values in order; Select: 0; CodataLit: method
//// bodies in order; CtorLit: 0 = the argument; WithCap: 0 = handler,
//// 1 = body; Bin: 0 = left, 1 = right; Fn: 0 = body).
////
//// Projection: `render` re-renders a program as canonical SEQ text.
//// The original text is not preserved byte for byte (SEQ sources carry
//// no trivia in the AST), but the AST is: `parse(render(parse(src)))`
//// equals `parse(src)`, and every surface construct survives the
//// cycle textually - the round-trip tests pin both properties.
////
//// Membranes: a hole is a `Var("_")` placeholder. `insert_binding`
//// creates one with an expected type from the binding's annotation;
//// `membrane_at` answers the expected type of the hole at a path by
//// walking to the nearest enclosing annotation. Holes are never
//// expanded or typechecked here - this layer never runs the checker's
//// passes inside its document model.
////
//// Commands are pure: they take a `Document` and return a new one or
//// a refusal naming the reason. Nothing here touches a stream,
//// a host, or the checker.
////
//// Two consumers share this one core: `seq/lsp.gleam` answers the
//// editor's structural requests (selection chains, wraps, chain
//// surgery) with it, and grout's `grout/seq_surface` delegates to it
//// so the editor and the tile model can never disagree about what a
//// path names.

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import seq/ast
import seq/lexer
import seq/parser

pub type Document {
  /// `tokens` resolves the AST's token-index spans to byte spans:
  /// `seq/parser.span_of` records token positions, while shards and
  /// selection work in bytes. Keeping both is what lets the surface
  /// layer address source text without re-lexing.
  Document(program: ast.Program, tokens: List(lexer.Token))
}

pub type Shard {
  /// One addressed AST node: its path, a human-readable kind label,
  /// and its byte span in the source the document was parsed from.
  Shard(path: List(Int), kind: String, span: #(Int, Int))
}

pub fn parse(source: String) -> Result(Document, String) {
  use program <- result.try(parser.parse(source))
  use tokens <- result.try(
    lexer.tokenize(source)
    |> result.map_error(fn(e) { e.message }),
  )
  Ok(Document(program:, tokens:))
}

/// Indexed access this stdlib version lacks: `list.get`.
fn child_at(items: List(a), index: Int) -> Result(a, Nil) {
  case list.drop(items, index) {
    [first, ..] -> Ok(first)
    [] -> Error(Nil)
  }
}

/// Indexed replacement this stdlib version lacks: `list.set`.
fn replace_at(items: List(a), index: Int, value: a) -> List(a) {
  list.take(items, index)
  |> list.append([value])
  |> list.append(list.drop(items, index + 1))
}

/// Indexed insertion this stdlib version lacks: `list.insert`.
fn insert_at(items: List(a), index: Int, value: a) -> List(a) {
  list.take(items, index)
  |> list.append([value])
  |> list.append(list.drop(items, index))
}

/// Indexed removal this stdlib version lacks: `list.remove`.
fn remove_at(items: List(a), index: Int) -> List(a) {
  list.append(list.take(items, index), list.drop(items, index + 1))
}

/// The child expressions of an expression, in path order (see the
/// module header). Leaves have no children.
pub fn children(expr: ast.Expr) -> List(ast.Expr) {
  case expr {
    ast.Fn(body:, ..) -> [body]
    ast.Apply(func:, args:, ..) -> [func, ..args]
    ast.Let(value:, body:, ..) -> [value, body]
    ast.If(cond:, then:, else_:, ..) -> [cond, then, else_]
    ast.Case(scrut:, arms:, else_:, ..) -> [
      scrut,
      ..list.map(arms, fn(arm) { arm.body })
      |> fn(bodies) {
        case else_ {
          Some(e) -> list.append(bodies, [e])
          None -> bodies
        }
      }
    ]
    ast.RecordLit(fields:, ..) -> list.map(fields, fn(field) { field.1 })
    ast.RecordUpdate(fields:, base:, ..) ->
      list.append(list.map(fields, fn(field) { field.1 }), [base])
    ast.ListLit(elements:, ..) ->
      list.map(elements, fn(elem) {
        case elem {
          ast.Elem(expr:) | ast.Spread(expr:) -> expr
        }
      })
    ast.Select(expr:, ..) -> [expr]
    ast.CodataLit(methods:, ..) -> list.map(methods, fn(method) { method.1 })
    ast.CtorLit(arg:, ..) ->
      case arg {
        Some(inner) -> [inner]
        None -> []
      }
    ast.WithCap(handler:, body:, ..) -> [handler, body]
    ast.Builtin(_, args:, ..) -> args
    _ -> []
  }
}

fn span_of(expr: ast.Expr) -> #(Int, Int) {
  case expr {
    ast.IntLit(span:, ..) -> #(span.start, span.end)
    ast.StrLit(span:, ..) -> #(span.start, span.end)
    ast.BoolLit(span:, ..) -> #(span.start, span.end)
    ast.UnitLit(span:) -> #(span.start, span.end)
    ast.Var(span:, ..) -> #(span.start, span.end)
    ast.Fn(span:, ..) -> #(span.start, span.end)
    ast.Apply(span:, ..) -> #(span.start, span.end)
    ast.Let(span:, ..) -> #(span.start, span.end)
    ast.If(span:, ..) -> #(span.start, span.end)
    ast.Case(span:, ..) -> #(span.start, span.end)
    ast.RecordLit(span:, ..) -> #(span.start, span.end)
    ast.Select(span:, ..) -> #(span.start, span.end)
    ast.CodataLit(span:, ..) -> #(span.start, span.end)
    ast.CtorLit(span:, ..) -> #(span.start, span.end)
    ast.WithCap(span:, ..) -> #(span.start, span.end)
    ast.RecordUpdate(span:, ..) -> #(span.start, span.end)
    ast.ListLit(span:, ..) -> #(span.start, span.end)
    ast.Builtin(span:, ..) -> #(span.start, span.end)
    ast.ContentRef(span:, ..) -> #(span.start, span.end)
  }
}

fn kind_of(expr: ast.Expr) -> String {
  case expr {
    ast.IntLit(..) -> "int"
    ast.StrLit(..) -> "string"
    ast.BoolLit(..) -> "bool"
    ast.UnitLit(..) -> "unit"
    ast.Var(..) -> "var"
    ast.Fn(..) -> "fn"
    ast.Apply(..) -> "apply"
    ast.Let(..) -> "let"
    ast.If(..) -> "if"
    ast.Case(..) -> "match"
    ast.RecordLit(..) -> "record"
    ast.RecordUpdate(..) -> "record-update"
    ast.ListLit(..) -> "list"
    ast.Select(..) -> "select"
    ast.CodataLit(..) -> "codata"
    ast.CtorLit(..) -> "ctor"
    ast.WithCap(..) -> "with"
    ast.Builtin(..) -> "builtin"
    ast.ContentRef(..) -> "content-ref"
  }
}

/// Every AST node as a shard, in document order.
pub fn shards(document: Document) -> List(Shard) {
  shard_expr(document.tokens, [1], document.program.main, [])
  |> fn(main_shards) {
    let decl_shards =
      list.index_map(document.program.decls, fn(decl, index) {
        Shard(
          path: [0, index],
          kind: decl_kind(decl),
          span: decl_span(document.tokens, decl),
        )
      })
    list.append(decl_shards, main_shards)
  }
}

fn decl_kind(decl: ast.Decl) -> String {
  case decl {
    ast.DataDecl(..) -> "data"
    ast.CodataDecl(..) -> "codata-decl"
    ast.MacroDecl(..) -> "macro"
    ast.InstanceDecl(..) -> "instance"
    ast.ForeignDecl(..) -> "foreign"
    ast.HostDecl(..) -> "host"
    ast.ExternDecl(..) -> "extern"
  }
}

fn decl_span(tokens: List(lexer.Token), decl: ast.Decl) -> #(Int, Int) {
  case decl {
    ast.MacroDecl(body:, ..) -> resolve_span(tokens, body)
    ast.InstanceDecl(span:, ..) | ast.HostDecl(span:, ..) | ast.ExternDecl(span:, ..) -> {
      // Instance/host spans are token indices from
      // `seq/parser.span_of`: resolve the first and last token they
      // name.
      let start = case child_at(tokens, span.start) {
        Ok(first) -> token_start(first)
        Error(_) -> 0
      }
      let end_ = case child_at(tokens, span.end - 1) {
        Ok(last) -> token_end(last)
        Error(_) -> start
      }
      #(start, end_)
    }
    ast.ForeignDecl(span:, ..) -> {
      // A foreign decl's span is a token index range too; resolve
      // its first token's start and end.
      case child_at(tokens, span.start) {
        Ok(first) -> #(token_start(first), token_end(first))
        Error(_) -> #(0, 0)
      }
    }
    _ -> #(0, 0)
  }
}

fn shard_expr(
  tokens: List(lexer.Token),
  path: List(Int),
  expr: ast.Expr,
  acc: List(Shard),
) -> List(Shard) {
  let acc = [
    Shard(path:, kind: kind_of(expr), span: resolve_span(tokens, expr)),
    ..acc
  ]
  list.index_fold(children(expr), acc, fn(shards, child, index) {
    shard_expr(tokens, list.append(path, [index]), child, shards)
  })
  |> list.reverse
}

fn leftmost(expr: ast.Expr) -> ast.Expr {
  expr
}

/// Resolve an expression's span to bytes. The AST mixes two
/// conventions: leaves (literals, variables, bare constructors) carry
/// the lexer's byte span, composites carry token indices from
/// `seq/parser.span_of`. Resolution is by variant.
fn resolve_span(tokens: List(lexer.Token), expr: ast.Expr) -> #(Int, Int) {
  let span = span_of(expr)
  case expr {
    ast.IntLit(..) -> span
    ast.StrLit(..) -> span
    ast.BoolLit(..) -> span
    ast.UnitLit(..) -> span
    ast.Var(..) -> span
    ast.CtorLit(..) -> span
    _ -> {
      // Composite spans are token-index ranges from the parser;
      // leaves carry byte spans directly (handled above).
      let _ = leftmost
      let start = case child_at(tokens, span.0) {
        Ok(first) -> token_start(first)
        Error(_) -> 0
      }
      let end_ = case child_at(tokens, span.1 - 1) {
        Ok(last) -> token_end(last)
        Error(_) -> start
      }
      #(start, end_)
    }
  }
}

fn token_start(token: lexer.Token) -> Int {
  case token {
    lexer.Ident(span:, ..) -> span.start
    lexer.IntLit(span:, ..) -> span.start
    lexer.StrLit(span:, ..) -> span.start
    lexer.Sym(span:, ..) -> span.start
    lexer.Eof(span:) -> span.start
  }
}

fn token_end(token: lexer.Token) -> Int {
  case token {
    lexer.Ident(span:, ..) -> span.end
    lexer.IntLit(span:, ..) -> span.end
    lexer.StrLit(span:, ..) -> span.end
    lexer.Sym(span:, ..) -> span.end
    lexer.Eof(span:) -> span.end
  }
}

// ---------------------------------------------------------------------
// Navigation.
// ---------------------------------------------------------------------

/// The expression at a path, or a refusal naming the bad step.
pub fn at(document: Document, path: List(Int)) -> Result(ast.Expr, String) {
  case path {
    [] -> Error("the root is the program, not an expression")
    [0, ..] -> Error("declarations are addressed but not expressions")
    [1, ..rest] -> at_expr(document.program.main, rest, [1])
    _ -> Error("paths start with 0 (declaration) or 1 (main)")
  }
}

fn at_expr(
  expr: ast.Expr,
  rest: List(Int),
  prefix: List(Int),
) -> Result(ast.Expr, String) {
  case rest {
    [] -> Ok(expr)
    [index, ..more] ->
      case child_at(children(expr), index) {
        Ok(child) -> at_expr(child, more, list.append(prefix, [index]))
        Error(Nil) ->
          Error(
            "no child "
            <> int_text(index)
            <> " of the node at "
            <> path_text(prefix),
          )
      }
  }
}

pub fn parent(path: List(Int)) -> Option(List(Int)) {
  case path {
    [] | [_] -> None
    _ -> Some(list.take(path, list.length(path) - 1))
  }
}

pub fn child(
  document: Document,
  path: List(Int),
  index: Int,
) -> Result(ast.Expr, String) {
  use expr <- result.try(at(document, path))
  case child_at(children(expr), index) {
    Ok(inner) -> Ok(inner)
    Error(Nil) ->
      Error(
        "no child " <> int_text(index) <> " of the node at " <> path_text(path),
      )
  }
}

/// The innermost path whose span contains `offset` (half-open spans,
/// as in grout's shard layer). A position outside every span answers
/// with the root expression's path `[1]`.
pub fn select_at(document: Document, offset: Int) -> List(Int) {
  select_in(document.tokens, [1], document.program.main, offset, [1])
}

fn select_in(
  tokens: List(lexer.Token),
  path: List(Int),
  expr: ast.Expr,
  offset: Int,
  best: List(Int),
) -> List(Int) {
  let #(start, end_) = resolve_span(tokens, expr)
  case offset >= start && offset < end_ {
    False -> best
    // This node contains the offset: it becomes the new best, and
    // children get a chance to beat it.
    True ->
      list.index_fold(children(expr), path, fn(best, child, index) {
        select_in(tokens, list.append(path, [index]), child, offset, best)
      })
  }
}

fn int_text(n: Int) -> String {
  case n {
    0 -> "0"
    _ ->
      case n < 10 {
        True -> string.slice("0123456789", n, 1)
        False -> int_text(n / 10) <> string.slice("0123456789", n % 10, 1)
      }
  }
}

fn path_text(path: List(Int)) -> String {
  string.join(list.map(path, int_text), "/")
}

// ---------------------------------------------------------------------
// Membranes: typed holes.
// ---------------------------------------------------------------------

/// True when the expression is a hole placeholder.
pub fn is_hole(expr: ast.Expr) -> Bool {
  case expr {
    ast.Var(name:, ..) -> name == "_"
    _ -> False
  }
}

/// The annotation in force at `path`: the type an enclosing `let`
/// value, `with` handler or `fn` body is expected to have. None when
/// the path is not an expression path or no annotation encloses it.
/// The type of a hole (`membrane_at`) is this same answer, gated on
/// the node actually being a hole.
pub fn expected_type_at(document: Document, path: List(Int)) -> Option(ast.Ty) {
  case at(document, path) {
    Error(_) -> None
    Ok(_) -> membrane_in(document.program.main, list.drop(path, 1), None)
  }
}

/// The expected type of a hole at `path`, from the nearest enclosing
/// annotation: a `let` value's annotation, a `with` handler's, or a
/// `fn` body's return type. None when the path does not name a hole
/// or no annotation encloses it.
pub fn membrane_at(document: Document, path: List(Int)) -> Option(ast.Ty) {
  case at(document, path) {
    Ok(expr) ->
      case is_hole(expr) {
        True -> expected_type_at(document, path)
        False -> None
      }
    Error(_) -> None
  }
}

fn membrane_in(
  expr: ast.Expr,
  rest: List(Int),
  inherited: Option(ast.Ty),
) -> Option(ast.Ty) {
  case rest {
    [] -> inherited
    [index, ..more] -> {
      let expected = case expr {
        ast.Let(value: _, ty: Some(ty), body: _, ..) if index == 0 -> Some(ty)
        ast.WithCap(handler: _, ty: ty, body: _, ..) if index == 0 -> Some(ty)
        ast.Fn(ret: Some(ret), ..) if index == 0 -> Some(ret)
        _ -> inherited
      }
      case child_at(children(expr), index) {
        Ok(child) -> membrane_in(child, more, expected)
        Error(Nil) -> None
      }
    }
  }
}

/// Every hole in the document, with its path and expected type
/// (None when no annotation encloses it).
pub fn holes(document: Document) -> List(#(List(Int), Option(ast.Ty))) {
  holes_in([1], document.program.main, None, [])
}

fn holes_in(
  path: List(Int),
  expr: ast.Expr,
  inherited: Option(ast.Ty),
  acc: List(#(List(Int), Option(ast.Ty))),
) -> List(#(List(Int), Option(ast.Ty))) {
  // A hole records the expectation in force at its own position.
  let acc = case expr {
    ast.Var(name:, ..) if name == "_" -> list.append(acc, [#(path, inherited)])
    _ -> acc
  }
  // Only the annotated child (let value / with handler / fn body)
  // inherits the annotation; siblings keep the outer expectation.
  list.index_fold(children(expr), acc, fn(acc, child, index) {
    let expected = case expr {
      ast.Let(ty: Some(ty), ..) if index == 0 -> Some(ty)
      ast.WithCap(ty: ty, ..) if index == 0 -> Some(ty)
      ast.Fn(ret: Some(ret), ..) if index == 0 -> Some(ret)
      _ -> inherited
    }
    holes_in(list.append(path, [index]), child, expected, acc)
  })
}

// ---------------------------------------------------------------------
// Structural commands (pure; refusals name the reason).
// ---------------------------------------------------------------------

/// Wrap the expression at `path` in a `let` whose value is a hole.
/// The new binding carries `name`, `ty` and the `linear` flag, so a
/// `linear` binding survives editing textually.
pub fn insert_binding(
  document: Document,
  path: List(Int),
  name: String,
  ty: ast.Ty,
  linear: Bool,
) -> Result(Document, String) {
  case at(document, path) {
    Error(reason) -> Error(reason)
    Ok(target) -> {
      let #(start, end_) = span_of(target)
      let span = ast.Span(start: start, end: end_)
      let hole = ast.Var(name: "_", span:)
      let bound =
        ast.Let(
          name:,
          linear:,
          ty: Some(ty),
          value: hole,
          body: target,
          span:,
          infix: None,
        )
      replace_expr(document, path, bound)
    }
  }
}

/// Replace the hole at `path` with `replacement`.
pub fn fill_hole(
  document: Document,
  path: List(Int),
  replacement: ast.Expr,
) -> Result(Document, String) {
  case at(document, path) {
    Ok(expr) ->
      case is_hole(expr) {
        True -> replace_expr(document, path, replacement)
        False -> Error("not a hole: the node at " <> path_text(path))
      }
    Error(reason) -> Error(reason)
  }
}

/// Unwrap a `let` at `path`, returning its body. Refuses on any other
/// node: deleting structure grout does not model is not a command.
pub fn unwrap_binding(
  document: Document,
  path: List(Int),
) -> Result(Document, String) {
  case at(document, path) {
    Ok(ast.Let(body:, ..)) -> replace_expr(document, path, body)
    Ok(_) -> Error("not a let binding at " <> path_text(path))
    Error(reason) -> Error(reason)
  }
}

/// Wrap the expression at `path` in an `fn` declaration expression.
pub fn wrap_fn(
  document: Document,
  path: List(Int),
  name: Option(String),
  params: List(#(String, ast.Ty)),
  ret: Option(ast.Ty),
) -> Result(Document, String) {
  case at(document, path) {
    Ok(body) -> {
      let span = span_of(body)
      let wrapped =
        ast.Fn(
          name:,
          tparams: [],
          params:,
          ret:,
          body:,
          span: ast.Span(start: span.0, end: span.1),
        )
      replace_expr(document, path, wrapped)
    }
    Error(reason) -> Error(reason)
  }
}

/// Replace the expression at a main-expression path. Paths into
/// declarations are refused: decl editing is not part of this slice.
pub fn replace_expr(
  document: Document,
  path: List(Int),
  replacement: ast.Expr,
) -> Result(Document, String) {
  case path {
    [1, ..rest] ->
      replace_in(document.program.main, rest, replacement)
      |> result.map(fn(main) {
        Document(
          program: ast.Program(..document.program, main:),
          tokens: document.tokens,
        )
      })
    _ -> Error("only main-expression paths can be replaced")
  }
}

fn replace_in(
  expr: ast.Expr,
  rest: List(Int),
  replacement: ast.Expr,
) -> Result(ast.Expr, String) {
  case rest {
    [] -> Ok(replacement)
    [index, ..more] -> {
      let kids = children(expr)
      case child_at(kids, index) {
        Ok(child) -> {
          use replaced <- result.try(replace_in(child, more, replacement))
          replace_child(expr, index, replaced, kids)
        }
        Error(Nil) -> Error("no child " <> int_text(index))
      }
    }
  }
}

fn replace_child(
  expr: ast.Expr,
  index: Int,
  replaced: ast.Expr,
  kids: List(ast.Expr),
) -> Result(ast.Expr, String) {
  let updated = replace_at(kids, index, replaced)
  case expr {
    ast.Fn(name:, tparams:, params:, ret:, span:, ..) -> {
      let #(body, _) = case updated {
        [inner, ..] -> #(inner, Nil)
        [] -> #(ast.UnitLit(ast.Span(start: 0, end: 0)), Nil)
      }
      Ok(ast.Fn(name:, tparams:, params:, ret:, body:, span:))
    }
    ast.Apply(func:, args:, span:) -> {
      let #(func, args) = case updated {
        [f, ..rest] -> #(f, rest)
        [] -> #(func, args)
      }
      Ok(ast.Apply(func:, args:, span:))
    }
    ast.Let(name:, linear:, ty:, span:, infix:, ..) -> {
      let #(value, body) = case updated {
        [v, b] -> #(v, b)
        _ -> #(
          ast.UnitLit(ast.Span(start: 0, end: 0)),
          ast.UnitLit(ast.Span(start: 0, end: 0)),
        )
      }
      Ok(ast.Let(name:, linear:, ty:, value:, body:, span:, infix:))
    }
    ast.If(span:, ..) -> {
      let #(cond, then, else_) = case updated {
        [c, t, e] -> #(c, t, e)
        _ -> #(
          ast.UnitLit(ast.Span(start: 0, end: 0)),
          ast.UnitLit(ast.Span(start: 0, end: 0)),
          ast.UnitLit(ast.Span(start: 0, end: 0)),
        )
      }
      Ok(ast.If(cond:, then:, else_:, span:))
    }
    ast.Case(scrut:, arms:, else_:, span:) -> {
      let #(scrut, bodies) = case updated {
        [s, ..rest] -> #(s, rest)
        [] -> #(scrut, [])
      }
      let #(new_arms, new_else) = case list.length(bodies) > list.length(arms) {
        True -> #(
          list.map2(
            list.take(arms, list.length(arms)),
            list.take(bodies, list.length(arms)),
            fn(arm, body) { ast.Arm(..arm, body:) },
          ),
          case list.last(bodies) {
            Ok(e) -> Some(e)
            Error(_) -> None
          },
        )
        False -> #(
          list.map2(arms, bodies, fn(arm, body) { ast.Arm(..arm, body:) }),
          else_,
        )
      }
      Ok(ast.Case(scrut:, arms: new_arms, else_: new_else, span:))
    }
    ast.RecordLit(fields: old_fields, span:) -> {
      let fields =
        list.map2(old_fields, updated, fn(field, value) { #(field.0, value) })
      Ok(ast.RecordLit(fields:, span:))
    }
    ast.Select(field:, span:, ..) -> {
      let inner = case updated {
        [e, ..] -> e
        [] -> ast.UnitLit(ast.Span(start: 0, end: 0))
      }
      Ok(ast.Select(expr: inner, field:, span:))
    }
    ast.CodataLit(name:, methods: old_methods, span:) -> {
      let methods =
        list.map2(old_methods, updated, fn(method, body) { #(method.0, body) })
      Ok(ast.CodataLit(name:, methods:, span:))
    }
    ast.CtorLit(label:, span:, ..) -> {
      let arg = case updated {
        [inner, ..] -> Some(inner)
        [] -> None
      }
      Ok(ast.CtorLit(label:, arg:, span:))
    }
    ast.WithCap(name:, ty:, span:, ..) -> {
      let #(handler, body) = case updated {
        [h, b] -> #(h, b)
        _ -> #(
          ast.UnitLit(ast.Span(start: 0, end: 0)),
          ast.UnitLit(ast.Span(start: 0, end: 0)),
        )
      }
      Ok(ast.WithCap(name:, ty:, handler:, body:, span:))
    }
    ast.RecordUpdate(fields: old_fields, base:, span:) -> {
      let #(new_fields, new_base) = case updated {
        [] -> #(old_fields, base)
        _ -> {
          let values = list.take(updated, list.length(old_fields))
          let new_base = case list.last(updated) {
            Ok(last) -> last
            Error(_) -> base
          }
          #(
            list.map2(old_fields, values, fn(field, value) { #(field.0, value) }),
            new_base,
          )
        }
      }
      Ok(ast.RecordUpdate(fields: new_fields, base: new_base, span:))
    }
    ast.ListLit(elements: old_elements, span:) -> {
      let elements =
        list.map2(old_elements, updated, fn(elem, value) {
          case elem {
            ast.Elem(_) -> ast.Elem(value)
            ast.Spread(_) -> ast.Spread(value)
          }
        })
      Ok(ast.ListLit(elements:, span:))
    }
    ast.Builtin(name:, args:, span:) -> {
      let args = case updated {
        [] -> args
        _ -> updated
      }
      Ok(ast.Builtin(name:, args:, span:))
    }
    _ -> Error("leaf nodes have no children to replace")
  }
}

// ---------------------------------------------------------------------
// Projection: canonical re-rendering of a program.
// ---------------------------------------------------------------------

pub fn render(program: ast.Program) -> String {
  let ops = collect_ops(program.main)
  let decl_text = list.map(program.decls, fn(decl) { decl_text(decl, ops) })
  case decl_text {
    [] -> render_expr(program.main, ops)
    _ -> string.join(decl_text, "\n") <> "\n" <> render_expr(program.main, ops)
  }
}

/// The infix operators declared by infix `let`s anywhere in the
/// main expression (top-level declarations wrap main, but edits
/// may nest the chain inside records or other constructs).
fn collect_ops(expr: ast.Expr) -> List(ast.InfixDecl) {
  let own = case expr {
    ast.Let(infix: Some(decl), ..) -> [decl]
    _ -> []
  }
  list.append(own, list.flatten(list.map(children(expr), collect_ops)))
}

fn decl_text(decl: ast.Decl, ops: List(ast.InfixDecl)) -> String {
  case decl {
    ast.DataDecl(name:, params:, ctors:) ->
      "data "
      <> name
      <> params_text(params)
      <> " { "
      <> string.join(
        list.map(ctors, fn(ctor) {
          case ctor.arg {
            // A bare ctor parses as a TUnit argument; render it bare.
            ast.TUnit -> ctor.label
            other -> ctor.label <> "(" <> ty_text(other) <> ")"
          }
        }),
        ", ",
      )
      <> " }"
    ast.CodataDecl(name:, params:, methods:) ->
      "codata "
      <> name
      <> params_text(params)
      <> " { "
      <> string.join(
        list.map(methods, fn(method) {
          method.name
          <> "("
          <> string.join(
            list.map(method.args, fn(arg) { arg.0 <> ": " <> ty_text(arg.1) }),
            ", ",
          )
          <> "): "
          <> ty_text(method.ret)
        }),
        ", ",
      )
      <> " }"
    ast.MacroDecl(name:, params:, body:) ->
      "macro "
      <> name
      <> "("
      <> string.join(params, ", ")
      <> ") = "
      <> render_expr(body, ops)
    ast.ForeignDecl(name:, ..) -> "foreign " <> name
    ast.ExternDecl(name:, methods:, ..) ->
      "extern "
      <> name
      <> " { "
      <> string.join(
        list.map(methods, fn(method) {
          method.name
          <> "("
          <> string.join(
            list.map(method.args, fn(arg) { arg.0 <> ": " <> ty_text(arg.1) }),
            ", ",
          )
          <> "): "
          <> ty_text(method.ret)
        }),
        ", ",
      )
      <> " }"
    ast.HostDecl(name:, methods:, ..) ->
      "host "
      <> name
      <> " { "
      <> string.join(
        list.map(methods, fn(method) {
          method.name
          <> "("
          <> string.join(
            list.map(method.args, fn(arg) { arg.0 <> ": " <> ty_text(arg.1) }),
            ", ",
          )
          <> "): "
          <> ty_text(method.ret)
        }),
        ", ",
      )
      <> " }"
    ast.InstanceDecl(class:, type_args:, methods:, ..) ->
      "instance "
      <> class
      <> "<"
      <> string.join(list.map(type_args, ty_text), ", ")
      <> "> { "
      <> string.join(
        list.map(methods, fn(method) {
          method.0 <> " = " <> render_expr(method.1, ops)
        }),
        ", ",
      )
      <> " }"
  }
}

fn params_text(params: List(String)) -> String {
  case params {
    [] -> ""
    _ -> "<" <> string.join(params, ", ") <> ">"
  }
}

fn ty_text(ty: ast.Ty) -> String {
  case ty {
    ast.TInt -> "Int"
    ast.TStr -> "String"
    ast.TBool -> "Bool"
    ast.TUnit -> "Unit"
    ast.TVar(name) -> name
    ast.TFun(from, to) -> ty_text(from) <> " -> " <> ty_text(to)
    ast.TRec(fields) ->
      "{ "
      <> string.join(
        list.map(fields, fn(field) { field.0 <> ": " <> ty_text(field.1) }),
        ", ",
      )
      <> " }"
    ast.TList(elem) -> "[" <> ty_text(elem) <> "]"
    ast.TData(name) -> name
    ast.TCodata(name) -> name
    ast.TForeign(name) -> name
  }
}

fn render_expr(expr: ast.Expr, ops: List(ast.InfixDecl)) -> String {
  render_prec(expr, ops, 0)
}

/// Render an expression with a minimum precedence: an infix
/// application whose operator binds looser than `min_prec` is
/// parenthesised, so `render` output reparses to the same AST.
fn render_prec(
  expr: ast.Expr,
  ops: List(ast.InfixDecl),
  min_prec: Int,
) -> String {
  case infix_apply(expr, ops) {
    Some(#(decl, left, right)) -> {
      let body =
        render_prec(left, ops, case decl.kind {
          // Left-associative and right-associative operators
          // accept an equal-precedence left operand; a plain
          // `infix` (non-associative) must parenthesise it.
          ast.Infix -> decl.prec + 1
          _ -> decl.prec
        })
        <> " "
        <> decl.name
        <> " "
        <> render_prec(right, ops, case ast.infix_right_assoc(decl.kind) {
          True -> decl.prec
          False -> decl.prec + 1
        })
      case decl.prec < min_prec {
        True -> "(" <> body <> ")"
        False -> body
      }
    }
    None -> render_plain(expr, ops)
  }
}

fn infix_apply(
  expr: ast.Expr,
  ops: List(ast.InfixDecl),
) -> Option(#(ast.InfixDecl, ast.Expr, ast.Expr)) {
  case expr {
    ast.Apply(func: ast.Var(name:, ..), args: [left, right], ..) ->
      case list.find(ops, fn(decl) { decl.name == name }) {
        Ok(decl) -> Some(#(decl, left, right))
        Error(_) -> None
      }
    _ -> None
  }
}

fn render_plain(expr: ast.Expr, ops: List(ast.InfixDecl)) -> String {
  case expr {
    ast.IntLit(value:, ..) -> int_text(value)
    ast.StrLit(value:, ..) -> "\"" <> value <> "\""
    ast.BoolLit(value:, ..) ->
      case value {
        True -> "true"
        False -> "false"
      }
    ast.UnitLit(..) -> "()"
    ast.Var(name:, ..) -> name
    ast.Fn(params:, ret:, body:, ..) ->
      "("
      <> string.join(
        list.map(params, fn(param) {
          case param {
            #("__dummy", _) | #("_", _) -> "_"
            other -> other.0 <> ": " <> ty_text(other.1)
          }
        }),
        ", ",
      )
      <> ")"
      <> case ret {
        Some(r) -> ": " <> ty_text(r)
        None -> ""
      }
      <> " -> { "
      <> render_expr(body, ops)
      <> " }"
    ast.Apply(func:, args:, ..) ->
      // A function position holding an infix application needs
      // parentheses: `(a add b)(x)` is not an infix use.
      case infix_apply(func, ops) {
        Some(_) -> "(" <> render_expr(func, ops) <> ")"
        None -> render_expr(func, ops)
      }
      <> "("
      <> string.join(list.map(args, fn(arg) { render_expr(arg, ops) }), ", ")
      <> ")"
    ast.Let(name:, linear:, ty:, value:, body:, infix:, ..) ->
      "let "
      <> case infix {
        Some(decl) ->
          case decl.kind {
            ast.InfixR -> "infixr "
            ast.Infix -> "infix "
            ast.InfixL -> "infixl "
          }
          <> int.to_string(decl.prec)
          <> " "
        None ->
          case linear {
            True -> "linear "
            False -> ""
          }
      }
      <> name
      <> case ty {
        Some(t) -> ": " <> ty_text(t)
        None -> ""
      }
      <> " = "
      <> render_expr(value, ops)
      <> "\n"
      <> render_expr(body, ops)
    ast.If(cond:, then:, else_:, ..) ->
      "if "
      <> render_expr(cond, ops)
      <> " then "
      <> render_expr(then, ops)
      <> " else "
      <> render_expr(else_, ops)
    ast.Case(scrut:, arms:, else_:, ..) ->
      "match "
      <> render_expr(scrut, ops)
      <> " { "
      <> string.join(
        list.map(arms, fn(arm) {
          render_pattern(arm.pattern)
          <> " -> { "
          <> render_expr(arm.body, ops)
          <> " }"
        }),
        "\n",
      )
      <> case else_ {
        Some(e) -> "\n| (_) -> { " <> render_expr(e, ops) <> " }"
        None -> ""
      }
      <> " }"
    ast.RecordLit(fields:, ..) ->
      "{ "
      <> string.join(
        list.map(fields, fn(field) {
          field.0 <> ": " <> render_expr(field.1, ops)
        }),
        ", ",
      )
      <> " }"
    ast.RecordUpdate(fields:, base:, ..) ->
      "{ "
      <> string.join(
        list.map(fields, fn(field) {
          field.0 <> ": " <> render_expr(field.1, ops)
        }),
        ", ",
      )
      <> ", .."
      <> render_expr(base, ops)
      <> " }"
    ast.ListLit(elements:, ..) ->
      "["
      <> string.join(
        list.map(elements, fn(elem) {
          case elem {
            ast.Elem(expr:) -> render_expr(expr, ops)
            ast.Spread(expr:) -> ".." <> render_expr(expr, ops)
          }
        }),
        ", ",
      )
      <> "]"
    ast.Select(expr:, field:, ..) -> render_expr(expr, ops) <> "." <> field
    ast.CodataLit(name:, methods:, ..) ->
      name
      <> " { "
      <> string.join(
        list.map(methods, fn(method) {
          method.0 <> " = " <> render_expr(method.1, ops)
        }),
        ", ",
      )
      <> " }"
    ast.CtorLit(label:, arg:, ..) ->
      case arg {
        Some(inner) -> label <> "(" <> render_expr(inner, ops) <> ")"
        None -> label
      }
    ast.WithCap(name:, ty:, handler:, body:, ..) ->
      "with "
      <> name
      <> ": "
      <> ty_text(ty)
      <> " = "
      <> render_expr(handler, ops)
      <> " do "
      <> render_expr(body, ops)
    ast.Builtin(name:, args:, ..) ->
      "!"
      <> name
      <> "("
      <> string.join(list.map(args, fn(arg) { render_expr(arg, ops) }), ", ")
      <> ")"
    ast.ContentRef(cid:, ..) -> "#" <> cid
  }
}

// ---------------------------------------------------------------------
// Selection chains and node-mode.
// ---------------------------------------------------------------------

/// Every node whose span contains `offset`, innermost first, down to
/// the main expression. Empty when the offset falls outside the main
/// expression's span (trailing whitespace, say) - the caller falls
/// back to the cursor itself rather than inventing a node.
pub fn selection_chain(document: Document, offset: Int) -> List(Shard) {
  chain_in(document.tokens, [1], document.program.main, offset, [])
}

fn chain_in(
  tokens: List(lexer.Token),
  path: List(Int),
  expr: ast.Expr,
  offset: Int,
  acc: List(Shard),
) -> List(Shard) {
  let #(start, end_) = resolve_span(tokens, expr)
  case offset >= start && offset < end_ {
    False -> acc
    True -> {
      let shard = Shard(path:, kind: kind_of(expr), span: #(start, end_))
      list.index_fold(children(expr), [shard, ..acc], fn(acc, child, index) {
        chain_in(tokens, list.append(path, [index]), child, offset, acc)
      })
    }
  }
}

/// True when some node's byte span is exactly `[start, end)` - the
/// node-mode test: a selection that matches a node whole, not merely
/// a position inside one.
pub fn is_node_at(document: Document, start: Int, end_: Int) -> Bool {
  list.any(shards(document), fn(shard) { shard.span == #(start, end_) })
}

/// The byte span of the node at `path`.
pub fn span_at(
  document: Document,
  path: List(Int),
) -> Result(#(Int, Int), String) {
  case at(document, path) {
    Ok(expr) -> Ok(resolve_span(document.tokens, expr))
    Error(reason) -> Error(reason)
  }
}

/// One step down from `path` to the child whose span contains
/// `offset`. `path` itself when no child contains it - the fixed point
/// a leaf selection stays on.
pub fn descend_at(
  document: Document,
  path: List(Int),
  offset: Int,
) -> List(Int) {
  case at(document, path) {
    Error(_) -> path
    Ok(expr) ->
      case descend_index(children(expr), offset, document.tokens, 0) {
        Ok(index) -> list.append(path, [index])
        Error(Nil) -> path
      }
  }
}

/// The index of the first child whose span contains `offset`.
fn descend_index(
  children: List(ast.Expr),
  offset: Int,
  tokens: List(lexer.Token),
  index: Int,
) -> Result(Int, Nil) {
  case children {
    [] -> Error(Nil)
    [first, ..rest] ->
      case
        offset >= resolve_span(tokens, first).0
        && offset < resolve_span(tokens, first).1
      {
        True -> Ok(index)
        False -> descend_index(rest, offset, tokens, index + 1)
      }
  }
}

/// Replace the node at `path` with a hole placeholder - the
/// selection's clear command. The membrane around the hole keeps
/// the expected type visible to whoever fills it.
pub fn clear_node(
  document: Document,
  path: List(Int),
) -> Result(Document, String) {
  replace_expr(document, path, hole())
}

// ---------------------------------------------------------------------
// Chain members: arguments, record fields, case arms, codata methods.
// ---------------------------------------------------------------------

/// How a child of a composite is addressed as a member.
pub type MemberKind {
  /// A call argument (path index >= 1; index 0 is the function).
  Arg
  /// A record field value.
  Field
  /// A case arm body (path index >= 1; index 0 is the scrutinee).
  Arm
  /// A codata method body.
  Method
}

/// A member of a parent expression: the parent's path, the member's
/// index within the parent, and what kind of member it is.
pub type MemberRef {
  MemberRef(parent_path: List(Int), index: Int, kind: MemberKind)
}

/// One member value, in the shape its parent keeps it.
pub type Member {
  ArgMember(expr: ast.Expr)
  FieldMember(name: String, expr: ast.Expr)
  ArmMember(arm: ast.Arm)
  MethodMember(name: String, expr: ast.Expr)
}

/// Resolve a path to the member it names: the parent expression's
/// path, the index inside it, and the kind. Refuses the root, paths
/// into declarations, and children that are not members (a `let`
/// value, a `fn` body, the function position of a call).
pub fn member_at(
  document: Document,
  path: List(Int),
) -> Result(MemberRef, String) {
  case path {
    [1, ..rest] ->
      case list.reverse(rest) {
        [index, ..reversed_parent] -> {
          let parent_path = [1, ..list.reverse(reversed_parent)]
          use parent <- result.try(at(document, parent_path))
          use kind <- result.try(member_kind(parent, index))
          Ok(MemberRef(parent_path:, index:, kind:))
        }
        [] -> Error("the main expression has no parent to be a member of")
      }
    _ -> Error("paths start with 0 (declaration) or 1 (main)")
  }
}

fn member_kind(parent: ast.Expr, index: Int) -> Result(MemberKind, String) {
  case parent {
    ast.Apply(args:, ..) ->
      case index >= 1 && index <= list.length(args) {
        True -> Ok(Arg)
        False ->
          case index == 0 {
            True -> Error("the function position is not a chain member")
            False -> Error("no member " <> int_text(index))
          }
      }
    ast.RecordLit(fields:, ..) ->
      case index < list.length(fields) {
        True -> Ok(Field)
        False -> Error("no member " <> int_text(index))
      }
    ast.Case(arms:, ..) ->
      case index >= 1 && index <= list.length(arms) {
        True -> Ok(Arm)
        False ->
          case index == 0 {
            True -> Error("the scrutinee is not a chain member")
            False -> Error("no member " <> int_text(index))
          }
      }
    ast.CodataLit(methods:, ..) ->
      case index < list.length(methods) {
        True -> Ok(Method)
        False -> Error("no member " <> int_text(index))
      }
    _ ->
      Error(
        "not a chain member: the parent is not a call, record, case or codata value",
      )
  }
}

fn member_count(parent: ast.Expr, kind: MemberKind) -> Int {
  case kind {
    Arg ->
      case parent {
        ast.Apply(args:, ..) -> list.length(args)
        _ -> 0
      }
    Field ->
      case parent {
        ast.RecordLit(fields:, ..) -> list.length(fields)
        _ -> 0
      }
    Arm ->
      case parent {
        ast.Case(arms:, ..) -> list.length(arms)
        _ -> 0
      }
    Method ->
      case parent {
        ast.CodataLit(methods:, ..) -> list.length(methods)
        _ -> 0
      }
  }
}

fn hole() -> ast.Expr {
  ast.Var(name: "_", span: ast.Span(start: 0, end: 0))
}

/// Render a pattern back to source: `Label`, `Label(x)`,
/// `Label(_)`, `Label(Other(y))`.
fn render_pattern(pattern: ast.Pattern) -> String {
  case pattern {
    ast.PCtor(label:, sub:, ..) ->
      case sub {
        None -> label
        Some(sub) -> label <> "(" <> render_pattern(sub) <> ")"
      }
    ast.PVar(name:, ..) -> name
    ast.PWild(..) -> "_"
  }
}

/// Rebuild `parent` with the member at `index` removed. Refuses to
/// empty a chain: a call keeps at least one argument, a record at
/// least one field, a case at least one arm, a codata value at least
/// one method - the surface layer will not render a shape the
/// language's own examples never write.
fn without_member(
  parent: ast.Expr,
  kind: MemberKind,
  index: Int,
) -> Result(ast.Expr, String) {
  case kind {
    Arg ->
      case parent {
        ast.Apply(func:, args:, span:) ->
          case list.length(args) <= 1 {
            True -> Error("a call needs at least one argument")
            False ->
              Ok(ast.Apply(func:, args: remove_at(args, index - 1), span:))
          }
        _ -> Error("the parent is not a call")
      }
    Field ->
      case parent {
        ast.RecordLit(fields:, span:) ->
          case list.length(fields) <= 1 {
            True -> Error("a record needs at least one field")
            False -> Ok(ast.RecordLit(fields: remove_at(fields, index), span:))
          }
        _ -> Error("the parent is not a record")
      }
    Arm ->
      case parent {
        ast.Case(scrut:, arms:, else_:, span:) ->
          case list.length(arms) <= 1 {
            True -> Error("a match needs at least one arm")
            False ->
              Ok(ast.Case(
                scrut:,
                arms: remove_at(arms, index - 1),
                else_:,
                span:,
              ))
          }
        _ -> Error("the parent is not a case")
      }
    Method ->
      case parent {
        ast.CodataLit(name:, methods:, span:) ->
          case list.length(methods) <= 1 {
            True -> Error("a codata value needs at least one method")
            False ->
              Ok(ast.CodataLit(name:, methods: remove_at(methods, index), span:))
          }
        _ -> Error("the parent is not a codata value")
      }
  }
}

fn with_member_inserted(
  parent: ast.Expr,
  kind: MemberKind,
  index: Int,
  member: Member,
) -> Result(ast.Expr, String) {
  case kind, member {
    Arg, ArgMember(expr:) ->
      case parent {
        ast.Apply(func:, args:, span:) ->
          Ok(ast.Apply(func:, args: insert_at(args, index - 1, expr), span:))
        _ -> Error("the parent is not a call")
      }
    Field, FieldMember(name:, expr:) ->
      case parent {
        ast.RecordLit(fields:, span:) ->
          Ok(ast.RecordLit(
            fields: insert_at(fields, index, #(name, expr)),
            span:,
          ))
        _ -> Error("the parent is not a record")
      }
    Arm, ArmMember(arm:) ->
      case parent {
        ast.Case(scrut:, arms:, else_:, span:) ->
          Ok(ast.Case(
            scrut:,
            arms: insert_at(arms, index - 1, arm),
            else_:,
            span:,
          ))
        _ -> Error("the parent is not a case")
      }
    Method, MethodMember(name:, expr:) ->
      case parent {
        ast.CodataLit(name: type_name, methods:, span:) ->
          Ok(ast.CodataLit(
            name: type_name,
            methods: insert_at(methods, index, #(name, expr)),
            span:,
          ))
        _ -> Error("the parent is not a codata value")
      }
    _, _ -> Error("the member does not fit this parent")
  }
}

fn with_member_moved(
  parent: ast.Expr,
  kind: MemberKind,
  index: Int,
  delta: Int,
) -> Result(ast.Expr, String) {
  let target = index + delta
  use member <- result.try(
    case kind {
      Arg ->
        case parent {
          ast.Apply(args:, ..) ->
            result.map(child_at(args, index - 1), fn(e) { ArgMember(expr: e) })
          _ -> Error(Nil)
        }
      Field ->
        case parent {
          ast.RecordLit(fields:, ..) ->
            result.map(child_at(fields, index), fn(field) {
              FieldMember(name: field.0, expr: field.1)
            })
          _ -> Error(Nil)
        }
      Arm ->
        case parent {
          ast.Case(arms:, ..) ->
            result.map(child_at(arms, index - 1), fn(arm) { ArmMember(arm:) })
          _ -> Error(Nil)
        }
      Method ->
        case parent {
          ast.CodataLit(methods:, ..) ->
            result.map(child_at(methods, index), fn(method) {
              MethodMember(name: method.0, expr: method.1)
            })
          _ -> Error(Nil)
        }
    }
    |> result.map_error(fn(_) { "no member " <> int_text(index) }),
  )
  use without <- result.try(without_member(parent, kind, index))
  with_member_inserted(without, kind, target, member)
}

/// Remove the chain member at `path` (a call argument, record field,
/// case arm or codata method). A `let` at `path` is unwrapped instead:
/// removing a binding is deleting its structure, not its member.
pub fn remove_member(
  document: Document,
  path: List(Int),
) -> Result(Document, String) {
  case at(document, path) {
    Ok(ast.Let(..)) -> unwrap_binding(document, path)
    Ok(_) -> {
      use ref <- result.try(member_at(document, path))
      use parent <- result.try(at(document, ref.parent_path))
      use rebuilt <- result.try(without_member(parent, ref.kind, ref.index))
      replace_expr(document, ref.parent_path, rebuilt)
    }
    Error(reason) -> Error(reason)
  }
}

/// Insert a new member into the chain at `path`:
///   - a `let` at `path`: a new binding above it (the annotation in
///     force gives the new binding its type);
///   - a call: a hole argument at the end (`label` ignored);
///   - a record: a field `label: _`;
///   - a case: an arm `label => _`;
///   - a codata value: a method `label = _`.
pub fn insert_member(
  document: Document,
  path: List(Int),
  label: String,
) -> Result(Document, String) {
  case at(document, path) {
    Error(reason) -> Error(reason)
    Ok(ast.Let(..)) -> {
      case label {
        "" -> Error("a new binding needs a name")
        _ ->
          case expected_type_at(document, path) {
            None -> Error("no annotation gives the new binding a type")
            Some(ty) -> insert_binding(document, path, label, ty, False)
          }
      }
    }
    Ok(ast.Apply(..)) -> append_member(document, path, Arg, ArgMember(hole()))
    Ok(ast.RecordLit(..)) -> {
      case label {
        "" -> Error("a new field needs a name")
        _ ->
          append_member(
            document,
            path,
            Field,
            FieldMember(name: label, expr: hole()),
          )
      }
    }
    Ok(ast.Case(..)) -> {
      case label {
        "" -> Error("a new arm needs a constructor label")
        _ ->
          append_member(
            document,
            path,
            Arm,
            ArmMember(arm: ast.Arm(
              pattern: ast.PCtor(
                label:,
                sub: None,
                span: ast.Span(start: 0, end: 0),
              ),
              body: hole(),
            )),
          )
      }
    }
    Ok(ast.CodataLit(..)) -> {
      case label {
        "" -> Error("a new method needs a name")
        _ ->
          append_member(
            document,
            path,
            Method,
            MethodMember(name: label, expr: hole()),
          )
      }
    }
    Ok(_) ->
      Error(
        "insert member needs a binding, call, record, case or codata value at "
        <> path_text(path),
      )
  }
}

fn append_member(
  document: Document,
  path: List(Int),
  kind: MemberKind,
  member: Member,
) -> Result(Document, String) {
  use parent <- result.try(at(document, path))
  let count = member_count(parent, kind)
  use rebuilt <- result.try(with_member_inserted(parent, kind, count, member))
  replace_expr(document, path, rebuilt)
}

/// Insert a hole as the sibling right after the member at `path`: an
/// argument after an argument, a `hole{n}: _` field after a field, a
/// `hole{n} = _` method after a method. Arms need a constructor
/// label, so they refuse here and belong to `insert_member`.
pub fn insert_sibling(
  document: Document,
  path: List(Int),
) -> Result(Document, String) {
  use ref <- result.try(member_at(document, path))
  use parent <- result.try(at(document, ref.parent_path))
  case ref.kind {
    Arg -> {
      use rebuilt <- result.try(with_member_inserted(
        parent,
        Arg,
        ref.index + 1,
        ArgMember(hole()),
      ))
      replace_expr(document, ref.parent_path, rebuilt)
    }
    Field -> {
      use rebuilt <- result.try(with_member_inserted(
        parent,
        Field,
        ref.index + 1,
        FieldMember(name: fresh_name(parent, ref.kind), expr: hole()),
      ))
      replace_expr(document, ref.parent_path, rebuilt)
    }
    Method -> {
      use rebuilt <- result.try(with_member_inserted(
        parent,
        Method,
        ref.index + 1,
        MethodMember(name: fresh_name(parent, ref.kind), expr: hole()),
      ))
      replace_expr(document, ref.parent_path, rebuilt)
    }
    Arm -> Error("an arm needs a constructor label - use Insert Chain Member")
  }
}

/// The first `hole{n}` not already taken among the parent's names.
fn fresh_name_from(n: Int, taken: List(String)) -> String {
  let candidate = "hole" <> int_text(n)
  case list.contains(taken, candidate) {
    True -> fresh_name_from(n + 1, taken)
    False -> candidate
  }
}

fn fresh_name(parent: ast.Expr, kind: MemberKind) -> String {
  let taken = case kind {
    Field ->
      case parent {
        ast.RecordLit(fields:, ..) -> list.map(fields, fn(field) { field.0 })
        _ -> []
      }
    Method ->
      case parent {
        ast.CodataLit(methods:, ..) ->
          list.map(methods, fn(method) { method.0 })
        _ -> []
      }
    _ -> []
  }
  fresh_name_from(0, taken)
}

/// The member's position within its parent's member list. Child
/// indices for arguments and arms count the function/scrutinee at
/// index 0, so their position is one less than the child index.
fn member_position(ref: MemberRef) -> Int {
  case ref.kind {
    Arg | Arm -> ref.index - 1
    Field | Method -> ref.index
  }
}

/// Move the chain member at `path` one step (`delta` of -1 or 1) in
/// its parent's member order. Refuses at the edges.
pub fn move_member(
  document: Document,
  path: List(Int),
  delta: Int,
) -> Result(Document, String) {
  use ref <- result.try(member_at(document, path))
  use parent <- result.try(at(document, ref.parent_path))
  let position = member_position(ref)
  case
    position + delta < 0 || position + delta >= member_count(parent, ref.kind)
  {
    True -> Error("already at the edge of the chain")
    False -> {
      use rebuilt <- result.try(with_member_moved(
        parent,
        ref.kind,
        ref.index,
        delta,
      ))
      replace_expr(document, ref.parent_path, rebuilt)
    }
  }
}

// ---------------------------------------------------------------------
// Wraps and abstraction.
// ---------------------------------------------------------------------

/// One wrap kind the editor offers for a node: its name, whether it
/// applies here, and the reason when it does not. SEQ is fully
/// annotated, so the surface layer offers only the wraps that need
/// nothing the source does not already say: a record field (the value
/// carries its own type) and a `let` whose annotation comes from the
/// membrane. `fn` and `with` wraps need a parameter/return or state
/// type the layer will not invent, so they are not offered at all.
pub type WrapKindInfo {
  WrapKindInfo(name: String, applicable: Bool, reason: String)
}

pub fn wrap_kinds(document: Document, path: List(Int)) -> List(WrapKindInfo) {
  case at(document, path) {
    Error(_) -> [
      WrapKindInfo(
        name: "record",
        applicable: False,
        reason: "the path names no node",
      ),
      WrapKindInfo(
        name: "let",
        applicable: False,
        reason: "the path names no node",
      ),
    ]
    Ok(_) -> [
      WrapKindInfo(name: "record", applicable: True, reason: ""),
      case expected_type_at(document, path) {
        Some(_) -> WrapKindInfo(name: "let", applicable: True, reason: "")
        None ->
          WrapKindInfo(
            name: "let",
            applicable: False,
            reason: "no annotation gives the binding a type",
          )
      },
    ]
  }
}

/// Wrap the node at `path` in a record field (`kind: "record"`,
/// `label` is the field name) or a `let` binding (`kind: "let"`,
/// `label` is the name, the membrane gives the type).
pub fn wrap(
  document: Document,
  path: List(Int),
  kind: String,
  label: String,
) -> Result(Document, String) {
  case kind {
    "record" ->
      case label {
        "" -> Error("a record wrap needs a field name")
        _ -> {
          use target <- result.try(at(document, path))
          let span = span_of(target)
          let wrapped =
            ast.RecordLit(
              fields: [#(label, target)],
              span: ast.Span(start: span.0, end: span.1),
            )
          replace_expr(document, path, wrapped)
        }
      }
    "let" ->
      case label {
        "" -> Error("a let wrap needs a binding name")
        _ ->
          case expected_type_at(document, path) {
            Some(ty) -> insert_binding(document, path, label, ty, False)
            None -> Error("no annotation gives the binding a type")
          }
      }
    _ -> Error("unknown wrap kind: " <> kind)
  }
}

/// Abstract the node at `path` into a `let name: T = <node>; <body>`
/// where the body is the whole main expression with the node replaced
/// by a reference to `name`. The annotation in force at `path` is the
/// binding's type; without one the surface layer refuses rather
/// than inventing a type.
pub fn abstract(
  document: Document,
  path: List(Int),
  name: String,
) -> Result(Document, String) {
  case name {
    "" -> Error("an extracted binding needs a name")
    _ -> {
      use target <- result.try(at(document, path))
      use ty <- result.try(case expected_type_at(document, path) {
        Some(ty) -> Ok(ty)
        None -> Error("no annotation gives the extracted binding a type")
      })
      let #(t_start, t_end) = span_of(target)
      use with_var <- result.try(replace_expr(
        document,
        path,
        ast.Var(name:, span: ast.Span(start: t_start, end: t_end)),
      ))
      let span = span_of(target)
      let bound =
        ast.Let(
          name:,
          linear: False,
          ty: Some(ty),
          value: target,
          body: with_var.program.main,
          span: ast.Span(start: span.0, end: span.1),
          infix: None,
        )
      Ok(Document(
        program: ast.Program(..with_var.program, main: bound),
        tokens: with_var.tokens,
      ))
    }
  }
}

// ---------------------------------------------------------------------
// The applicable-action table.
// ---------------------------------------------------------------------

/// One row of `applicable`: a command, its title, the keybinding the
/// extension binds it to (None when unbound), and whether it applies
/// at the node with the refusal reason when it does not.
pub type Action {
  Action(
    id: String,
    title: String,
    keybinding: Option(String),
    enabled: Bool,
    reason: String,
  )
}

/// The structural actions applicable at `path`, in command order.
/// The editor renders this one table three ways - lightbulb code
/// actions, the inlay affordance strip, and the keybinding mirror in
/// package.json - so a command that applies here but is not bound
/// (or bound but not applicable) is a bug the tests catch, not a
/// surprise. Empty when the path names no node.
pub fn applicable(document: Document, path: List(Int)) -> List(Action) {
  case at(document, path) {
    Error(_) -> []
    Ok(expr) -> {
      let #(member, count) = case member_at(document, path) {
        Ok(ref) -> #(Some(ref), case at(document, ref.parent_path) {
          Ok(parent) -> member_count(parent, ref.kind)
          Error(_) -> 0
        })
        Error(_) -> #(None, 0)
      }
      let removable = case member {
        None -> False
        Some(_) -> count > 1
      }
      let has_type = case expected_type_at(document, path) {
        Some(_) -> True
        None -> False
      }
      [
        Action(
          id: "selectNode",
          title: "Select Node",
          keybinding: Some("ctrl+alt+s"),
          enabled: True,
          reason: "",
        ),
        Action(
          id: "selectParent",
          title: "Select Parent",
          keybinding: Some("ctrl+alt+up"),
          enabled: case parent(path) {
            Some(_) -> True
            None -> False
          },
          reason: case parent(path) {
            Some(_) -> ""
            None -> "already at the root"
          },
        ),
        Action(
          id: "selectChild",
          title: "Select Child",
          keybinding: Some("ctrl+alt+down"),
          enabled: children(expr) != [],
          reason: case children(expr) {
            [] -> "a leaf has no children"
            _ -> ""
          },
        ),
        Action(
          id: "wrap",
          title: "Wrap Selection...",
          keybinding: Some("ctrl+alt+w"),
          enabled: True,
          reason: "",
        ),
        Action(
          id: "clear",
          title: "Clear Selection",
          keybinding: Some("ctrl+alt+k"),
          enabled: True,
          reason: "",
        ),
        Action(
          id: "insertSibling",
          title: "Insert Sibling Hole",
          keybinding: Some("ctrl+alt+i"),
          enabled: case member {
            Some(MemberRef(kind: Arm, ..)) -> False
            Some(_) -> True
            None -> False
          },
          reason: case member {
            Some(MemberRef(kind: Arm, ..)) ->
              "an arm needs a constructor label - use Insert Chain Member"
            Some(_) -> ""
            None -> "not a chain member"
          },
        ),
        Action(
          id: "insertMember",
          title: "Insert Chain Member",
          keybinding: Some("ctrl+alt+m"),
          enabled: case expr {
            ast.Let(..) -> has_type
            ast.Apply(..)
            | ast.RecordLit(..)
            | ast.Case(..)
            | ast.CodataLit(..) -> True
            _ -> False
          },
          reason: case expr {
            ast.Let(..) ->
              case has_type {
                True -> ""
                False -> "no annotation gives the new binding a type"
              }
            ast.Apply(..)
            | ast.RecordLit(..)
            | ast.Case(..)
            | ast.CodataLit(..) -> ""
            _ -> "not a binding, call, record, case or codata value"
          },
        ),
        Action(
          id: "removeMember",
          title: "Remove Chain Member",
          keybinding: Some("ctrl+alt+backspace"),
          enabled: case expr {
            ast.Let(..) -> True
            _ -> removable
          },
          reason: case expr {
            ast.Let(..) -> ""
            _ ->
              case member {
                None -> "not a chain member"
                Some(_) -> "the last member of a chain"
              }
          },
        ),
        Action(
          id: "moveUp",
          title: "Move Binding Up",
          keybinding: Some("ctrl+alt+shift+up"),
          enabled: case member {
            Some(ref) -> member_position(ref) > 0
            None -> False
          },
          reason: case member {
            Some(ref) ->
              case member_position(ref) > 0 {
                True -> ""
                False -> "already first"
              }
            None -> "not a chain member"
          },
        ),
        Action(
          id: "moveDown",
          title: "Move Binding Down",
          keybinding: Some("ctrl+alt+shift+down"),
          enabled: case member {
            Some(ref) -> member_position(ref) + 1 < count
            None -> False
          },
          reason: case member {
            Some(ref) ->
              case member_position(ref) + 1 < count {
                True -> ""
                False -> "already last"
              }
            None -> "not a chain member"
          },
        ),
        Action(
          id: "abstract",
          title: "Abstract Selection to Let",
          keybinding: None,
          enabled: has_type,
          reason: case has_type {
            True -> ""
            False -> "no annotation gives the extracted binding a type"
          },
        ),
      ]
    }
  }
}
