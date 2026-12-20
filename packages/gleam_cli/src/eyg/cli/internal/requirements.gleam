//// What a package's blocks require of a host, derived by one walk.
////
//// The requirement list is derivable (research response 10, Change 1): a
//// walk for the `!`-names and the effect labels the blocks carry. No field
//// is added to the IR - the blocks are the document, and the walk reads
//// them. The report is what `eyg add` prints before it is asked to grant
//// anything: a package can be inspected without a grant.
////
//// The walk is the same pure continuation style as `ir.list_references`:
//// pre-order, deduplicate on the way in, sort on the way out so the report
//// is stable. A block that is not an IR module is a gap, not a failure -
//// `add` has already landed it under its CID, and the report names the
//// blocks the walk could not read rather than guessing what they need.
////
//// What the report does NOT carry: the host bindings' types. A requirement
//// is a name (response 10: "a publisher cannot supply a type anyway - they
//// only know what they call"); the type belongs to the consumer's
//// declaration, and a package that supplies one is asserting its own type.

import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/json
import gleam/list
import gleam/string
import midas/continuation.{return}
import multiformats/cid/v1

pub type Requirements {
  Requirements(builtins: List(String), effects: List(String))
}

/// The requirements every block states, deduplicated and sorted. The second
/// component names the blocks that are not IR modules: their requirements
/// are unknown, and the report says so.
pub fn of_blocks(
  blocks: List(#(v1.Cid, BitArray)),
) -> #(Requirements, List(v1.Cid)) {
  let walked = go(blocks, #([], []), [])
  #(
    Requirements(
      builtins: list.sort(list.unique(walked.0.0), by: string.compare),
      effects: list.sort(list.unique(walked.0.1), by: string.compare),
    ),
    walked.1,
  )
}

fn go(
  blocks: List(#(v1.Cid, BitArray)),
  acc: #(List(String), List(String)),
  gaps: List(v1.Cid),
) -> #(#(List(String), List(String)), List(v1.Cid)) {
  case blocks {
    [] -> #(acc, gaps)
    [block, ..rest] ->
      case json.parse_bits(block.1, dag_json.decoder(Nil)) {
        Ok(node) -> {
          let walked = walk(node)
          go(
            rest,
            #(list.append(acc.0, walked.0), list.append(acc.1, walked.1)),
            gaps,
          )
        }
        Error(_) -> go(rest, acc, [block.0, ..gaps])
      }
  }
}

/// One module's requirements: the `!`-names and the effect labels, deduplicated
/// in traversal order. The fold is pure - no effect is performed - so the
/// continuation runs to its final value directly, the way `list_references`
/// does.
fn walk(node: ir.Node(Nil)) -> #(List(String), List(String)) {
  {
    use pair, #(exp, _meta) <- ir.fold(node, #([], []))
    case exp {
      ir.Builtin(identifier: name) ->
        #(add_unique(pair.0, name), pair.1)
        |> return
      ir.Perform(label:) ->
        #(pair.0, add_unique(pair.1, label))
        |> return
      ir.Handle(label:) ->
        #(pair.0, add_unique(pair.1, label))
        |> return
      _ -> pair |> return
    }
  }(fn(final) { final })
}

fn add_unique(items: List(String), item: String) -> List(String) {
  case list.contains(items, item) {
    True -> items
    False -> [item, ..items]
  }
}
