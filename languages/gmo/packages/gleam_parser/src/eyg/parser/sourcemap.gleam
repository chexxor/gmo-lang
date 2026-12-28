//// Occurrence-address keying, locally first (proposal §8 step 2).
////
//// A source map keys on *occurrence addresses*, not subtree CIDs: the same
//// subterm occurs twice in `f(x, x)`, and a CID is not an occurrence address
//// (proposal §7.7). An address is a path of field keys into the canonical
//// dag-json encoding of the module (`eyg/ir/dag_json.to_data_model`), so the
//// address names exactly one node of the term a CID already identifies:
////
//// - root: `[]`
//// - `Apply`: `["f"]` (function) and `["a"]` (argument)
//// - `Lambda`: `["b"]` (body)
//// - `Let`: `["v"]` (definition) and `["t"]` (body)
////
//// Leaf nodes keep the address of their position and carry no children.
////
//// This module only *keys*: it re-parses local source and records the
//// byte-offset span the parser already attached to each node
//// (`location.Span`, half-open byte ranges, ADR-008). It writes no
//// format, no attachment, and no store entry; wiring the map into
//// `eyg/source/1` / `eyg/sourcemap/1` is §8 step 4. Nodes whose span is
//// `#(0, 0)` (synthesized, "no location") are still walked through but
//// carry no entry - a map must never claim bytes that were not written.

import eyg/ir/tree as ir
import eyg/parser
import eyg/parser/location
import eyg/parser/parser as parse
import gleam/list
import gleam/result

/// A path of field keys into the canonical dag-json encoding of a module.
pub type Address =
  List(String)

/// One keyed occurrence: where in the encoding, and the byte range of the
/// bytes it was written with.
pub type Entry {
  Entry(address: Address, span: location.Span)
}

/// Key every located node of a parsed module, in pre-order.
pub fn key(node: ir.Node(location.Span)) -> List(Entry) {
  walk([], node, []) |> list.reverse
}

// Accumulates by prepending (reverse pre-order); `key` reverses once, so
// sibling subtrees keep their left-to-right order.
fn walk(address: Address, node: ir.Node(location.Span), acc: List(Entry)) {
  let #(exp, span) = node
  let acc = case location.is_empty(span) {
    True -> acc
    False -> [Entry(address:, span:), ..acc]
  }
  case exp {
    ir.Lambda(_, body) -> walk(list.append(address, ["b"]), body, acc)
    ir.Apply(func, argument) -> {
      let acc = walk(list.append(address, ["f"]), func, acc)
      walk(list.append(address, ["a"]), argument, acc)
    }
    ir.Let(_, definition, body) -> {
      let acc = walk(list.append(address, ["v"]), definition, acc)
      walk(list.append(address, ["t"]), body, acc)
    }
    _ -> acc
  }
}

/// Parse local source and key its occurrences. The error is the parser's own
/// `Reason`; a source that does not parse has no map to key.
pub fn from_source(source: String) -> Result(List(Entry), parse.Reason) {
  use node <- result.try(parser.all_from_string(source))
  Ok(key(node))
}
