//// The custom surface AST and its lowering to EYG-IR.
////
//// This AST exists only inside this front-end. It is deliberately
//// *not* a second IR: `Select` and `Extend` appear here only
//// because a macro may produce them, never because the surface
//// syntax writes them. Everything else mirrors a small subset of
//// what `packages/gleam_parser` accepts from text, and the
//// lowering below is written to produce the *same* IR nodes the
//// existing parser produces, so lowered programs hash to the same
//// CIDs as upstream EYG programs.

import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/crypto
import gleam/list
import multiformats/cid/v1
import multiformats/hashes

pub type Expr {
  Int(Int)
  Str(String)
  Var(String)
  Tag(String)
  /// A bare `Select(label)` partial: macro-produced only.
  Select(String)
  /// A bare `Extend(label)` partial: macro-produced only.
  Extend(String)
  Empty
  Vacant
  Lam(String, Expr)
  App(Expr, Expr)
  Let(String, Expr, Expr)
  Record(List(#(String, Expr)))
}

/// Lower an expanded AST to IR, using `Nil` metadata throughout.
/// `dag_json.to_block` drops metadata on encode, so the result
/// hashes identically to the same program parsed by the existing
/// parser (whose nodes carry source locations).
pub fn lower(expr: Expr) -> ir.Node(Nil) {
  case expr {
    Int(n) -> #(ir.Integer(n), Nil)
    Str(s) -> #(ir.String(s), Nil)
    Var(x) -> #(ir.Variable(x), Nil)
    Tag(t) -> #(ir.Tag(t), Nil)
    Select(s) -> #(ir.Select(s), Nil)
    Extend(e) -> #(ir.Extend(e), Nil)
    Empty -> #(ir.Empty, Nil)
    Vacant -> #(ir.Vacant, Nil)
    Lam(x, body) -> #(ir.Lambda(x, lower(body)), Nil)
    App(f, a) -> #(ir.Apply(lower(f), lower(a)), Nil)
    Let(x, v, b) -> #(ir.Let(x, lower(v), lower(b)), Nil)
    Record(fields) -> lower_record(fields)
  }
}

/// Record literals lower to nested `Extend`/`Empty` the way
/// `build_record` in `packages/gleam_parser` does: it receives
/// the fields reversed (the parser prepends each field) and
/// folds over that, so each field wraps the record built so
/// far and the *first* field is the outermost `Apply`.
fn lower_record(fields: List(#(String, Expr))) -> ir.Node(Nil) {
  list.fold(list.reverse(fields), #(ir.Empty, Nil), fn(acc, field) {
    let #(label, value) = field
    #(
      ir.Apply(#(ir.Apply(#(ir.Extend(label), Nil), lower(value)), Nil), acc),
      Nil,
    )
  })
}

/// The CID of a lowered node: SHA-256 over its dag_json bytes
/// under the dag_json codec — the same hash `eyg bundle` reports
/// as the root CID of the equivalent upstream program.
pub fn cid_of(node: ir.Node(Nil)) -> v1.Cid {
  let digest = crypto.hash(crypto.Sha256, dag_json.to_block(node))
  v1.Cid(dag_json.code(), hashes.Multihash(hashes.Sha256, digest))
}
