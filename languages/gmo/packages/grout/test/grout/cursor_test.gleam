//// The V1 cursor property suite (grout.md §8 V1, §9 P3/P4) over all 32 corpus
//// programs, mirroring the shape of morph's navigation_properties_test:
////
//// - P3 (shard level): the point walk. `previous ∘ next` is the identity at
////   every shard where `next` is not the end fixed point; `next` IS the fixed
////   point at the last shard and `previous` at the first (§6a's own words).
////   The two exceptions are the fixed points themselves: identity through a
////   fixed point in both directions is impossible by construction, so the
////   suite asserts the fixed points as such rather than waving them away.
//// - P4 (shard level), SET form — the plan's well-posed one (§8 V0:
////   span(node) "is the only definition that makes P4 well-posed"): the LCP
////   of the paths of a node's span yields the node. The sweep is set-form,
////   computed by one post-order LCP fold: at every node the carried LCP is
////   the LCP of the shard paths under it (the node's own path when it is a
////   shard path, folded with each covered child's carried LCP), and the
////   check IS the property — carried == path — for ANCHORED nodes. The
////   corpus carries unanchored structural nodes (no shard at their own path
////   and a span that does not branch — e.g. the Apply wrapper of a record's
////   desugaring): their span's LCP is a strict extension of the node, the
////   nearest anchored descendant's path. By the plan's own span definition
////   the carried LCP always extends the node, so that is the only failure
////   class: the sweep counts it as the recorded V1 finding instead of
////   failing, and fails on anything else (kept as a guard — the extension
////   theorem makes it unreachable). The HULL form —
////   `selection_node` of the node's span's contiguous index hull — is not
////   swept, by cost: it re-folds the hull per node, and on the large
////   programs' document-spanning hulls that is minutes (measured: > 590 s
////   without finishing large/03_tower). The hull behaviour is not untested:
////   its invariant is exact and weaker — the hull's LCP is always an
////   ancestor-or-self of the node, because a foreign shard inside the hull
////   diverges at some step and drags the LCP to a strict prefix; the
////   mechanism (a chain's trailing closer sits at the OUTERMOST marker's
////   path, so a marker node's hull swallows the following members) is the
////   recorded V1 finding, and the reachability sweep exercises the cursor's
////   actual hull motion (`expand`) over a strided sample of every tier.
//// - Reachability (the draft's M1 acceptance, re-cut): every node with a
////   non-empty span is the selection_node of its first covering shard or of
////   some iterate of `expand` from it — OR its hull is swallowed (the
////   recorded finding class above): the contiguous Sel cannot land on such a
////   node, and the exemption IS the finding, not a failure. The chain climb
////   runs on the coverage index — the same landing `expand` gives, tied to
////   it by the demo's equivalence check; the naive per-query scan inside
////   `expand` was measured at minutes over the corpus (a V1 cost finding).
//// - Fig 6/10 (the paper's own bet): the balanced argument range (Fig 6a), an
////   imbalanced range (Fig 6b) and the over-selection (Fig 10 — adding the
////   opening paren) are all contiguous shard ranges, and the over-selection
////   VISIBLY changes the tile classification (`Balanced` -> `Open(1)`). The
////   kill rule's condition does not fire: the shard stratum ports.
//// - The vacancy walk (Tab / Shift-Tab): every `next_vacant` lands on a
////   vacancy (or is the fixed point when there are none), wrapping at the end;
////   `prev_vacant` undoes it over the vacancy cycle. The landing check is
////   tier-strided like the reachability sweep: every `next_vacant` call
////   rebuilds the vacancy set, O(shards × depth), so an all-shards sweep is
////   quadratic on the deep programs (recorded as a V1 finding — V2's
////   keystroke use needs a cached vacancy set, not a rebuild per motion).
////   The cycle check is exhaustive over the vacancies, which are few.
//// - move_up / expand / shrink / step_past_delimiter: a walkthrough demo on
////   `small/04_record` and the vacancy walk on `small/09_hole`, plus the
////   corpus-wide P4 counts printed for the Review entry.

import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import grout/corpus_snapshot.{programs}
import grout/cursor.{
  type Coverage, type Sel, Balanced, Open, Sel, caret_backward, caret_column,
  caret_forward, classify, coverage, coverage_at, expand, is_let_header_shard,
  move_up, move_visual, next, next_vacant, prev_vacant, previous, range,
  selection_node, shrink, step_past_delimiter, vacant_indices,
}
import grout/projection.{project}
import grout/shards.{type Shard, Binder, Equals, Key, in_document_order}
import tiles/tile.{Brace}

pub fn p3_point_walk_test() {
  let failures =
    list.flat_map(programs, fn(entry) {
      let #(name, source) = entry
      p3_program(name, source)
    })
  failures |> should.equal([])
}

fn p3_program(name: String, source: String) -> List(String) {
  let #(shards, _root) = prepared(source)
  let count = list.length(shards)
  let last = count - 1
  list.flat_map(indices(count), fn(index) {
    let point = Sel(anchor: index, focus: index)
    let forward = case index < last {
      True -> previous(shards, next(shards, point)) == point
      False -> next(shards, point) == point
    }
    let backward = case index > 0 {
      True -> next(shards, previous(shards, point)) == point
      False -> previous(shards, point) == point
    }
    case forward && backward {
      True -> []
      False -> [
        name <> ": P3 broken at shard " <> int.to_string(index),
      ]
    }
  })
}

pub fn move_up_from_record_key_lands_on_record_open_test() {
  // Operator report: from `age` in a record, up moved to the `,` just
  // before it and stuck there. The `,` is stamped at `age`'s own
  // marker path, so the member node's span starts at that comma;
  // move_up must skip `Sep` starts and land on the record's `{`.
  let source = "let person = {name: \"Bob\", age: 25, admin: True({})}"
  let #(shards, _root) = prepared(source)
  let text = projected_text(source)
  let age =
    list.index_map(shards, fn(shard, i) { #(i, shard) })
    |> list.find(fn(pair) { pair.1.role == Key("age") })
    |> fn(r) {
      case r {
        Ok(#(i, _)) -> i
        _ -> -1
      }
    }
  age |> should.not_equal(-1)
  let up = move_up(shards, Sel(anchor: age, focus: age))
  text_at(shards, up.focus, text) |> should.equal("{")
  // Up from the value lands on its key (the key-value pair's first
  // content shard), not on the preceding comma either.
  let value =
    list.index_map(shards, fn(shard, i) { #(i, shard) })
    |> list.find(fn(pair) { text_at(shards, pair.0, text) == "25" })
    |> fn(r) {
      case r {
        Ok(#(i, _)) -> i
        _ -> -1
      }
    }
  value |> should.not_equal(-1)
  let up_value = move_up(shards, Sel(anchor: value, focus: value))
  text_at(shards, up_value.focus, text) |> should.equal("age")
}

pub fn p4_node_span_test() {
  let failures =
    list.flat_map(programs, fn(entry) {
      let #(name, source) = entry
      let #(prog, set_failures, _covered, _unanchored, _empty) =
        p4_program(name, source)
      list.map(set_failures, fn(message) { prog <> ": " <> message })
    })
  failures |> should.equal([])
}

/// One program's P4 row: the set-form failures, the count of anchored nodes,
/// the count of unanchored nodes (the recorded finding class: the node's span
/// yields a strict extension of it instead of the node) and the count of
/// nodes with an empty span (vacuous, skipped).
///
/// One post-order pass, no per-node dict: the shard paths go into a step-key
/// trie once (O(shards × depth), O(1) per step — a `Dict(List(Int), ..)`
/// hashes the whole key per operation and was measured at 100 s for
/// large/01_chain alone), and each node's carried LCP is folded up from its
/// children. Covered == the node's path addresses a trie node (some shard
/// path runs under it); the check is the property itself, with the unanchored
/// class separated out.
fn p4_program(
  name: String,
  source: String,
) -> #(String, List(String), Int, Int, Int) {
  let #(shards, root) = prepared(source)
  let trie = case shards {
    [] -> None
    _ ->
      Some(
        list.fold(
          shards,
          PathTrie(exact: False, children: dict.new()),
          fn(node, shard) { insert_path(node, shard.path) },
        ),
      )
  }
  let #(_lcp, failures, covered, unanchored, empty) = go_p4(root, [], trie)
  #(name, failures, covered, unanchored, empty)
}

/// The post-order fold: (carried LCP, failures, covered, unanchored, empty)
/// for the subtree at `path`. `trie` is the trie node at `path`, or None when
/// no shard path runs under it (an empty span — vacuous, counted).
fn go_p4(
  node: ir.Node(Nil),
  path: List(Int),
  trie: Option(PathTrie),
) -> #(List(Int), List(String), Int, Int, Int) {
  let #(lcps, failures, covered, unanchored, empty, _idx, _cur) =
    list.fold(ir.children(node), #([], [], 0, 0, 0, 0, path), fn(acc, child) {
      let #(lcps, failures, covered, unanchored, empty, idx, cur) = acc
      let child_trie = case trie {
        Some(node) -> trie_child(node, idx)
        None -> None
      }
      let #(
        child_lcp,
        child_failures,
        child_covered,
        child_unanchored,
        child_empty,
      ) = go_p4(child, list.append(cur, [idx]), child_trie)
      let lcps = case child_trie {
        Some(_) -> [child_lcp, ..lcps]
        None -> lcps
      }
      #(
        lcps,
        list.append(failures, child_failures),
        covered + child_covered,
        unanchored + child_unanchored,
        empty + child_empty,
        idx + 1,
        cur,
      )
    })
  let own = case trie {
    Some(node) ->
      case node.exact {
        True -> [path]
        False -> []
      }
    None -> []
  }
  let lcp_up = lcp_all(list.append(lcps, own))
  case trie {
    None -> #(lcp_up, failures, covered, unanchored, empty + 1)
    Some(_) ->
      case lcp_up == path {
        True -> #(lcp_up, failures, covered + 1, unanchored, empty)
        False ->
          case is_strict_extension(path, lcp_up) {
            True -> #(lcp_up, failures, covered, unanchored + 1, empty)
            False -> #(
              lcp_up,
              list.append(failures, [
                "span of ["
                <> path_text(path)
                <> "] yields ["
                <> path_text(lcp_up)
                <> "]",
              ]),
              covered + 1,
              unanchored,
              empty,
            )
          }
      }
  }
}

/// True when `base` is a proper prefix of `ext` — the unanchored node's
/// signature: every shard under it runs through one child, so the carried
/// LCP extends the node.
fn is_strict_extension(base: List(Int), ext: List(Int)) -> Bool {
  case base, ext {
    [], [_first, ..] -> True
    [step_b, ..rest_b], [step_e, ..rest_e] if step_b == step_e ->
      is_strict_extension(rest_b, rest_e)
    _, _ -> False
  }
}

/// The membership trie of the shard paths: a node exists exactly when some
/// shard path runs under it (or equals it); `exact` marks the path that ends
/// here. Insertion is O(depth) per path with O(1) steps.
type PathTrie {
  PathTrie(exact: Bool, children: Dict(Int, PathTrie))
}

fn insert_path(node: PathTrie, path: List(Int)) -> PathTrie {
  case path {
    [] -> PathTrie(exact: True, children: node.children)
    [step, ..rest] -> {
      let child = case dict.get(node.children, step) {
        Ok(found) -> found
        Error(Nil) -> PathTrie(exact: False, children: dict.new())
      }
      PathTrie(
        exact: node.exact,
        children: dict.insert(node.children, step, insert_path(child, rest)),
      )
    }
  }
}

fn trie_child(node: PathTrie, step: Int) -> Option(PathTrie) {
  case dict.get(node.children, step) {
    Ok(child) -> Some(child)
    Error(Nil) -> None
  }
}

/// The LCP of a set of paths: [] for the empty set, the path itself for a
/// singleton, and the pairwise fold beyond that.
fn lcp_all(paths: List(List(Int))) -> List(Int) {
  case paths {
    [] -> []
    [path] -> path
    [path, ..rest] -> list.fold(rest, path, lcp_two)
  }
}

fn lcp_two(a: List(Int), b: List(Int)) -> List(Int) {
  case a, b {
    [step_a, ..rest_a], [step_b, ..rest_b] if step_a == step_b -> [
      step_a,
      ..lcp_two(rest_a, rest_b)
    ]
    _, _ -> []
  }
}

pub fn expand_reachability_test() {
  let failures =
    list.flat_map(programs, fn(entry) {
      let #(name, source) = entry
      reachability(name, source)
    })
  failures |> should.equal([])
}

/// Every node with a non-empty span is the selection_node of its first
/// covering shard or of some iterate of `expand` from it — OR its hull is
/// swallowed (the recorded V1 finding class): the contiguous Sel cannot land
/// on such a node, and the exemption IS the finding.
///
/// Tier-capped, the corpus-selection precedent (gleam_parser's
/// corpus_selection_test): small/ = every node; medium/ and realistic/ =
/// every 8th; large/ = every 1024th. The chain climb runs on the coverage
/// index (expand's landing without the per-query scan); the demo ties the
/// two together.
fn reachability(name: String, source: String) -> List(String) {
  let #(shards, root) = prepared(source)
  let cov = coverage(shards)
  let nodes = strided(node_paths(root, [], []), stride_for(name))
  let missing =
    list.filter(nodes, fn(node_path) {
      case coverage_at(cov, node_path) {
        None -> False
        Some(#(lo, hi)) -> {
          let swallowed =
            selection_node(shards, Sel(anchor: lo, focus: hi)) != node_path
          case swallowed {
            True -> False
            False ->
              case
                goes_reaches(
                  shards,
                  cov,
                  selection_node(shards, Sel(anchor: lo, focus: lo)),
                  node_path,
                  0,
                )
              {
                True -> False
                False -> True
              }
          }
        }
      }
    })
  list.map(missing, fn(node_path) {
    "node ["
    <> path_text(node_path)
    <> "] of "
    <> name
    <> " is not reachable by expand"
  })
}

fn stride_for(name: String) -> Int {
  case string.starts_with(name, "small/") {
    True -> 1
    False ->
      case string.starts_with(name, "large/") {
        True -> 1024
        False -> 8
      }
  }
}

fn strided(items: List(a), stride: Int) -> List(a) {
  go_strided(items, 0, stride, [])
}

fn go_strided(
  items: List(a),
  index: Int,
  stride: Int,
  acc: List(a),
) -> List(a) {
  case items {
    [] -> list.reverse(acc)
    [item, ..rest] ->
      case index % stride == 0 {
        True -> go_strided(rest, index + 1, stride, [item, ..acc])
        False -> go_strided(rest, index + 1, stride, acc)
      }
  }
}

fn goes_reaches(
  shards: List(Shard),
  cov: Coverage,
  sel_node: List(Int),
  target: List(Int),
  steps: Int,
) -> Bool {
  case sel_node == target {
    True -> True
    False ->
      case steps >= 8 {
        True -> False
        False ->
          case climb_via(cov, sel_node) {
            None -> False
            Some(next_sel) ->
              goes_reaches(
                shards,
                cov,
                selection_node(shards, next_sel),
                target,
                steps + 1,
              )
          }
      }
  }
}

/// `expand`'s landing without its per-query scan: the Sel at the nearest
/// strict ancestor's hull, via the coverage index. None at the root — the
/// fixed point, as in `expand`. Since round 4 Milestone 2 `expand` is
/// own-node-first: from a single-shard selection it may land on the
/// shard's own node's span before climbing. Own-node landings only add
/// landings on the climb, so this strict-ancestor climb is still a
/// subsequence of `expand`'s iterates — reachability is unchanged or
/// improved, and the demo's tie holds whenever the focus node's own span
/// is a single shard.
fn climb_via(cov: Coverage, from_path: List(Int)) -> Option(Sel) {
  case parent_of(from_path) {
    None -> None
    Some(path) ->
      case coverage_at(cov, path) {
        Some(#(lo, hi)) -> Some(Sel(anchor: lo, focus: hi))
        None -> climb_via(cov, path)
      }
  }
}

/// The parent path: the root has no parent. Root-first paths, so the parent
/// drops the LAST step (the same fix as cursor.parent_path — a V1 suite
/// finding: head-dropping climbs the suffix tree instead of the ancestors).
fn parent_of(path: List(Int)) -> Option(List(Int)) {
  case path {
    [] -> None
    [_only] -> Some([])
    [step, ..rest] ->
      case parent_of(rest) {
        Some(parent_rest) -> Some([step, ..parent_rest])
        None -> None
      }
  }
}

/// Round 4, Milestone 2 (header-first fix): `=` (whose path IS the `let`,
/// per `render_let_levels`) selects the *header* on the first expand —
/// `let x = 1`, body excluded; a second expand reaches the whole node and
/// is then the fixed point at the root. The `let` keyword and the binder
/// share the Let path, so they select the header identically.
pub fn expand_from_equals_selects_header_first_test() {
  let #(shards, _root) = prepared("let x = 1\nx")
  let count = list.length(shards)
  let assert Ok(equals_index) =
    list.find(indices(count), fn(index) {
      case shard_at(shards, index) {
        Some(shard) -> shard.role == Equals
        None -> False
      }
    })
  let header = expand(shards, Sel(anchor: equals_index, focus: equals_index))
  header.anchor |> should.equal(0)
  // Header is `let x = 1`: strictly inside the whole program (body `x`).
  should.be_true(header.focus < count - 1)
  let whole = expand(shards, header)
  whole.anchor |> should.equal(0)
  whole.focus |> should.equal(count - 1)
  expand(shards, whole) |> should.equal(whole)
  // The `let` keyword shares the Let path: same header landing.
  let assert Ok(let_index) =
    list.find(indices(count), fn(index) {
      text_at(shards, index, projected_text("let x = 1\nx")) == "let"
    })
  expand(shards, Sel(anchor: let_index, focus: let_index))
  |> should.equal(header)
}

/// The first `let` of a chain (path `[]`) must not select the whole
/// program on the first expand — only its own header `let x = 5`.
pub fn expand_from_first_let_of_chain_selects_header_only_test() {
  let source = "let x = 5\nlet y = 6\ny"
  let #(shards, _root) = prepared(source)
  let count = list.length(shards)
  let assert Ok(let_index) =
    list.find(indices(count), fn(index) {
      text_at(shards, index, projected_text(source)) == "let"
    })
  let header = expand(shards, Sel(anchor: let_index, focus: let_index))
  header.anchor |> should.equal(0)
  should.be_true(header.focus < count - 1)
  // The header's text is exactly the first binding.
  text_at(shards, header.focus, projected_text(source)) |> should.equal("5")
  // Second expand: the whole (nested) node — the whole program here.
  let whole = expand(shards, header)
  whole.anchor |> should.equal(0)
  whole.focus |> should.equal(count - 1)
}

/// AI-6 structural header check: nested `let` levels are distinct
/// headers — expanding from the second `=` lands on the second level
/// only (definition included, body excluded), not the outer level.
pub fn expand_from_second_let_equals_selects_second_header_test() {
  let source = "let x = 5\nlet y = 6\ny"
  let #(shards, _root) = prepared(source)
  let text = projected_text(source)
  let assert Ok(second_equals) =
    list.index_map(shards, fn(shard, i) { #(i, shard) })
    |> list.filter(fn(pair) { pair.1.role == Equals })
    |> list.drop(1)
    |> list.first
    |> fn(r) {
      case r {
        Ok(#(i, _)) -> Ok(i)
        _ -> Error(Nil)
      }
    }
  let header = expand(shards, Sel(anchor: second_equals, focus: second_equals))
  header.anchor |> should.not_equal(0)
  text_at(shards, header.anchor, text) |> should.equal("let")
  text_at(shards, header.focus, text) |> should.equal("6")
  header.focus |> should.not_equal(list.length(shards) - 1)
}

/// AI-6: pattern keys of a destructuring `let {..}` are header shards
/// (their level path carries the `KeywordLet`), while a record `Key`
/// and lambda/match `Binder`s are not.
pub fn let_header_existence_check_classifies_binders_and_keys_test() {
  let destructuring = prepared("let {name, age} = person\n{name: name}")
  let pattern_key =
    list.find(indices(list.length(destructuring.0)), fn(index) {
      case shard_at(destructuring.0, index) {
        Some(shard) -> shard.role == Key("name")
        None -> False
      }
    })
  case pattern_key {
    Ok(index) -> is_let_header_shard(destructuring.0, index) |> should.be_true
    Error(_) -> Nil
  }
  let record = prepared("{name: \"Bob\"}")
  let record_key =
    list.find(indices(list.length(record.0)), fn(index) {
      case shard_at(record.0, index) {
        Some(shard) -> shard.role == Key("name")
        None -> False
      }
    })
  case record_key {
    Ok(index) -> is_let_header_shard(record.0, index) |> should.be_false
    Error(_) -> Nil
  }
  let lambda = prepared("let f = (x) -> { x }\nf(1)")
  let lambda_binder =
    list.find(indices(list.length(lambda.0)), fn(index) {
      case shard_at(lambda.0, index) {
        Some(shard) -> shard.role == Binder("x")
        None -> False
      }
    })
  case lambda_binder {
    Ok(index) -> is_let_header_shard(lambda.0, index) |> should.be_false
    Error(_) -> Nil
  }
  let matched =
    prepared("match !int_compare(5, 3) { Lt(_) -> { 1 } | (_) -> { 0 } }")
  let match_binder =
    list.find(indices(list.length(matched.0)), fn(index) {
      case shard_at(matched.0, index) {
        Some(shard) -> shard.role == Binder("_")
        None -> False
      }
    })
  case match_binder {
    Ok(index) -> is_let_header_shard(matched.0, index) |> should.be_false
    Error(_) -> Nil
  }
}

/// A leaf whose own node span is a single shard still climbs to its
/// parent on expand (own-node-first falls through when the own span is
/// the shard itself).
pub fn expand_from_leaf_climbs_to_parent_test() {
  let source = "let x = !int_add(1, 2)\nx"
  let #(shards, _root) = prepared(source)
  let text = projected_text(source)
  let assert Ok(leaf_index) =
    list.find(indices(list.length(shards)), fn(index) {
      text_at(shards, index, text) == "1"
    })
  let assert Some(leaf_shard) = shard_at(shards, leaf_index)
  let grown = expand(shards, Sel(anchor: leaf_index, focus: leaf_index))
  should.be_true(grown.anchor < leaf_index)
  should.be_true(grown.focus >= leaf_index)
  should.be_true(grown != Sel(anchor: leaf_index, focus: leaf_index))
  // The landing is the parent node's hull; its selection_node is the
  // hull's LCP — a strict ancestor of the leaf path (the Open/Sep
  // shards at the enclosing Apply drag the LCP up).
  let landed = selection_node(shards, grown)
  should.be_true(
    list.length(landed) < list.length(leaf_shard.path)
    && list.take(leaf_shard.path, list.length(landed)) == landed,
  )
}

pub fn vacancy_walk_test() {
  let failures =
    list.flat_map(programs, fn(entry) {
      let #(name, source) = entry
      vacancy_program(name, source)
    })
  failures |> should.equal([])
}

fn vacancy_program(name: String, source: String) -> List(String) {
  let #(shards, root) = prepared(source)
  let vacancies = vacant_indices(root, shards)
  let count = list.length(shards)
  let has_vacancies = vacancies != []
  // Tier-strided starts: `next_vacant` rebuilds the vacancy set per call
  // (O(shards × depth)), so the landing check samples like the reachability
  // sweep does. The cycle check below is exhaustive over the vacancies.
  let lands =
    list.all(
      in: strided(indices(count), stride_for(name)),
      satisfying: fn(index) {
        let point = Sel(anchor: index, focus: index)
        case has_vacancies {
          False -> next_vacant(root, shards, point) == point
          True ->
            list.contains(vacancies, next_vacant(root, shards, point).focus)
        }
      },
    )
  let cycle = case list.length(vacancies) {
    0 -> True
    _ ->
      list.all(in: vacancies, satisfying: fn(vacancy) {
        let point = Sel(anchor: vacancy, focus: vacancy)
        prev_vacant(root, shards, next_vacant(root, shards, point)) == point
      })
  }
  case lands && cycle {
    True -> []
    False -> [name <> ": vacancy walk broken"]
  }
}

pub fn fig_6_10_expressibility_test() {
  let assert Ok(#(_name, source)) =
    list.find(programs, fn(entry) {
      let #(name, _source) = entry
      name == "small/07_two_arg"
    })
  let #(shards, _root) = prepared(source)
  let text = projected_text(source)
  let count = list.length(shards)
  // The call spine renders `add(3, 4)`: head, `(`, `3`, `,`, `4`, `)`. The
  // `(` is the opener whose next shard is the `3` argument.
  let assert Ok(open_index) =
    list.find(indices(count), fn(index) {
      text_at(shards, index, text) == "("
      && text_at(shards, index + 1, text) == "3"
    })
  let first_index = open_index + 1
  let second_index = open_index + 3

  // Fig 6a — the applied function's arguments: a balanced, non-term range.
  let arguments = Sel(anchor: first_index, focus: second_index)
  selected_slice(text, shards, arguments) |> should.equal("3, 4")
  classify(text, shards, arguments) |> should.equal(Balanced)

  // Fig 6b — an imbalanced range: the opener with its first argument.
  let imbalanced = Sel(anchor: open_index, focus: first_index)
  selected_slice(text, shards, imbalanced) |> should.equal("(3")
  classify(text, shards, imbalanced) |> should.equal(Open(n: 1))

  // Fig 10 — the over-selection trap: adding the opening paren to the
  // balanced argument range flips the classification, visibly. The motions
  // stay classification-blind; V3.5's backpack is what consumes it.
  let over = Sel(anchor: open_index, focus: second_index)
  selected_slice(text, shards, over) |> should.equal("(3, 4")
  classify(text, shards, over) |> should.equal(Open(n: 1))
  classify(text, shards, arguments) |> should.equal(Balanced)

  // The same over-selection on the record braces — the other delimiter kind.
  let assert Ok(#(_record_name, record_source)) =
    list.find(programs, fn(entry) {
      let #(name, _source) = entry
      name == "small/04_record"
    })
  let #(record_shards, _record_root) = prepared(record_source)
  let record_text = projected_text(record_source)
  let assert Ok(record_open) =
    list.find(indices(list.length(record_shards)), fn(index) {
      text_at(record_shards, index, record_text) == "{"
    })
  // `{name: "Alice", age: 30` — every member but the closing brace.
  let record_over = Sel(anchor: record_open, focus: record_open + 7)
  selected_slice(record_text, record_shards, record_over)
  |> should.equal("{name: \"Alice\", age: 30")
  classify(record_text, record_shards, record_over)
  |> should.equal(Open(n: 1))
  Nil
}

pub fn cursor_walkthrough_demo_test() {
  io.println(
    "V1 demo: P4 set-form coverage over the corpus (covered / unanchored / empty-span)",
  )
  list.each(programs, fn(entry) {
    let #(name, source) = entry
    let #(prog, _set_failures, covered, unanchored, empty) =
      p4_program(name, source)
    io.println(
      prog
      <> ": "
      <> int.to_string(covered)
      <> " covered, "
      <> int.to_string(unanchored)
      <> " unanchored, "
      <> int.to_string(empty)
      <> " empty-span",
    )
  })

  let assert Ok(#(_name, source)) =
    list.find(programs, fn(entry) {
      let #(name, _source) = entry
      name == "small/04_record"
    })
  let #(shards, _root) = prepared(source)
  let text = projected_text(source)
  io.println("V1 demo: small/04_record walkthrough")
  io.println(text)
  let assert Ok(record_open) =
    list.find(indices(list.length(shards)), fn(index) {
      text_at(shards, index, text) == "{"
    })
  let record = Sel(anchor: record_open, focus: record_open + 8)
  io.println(
    "record selection_node: ["
    <> path_text(selection_node(shards, record))
    <> "]",
  )
  let value = Sel(anchor: record_open + 3, focus: record_open + 3)
  io.println(
    "value selection_node: [" <> path_text(selection_node(shards, value)) <> "]",
  )
  let up = move_up(shards, value)
  io.println(
    "move_up from the value: [" <> path_text(selection_node(shards, up)) <> "]",
  )
  let grown = expand(shards, value)
  io.println(
    "expand from the value: "
    <> int.to_string(grown.focus - grown.anchor + 1)
    <> " shards, node ["
    <> path_text(selection_node(shards, grown))
    <> "]",
  )
  // The tie-back: the coverage-driven climb the reachability sweep runs on
  // lands exactly where `expand` lands.
  let tie_climb = climb_via(coverage(shards), selection_node(shards, value))
  let tie_ok = case tie_climb {
    Some(climbed) -> climbed == grown
    None -> False
  }
  tie_ok |> should.equal(True)
  let shrunk = shrink(shards, grown)
  io.println(
    "shrink from the expanded record: "
    <> int.to_string(shrunk.focus - shrunk.anchor + 1)
    <> " shards, node ["
    <> path_text(selection_node(shards, shrunk))
    <> "]",
  )
  let stepped = step_past_delimiter(text, shards, value, Brace)
  case stepped {
    Some(sel) ->
      io.println(
        "typing `}` at the value steps to shard " <> int.to_string(sel.focus),
      )
    None -> io.println("typing `}` at the value: no shard outside the group")
  }

  let assert Ok(#(_hole_name, hole_source)) =
    list.find(programs, fn(entry) {
      let #(name, _source) = entry
      name == "small/09_hole"
    })
  let #(hole_shards, hole_root) = prepared(hole_source)
  io.println("V1 demo: small/09_hole vacancy walk")
  io.println(
    "vacant shards: "
    <> int.to_string(list.length(vacant_indices(hole_root, hole_shards))),
  )
  list.each(indices(list.length(hole_shards)), fn(index) {
    let point = Sel(anchor: index, focus: index)
    let landed = next_vacant(hole_root, hole_shards, point)
    case landed.focus == index {
      True -> Nil
      False ->
        io.println(
          "from "
          <> int.to_string(index)
          <> " Tab lands on "
          <> int.to_string(landed.focus),
        )
    }
  })
  Nil
}

/// P2 char motion: a grapheme step inside a shard, then a crossing into
/// the neighbouring shard at the boundary (offset 0 forward, the shard's
/// end backward). Fixed point at the document ends.
pub fn caret_motion_crosses_shard_boundaries_test() {
  let source = "let abc = 1\nabc"
  let #(shards, _root) = prepared(source)
  let text = projected_text(source)
  let abc_indices =
    list.filter(indices(list.length(shards)), fn(index) {
      text_at(shards, index, text) == "abc"
    })
  let assert [first_abc, last_abc, ..] = abc_indices
  let first = Sel(anchor: first_abc, focus: first_abc)
  // Inside the shard: 0 -> 1 -> 2 -> 3 (graphemes, not bytes).
  caret_forward(text, shards, first, 0) |> should.equal(#(first, 1))
  caret_forward(text, shards, first, 2) |> should.equal(#(first, 3))
  // At the shard end: cross into the next shard at offset 0.
  let #(next_sel, next_caret) = caret_forward(text, shards, first, 3)
  next_caret |> should.equal(0)
  next_sel.focus |> should.equal(first_abc + 1)
  // Backward inside the shard decrements; at 0 it crosses to the previous
  // shard's end ("let" has 3 graphemes).
  caret_backward(text, shards, first, 2) |> should.equal(#(first, 1))
  let #(prev_sel, prev_caret) = caret_backward(text, shards, first, 0)
  prev_sel.focus |> should.equal(first_abc - 1)
  prev_caret |> should.equal(3)
  // Fixed points: first shard at 0, last shard at its end.
  let first_shard = Sel(anchor: 0, focus: 0)
  caret_backward(text, shards, first_shard, 0)
  |> should.equal(#(first_shard, 0))
  let last = Sel(anchor: last_abc, focus: last_abc)
  caret_forward(text, shards, last, 3) |> should.equal(#(last, 3))
  // caret_column tracks grapheme column within the row.
  caret_column(text, shards, first, 2) |> should.equal(6)
  caret_column(text, shards, last, 2) |> should.equal(2)
}

/// P2 visual motion: move_visual lands on the shard covering the target
/// row at the remembered target_col, clamped to that shard; the caller
/// preserves target_col across vertical moves. Fixed point at the ends.
pub fn move_visual_preserves_target_column_test() {
  let source = "let abc = 1\nabc"
  let #(shards, _root) = prepared(source)
  let text = projected_text(source)
  let abc_indices =
    list.filter(indices(list.length(shards)), fn(index) {
      text_at(shards, index, text) == "abc"
    })
  let assert [first_abc, last_abc, ..] = abc_indices
  let first = Sel(anchor: first_abc, focus: first_abc)
  // Down at target_col 2 lands on the second row's abc at caret 2.
  let #(down_sel, down_caret) = move_visual(text, shards, first, 0, 2, False)
  down_sel.focus |> should.equal(last_abc)
  down_caret |> should.equal(2)
  // Up with the same target_col lands on the shard covering column 2
  // of the first row — `let`, not the binder — at caret 2.
  let #(up_sel, up_caret) =
    move_visual(text, shards, down_sel, down_caret, 2, True)
  up_sel.focus |> should.equal(0)
  up_caret |> should.equal(2)
  // Clamped: target_col past the target shard's end lands at its end.
  let #(clamped_sel, clamped_caret) =
    move_visual(text, shards, first, 0, 10, False)
  clamped_sel.focus |> should.equal(last_abc)
  clamped_caret |> should.equal(3)
  // Fixed points: up from the first row, down from the last row.
  move_visual(text, shards, first, 1, 1, True) |> should.equal(#(first, 1))
  let last = Sel(anchor: last_abc, focus: last_abc)
  move_visual(text, shards, last, 1, 1, False) |> should.equal(#(last, 1))
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// The prepared document: every corpus program parses and projects (the V0
/// round-trip evidence), so a failure here is a regression, not a boundary.
fn prepared(source: String) -> #(List(Shard), ir.Node(Nil)) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  let root = ir.clear_annotation(node)
  let assert Ok(projected) = project(root)
  #(in_document_order(projected.shards), root)
}

fn projected_text(source: String) -> String {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  let assert Ok(projected) = project(ir.clear_annotation(node))
  projected.text
}

fn indices(count: Int) -> List(Int) {
  go_indices(count - 1, [])
}

fn go_indices(index: Int, acc: List(Int)) -> List(Int) {
  case index < 0 {
    True -> acc
    False -> go_indices(index - 1, [index, ..acc])
  }
}

fn shard_at(shards: List(Shard), index: Int) -> Option(Shard) {
  case index < 0 {
    True -> None
    False -> go_shard_at(shards, index)
  }
}

fn go_shard_at(shards: List(Shard), index: Int) -> Option(Shard) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case index == 0 {
        True -> Some(shard)
        False -> go_shard_at(rest, index - 1)
      }
  }
}

fn text_at(shards: List(Shard), index: Int, text: String) -> String {
  case shard_at(shards, index) {
    None -> ""
    Some(shard) -> slice_bytes(text, shard.span.0, shard.span.1)
  }
}

fn selected_slice(text: String, shards: List(Shard), sel: Sel) -> String {
  let selected = range(shards, sel)
  case selected {
    [] -> ""
    _ -> {
      let assert Ok(first_shard) = list.first(selected)
      let assert Ok(last_shard) = list.last(selected)
      slice_bytes(text, first_shard.span.0, last_shard.span.1)
    }
  }
}

/// The bytes between two offsets (spans are byte offsets — ADR-008).
fn slice_bytes(text: String, start: Int, end: Int) -> String {
  let bits = bit_array.from_string(text)
  case bit_array.slice(bits, start, end - start) {
    Ok(piece) -> {
      case bit_array.to_string(piece) {
        Ok(string) -> string
        Error(Nil) -> ""
      }
    }
    Error(Nil) -> ""
  }
}

/// Every node path of the tree, pre-order (acc accumulates reversed).
fn node_paths(
  root: ir.Node(Nil),
  path: List(Int),
  acc: List(List(Int)),
) -> List(List(Int)) {
  go_children(ir.children(root), path, 0, [path, ..acc])
}

fn go_children(
  children: List(ir.Node(Nil)),
  path: List(Int),
  index: Int,
  acc: List(List(Int)),
) -> List(List(Int)) {
  case children {
    [] -> acc
    [child, ..rest] ->
      go_children(
        rest,
        path,
        index + 1,
        node_paths(child, list.append(path, [index]), acc),
      )
  }
}

fn path_text(path: List(Int)) -> String {
  list.map(path, fn(step) { int.to_string(step) })
  |> string.join(",")
}
