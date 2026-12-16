//// IR-only storage (lattice.md L0.3): the document IS the IR.
////
//// There is no sidecar and no layout file - a `.eyg.json` decodes to an
//// `ir.Node(Nil)`, that node is the whole document, and every edit is a pure
//// function over it. The cycle the plan asks for lives here:
////
////   open(text)      -> ir.Node(Nil)          (decode, coverage.decode's path)
////   cell.editor     -> Cell tree             (render - lives in lattice/cell)
////   update(node, ..)-> Result(ir.Node(Nil))  (ONE edit channel)
////   cell.editor     -> Cell tree             (re-render)
////
//// `update` is the single edit channel (source principle 6: no action is
//// mouse-only or key-only, both go through one `update`). It parses the new
//// text according to the lens's literal kind, then replaces the node at the
//// lens's child-index path. Everything is pure: no interpreter, no effects,
//// no source text.
////
//// Since LR1 the channel is an `Edit` value, and `update` is the `SetLeaf`
//// case of it: leaf-text edits parse a literal and `Replace` at the lens's
//// path, so `SetLeaf == Replace` is a property, not a hope. `Replace` is the
//// structural channel - any node at any path, no parsing - and per LR8 (the
//// ratified authoring-channel decision) it is the ONLY channel structural
//// edits may use: `sugar.commit` stays pinned away from destructuring
//// constructs (F1), and nothing here routes through it.
////
//// The path convention is the one `cell.gleam` builds: a chain of child
//// indices from the root in `ir.children` order. `replace_at` walks that path
//// back down with the same steps and rebuilds each ancestor, so an edit never
//// touches anything the path does not name.
////
//// `encode` mirrors `open`: the tree back out as the dag_json document other
//// tools read, which is what makes `open(encode(x)) == x` a property (LR6) -
//// and unblocks write-back to `.eyg.json`, layout persistence and diff.

import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/int
import gleam/json
import gleam/result
import gleam/string
import lattice/cell.{type Kind}

/// Why an edit could not be applied.
pub type EditError {
  /// The new text does not parse as the leaf's literal kind. The message names
  /// the problem so the UI can say exactly why the edit was refused.
  InvalidValue(reason: String)
  /// The lens's path ran off the tree - the projection and the document
  /// disagree. Should not happen for a lens `cell.editor` built from the same
  /// node; guarded anyway rather than guessed.
  PathMismatch(what: String)
}

/// Decode a dag_json document (the `eyg parse` output) into the IR that is the
/// whole document. `Error(Nil)` when the document does not decode - a
/// toolchain change to investigate, not data to drop (the same reading as
/// `coverage.decode`).
pub fn open(document: String) -> Result(ir.Node(Nil), Nil) {
  json.parse(document, dag_json.decoder(Nil))
  |> result.map_error(fn(_) { Nil })
}

/// Encode the tree back into the dag_json document `open` reads (LR6). One
/// function mirroring `open`, so the round trip `open(encode(x)) == x` is a
/// property over the corpus and a `.eyg.json` written from a lattice session
/// is a document the rest of the toolchain reads.
pub fn encode(node: ir.Node(Nil)) -> String {
  dag_json.to_string(node)
}

/// One edit, in the vocabulary LR1 fixed and LR8 ratified:
/// - `SetLeaf` is the leaf-text edit the editor has always taken: a lens and
///   the replacement text, parsed as the lens's literal kind. Every `SetLeaf`
///   IS a `Replace` at the lens's path (the property in the tests).
/// - `Replace` is the structural channel: any node at any path, no parsing, no
///   sugar. The commands (`fill`, `clear`, `wrap`, `insertMember` - LR4) are
///   `Replace` values, and per LR8 this is the only authoring path for
///   structural edits.
pub type Edit {
  SetLeaf(lens: cell.Lens, new_text: String)
  Replace(path: List(Int), with: ir.Node(Nil))
}

/// Apply one edit through the one channel: `SetLeaf` parses the text and
/// replaces at the lens's path; `Replace` replaces at its own path. The caller
/// re-renders with `cell.editor`.
pub fn apply_edit(
  node: ir.Node(Nil),
  edit: Edit,
) -> Result(ir.Node(Nil), EditError) {
  case edit {
    SetLeaf(lens, new_text) -> {
      use replacement <- result.try(parse_leaf(lens.kind, new_text))
      replace_at(node, lens.path, replacement)
    }
    Replace(path, with) -> replace_at(node, path, with)
  }
}

/// Apply one leaf edit: replace the leaf at `lens.path` with `new_text`
/// parsed as `lens.kind`. This is the ONE update function for leaf edits -
/// every edit in the workbench goes through here (as `Edit.SetLeaf`), then the
/// caller re-renders with `cell.editor`.
pub fn update(
  node: ir.Node(Nil),
  lens: cell.Lens,
  new_text: String,
) -> Result(ir.Node(Nil), EditError) {
  apply_edit(node, SetLeaf(lens: lens, new_text: new_text))
}

/// Parse the replacement text for a leaf kind. An integer must parse; a string
/// and a variable name are taken as written (a variable name may not be empty -
/// a degenerate binder the document should not hold).
fn parse_leaf(kind: Kind, text: String) -> Result(ir.Node(Nil), EditError) {
  case kind {
    cell.IntKind ->
      case int.parse(text) {
        Ok(value) -> Ok(ir.integer(value))
        Error(Nil) ->
          Error(InvalidValue("not an integer: " <> string.inspect(text)))
      }
    cell.StrKind -> Ok(ir.string(text))
    cell.VarKind ->
      case string.is_empty(text) {
        True -> Error(InvalidValue("a variable name may not be empty"))
        False -> Ok(ir.variable(text))
      }
  }
}

/// Replace the node at `path` with `replacement`, returning the new tree. An
/// empty path replaces the node itself. Each step descends one child (the
/// `ir.children` order), so the steps must match the constructor the node
/// actually is. Mirrors lever's `patch.replace_at`, over child indices rather
/// than typed steps.
pub fn replace_at(
  node: ir.Node(Nil),
  path: List(Int),
  replacement: ir.Node(Nil),
) -> Result(ir.Node(Nil), EditError) {
  case path {
    [] -> Ok(replacement)
    [step, ..rest] -> descend(node, step, rest, replacement)
  }
}

fn descend(
  node: ir.Node(Nil),
  step: Int,
  rest: List(Int),
  replacement: ir.Node(Nil),
) -> Result(ir.Node(Nil), EditError) {
  let #(exp, meta) = node
  case exp {
    ir.Lambda(label, body) ->
      case step {
        0 ->
          result.map(replace_at(body, rest, replacement), fn(new_body) {
            #(ir.Lambda(label, new_body), meta)
          })
        _ -> Error(path_mismatch(step, "lambda"))
      }
    ir.Apply(func, argument) ->
      case step {
        0 ->
          result.map(replace_at(func, rest, replacement), fn(new_func) {
            #(ir.Apply(new_func, argument), meta)
          })
        1 ->
          result.map(replace_at(argument, rest, replacement), fn(new_arg) {
            #(ir.Apply(func, new_arg), meta)
          })
        _ -> Error(path_mismatch(step, "apply"))
      }
    ir.Let(label, definition, body) ->
      case step {
        0 ->
          result.map(replace_at(definition, rest, replacement), fn(new_def) {
            #(ir.Let(label, new_def, body), meta)
          })
        1 ->
          result.map(replace_at(body, rest, replacement), fn(new_body) {
            #(ir.Let(label, definition, new_body), meta)
          })
        _ -> Error(path_mismatch(step, "let"))
      }
    // A leaf or a constructor with no child: the path ran off the tree.
    _ -> Error(path_mismatch(step, "a node with no child"))
  }
}

fn path_mismatch(step: Int, node: String) -> EditError {
  PathMismatch(
    "child " <> int.to_string(step) <> " does not descend into " <> node,
  )
}
