//// The SEQ surface layer for grout - a delegation to `seq/surface`.
////
//// The structural core used to live here; it now lives in the
//// seq_compiler package so the `seq lsp` server and grout share one
//// implementation of what a path names, what a shard's span is, and
//// what a structural command does. This module keeps grout's import
//// path and public API stable and forwards every call, so grout's
//// tests pin the same behaviour through the same names.
////
//// See `seq/surface.gleam` for the design: surface AST over SEQ
//// source text (lowering erases `linear`, codata values, macros and
//// capability bindings), paths `[0, i]` for declarations and `[1, ..]`
//// for the main expression, holes as `Var("_")` membranes, canonical
//// re-rendering for projection.

import gleam/option.{type Option}
import seq/ast
import seq/surface

pub type Document =
  surface.Document

pub type Shard =
  surface.Shard

pub fn parse(source: String) -> Result(Document, String) {
  surface.parse(source)
}

pub fn children(expr: ast.Expr) -> List(ast.Expr) {
  surface.children(expr)
}

pub fn shards(document: Document) -> List(Shard) {
  surface.shards(document)
}

pub fn at(document: Document, path: List(Int)) -> Result(ast.Expr, String) {
  surface.at(document, path)
}

pub fn parent(path: List(Int)) -> Option(List(Int)) {
  surface.parent(path)
}

pub fn child(
  document: Document,
  path: List(Int),
  index: Int,
) -> Result(ast.Expr, String) {
  surface.child(document, path, index)
}

pub fn select_at(document: Document, offset: Int) -> List(Int) {
  surface.select_at(document, offset)
}

pub fn is_hole(expr: ast.Expr) -> Bool {
  surface.is_hole(expr)
}

pub fn membrane_at(document: Document, path: List(Int)) -> Option(ast.Ty) {
  surface.membrane_at(document, path)
}

pub fn holes(document: Document) -> List(#(List(Int), Option(ast.Ty))) {
  surface.holes(document)
}

pub fn insert_binding(
  document: Document,
  path: List(Int),
  name: String,
  ty: ast.Ty,
  linear: Bool,
) -> Result(Document, String) {
  surface.insert_binding(document, path, name, ty, linear)
}

pub fn fill_hole(
  document: Document,
  path: List(Int),
  replacement: ast.Expr,
) -> Result(Document, String) {
  surface.fill_hole(document, path, replacement)
}

pub fn unwrap_binding(
  document: Document,
  path: List(Int),
) -> Result(Document, String) {
  surface.unwrap_binding(document, path)
}

pub fn wrap_fn(
  document: Document,
  path: List(Int),
  name: Option(String),
  params: List(#(String, ast.Ty)),
  ret: ast.Ty,
) -> Result(Document, String) {
  surface.wrap_fn(document, path, name, params, ret)
}

pub fn replace_expr(
  document: Document,
  path: List(Int),
  replacement: ast.Expr,
) -> Result(Document, String) {
  surface.replace_expr(document, path, replacement)
}

pub fn render(program: ast.Program) -> String {
  surface.render(program)
}
