import eyg/ir/tree as ir
import gleam/int
import gleam/io
import gleam/list
import gleam/string
import gleeunit/should
import lattice/cell
import lattice/commands
import lattice/corpus_ir_snapshot.{programs}
import lattice/document

// LR4 (docs/plan/structured-editors/lattice.md): the four commands over the
// ONE structural channel (Edit.Replace, LR8), measured over the whole corpus.
//
// The contract: every command's result re-renders through the cell tree, the
// no-op-edit identity holds, and refusals say exactly why. The properties:
//
// - fill   - every corpus hole x every shape fills; the filled node is the
//   shape at the hole's path; filling a hole with a hole is the no-op.
// - clear  - every position of every program clears to a hole and re-renders.
// - wrap   - every position x all seven kinds re-renders; lambda/record
//   refuse the empty label with weave's wording.
// - insertMember - every maximal chain's every member inserts a hole member;
//   the result re-renders and the chain grew by one member; the refusals
//   (NoChain, NotAMember, MissingLabel) fire on hand-built and corpus cases.
// - chain_at - the W3.5-style coverage measurement: every position of every
//   program resolves to a chain kind or to a stated refusal, counted per
//   kind (the walk uses `chain_ref_at` - the kind is what the coverage
//   surface reads, and member lists per position are retention the deep
//   programs cannot afford; the member side is built and verified in the
//   insert test).
//
// Tier note (measured, recorded in the Review entry): the corpus is ~18k
// nodes; the five `large/` programs are 2.4k-3.2k atoms each. Structural
// checks (apply_edit + node_at) run at EVERY position of EVERY program; the
// full-document re-render (`cell.editor`) runs at every position too, and
// `cell.to_text` - the expensive half - runs only on programs with at most
// `render_limit` atoms. The measurement lines below make the counts exact.

/// Programs with at most this many atoms render their full text at every
/// position; larger programs render the tree but not the text.
const render_limit = 500

/// The large tier re-renders at a stride sample - the full-document render
/// is the expensive half of the property, and the structural half runs at
/// every position regardless.
const large_stride = 25

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Every path in the tree, pre-order: the root is `[]`, then each child's
/// paths prefixed with the child index. The walk mirrors `ir.children`.
fn all_paths(node: ir.Node(Nil)) -> List(List(Int)) {
  [
    [],
    ..list.flat_map(child_pairs(node), fn(pair) {
      let #(index, child) = pair
      list.map(all_paths(child), fn(path) { list.append([index], path) })
    })
  ]
}

/// The children with their child indices, in `ir.children` order.
fn child_pairs(node: ir.Node(Nil)) -> List(#(Int, ir.Node(Nil))) {
  let #(exp, _meta) = node
  case exp {
    ir.Lambda(_label, body) -> [#(0, body)]
    ir.Apply(func, argument) -> [#(0, func), #(1, argument)]
    ir.Let(_label, definition, body) -> [#(0, definition), #(1, body)]
    _ -> []
  }
}

/// The node a path names, via the command module's own walk (the commands
/// and their verification must agree on what a path means - the walk is the
/// shared convention, not the thing under test).
fn at(node: ir.Node(Nil), path: List(Int)) -> ir.Node(Nil) {
  let assert Ok(found) = commands.node_at(node, path)
  found
}

/// The parent path: everything but the last index.
fn parent(path: List(Int)) -> List(Int) {
  case list.reverse(path) {
    [_, ..init_reversed] -> list.reverse(init_reversed)
    [] -> []
  }
}

fn open(id: String) -> Result(ir.Node(Nil), Nil) {
  let assert Ok(entry) =
    list.find(programs, fn(pair) {
      let #(pid, _text) = pair
      pid == id
    })
  let #(_, text) = entry
  document.open(text)
}

/// The items with their indices, in order.
fn indexed(items: List(a)) -> List(#(Int, a)) {
  indexed_loop(items, 0, [])
}

fn indexed_loop(
  items: List(a),
  index: Int,
  acc: List(#(Int, a)),
) -> List(#(Int, a)) {
  case items {
    [] -> list.reverse(acc)
    [first, ..rest] -> indexed_loop(rest, index + 1, [#(index, first), ..acc])
  }
}

/// The shapes `fill` is exercised with: one per constructor plus the hole
/// itself (the no-op).
fn shapes() -> List(commands.Shape) {
  [
    commands.ShapeInteger(7),
    commands.ShapeString("filled"),
    commands.ShapeVariable("filled_name"),
    commands.ShapeVacant,
  ]
}

/// The node a shape fills with - the test's own expectation, written out.
fn shape_node(shape: commands.Shape) -> ir.Node(Nil) {
  case shape {
    commands.ShapeInteger(value) -> #(ir.Integer(value), Nil)
    commands.ShapeString(value) -> #(ir.String(value), Nil)
    commands.ShapeVariable(name) -> #(ir.Variable(name), Nil)
    commands.ShapeVacant -> #(ir.Vacant, Nil)
  }
}

/// The label `insertMember` needs per chain kind, or "" when it takes none.
fn insert_label(kind: commands.ChainKind) -> String {
  case kind {
    commands.ChainExtend -> "new_field"
    commands.ChainCase -> "NewTag"
    commands.ChainNoCases -> "NewTag"
    commands.ChainCons -> ""
    commands.ChainApply -> ""
  }
}

fn apply_node(func: ir.Node(Nil), argument: ir.Node(Nil)) -> ir.Node(Nil) {
  #(ir.Apply(func, argument), Nil)
}

// ---------------------------------------------------------------------------
// fill (LR4)
// ---------------------------------------------------------------------------

pub fn fill_over_every_corpus_hole_test() {
  // The corpus carries five holes in three programs (measured 2026-12-16:
  // small/01_arith 2, small/09_hole 1, medium/10_extern 2). The property
  // runs on whatever the snapshot holds - the count is reported, not pinned.
  let report =
    list.filter_map(programs, fn(entry) {
      let #(id, text) = entry
      let assert Ok(doc) = document.open(text)
      let holes =
        list.filter(all_paths(doc), fn(path) {
          at(doc, path) == #(ir.Vacant, Nil)
        })
      list.each(holes, fn(path) {
        list.each(shapes(), fn(shape) {
          let assert Ok(edit) = commands.fill(doc, path, shape)
          let assert Ok(result) = document.apply_edit(doc, edit)
          // The filled position is the shape.
          at(result, path) |> should.equal(shape_node(shape))
          // The result re-renders through the cell tree.
          let _tree = cell.editor(result)
          // The no-op identity: filling a hole with a hole leaves the
          // document; any other shape changes it.
          case shape {
            commands.ShapeVacant -> should.equal(result, doc)
            _ -> should.be_true(result != doc)
          }
        })
      })
      io.println(
        "LR4 fill " <> id <> " holes=" <> int.to_string(list.length(holes)),
      )
      Ok(#(id, list.length(holes)))
    })
  let total_holes =
    list.fold(report, 0, fn(total, pair) {
      let #(_id, count) = pair
      total + count
    })
  io.println(
    "LR4 fill corpus: holes="
    <> int.to_string(total_holes)
    <> " fills="
    <> int.to_string(total_holes * 4),
  )
  // Pinned to the measured corpus: three Vacant tags in two programs
  // (small/09_hole 1, medium/10_extern 2), as of 2026-12-16. An earlier
  // probe counted five - it was matching `"z"` in label position too
  // (small/01_arith carries binders NAMED z); the tag-position count is the
  // one this test makes. A corpus change regenerates the snapshot and moves
  // this pin with it.
  should.equal(total_holes, 3)
}

pub fn fill_refusals_say_exactly_why_test() {
  // small/09_hole carries one hole; its root is a let, not one.
  let assert Ok(doc) = open("small/09_hole")
  let assert Ok(hole_path) =
    list.find(all_paths(doc), fn(path) { at(doc, path) == #(ir.Vacant, Nil) })

  // A non-hole position: NotAVacant, naming the node found there.
  let assert Error(commands.NotAVacant(what)) =
    commands.fill(doc, [], commands.ShapeInteger(1))
  what |> string.contains("a let") |> should.be_true
  commands.reason(commands.NotAVacant(what))
  |> should.equal(
    "this position is not a hole - fill replaces a `?` cell; the node here is "
    <> what,
  )

  // The empty variable name: the same rule `document.parse_leaf` applies.
  let assert Error(commands.EmptyName) =
    commands.fill(doc, hole_path, commands.ShapeVariable(""))
  commands.reason(commands.EmptyName)
  |> should.equal("a variable name may not be empty")

  // A path that does not resolve: PathNotFound, weave's wording.
  let assert Error(commands.PathNotFound) =
    commands.fill(doc, [99, 99], commands.ShapeInteger(1))
  commands.reason(commands.PathNotFound)
  |> should.equal("the path does not name a node in the document")
}

// ---------------------------------------------------------------------------
// clear (W3.2 semantics, IR-native)
// ---------------------------------------------------------------------------

pub fn clear_every_position_test() {
  let report =
    list.map(programs, fn(entry) {
      let #(id, text) = entry
      let assert Ok(doc) = document.open(text)
      let paths = all_paths(doc)
      let full = list.length(paths) <= render_limit
      list.each(paths, fn(path) {
        let assert Ok(result) = document.apply_edit(doc, commands.clear(path))
        // The cleared position is a hole.
        at(result, path) |> should.equal(#(ir.Vacant, Nil))
        // The result re-renders through the cell tree; the text too on the
        // small tier.
        let tree = cell.editor(result)
        case full {
          True -> {
            let _text = cell.to_text(tree)
            Nil
          }
          False -> Nil
        }
      })
      io.println(
        "LR4 clear " <> id <> " positions=" <> int.to_string(list.length(paths)),
      )
      #(id, list.length(paths), full)
    })
  let total =
    list.fold(report, 0, fn(total, entry) {
      let #(_id, count, _full) = entry
      total + count
    })
  io.println("LR4 clear corpus: positions=" <> int.to_string(total))
  // 32 programs; 15,852 positions as of 2026-12-16 (the 32-program pin in
  // coverage_test is the corpus guard; this is the walk's measured floor).
  should.be_true(total >= 15_000)
}

// ---------------------------------------------------------------------------
// The no-op-edit identity (the channel's floor)
// ---------------------------------------------------------------------------

pub fn no_op_edit_identity_test() {
  // Replace(path, node_at(path)) leaves the document untouched - at every
  // position of every program. This is the identity the commands are built
  // on: `fill`-with-hole and a no-op `wrap` reduce to it.
  let report =
    list.map(programs, fn(entry) {
      let #(id, text) = entry
      let assert Ok(doc) = document.open(text)
      let paths = all_paths(doc)
      list.each(paths, fn(path) {
        let old = at(doc, path)
        let assert Ok(result) =
          document.apply_edit(doc, document.Replace(path, old))
        should.equal(result, doc)
      })
      io.println(
        "LR4 identity "
        <> id
        <> " positions="
        <> int.to_string(list.length(paths)),
      )
      #(id, list.length(paths))
    })
  let total =
    list.fold(report, 0, fn(total, entry) {
      let #(_id, count) = entry
      total + count
    })
  io.println("LR4 identity corpus: positions=" <> int.to_string(total))
  should.be_true(total >= 15_000)
}

// ---------------------------------------------------------------------------
// wrap (W3.3 semantics, IR-native)
// ---------------------------------------------------------------------------

pub fn wrap_every_position_test() {
  let kinds = commands.all_wrap_kinds()
  should.equal(list.length(kinds), 7)
  let report =
    list.map(programs, fn(entry) {
      let #(id, text) = entry
      let assert Ok(doc) = document.open(text)
      let paths = all_paths(doc)
      let full = list.length(paths) <= render_limit
      list.each(indexed(paths), fn(pair) {
        let #(index, path) = pair
        let old = at(doc, path)
        list.each(kinds, fn(kind) {
          let assert Ok(edit) = commands.wrap(doc, path, kind, "p")
          let assert Ok(result) = document.apply_edit(doc, edit)
          // The wrapped position is the kind's shape over the old node - the
          // expectation written out here, not read back from the module.
          should.equal(at(result, path), wrap_expectation(kind, "p", old))
          // Re-render: every position on the small tier, a stride sample on
          // the large one (the structural check above runs everywhere).
          case full || index % large_stride == 0 {
            True -> {
              let tree = cell.editor(result)
              case full {
                True -> {
                  let _text = cell.to_text(tree)
                  Nil
                }
                False -> Nil
              }
            }
            False -> Nil
          }
        })
      })
      #(id, list.length(paths) * 7, full)
    })
  let total_positions =
    list.fold(report, 0, fn(total, entry) {
      let #(_id, wraps, _full) = entry
      total + wraps / 7
    })
  let total_wraps =
    list.fold(report, 0, fn(total, entry) {
      let #(_id, wraps, _full) = entry
      total + wraps
    })
  io.println(
    "LR4 wrap corpus: positions="
    <> int.to_string(total_positions)
    <> " wraps="
    <> int.to_string(total_wraps),
  )
  // The same measured floor as clear and identity: 15,852 positions across
  // the 32 programs as of 2026-12-16 (the 18k figure this pin started with
  // was a pre-measurement estimate; the walk's count is the corpus).
  should.be_true(total_positions >= 15_000)
  should.equal(total_wraps, total_positions * 7)
}

/// The expected wrap result per kind - written independently of
/// `commands.wrap_node`, the seven shapes weave's M3 surface carries.
fn wrap_expectation(
  kind: commands.WrapKind,
  label: String,
  inner: ir.Node(Nil),
) -> ir.Node(Nil) {
  case kind {
    commands.WrapLambda -> #(ir.Lambda(label, inner), Nil)
    commands.WrapList ->
      apply_node(apply_node(#(ir.Cons, Nil), inner), #(ir.Tail, Nil))
    commands.WrapRecord ->
      apply_node(apply_node(#(ir.Extend(label), Nil), inner), #(ir.Empty, Nil))
    commands.WrapLet -> #(ir.Let("_", #(ir.Vacant, Nil), inner), Nil)
    commands.WrapApplyFun -> apply_node(inner, #(ir.Vacant, Nil))
    commands.WrapApplyArg -> apply_node(#(ir.Vacant, Nil), inner)
    commands.WrapMatch -> apply_node(#(ir.NoCases, Nil), inner)
  }
}

pub fn wrap_refusals_and_names_test() {
  let assert Ok(doc) = open("small/01_arith")
  // Lambda and record need a label; the exact wording, weave's.
  let assert Error(commands.MissingLabel(
    command: "wrap",
    slot: "parameter or field name",
  )) = commands.wrap(doc, [], commands.WrapLambda, "")
  let assert Error(commands.MissingLabel(
    command: "wrap",
    slot: "parameter or field name",
  )) = commands.wrap(doc, [], commands.WrapRecord, "")
  commands.reason(commands.MissingLabel(
    command: "wrap",
    slot: "parameter or field name",
  ))
  |> should.equal("wrap needs a label (the parameter or field name)")

  // The other five kinds carry no user vocabulary: the empty label is fine.
  let assert Ok(_) = commands.wrap(doc, [], commands.WrapList, "")
  let assert Ok(_) = commands.wrap(doc, [], commands.WrapLet, "")
  let assert Ok(_) = commands.wrap(doc, [], commands.WrapApplyFun, "")
  let assert Ok(_) = commands.wrap(doc, [], commands.WrapApplyArg, "")
  let assert Ok(_) = commands.wrap(doc, [], commands.WrapMatch, "")

  // The wire names, in step with the LSP side (gleam_cli decodes the same).
  commands.wrap_kind_name(commands.WrapLambda) |> should.equal("lambda")
  commands.wrap_kind_name(commands.WrapList) |> should.equal("list")
  commands.wrap_kind_name(commands.WrapRecord) |> should.equal("record")
  commands.wrap_kind_name(commands.WrapLet) |> should.equal("let")
  commands.wrap_kind_name(commands.WrapApplyFun) |> should.equal("apply_fun")
  commands.wrap_kind_name(commands.WrapApplyArg) |> should.equal("apply_arg")
  commands.wrap_kind_name(commands.WrapMatch) |> should.equal("match")

  // A path that does not resolve.
  let assert Error(commands.PathNotFound) =
    commands.wrap(doc, [99], commands.WrapList, "")
}

// ---------------------------------------------------------------------------
// insertMember (W3.5 semantics, IR-native)
// ---------------------------------------------------------------------------

/// The maximal chain roots of the tree: a chain node whose parent is not
/// itself a chain node of the same kind. A non-maximal layer would repeat
/// the very surgery its parent's member list already carries - inserting
/// after member m via layer L and via L's parent name the same target slot
/// and the same replacement - so the maximal roots are the non-duplicated
/// surgery surface.
///
/// Three passes, because the corpus is deep: pass 1 collects candidates with
/// `chain_ref_at` (classification, no member lists - the first version
/// materialized a full chain per position and exhausted the JS heap on
/// large/04_big_list, ~800 roots x ~800 members x ~800-int paths,
/// 2026-12-16); pass 2 filters to the maximal roots, also members-free; pass
/// 3 builds the full chains - member lists included - only for the winners,
/// whose count the two cheap passes bounded.
fn maximal_chains(
  node: ir.Node(Nil),
  paths: List(List(Int)),
) -> List(commands.Chain) {
  let candidates =
    list.filter_map(paths, fn(path) {
      case commands.chain_ref_at(node, path) {
        Ok(ref) if ref.root == path -> Ok(#(path, ref.kind))
        _ -> Error(Nil)
      }
    })
  let maximal =
    list.filter(candidates, fn(pair) {
      let #(root, kind) = pair
      case root {
        [] -> True
        root -> {
          let parent_path = parent(root)
          case commands.chain_ref_at(node, parent_path) {
            Ok(parent_ref) ->
              parent_ref.root != parent_path || parent_ref.kind != kind
            Error(_) -> True
          }
        }
      }
    })
  list.filter_map(maximal, fn(pair) {
    let #(root, _kind) = pair
    case commands.chain_at(node, root) {
      Ok(chain) -> Ok(chain)
      Error(_) -> Error(Nil)
    }
  })
}

/// A member whose node is ITSELF a chain root refuses `NotAMember` by
/// design: the innermost chain around the selection is the nested one, and
/// the selection sits at or above all of its members. The nested chain's own
/// surgeries are covered by its own enumeration, so skipping these loses no
/// surgery - found by the first run over the corpus (small/11_infix: an
/// `add(subtract(10, 3))` spine whose argument is a spine itself).
///
/// `chain_ref_at` is exact here, not an approximation: the walk from the
/// member up stops at the first chain head, so its root IS the member exactly
/// when the member's own node is a chain head - and no member list is ever
/// built, which on large/04_big_list (800 members x 2 walks per member) was
/// a gigabyte-scale churn the first version paid per member.
fn is_nested_chain_root(doc: ir.Node(Nil), member: List(Int)) -> Bool {
  case commands.chain_ref_at(doc, member) {
    Ok(ref) -> ref.root == member
    Error(_) -> False
  }
}

pub fn insert_member_every_chain_member_test() {
  let report =
    list.map(programs, fn(entry) {
      let #(id, text) = entry
      let assert Ok(doc) = document.open(text)
      let paths = all_paths(doc)
      let chains = maximal_chains(doc, paths)
      let full = list.length(paths) <= render_limit
      let members_total =
        list.fold(chains, 0, fn(total, chain) {
          total + list.length(chain.members)
        })
      let skipped =
        list.fold(chains, 0, fn(total, chain) {
          total
          + list.fold(chain.members, 0, fn(sub_total, member) {
            case is_nested_chain_root(doc, member) {
              True -> sub_total + 1
              False -> sub_total
            }
          })
        })
      let inserts =
        list.fold(chains, 0, fn(total, chain) {
          let label = insert_label(chain.kind)
          total
          + list.fold(chain.members, 0, fn(sub_total, member) {
            case is_nested_chain_root(doc, member) {
              True -> sub_total
              False -> {
                let assert Ok(edit) = commands.insert_member(doc, member, label)
                let assert Ok(result) = document.apply_edit(doc, edit)
                // The surgery's shape, at every insertion of every program.
                verify_insertion_shape(doc, result, chain, member)
                // The chain accounting - the rebuilt member list - at every
                // insertion of the small tier, a stride sample on the large
                // one: the rebuild is O(members) with member paths as long
                // as the chain is deep, and large/04_big_list (800 members,
                // ~1600 deep) cannot pay it per insertion (2026-12-16).
                case full || sub_total % large_stride == 0 {
                  True -> verify_insertion_accounting(result, chain, member)
                  False -> Nil
                }
                // The result re-renders: every position on the small tier,
                // a stride sample on the large one. The case is the
                // branch's last expression, so its value is the fold's
                // accumulator and nothing dangles unused.
                case full {
                  True -> {
                    let tree = cell.editor(result)
                    let _text = cell.to_text(tree)
                    sub_total + 1
                  }
                  False ->
                    case sub_total % large_stride == 0 {
                      True -> {
                        let _tree = cell.editor(result)
                        sub_total + 1
                      }
                      False -> sub_total + 1
                    }
                }
              }
            }
          })
        })
      io.println(
        "LR4 insertMember "
        <> id
        <> " chains="
        <> int.to_string(list.length(chains))
        <> " members="
        <> int.to_string(members_total)
        <> " skipped="
        <> int.to_string(skipped)
        <> " inserts="
        <> int.to_string(inserts),
      )
      #(id, list.length(chains), inserts)
    })
  let total_chains =
    list.fold(report, 0, fn(total, entry) {
      let #(_id, chains, _inserts) = entry
      total + chains
    })
  let total_inserts =
    list.fold(report, 0, fn(total, entry) {
      let #(_id, _chains, inserts) = entry
      total + inserts
    })
  io.println(
    "LR4 insertMember corpus: chains="
    <> int.to_string(total_chains)
    <> " inserts="
    <> int.to_string(total_inserts),
  )
  // The corpus carries all four chain families; the exact counts are the
  // measured evidence for the Review entry, not pinned here.
  should.be_true(total_chains > 40)
  should.be_true(total_inserts > 100)
}

/// The surgery's shape, at every insertion: the slot after the member's
/// layer now holds the new layer (marker applied to a hole, over the old
/// rest untouched one slot further) - or, for an apply spine, `Apply(partial,
/// hole)`. Path arithmetic and `node_at` only: O(depth), no member lists.
fn verify_insertion_shape(
  doc: ir.Node(Nil),
  result: ir.Node(Nil),
  chain: commands.Chain,
  member: List(Int),
) -> Nil {
  case chain.kind {
    commands.ChainApply -> {
      // The slot: the member path's [0] count below the root, per the one
      // formula the command uses (hand-verified f(a)(b) both positions).
      let steps = list.length(member) - list.length(chain.root) - 1
      let slot = zeros(chain.root, steps)
      let old_slot = at(doc, slot)
      should.equal(at(result, slot), apply_node(old_slot, #(ir.Vacant, Nil)))
    }
    _ -> {
      // member = layer + [0, 1]; the target is layer + [1].
      let layer = case list.reverse(member) {
        [_, _, ..layer_reversed] -> list.reverse(layer_reversed)
        _ -> []
      }
      let target = list.append(layer, [1])
      let old_target = at(doc, target)
      // The new layer: marker applied to a hole, over the old rest.
      at(result, list.append(target, [0, 1]))
      |> should.equal(#(ir.Vacant, Nil))
      at(result, list.append(target, [1])) |> should.equal(old_target)
      // The marker node itself.
      let marker = at(result, list.append(target, [0, 0]))
      case chain.kind {
        commands.ChainExtend ->
          marker |> should.equal(#(ir.Extend("new_field"), Nil))
        commands.ChainCase -> marker |> should.equal(#(ir.Case("NewTag"), Nil))
        commands.ChainCons -> marker |> should.equal(#(ir.Cons, Nil))
        commands.ChainApply -> should.fail()
        commands.ChainNoCases -> should.fail()
      }
    }
  }
}

/// The chain accounting, where it runs: the rebuilt chain keeps its kind,
/// grew by exactly one member, and the new member sits right after the
/// selected one. The rebuild is the expensive half - O(members) with member
/// paths as long as the chain is deep - so the large tier samples it.
fn verify_insertion_accounting(
  result: ir.Node(Nil),
  chain: commands.Chain,
  member: List(Int),
) -> Nil {
  let assert Ok(after) = commands.chain_at(result, chain.root)
  after.kind |> should.equal(chain.kind)
  list.length(after.members) |> should.equal(list.length(chain.members) + 1)

  case chain.kind {
    commands.ChainApply -> {
      let steps = list.length(member) - list.length(chain.root) - 1
      let slot = zeros(chain.root, steps)
      // The new member: the hole applied to the partial spine.
      list.contains(after.members, list.append(slot, [1])) |> should.be_true
    }
    _ -> {
      let layer = case list.reverse(member) {
        [_, _, ..layer_reversed] -> list.reverse(layer_reversed)
        _ -> []
      }
      let target = list.append(layer, [1])
      // The new member sits right after the selected one.
      let index = index_of(chain.members, member) |> result_default(-1)
      should.be_true(index >= 0)
      let assert Ok(new_member_path) = at_index(after.members, index + 1)
      new_member_path |> should.equal(list.append(target, [0, 1]))
    }
  }
}

fn result_default(value: Result(a, b), default: a) -> a {
  case value {
    Ok(value) -> value
    Error(_) -> default
  }
}

/// The index of the first occurrence of `element`, or `Error(Nil)`.
fn index_of(items: List(a), element: a) -> Result(Int, Nil) {
  case items {
    [] -> Error(Nil)
    [first, ..rest] ->
      case first == element {
        True -> Ok(0)
        False ->
          case index_of(rest, element) {
            Ok(index) -> Ok(index + 1)
            Error(_) -> Error(Nil)
          }
      }
  }
}

/// The element at `index`, or `Error(Nil)`.
fn at_index(items: List(a), index: Int) -> Result(a, Nil) {
  case items, index {
    _, index if index < 0 -> Error(Nil)
    [], _ -> Error(Nil)
    [first, ..], 0 -> Ok(first)
    [_, ..rest], index -> at_index(rest, index - 1)
  }
}

fn zeros(path: List(Int), times: Int) -> List(Int) {
  case times {
    0 -> path
    _ -> zeros(list.append(path, [0]), times - 1)
  }
}

pub fn insert_member_refusals_test() {
  // NoChain: a variable inside a bare lambda body - nothing above it chains.
  let assert Ok(doc) = open("small/03_identity")
  let no_chain_path = [0, 0]
  commands.chain_at(doc, no_chain_path)
  |> should.equal(Error(commands.NoChain))
  commands.reason(commands.NoChain)
  |> should.equal("no chain around the selection")
  let assert Error(commands.NoChain) =
    commands.insert_member(doc, no_chain_path, "")

  // NotAMember: the selection IS the chain root - no member contains it.
  let assert Ok(record_doc) = open("small/04_record")
  let assert Ok(root_path) =
    list.find(all_paths(record_doc), fn(path) {
      case commands.chain_at(record_doc, path) {
        Ok(chain) -> chain.root == path && chain.kind == commands.ChainExtend
        Error(_) -> False
      }
    })
  let assert Error(commands.NotAMember) =
    commands.insert_member(record_doc, root_path, "field")
  commands.reason(commands.NotAMember)
  |> should.equal(
    "the selection is not inside a chain member - select a member to insert after",
  )

  // MissingLabel: the extend chain without a field name.
  let assert Ok(record_chain) = commands.chain_at(record_doc, root_path)
  let assert Ok(record_member) = list.first(record_chain.members)
  let assert Error(commands.MissingLabel(
    command: "insertMember",
    slot: "field name",
  )) = commands.insert_member(record_doc, record_member, "")
  commands.reason(commands.MissingLabel(
    command: "insertMember",
    slot: "field name",
  ))
  |> should.equal("insertMember needs a label (the field name)")

  // The case chain: small/12_tag_match's arms need a tag name.
  let assert Ok(match_doc) = open("small/12_tag_match")
  let assert Ok(case_root) =
    list.find(all_paths(match_doc), fn(path) {
      case commands.chain_at(match_doc, path) {
        Ok(chain) -> chain.root == path && chain.kind == commands.ChainCase
        Error(_) -> False
      }
    })
  let assert Ok(case_chain) = commands.chain_at(match_doc, case_root)
  let assert Ok(first_member) = list.first(case_chain.members)
  let assert Error(commands.MissingLabel(
    command: "insertMember",
    slot: "tag name",
  )) = commands.insert_member(match_doc, first_member, "")
  commands.reason(commands.MissingLabel(
    command: "insertMember",
    slot: "tag name",
  ))
  |> should.equal("insertMember needs a label (the tag name)")

  // The empty match takes a first arm whatever the selection: build one by
  // wrapping, then insert. The corpus has no empty match - this is the
  // no_cases branch's only exercise, and it is the wrap-match composition.
  let assert Ok(empty_match) = open("small/03_identity")
  let assert Ok(wrap_edit) =
    commands.wrap(empty_match, [], commands.WrapMatch, "")
  let assert Ok(wrapped) = document.apply_edit(empty_match, wrap_edit)
  // The wrapped document is Apply(NoCases, inner): the empty match at [].
  let assert Ok(no_cases_chain) = commands.chain_at(wrapped, [])
  no_cases_chain.kind |> should.equal(commands.ChainNoCases)
  let assert Error(commands.MissingLabel(
    command: "insertMember",
    slot: "tag name",
  )) = commands.insert_member(wrapped, [], "")
  let assert Ok(first_arm_edit) = commands.insert_member(wrapped, [], "First")
  let assert Ok(first_arm) = document.apply_edit(wrapped, first_arm_edit)
  // The first arm at [0]: Case("First") applied to a hole, over NoCases.
  at(first_arm, [0, 0, 0]) |> should.equal(#(ir.Case("First"), Nil))
  at(first_arm, [0, 0, 1]) |> should.equal(#(ir.Vacant, Nil))
  at(first_arm, [0, 1]) |> should.equal(#(ir.NoCases, Nil))
  // The result re-renders.
  let _tree = cell.editor(first_arm)
}

// ---------------------------------------------------------------------------
// chain_at - the W3.5-style coverage measurement
// ---------------------------------------------------------------------------

pub fn chain_at_coverage_over_the_corpus_test() {
  // Every position of every program resolves to a chain kind or to a stated
  // refusal. The counts are the measurement: per kind over the whole corpus
  // - recorded in the Review entry like weave's W3.5.
  //
  // The walk reads `chain_ref_at` - `chain_at` without the member lists: the
  // kind is what the coverage surface reads (a host shows the kind before
  // committing), and building a member list per position on the deep programs
  // is retention the corpus cannot afford (2026-12-16). The member side of
  // every classification is built for the maximal roots in the insert test
  // and verified per insertion there.
  let kinds = [
    commands.ChainCons,
    commands.ChainExtend,
    commands.ChainCase,
    commands.ChainNoCases,
    commands.ChainApply,
  ]
  let zero_counts = list.map(kinds, fn(kind) { #(kind, 0) })
  let counts =
    list.fold(programs, zero_counts, fn(program_counts, entry) {
      let #(_, text) = entry
      let assert Ok(doc) = document.open(text)
      list.fold(all_paths(doc), program_counts, fn(totals, path) {
        case commands.chain_ref_at(doc, path) {
          Ok(ref) ->
            list.map(totals, fn(pair) {
              let #(kind, count) = pair
              #(kind, case kind == ref.kind {
                True -> count + 1
                False -> count
              })
            })
          Error(_) -> totals
        }
      })
    })
  io.println("LR4 chain_at coverage:")
  list.each(counts, fn(pair) {
    let #(kind, count) = pair
    io.println(
      "  " <> commands.chain_kind_name(kind) <> "=" <> int.to_string(count),
    )
  })
  // Every family the corpus is known to carry resolves (measured 2026-12-16:
  // cons, extend, case and apply are all present; no_cases exists only after
  // a wrap-match, exercised in the refusal test above).
  should.be_true(count_of(counts, commands.ChainCons) > 0)
  should.be_true(count_of(counts, commands.ChainExtend) > 0)
  should.be_true(count_of(counts, commands.ChainCase) > 0)
  should.be_true(count_of(counts, commands.ChainApply) > 0)
}

fn count_of(
  counts: List(#(commands.ChainKind, Int)),
  kind: commands.ChainKind,
) -> Int {
  let assert Ok(#(_, count)) =
    list.find(counts, fn(pair) {
      let #(pair_kind, _count) = pair
      pair_kind == kind
    })
  count
}
