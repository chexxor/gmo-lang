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

/// The seed document (LR3): a single `Vacant` root - the lattice document
/// that did not come from the corpus. It opens, renders as `?`, and its root
/// is fillable through the LR4 `fill` command; the result re-renders from IR.
/// The L0.3 storage rule is unchanged: IR-only, no text round trip is
/// introduced here (that is LR6/LR10).
pub fn new() -> ir.Node(Nil) {
  #(ir.Vacant, Nil)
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
    // A label rename is not a leaf parse: the lens path names the HOLDER
    // node (lambda / let / Extend / Case) and the replacement rebuilds it
    // with the new label (LR7). Every other kind parses a literal and
    // replaces at the path.
    SetLeaf(lens, new_text) ->
      case lens.kind {
        cell.LabelKind -> rename_label(node, lens.path, new_text)
        _ -> {
          use replacement <- result.try(parse_leaf(lens.kind, new_text))
          replace_at(node, lens.path, replacement)
        }
      }
    Replace(path, with) -> replace_at(node, path, with)
  }
}

/// LR7: rename a label cell. The path names the holder node; the replacement
/// is the same constructor carrying the new label, so nothing but the label
/// moves. A binder rename is a dependency edition - the app checks for free
/// occurrences before applying (LR7: reports instead of breaking); this
/// channel applies whatever it is handed.
fn rename_label(
  node: ir.Node(Nil),
  path: List(Int),
  new_label: String,
) -> Result(ir.Node(Nil), EditError) {
  case string.is_empty(new_label) {
    True -> Error(InvalidValue("a label may not be empty"))
    False ->
      case at(node, path) {
        Error(error) -> Error(error)
        Ok(#(ir.Lambda(_old, body), _meta)) ->
          replace_at(node, path, #(ir.Lambda(new_label, body), Nil))
        Ok(#(ir.Let(_old, definition, body), _meta)) ->
          replace_at(node, path, #(ir.Let(new_label, definition, body), Nil))
        Ok(#(ir.Extend(_old), _meta)) ->
          replace_at(node, path, #(ir.Extend(new_label), Nil))
        Ok(#(ir.Case(_old), _meta)) ->
          replace_at(node, path, #(ir.Case(new_label), Nil))
        Ok(#(other, _meta)) ->
          Error(InvalidValue(
            "this position has no renameable label - the node here is "
            <> describe_leaf(other),
          ))
      }
  }
}

/// A short name for an expression that is not a label holder, for the refusal
/// message (the same job `commands.describe` does for fill's refusals).
fn describe_leaf(exp: ir.Expression(Nil)) -> String {
  case exp {
    ir.Variable(l) -> "variable " <> l
    ir.Apply(_, _) -> "an application"
    ir.Lambda(_, _) -> "a lambda"
    ir.Let(_, _, _) -> "a let"
    ir.Integer(_) -> "an integer"
    ir.String(_) -> "a string"
    ir.Vacant -> "a hole"
    _ -> "another node"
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

/// Parse the replacement text for a VALUE leaf kind. An integer must parse; a
/// string and a variable name are taken as written (a variable name may not be
/// empty - a degenerate binder the document should not hold). `LabelKind` is
/// not a leaf parse - `rename_label` owns it - so the caller splits on the kind
/// before reaching here.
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
    cell.LabelKind ->
      Error(InvalidValue("a label rename does not parse as a leaf"))
  }
}

/// The node a path names, walking `ir.children` order down from the root -
/// the read-side walk `replace_at`'s steps mirror. `Err` when the path runs
/// off the tree. Public since LR7: the app's binder-rename check reads the
/// holder a label lens points at, and `commands.node_at` is this walk with
/// the error mapped to `Nil`.
pub fn at(
  node: ir.Node(Nil),
  path: List(Int),
) -> Result(ir.Node(Nil), EditError) {
  case path {
    [] -> Ok(node)
    [first, ..rest] -> descend_at(node, first, rest)
  }
}

fn descend_at(
  node: ir.Node(Nil),
  step: Int,
  rest: List(Int),
) -> Result(ir.Node(Nil), EditError) {
  let #(exp, _meta) = node
  case step, exp {
    0, ir.Lambda(_label, body) -> at(body, rest)
    0, ir.Apply(func, _argument) -> at(func, rest)
    0, ir.Let(_label, definition, _body) -> at(definition, rest)
    1, ir.Apply(_func, argument) -> at(argument, rest)
    1, ir.Let(_label, _definition, body) -> at(body, rest)
    _, _ -> Error(path_mismatch(step, "a node with no child"))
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
