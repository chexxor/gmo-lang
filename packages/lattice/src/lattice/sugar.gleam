//// The sugar editors (lattice.md L1.1): gathered presentations of the
//// document, over the SAME Cell/Lens vocabulary as cell.gleam.
////
//// The design decision (lattice.md, "L1.1 design decision") binds this
//// module:
////
//// - The document stays the IR (L0.3). `editable.from_annotated` computes
////   the Editable projection of a node; the sugar editors present the
////   gathered forms the IR does not - a curried apply as `f(a, b)`, a let
////   chain as a flat block, a record as rows - while the IR stays the tree.
//// - One editor per sugared Editable variant the plan names: Function,
////   Block, Call, Record, List, Case (six). With the 3 M0 core editors and
////   the one shared grammar-cell editor that is 10 - inside the ~15 bound.
//// - Every editable leaf carries an ordinary `cell.Lens`: the sugar editor
////   maps the Editable leaf to the IR node underneath it and hands the
////   child-index path to the same lens type M0 uses. An edit therefore
////   commits through `document.update` unchanged - the view and the message
////   surface do not fork, and there is still ONE surgery primitive
////   (`document.replace_at`).
//// - `commit` is the construct-level channel: an edited Editable subtree
////   goes back to IR with `editable.to_annotated` and replaces the
////   construct's IR subtree with `document.replace_at`. Structural sugar
////   edits (adding or removing a field, say) use it; leaf edits do not need
////   it. Recorded limit (finding F1): `to_annotated` renames a destructured
////   base to `$`, so `commit` must NOT be used on a destructuring construct
////   at M1 depth - it rewrites the document's binder. Leaf edits on the same
////   construct are safe (they touch one IR leaf, never the whole subtree).
////
//// Recorded boundaries (M1 depth, not oversights):
//// - Binder, field and tag NAMES are Constants (the M0 boundary; renaming a
////   binder is a field edit the child-index lens cannot reach).
//// - A Block assignment with a Destructure pattern maps its value to the
////   base let's definition and consumes the fused chain - the walk mirrors
////   morph's `gather_destructure` on the IR (a field let is a let whose
////   value selects the base variable), so no destructuring introspection is
////   needed and the `non_empty_list` dependency stays out of this package.
////   The destructured binder names are not editable (F1 area; also F5).
//// - A Function with a Destructure parameter pattern, a Record with a
////   spread base and a List with a spread tail fall back to the M0 editors.
//// - Everything `from_annotated` does not sugar (Select, leaves, anything
////   else) falls back to `cell.editor` - the sugar layer is a superset view,
////   never a competing surface.

import eyg/ir/tree as ir
import gleam/list
import gleam/option.{type Option, None, Some}
import lattice/cell.{type Cell}
import lattice/document
import morph/editable as e

/// Render the sugar cell tree for the node at `path`. Total: a node without a
/// sugared form falls back to the M0 editors, so the app can call this for
/// every node and never forks the message surface.
pub fn editor(node: ir.Node(Nil), path: List(Int)) -> Cell {
  editor_with(
    fn(child_path: List(Int), child_node: ir.Node(Nil)) -> Cell {
      editor(child_node, child_path)
    },
    node,
    path,
  )
}

/// The threaded renderer (lattice.md, L2.2 design refinement): `render` is
/// the child renderer the caller wants every recursive cell to go through -
/// the notation registry supplies its own `render` here, so a nested record
/// inside a let block still meets the table notation. `editor` is exactly
/// `editor_with` with the self-recursive renderer (pinned by the test
/// suite: the two agree on the whole corpus).
pub fn editor_with(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  node: ir.Node(Nil),
  path: List(Int),
) -> Cell {
  // Method and field access first (LR10): an apply chain headed by a Select
  // is the language's `receiver.label(args)` - `person.name`,
  // `list.filter(f, x)`. Before this, such chains fell through the Editable
  // dispatch to the M0 layer, which renders `.filter(list)(is_core)` - text
  // the parser refuses.
  case peel_method(path, node, []) {
    Ok(#(label, recv_path, recv_node, arg_entries)) ->
      with_fallback(
        path,
        node,
        Ok(method_editor(render, label, recv_path, recv_node, arg_entries)),
      )
    Error(Nil) ->
      // A scrutinee-less case chain (LR10): `match { Tag(_) -> { body } }`
      // carries no scrutinee for case_editor's Apply(chain, top) shape, and
      // morph wraps it in a Function([Bind("$")]) - peel it here instead.
      case peel_naked_case(path, node, []) {
        Ok(arms) ->
          with_fallback(path, node, Ok(naked_case_editor(render, path, arms)))
        Error(Nil) -> editable_dispatch(render, path, node)
      }
  }
}

/// The Editable dispatch: the six sugared variants over morph's projection,
/// and the M0 layer for everything else.
fn editable_dispatch(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  node: ir.Node(Nil),
) -> Cell {
  case editable_of(node) {
    e.Block(assigns, then, _) ->
      with_fallback(path, node, block_editor(render, path, node, assigns, then))
    e.Function(patterns, body) ->
      with_fallback(
        path,
        node,
        function_editor(render, path, node, patterns, body),
      )
    e.Call(func, args) ->
      with_fallback(path, node, call_editor(render, path, node, func, args))
    e.Record(fields, rest) ->
      with_fallback(path, node, record_editor(render, path, node, fields, rest))
    e.List(items, tail) ->
      with_fallback(path, node, list_editor(render, path, node, items, tail))
    e.Case(top, matches, otherwise) ->
      with_fallback(
        path,
        node,
        case_editor(render, path, node, top, matches, otherwise),
      )
    // Leaves and anything else the sugar layer does not cover: the M0
    // dispatch (which is itself total).
    _ -> cell.editor_at(path, node)
  }
}

/// Peel a method-call chain: Apply^n(Select(label), receiver) applied to the
/// args. The receiver is the head layer's argument (child [1]); each
/// recursion PREPENDS its arg, so the accumulator already reads in
/// application order - `list.filter(is_core, team)` curries
/// Apply(Apply(Apply(Select, list), is_core), team), and the walk collects
/// team then is_core, leaving [is_core, team]: first-applied arg first.
/// (Reversing here was LR10's first diff: it rendered the args in the wrong
/// order, and the reparsed IR differed from the snapshot.) Error for
/// anything not headed by a Select - a plain call chain
/// (`describe(True({}))`, `!builtin(x)`) stays on the Editable dispatch.
fn peel_method(
  path: List(Int),
  node: ir.Node(Nil),
  args: List(#(List(Int), ir.Node(Nil))),
) -> Result(
  #(String, List(Int), ir.Node(Nil), List(#(List(Int), ir.Node(Nil)))),
  Nil,
) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(#(ir.Select(label), _), recv_node) ->
      Ok(#(label, descend(path, 1), recv_node, args))
    ir.Apply(func_node, arg_node) ->
      peel_method(descend(path, 0), func_node, [
        #(descend(path, 1), arg_node),
        ..args
      ])
    _ -> Error(Nil)
  }
}

/// `receiver.label` or `receiver.label(arg, ...)`: the receiver keeps its own
/// lens (a variable stays editable at its IR path); the label is text - the
/// receiver's field name is not a renameable label here (LR7's label lenses
/// are binders, params, record fields and case tags).
fn method_editor(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  label: String,
  recv_path: List(Int),
  recv_node: ir.Node(Nil),
  arg_entries: List(#(List(Int), ir.Node(Nil))),
) -> Cell {
  let recv_cell = render(recv_path, recv_node)
  case arg_entries {
    [] -> cell.Collection([recv_cell, const_cell("." <> label)])
    _ ->
      cell.Collection(list.append(
        [recv_cell, const_cell("." <> label <> "(")],
        list.append(
          join_cells(
            list.map(arg_entries, fn(entry) {
              let #(arg_path, arg_node) = entry
              render(arg_path, arg_node)
            }),
            ", ",
          ),
          [const_cell(")")],
        ),
      ))
  }
}

/// The construct-level commit channel (design decision, point 3): rebuild the
/// IR for `edited` with `to_annotated` and replace the construct's IR subtree
/// at `root`. MUST NOT be used on a destructuring construct (finding F1: the
/// base renames to `$`). Structural sugar edits use it; the test suite proves
/// the gathered form is a true projection with it.
pub fn commit(
  doc: ir.Node(Nil),
  root: List(Int),
  edited: e.Expression,
) -> Result(ir.Node(Nil), document.EditError) {
  // to_annotated carries the rev path as its meta; the document's meta is
  // Nil (ir.clear_annotation is the trunk's own meta-erasure).
  let rebuilt = e.to_annotated(edited, [])
  document.replace_at(doc, root, ir.clear_annotation(rebuilt))
}

// ---------------------------------------------------------------------------
// Chain helpers (L2.2): the peeled shapes the notations render, with IR
// paths. They are the sugar editors' own peels, exposed so a notation renders
// the SAME chain the sugar layer would - one peel, two consumers.
// ---------------------------------------------------------------------------

/// A record chain in display order (lattice.md, canonical-inverse rule):
/// fields in `Record.fields` order (source order - `gather_extends` peels
/// outside-in and reverses), each with its Extend marker path (the node the
/// label lens renames, LR7), value node and IR value path. The first field is
/// the OUTERMOST layer of the IR chain (`to_annotated`'s fold_right shape).
/// Error for anything but a plain record chain - a spread base is a recorded
/// fallback boundary.
pub fn record_chain(
  path: List(Int),
  node: ir.Node(Nil),
) -> Result(List(#(String, List(Int), ir.Node(Nil), List(Int))), Nil) {
  case editable_of(node) {
    e.Record(fields, None) -> {
      case peel_record(path, node, fields, []) {
        Ok(#(value_entries, _tail_node)) -> {
          Ok(
            list.map2(fields, value_entries, fn(field, value) {
              let #(label, _value) = field
              let #(value_path, marker_path, value_node) = value
              #(label, marker_path, value_node, value_path)
            }),
          )
        }
        Error(Nil) -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

/// A list chain: items with their IR paths. Error for a spread tail (a
/// recorded fallback boundary) or anything but a plain list chain.
pub fn list_chain(
  path: List(Int),
  node: ir.Node(Nil),
) -> Result(List(#(ir.Node(Nil), List(Int))), Nil) {
  case editable_of(node) {
    e.List(items, None) -> {
      case peel_cons(path, node, items, []) {
        Ok(#(item_nodes, tail_node, _tail_path)) -> {
          case tail_node {
            #(ir.Tail, _) -> {
              Ok(
                list.map(item_nodes, fn(item) {
                  let #(item_path, item_node) = item
                  #(item_node, item_path)
                }),
              )
            }
            _ -> Error(Nil)
          }
        }
        Error(Nil) -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

/// A case chain: the scrutinee node and path, the branches in display order
/// (label, Case marker path - the node the tag lens renames, LR7 -, branch
/// node, branch path), and the optional otherwise (node, path). Error for
/// anything but a plain case chain.
pub fn case_chain(
  path: List(Int),
  node: ir.Node(Nil),
) -> Result(
  #(
    ir.Node(Nil),
    List(Int),
    List(#(String, List(Int), ir.Node(Nil), List(Int))),
    Option(#(ir.Node(Nil), List(Int))),
  ),
  Nil,
) {
  let #(exp, _meta) = node
  case exp {
    // The outermost Apply wraps the match chain with the scrutinee (the
    // shape case_editor matches).
    ir.Apply(chain, top_node) -> {
      case editable_of(node) {
        e.Case(_top, matches, otherwise) -> {
          case peel_case(descend(path, 0), chain, matches, []) {
            Ok(#(branch_nodes, other_node, other_path)) -> {
              case otherwise, other_node {
                None, #(ir.NoCases, _) -> {
                  Ok(#(
                    top_node,
                    descend(path, 1),
                    branches(matches, branch_nodes),
                    None,
                  ))
                }
                Some(_), #(ir.NoCases, _) -> Error(Nil)
                None, _ -> Error(Nil)
                Some(_), _ -> {
                  Ok(#(
                    top_node,
                    descend(path, 1),
                    branches(matches, branch_nodes),
                    Some(#(other_node, other_path)),
                  ))
                }
              }
            }
            Error(Nil) -> Error(Nil)
          }
        }
        _ -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

fn branches(
  matches: List(#(String, e.Expression)),
  branch_nodes: List(#(List(Int), List(Int), ir.Node(Nil))),
) -> List(#(String, List(Int), ir.Node(Nil), List(Int))) {
  list.map2(matches, branch_nodes, fn(match, branch) {
    let #(label, _value) = match
    let #(branch_path, marker_path, branch_node) = branch
    #(label, marker_path, branch_node, branch_path)
  })
}

fn with_fallback(
  path: List(Int),
  node: ir.Node(Nil),
  sugared: Result(Cell, Nil),
) -> Cell {
  case sugared {
    Ok(built) -> built
    Error(Nil) -> cell.editor_at(path, node)
  }
}

fn editable_of(node: ir.Node(Nil)) -> e.Expression {
  e.from_annotated(node)
}

fn descend(path: List(Int), index: Int) -> List(Int) {
  list.append(path, [index])
}

// The path after `times` [1] steps (one per consumed let / chain layer).
fn steps(path: List(Int), times: Int) -> List(Int) {
  case times {
    0 -> path
    _ -> steps(list.append(path, [1]), times - 1)
  }
}

// The path after `times` [0] steps (the child-0 spine: lambda bodies, apply
// function sides).
fn zeros(path: List(Int), times: Int) -> List(Int) {
  case times {
    0 -> path
    _ -> zeros(list.append(path, [0]), times - 1)
  }
}

fn const_cell(text: String) -> Cell {
  cell.Constant(text)
}

fn join_cells(cells: List(Cell), sep: String) -> List(Cell) {
  case cells {
    [] -> []
    [_] -> cells
    [first, ..rest] ->
      list.append([first, const_cell(sep)], join_cells(rest, sep))
  }
}

// ---------------------------------------------------------------------------
// Block: a flat block of assignments (the gathered let chain).
// ---------------------------------------------------------------------------

fn block_editor(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  node: ir.Node(Nil),
  assigns: List(#(e.Pattern, e.Expression)),
  _then: e.Expression,
) -> Result(Cell, Nil) {
  case walk_block(render, path, node, assigns, []) {
    Ok(#(rows, tail_node, tail_path)) ->
      Ok(cell.Collection(list.append(rows, [render(tail_path, tail_node)])))
    Error(Nil) -> Error(Nil)
  }
}

fn walk_block(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  node: ir.Node(Nil),
  assigns: List(#(e.Pattern, e.Expression)),
  acc: List(Cell),
) -> Result(#(List(Cell), ir.Node(Nil), List(Int)), Nil) {
  case assigns {
    [] -> Ok(#(list.reverse(acc), node, path))
    [assign, ..rest] ->
      case consume_assign(render, path, node, assign) {
        Ok(#(next_node, consumed, row)) ->
          walk_block(render, steps(path, consumed), next_node, rest, [
            row,
            ..acc
          ])
        Error(Nil) -> Error(Nil)
      }
  }
}

// Consume the IR let(s) behind one Editable assignment. Returns the next IR
// node, how many lets were consumed (one [1] step each from the assignment's
// path), and the row cell.
fn consume_assign(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  node: ir.Node(Nil),
  assign: #(e.Pattern, e.Expression),
) -> Result(#(ir.Node(Nil), Int, Cell), Nil) {
  let #(pattern, _value) = assign
  let #(exp, _meta) = node
  case exp {
    ir.Let(label, definition, body) ->
      case pattern {
        // A Bind assignment consumes exactly the current let; the label must
        // match (gather_assignments binds the let's own name).
        e.Bind(name) ->
          case name == label {
            False -> Error(Nil)
            True ->
              Ok(#(
                body,
                1,
                assign_row(
                  render,
                  [
                    const_cell("let "),
                    // The binder is a label cell (LR7): the lens path is the
                    // let node itself, and the rename rebuilds it.
                    cell.Property(cell.Lens(
                      path: path,
                      kind: cell.LabelKind,
                      current: name,
                    )),
                    const_cell(" = "),
                  ],
                  path,
                  definition,
                ),
              ))
          }
        // A Destructure assignment maps its value to the base let's
        // definition and consumes the base let plus the field lets. LR10:
        // the fused `let {f} = value` form parses back to a `$` base
        // binder, so it is faithful only when the IR's base binder IS `$`
        // (what destructuring desugars to). A named base renders as the
        // separate lets it is - `let person = ...` then
        // `let name = person.name` - because the fused form drops the base
        // name and rewrites every binder to its field name (large/02_record
        // binds v0..v199 to fields f0..f199).
        e.Destructure(_) ->
          case label {
            "$" -> consume_destructure(render, path, label, definition, body)
            _ -> consume_field_chain(render, path, label, definition, body)
          }
      }
    _ -> Error(Nil)
  }
}

fn assign_row(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  prefix: List(Cell),
  path: List(Int),
  value: ir.Node(Nil),
) -> Cell {
  cell.Collection(
    list.append(prefix, [render(descend(path, 0), value), const_cell("\n")]),
  )
}

// The fused chain: field lets whose value selects the base variable
// (the shape morph's do_gather_destructure matches). Collect the field names
// for the pattern text; the final continuation is the node the walk stops at.
fn consume_destructure(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  base_label: String,
  base_definition: ir.Node(Nil),
  body: ir.Node(Nil),
) -> Result(#(ir.Node(Nil), Int, Cell), Nil) {
  case walk_field_lets(descend(path, 1), base_label, body, []) {
    Ok(#(fields, final_node)) ->
      case fields {
        // A Destructure pattern is non-empty by construction; zero field
        // lets means the IR and the projection disagree.
        [] -> Error(Nil)
        [_first, ..] -> {
          let names =
            list.map(fields, fn(entry) {
              let #(name, _let_path, _let_value) = entry
              name
            })
          let pattern_text = "let {" <> join_strings(names, ", ") <> "} = "
          Ok(#(
            final_node,
            list.length(fields) + 1,
            assign_row(
              render,
              [const_cell(pattern_text)],
              path,
              base_definition,
            ),
          ))
        }
      }
    Error(Nil) -> Error(Nil)
  }
}

/// The named-base chain, UNFUSED (LR10): one row per let - the base let, then
/// each field let as `let <binder> = <base>.<field>`. The fused form cannot
/// carry this chain: `let {f} = value` parses back to a `$` base binder and
/// field-named binders, dropping the lets' own names. Same walk, same stop
/// rule, same consumed count as the fused form - the row cells differ, the
/// lockstep with morph's assignment list does not.
fn consume_field_chain(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  base_label: String,
  base_definition: ir.Node(Nil),
  body: ir.Node(Nil),
) -> Result(#(ir.Node(Nil), Int, Cell), Nil) {
  case walk_field_lets(descend(path, 1), base_label, body, []) {
    Ok(#(fields, final_node)) ->
      case fields {
        // A Destructure pattern is non-empty by construction; zero field
        // lets means the IR and the projection disagree.
        [] -> Error(Nil)
        [_first, ..] -> {
          let base_row =
            assign_row(
              render,
              [
                const_cell("let "),
                // The base binder is a label cell (LR7), exactly as the
                // Bind branch renders it - the fused form's pattern text was
                // a Constant; here the lets are ordinary lets again.
                cell.Property(cell.Lens(
                  path: path,
                  kind: cell.LabelKind,
                  current: base_label,
                )),
                const_cell(" = "),
              ],
              path,
              base_definition,
            )
          let field_rows =
            list.map(fields, fn(entry) {
              let #(binder, let_path, let_value) = entry
              assign_row(
                render,
                [
                  const_cell("let "),
                  cell.Property(cell.Lens(
                    path: let_path,
                    kind: cell.LabelKind,
                    current: binder,
                  )),
                  const_cell(" = "),
                ],
                let_path,
                let_value,
              )
            })
          Ok(#(
            final_node,
            list.length(fields) + 1,
            cell.Collection(list.append([base_row], field_rows)),
          ))
        }
      }
    Error(Nil) -> Error(Nil)
  }
}

/// Walk the field lets of a destructuring base: each let whose value is a
/// field access on the base variable. Collects the let's own binder, its IR
/// path and its value node - the fused form needs the binder as pattern text,
/// the unfused form needs all three (the binder may differ from the field:
/// `let v0 = big.f0`). The walk stops at the first non-field let - exactly
/// where morph's do_gather_destructure stops, so the consumed count stays in
/// lockstep with the assignment list.
fn walk_field_lets(
  path: List(Int),
  base_label: String,
  node: ir.Node(Nil),
  acc: List(#(String, List(Int), ir.Node(Nil))),
) -> Result(#(List(#(String, List(Int), ir.Node(Nil))), ir.Node(Nil)), Nil) {
  let #(exp, _meta) = node
  case exp {
    ir.Let(label, let_value, body) ->
      case let_value {
        // Select(field)(Variable(base_label)) - a field access on the base.
        #(ir.Apply(#(ir.Select(_field), _), #(ir.Variable(v), _)), _) ->
          case v == base_label {
            False -> Ok(#(list.reverse(acc), node))
            True ->
              walk_field_lets(descend(path, 1), base_label, body, [
                #(label, path, let_value),
                ..acc
              ])
          }
        // The fused chain ENDS here: this let is not a field access on the
        // base. Stop - the walk continues with this node, exactly where
        // morph's do_gather_destructure stops. Erroring here sank the whole
        // block to the M0 dispatch whenever a destructuring let was followed
        // by an ordinary one (the realistic corpus: `let {list} = import ...`
        // then `let team = ...`).
        _ -> Ok(#(list.reverse(acc), node))
      }
    _ -> Ok(#(list.reverse(acc), node))
  }
}

fn join_strings(items: List(String), sep: String) -> String {
  case items {
    [] -> ""
    [last] -> last
    [first, ..rest] -> first <> sep <> join_strings(rest, sep)
  }
}

// ---------------------------------------------------------------------------
// Function: fn(params) -> body (the gathered curried lambda chain).
// ---------------------------------------------------------------------------

fn function_editor(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  node: ir.Node(Nil),
  patterns: List(e.Pattern),
  _body: e.Expression,
) -> Result(Cell, Nil) {
  case list.all(patterns, is_bind) {
    False -> Error(Nil)
    True ->
      case peel_lambdas(path, node, patterns, []) {
        Ok(#(param_paths, final_node)) -> {
          let k = list.length(patterns)
          let param_cells =
            list.map2(patterns, param_paths, fn(pattern, param_path) {
              case pattern {
                e.Bind(name) ->
                  // The parameter is a label cell (LR7): the lens path is the
                  // lambda node carrying it, and the rename rebuilds it.
                  cell.Property(cell.Lens(
                    path: param_path,
                    kind: cell.LabelKind,
                    current: name,
                  ))
                e.Destructure(_) -> const_cell("?")
              }
            })
          // The language's lambda syntax: `(x, y) -> { body }` - the parser
          // requires `{` after `->` (LR10's round trip measured it: `fn(x) ->`
          // and a bare `-> x` are both refused). The body is the rendered
          // cell, so a multi-statement block renders newline-separated
          // inside the braces, exactly as the corpus writes them.
          Ok(
            cell.Collection(list.append(
              [const_cell("(")],
              list.append(
                join_cells(param_cells, ", "),
                list.append(
                  [const_cell(") -> { ")],
                  list.append([render(zeros(path, k), final_node)], [
                    const_cell(" }"),
                  ]),
                ),
              ),
            )),
          )
        }
        Error(Nil) -> Error(Nil)
      }
  }
}

fn is_bind(pattern: e.Pattern) -> Bool {
  case pattern {
    e.Bind(_) -> True
    e.Destructure(_) -> False
  }
}

fn peel_lambdas(
  path: List(Int),
  node: ir.Node(Nil),
  patterns: List(e.Pattern),
  acc: List(List(Int)),
) -> Result(#(List(List(Int)), ir.Node(Nil)), Nil) {
  case patterns {
    [] -> Ok(#(list.reverse(acc), node))
    [e.Bind(name), ..rest] -> {
      let #(exp, _meta) = node
      case exp {
        ir.Lambda(label, body) ->
          case name == label {
            False -> Error(Nil)
            True -> peel_lambdas(descend(path, 0), body, rest, [path, ..acc])
          }
        _ -> Error(Nil)
      }
    }
    [e.Destructure(_), ..] -> Error(Nil)
  }
}

// ---------------------------------------------------------------------------
// Call: f(a, b, ...) (the gathered curried apply chain).
// ---------------------------------------------------------------------------

fn call_editor(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  node: ir.Node(Nil),
  _func: e.Expression,
  args: List(e.Expression),
) -> Result(Cell, Nil) {
  let n = list.length(args)
  case peel_call(path, node, n, []) {
    Ok(#(func_node, arg_nodes)) -> {
      let arg_cells = build_arg_cells(render, path, arg_nodes, n, 0, [])
      Ok(
        cell.Collection(list.append(
          [render(zeros(path, n), func_node), const_cell("(")],
          list.append(join_cells(arg_cells, ", "), [const_cell(")")]),
        )),
      )
    }
    Error(Nil) -> Error(Nil)
  }
}

// The argument cells in source order: args[i] sits at [0^(n-1-i), 1].
fn build_arg_cells(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  nodes: List(ir.Node(Nil)),
  n: Int,
  i: Int,
  acc: List(Cell),
) -> List(Cell) {
  case nodes {
    [] -> list.reverse(acc)
    [node, ..rest] -> {
      let cell = render(list.append(zeros(path, n - 1 - i), [1]), node)
      build_arg_cells(render, path, rest, n, i + 1, [cell, ..acc])
    }
  }
}

// Peel n Apply layers down the child-0 spine, collecting the argument nodes
// in source order: peeling runs outside-in, and each argument is prepended,
// so the accumulator is already innermost-first (the Editable order).
fn peel_call(
  path: List(Int),
  node: ir.Node(Nil),
  n: Int,
  acc: List(ir.Node(Nil)),
) -> Result(#(ir.Node(Nil), List(ir.Node(Nil))), Nil) {
  case n {
    0 -> Ok(#(node, acc))
    _ -> {
      let #(exp, _meta) = node
      case exp {
        ir.Apply(func, argument) ->
          peel_call(descend(path, 0), func, n - 1, [argument, ..acc])
        _ -> Error(Nil)
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Record: {label: value, ...} (the gathered Extend chain).
// ---------------------------------------------------------------------------

fn record_editor(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  node: ir.Node(Nil),
  fields: List(#(String, e.Expression)),
  rest: Option(e.Expression),
) -> Result(Cell, Nil) {
  // A spread base (`{field: value, ..base}`, LR10): the chain is Overwrite
  // markers over a base expression instead of Extend markers over Empty.
  case rest {
    Some(_) ->
      case peel_overwrite(path, node, fields, []) {
        Ok(#(value_entries, base_node, base_path)) ->
          Ok(
            cell.Collection(list.append(
              [const_cell("{")],
              list.append(
                join_cells(record_rows(render, fields, value_entries), ", "),
                list.append([const_cell(", .."), render(base_path, base_node)], [
                  const_cell("}"),
                ]),
              ),
            )),
          )
        Error(Nil) -> Error(Nil)
      }
    None ->
      case peel_record(path, node, fields, []) {
        Ok(#(value_entries, _tail_node)) ->
          Ok(
            cell.Collection(list.append(
              [const_cell("{")],
              list.append(
                join_cells(record_rows(render, fields, value_entries), ", "),
                [const_cell("}")],
              ),
            )),
          )
        Error(Nil) -> Error(Nil)
      }
  }
}

/// The field rows of a record chain: label (a label cell, LR7 - the lens
/// path is the marker the rename rebuilds, and the rendering text is
/// unchanged) then value.
fn record_rows(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  fields: List(#(String, e.Expression)),
  value_entries: List(#(List(Int), List(Int), ir.Node(Nil))),
) -> List(Cell) {
  list.map2(fields, value_entries, fn(field, value) {
    let #(label, _value) = field
    let #(value_path, marker_path, value_node) = value
    cell.Collection([
      cell.Property(cell.Lens(
        path: marker_path,
        kind: cell.LabelKind,
        current: label,
      )),
      const_cell(": "),
      render(value_path, value_node),
    ])
  })
}

// Peel the Extend chain: each layer is Apply(Apply(Extend(label), value),
// acc). The value of field i sits at C_i_path + [0, 1] and the Extend marker
// - the node a label rename rebuilds (LR7) - at C_i_path + [0, 0]; the chain
// descends with [1]. The final node is the record's empty base (rest = None).
fn peel_record(
  path: List(Int),
  node: ir.Node(Nil),
  fields: List(#(String, e.Expression)),
  acc: List(#(List(Int), List(Int), ir.Node(Nil))),
) -> Result(#(List(#(List(Int), List(Int), ir.Node(Nil))), ir.Node(Nil)), Nil) {
  case fields {
    [] -> Ok(#(list.reverse(acc), node))
    [first, ..rest] -> {
      let #(label, _value) = first
      let #(exp, _meta) = node
      case exp {
        ir.Apply(func, argument) ->
          case func {
            #(ir.Apply(#(ir.Extend(field), _), value), _) ->
              case field == label {
                False -> Error(Nil)
                True ->
                  peel_record(steps(path, 1), argument, rest, [
                    #(
                      list.append(descend(path, 0), [1]),
                      list.append(descend(path, 0), [0]),
                      value,
                    ),
                    ..acc
                  ])
              }
            _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    }
  }
}

/// Peel an Overwrite chain (`{f: v, ..base}` - LR10): each layer is
/// Apply(Apply(Overwrite(label), value), acc) and the chain ends at the base
/// expression, whose node and path are returned. Same path arithmetic as
/// peel_record: value at path+[0,1], marker at path+[0,0], chain descends
/// with [1].
fn peel_overwrite(
  path: List(Int),
  node: ir.Node(Nil),
  fields: List(#(String, e.Expression)),
  acc: List(#(List(Int), List(Int), ir.Node(Nil))),
) -> Result(
  #(List(#(List(Int), List(Int), ir.Node(Nil))), ir.Node(Nil), List(Int)),
  Nil,
) {
  case fields {
    [] -> Ok(#(list.reverse(acc), node, path))
    [first, ..rest] -> {
      let #(label, _value) = first
      let #(exp, _meta) = node
      case exp {
        ir.Apply(func, argument) ->
          case func {
            #(ir.Apply(#(ir.Overwrite(field), _), value), _) ->
              case field == label {
                False -> Error(Nil)
                True ->
                  peel_overwrite(steps(path, 1), argument, rest, [
                    #(
                      list.append(descend(path, 0), [1]),
                      list.append(descend(path, 0), [0]),
                      value,
                    ),
                    ..acc
                  ])
              }
            _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    }
  }
}

// ---------------------------------------------------------------------------
// List: [a, b, ...] (the gathered Cons chain).
// ---------------------------------------------------------------------------

fn list_editor(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  node: ir.Node(Nil),
  items: List(e.Expression),
  tail: Option(e.Expression),
) -> Result(Cell, Nil) {
  // A spread tail (`[item, ..rest]`, LR10): the chain ends at the tail
  // expression instead of the bare Tail node. A spread with NO items is
  // refused by the parser (`[..xs]` does not parse), so it stays an Error -
  // M0 fallback.
  case tail, items {
    Some(_), [] -> Error(Nil)
    _, _ ->
      case peel_cons(path, node, items, []) {
        Ok(#(item_nodes, tail_node, tail_path)) -> {
          let item_cells =
            list.map(item_nodes, fn(item) {
              let #(item_path, item_node) = item
              render(item_path, item_node)
            })
          // rest = None means the chain ends at the bare Tail node; Some means
          // it ends at the spread tail expression. The projection and the IR
          // must agree - either disagreement is an Error.
          case tail, tail_node {
            None, #(ir.Tail, _) ->
              Ok(
                cell.Collection(list.append(
                  [const_cell("[")],
                  list.append(join_cells(item_cells, ", "), [const_cell("]")]),
                )),
              )
            Some(_), #(ir.Tail, _) -> Error(Nil)
            Some(_), spread_node ->
              Ok(
                cell.Collection(list.append(
                  [const_cell("[")],
                  list.append(
                    join_cells(item_cells, ", "),
                    list.append(
                      [const_cell(", .."), render(tail_path, spread_node)],
                      [const_cell("]")],
                    ),
                  ),
                )),
              )
            None, _ -> Error(Nil)
          }
        }
        Error(Nil) -> Error(Nil)
      }
  }
}

// Peel the Cons chain: each layer is Apply(Apply(Cons, element), acc). The
// element of item i sits at C_i_path + [0, 1]; the chain descends with [1].
fn peel_cons(
  path: List(Int),
  node: ir.Node(Nil),
  items: List(e.Expression),
  acc: List(#(List(Int), ir.Node(Nil))),
) -> Result(#(List(#(List(Int), ir.Node(Nil))), ir.Node(Nil), List(Int)), Nil) {
  case items {
    [] -> Ok(#(list.reverse(acc), node, path))
    [_, ..rest] -> {
      let #(exp, _meta) = node
      case exp {
        ir.Apply(func, argument) ->
          case func {
            #(ir.Apply(#(ir.Cons, _), element), _) ->
              peel_cons(steps(path, 1), argument, rest, [
                #(list.append(descend(path, 0), [1]), element),
                ..acc
              ])
            _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Case: match top { label -> branch; ... } (the gathered Case chain).
// ---------------------------------------------------------------------------

fn case_editor(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  node: ir.Node(Nil),
  _top: e.Expression,
  matches: List(#(String, e.Expression)),
  otherwise: Option(e.Expression),
) -> Result(Cell, Nil) {
  let #(exp, _meta) = node
  case exp {
    // The outermost Apply wraps the match chain with the scrutinee.
    ir.Apply(chain, top_node) ->
      case peel_case(descend(path, 0), chain, matches, []) {
        Ok(#(branch_nodes, other_node, other_path)) ->
          // otherwise = None means the chain ends at the bare NoCases node.
          case otherwise, other_node {
            None, #(ir.NoCases, _) ->
              build_case(render, path, top_node, matches, branch_nodes, [])
            Some(_), #(ir.NoCases, _) -> Error(Nil)
            None, _ -> Error(Nil)
            Some(_), _ ->
              build_case(
                render,
                path,
                top_node,
                matches,
                branch_nodes,
                otherwise_row(render, other_path, other_node),
              )
          }
        Error(Nil) -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

fn build_case(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  path: List(Int),
  top_node: ir.Node(Nil),
  matches: List(#(String, e.Expression)),
  branch_nodes: List(#(List(Int), List(Int), ir.Node(Nil))),
  otherwise_cells: List(Cell),
) -> Result(Cell, Nil) {
  let row_cells =
    list.map2(matches, branch_nodes, fn(match, branch) {
      let #(label, _value) = match
      let #(branch_path, marker_path, branch_node) = branch
      arm_row(render, label, marker_path, branch_path, branch_node)
    })
  Ok(
    cell.Collection(list.append(
      [
        const_cell("match "),
        render(descend(path, 1), top_node),
        const_cell(" {\n"),
      ],
      list.append(
        join_cells(row_cells, "\n"),
        list.append(otherwise_cells, [const_cell("\n}")]),
      ),
    )),
  )
}

/// One match arm. The language's arm syntax (LR10 measured the parser on it):
/// `Tag(params) -> { body }` - a bare tag is refused, the body must be braced,
/// and arms are newline-separated. A branch that IS a lambda chain renders in
/// that form, its binder staying a label cell (LR7): the lens path is the
/// lambda carrying it. A non-lambda branch (a hand-built shape the parser
/// cannot produce) keeps the old `Tag -> value` form.
fn arm_row(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  label: String,
  marker_path: List(Int),
  branch_path: List(Int),
  branch_node: ir.Node(Nil),
) -> Cell {
  // The tag is a label cell (LR7): the lens path is the Case marker the
  // rename rebuilds.
  let tag_cell =
    cell.Property(cell.Lens(
      path: marker_path,
      kind: cell.LabelKind,
      current: label,
    ))
  case peel_branch_lambdas(branch_path, branch_node, []) {
    Ok(#(params, body_path, body_node)) ->
      case params {
        // The branch is a lambda chain: `Tag(params) -> { body }`.
        [_first, ..] ->
          cell.Collection(list.append(
            [tag_cell, const_cell("(")],
            list.append(
              join_cells(
                list.map(params, fn(entry) {
                  let #(param_path, param_name) = entry
                  cell.Property(cell.Lens(
                    path: param_path,
                    kind: cell.LabelKind,
                    current: param_name,
                  ))
                }),
                ", ",
              ),
              list.append(
                [const_cell(") -> { ")],
                list.append([render(body_path, body_node)], [const_cell(" }")]),
              ),
            ),
          ))
        // No params peeled: not a lambda - the old form.
        [] ->
          cell.Collection([
            tag_cell,
            const_cell(" -> "),
            render(branch_path, branch_node),
          ])
      }
    Error(Nil) ->
      cell.Collection([
        tag_cell,
        const_cell(" -> "),
        render(branch_path, branch_node),
      ])
  }
}

/// The default arm. The language writes `| (param) -> { body }` - LR10
/// measured the parser on it: `; otherwise` is not syntax, and the arm is a
/// newline-separated match clause like the rest. The binder keeps its label
/// lens at the arm's lambda (the rename rebuilds it); a non-lambda otherwise
/// renders as written.
fn otherwise_row(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  other_path: List(Int),
  other_node: ir.Node(Nil),
) -> List(Cell) {
  case peel_branch_lambdas(other_path, other_node, []) {
    Ok(#(params, body_path, body_node)) ->
      case params {
        [_first, ..] ->
          list.append(
            [const_cell("\n| (")],
            list.append(
              join_cells(
                list.map(params, fn(entry) {
                  let #(param_path, param_name) = entry
                  cell.Property(cell.Lens(
                    path: param_path,
                    kind: cell.LabelKind,
                    current: param_name,
                  ))
                }),
                ", ",
              ),
              list.append(
                [const_cell(") -> { "), render(body_path, body_node)],
                [const_cell(" }")],
              ),
            ),
          )
        [] -> [const_cell("\n| "), render(other_path, other_node)]
      }
    Error(Nil) -> [const_cell("\n| "), render(other_path, other_node)]
  }
}

/// Peel a branch's curried lambda chain: the (path, name) of each parameter
/// and the body node with its path. The body is the first non-lambda child.
fn peel_branch_lambdas(
  path: List(Int),
  node: ir.Node(Nil),
  acc: List(#(List(Int), String)),
) -> Result(#(List(#(List(Int), String)), List(Int), ir.Node(Nil)), Nil) {
  let #(exp, _meta) = node
  case exp {
    ir.Lambda(label, body) ->
      peel_branch_lambdas(descend(path, 0), body, [#(path, label), ..acc])
    _ -> Ok(#(list.reverse(acc), path, node))
  }
}

/// Peel a scrutinee-less case chain (LR10): each layer is
/// Apply(Apply(Case(label), branch), rest) - an arm with no scrutinee to
/// match against - and the chain ends at the bare NoCases node. The branch
/// of arm i sits at C_i_path + [0, 1] and the Case marker - the node a tag
/// rename rebuilds (LR7) - at C_i_path + [0, 0]; the chain descends with
/// [1]. Error for anything else: a case WITH a scrutinee has the
/// Apply(chain, top) shape case_editor owns, and a chain that does not end
/// at NoCases (a naked otherwise) is a recorded M0 boundary.
fn peel_naked_case(
  path: List(Int),
  node: ir.Node(Nil),
  acc: List(#(String, List(Int), List(Int), ir.Node(Nil))),
) -> Result(List(#(String, List(Int), List(Int), ir.Node(Nil))), Nil) {
  let #(exp, _meta) = node
  case exp {
    ir.Apply(func, rest_node) ->
      case func {
        #(ir.Apply(#(ir.Case(label), _), branch_node), _) -> {
          let arm = #(
            label,
            list.append(descend(path, 0), [0]),
            list.append(descend(path, 0), [1]),
            branch_node,
          )
          case rest_node {
            // The LAST arm's rest is the bare NoCases node - collect the
            // current arm too (recursion alone would drop it).
            #(ir.NoCases, _) -> Ok(list.reverse([arm, ..acc]))
            _ -> peel_naked_case(descend(path, 1), rest_node, [arm, ..acc])
          }
        }
        _ -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// `match { Tag(params) -> { body } }` - the scrutinee-less form (LR10): the
/// arms render exactly as case_editor's, minus the scrutinee between
/// `match ` and ` {`. The source of medium/09_function_match is this form,
/// and the parser accepts it (probe-verified 2026-12-16).
fn naked_case_editor(
  render: fn(List(Int), ir.Node(Nil)) -> Cell,
  _path: List(Int),
  arms: List(#(String, List(Int), List(Int), ir.Node(Nil))),
) -> Cell {
  let row_cells =
    list.map(arms, fn(arm) {
      let #(label, marker_path, branch_path, branch_node) = arm
      arm_row(render, label, marker_path, branch_path, branch_node)
    })
  cell.Collection(list.append(
    [const_cell("match {\n")],
    list.append(join_cells(row_cells, "\n"), [const_cell("\n}")]),
  ))
}

// Peel the match chain: each layer is Apply(Apply(Case(label), branch), acc).
// The branch of match i sits at C_i_path + [0, 1] and the Case marker - the
// node a tag rename rebuilds (LR7) - at C_i_path + [0, 0]; the chain descends
// with [1]. The final node is the otherwise value (or the bare NoCases node).
fn peel_case(
  path: List(Int),
  node: ir.Node(Nil),
  matches: List(#(String, e.Expression)),
  acc: List(#(List(Int), List(Int), ir.Node(Nil))),
) -> Result(
  #(List(#(List(Int), List(Int), ir.Node(Nil))), ir.Node(Nil), List(Int)),
  Nil,
) {
  case matches {
    [] -> Ok(#(list.reverse(acc), node, path))
    [first, ..rest] -> {
      let #(label, _value) = first
      let #(exp, _meta) = node
      case exp {
        ir.Apply(func, argument) ->
          case func {
            #(ir.Apply(#(ir.Case(match_label), _), branch), _) ->
              case match_label == label {
                False -> Error(Nil)
                True ->
                  peel_case(steps(path, 1), argument, rest, [
                    #(
                      list.append(descend(path, 0), [1]),
                      list.append(descend(path, 0), [0]),
                      branch,
                    ),
                    ..acc
                  ])
              }
            _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    }
  }
}
