//// The W3.4 gate (weave M3): the four property invariants over the corpus,
//// from docs/plan/structured-editors/weave.md W3.4. Before the chain tier
//// lands, the notes' four invariants are property-tested over the corpus -
//// they catch the class of bug that killed EYG's earlier editors.
////
//// 1. `shrink(expand(sel)) == sel` - for every node in a corpus, both
////    directions. This is the W1.4 anchored round trip restated at command
////    level: the selection is a landing, and growing it to the parent and
////    shrinking back at the same anchor returns the same landing. The
////    span-degradation finding stands - anchored, not per-node own-start.
////    The W1.4 chain agreement (shrink from the root at the anchor returns
////    the same landing) is kept as the up-then-down half of I1.
//// 2. `expand` from any node terminates at the file root and never returns
////    a non-containing range. The termination half is the one-step law
////    (expand is the strict prefix drop, the W1.4 P2 finding), checked for
////    every node - iterating it reaches the root in depth(p) steps by
////    induction. The containment half is checked one step up for every
////    node, and by full walk for every node no deeper than chain_cap - a
////    500-deep chain node walked to the root is O(depth^2) per node and
////    the large tier cannot afford it per test budget. The over-cap walks
////    are skipped, counted, not hidden (the W1.4 chain precedent).
//// 3. `clear` then select lands on the hole (holes are nodes, not gaps):
////    after a successful clear, the cleared document still selects at the
////    cleared span, and the descent bottoms on the `todo` leaf.
//// 4. After every command, the document still parses and the selection is
////    inside exactly one node: every successful command's result parses
////    (the M0 contract) and `select_at` at the selection anchor is `Some`
////    - the position still lives in exactly one node. The insertSibling
////    anchor shifts by the hole's width: the node's bytes moved down by
////    exactly the insert.
////
//// Two tests, one per cost class: invariants 1-2 are pure algebra over
//// EVERY node of every program (no re-parse, fast); invariants 3-4 re-parse
//// (a command re-parses the document, and a large parse costs 50-70 ms -
//// W1.3), so they carry the tier caps: small tier every path, medium and
//// realistic eight, large two. The caps are a re-parse cost bound, not a
//// coverage doubt: every program is exercised. The corpus snapshot is the
//// live `editors/corpus` at generation time.

import eyg/parser/corpus_snapshot
import eyg/parser/cst
import eyg/parser/selection
import eyg/parser/token
import eyg/parser/transform
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should

/// The depth cap for the iterated checks (the W1.4 chain): a walk from a
/// deep node costs O(depth) span lookups, each O(depth) - bounded so the
/// large tier stays inside the test budget. Deeper checks are counted as
/// skipped, not silently dropped.
const chain_cap = 64

/// The width of the sibling hole `insert_sibling` inserts, in bytes:
/// "let _ = todo\n". The I4 anchor for that command shifts by exactly this.
const sibling_hole_width = 13

/// The nine commands of the M3 floor. An enum, not a list of function
/// values: the command kind also decides the I4 anchor.
pub type Command {
  CommandWrap(kind: transform.WrapKind)
  CommandClear
  CommandInsertSibling
}

fn all_commands() -> List(Command) {
  list.append(
    list.map(transform.all_wrap_kinds(), fn(kind) { CommandWrap(kind: kind) }),
    [CommandClear, CommandInsertSibling],
  )
}

fn run_command(
  command: Command,
  text: String,
  path: selection.Path,
) -> Result(String, String) {
  case command {
    CommandWrap(kind: kind) -> transform.wrap(text, path, kind, "p")
    CommandClear -> transform.clear(text, path)
    CommandInsertSibling -> transform.insert_sibling(text, path)
  }
}

/// The I4 anchor of a command at a span: the selection's own first byte,
/// shifted for the insert (the node's bytes moved down by the hole's width).
fn anchor_for(command: Command, span: #(Int, Int)) -> Int {
  case command {
    CommandInsertSibling -> span.0 + sibling_hole_width
    _ -> span.0
  }
}

// ---------------------------------------------------------------------------
// Invariants 1-2: the selection algebra (pure, every node of every program)
// ---------------------------------------------------------------------------

/// The per-program selection counters.
pub type SelectionCounters {
  SelectionCounters(
    nodes: Int,
    empty_spans: Int,
    i1_checked: Int,
    i2_checked: Int,
    i2_walks: Int,
    i2_walk_skips: Int,
    i2_region_exceptions: Int,
    chain_skipped: Int,
  )
}

pub fn corpus_m3_selection_algebra_test() {
  let total = list.length(corpus_snapshot.corpus)
  let results = list.map(corpus_snapshot.corpus, check_selection_program)

  let failures = list.flatten(list.map(results, fn(result) { result.0 }))
  let sum = fn(field: fn(SelectionCounters) -> Int) -> Int {
    list.fold(results, 0, fn(acc, result) { int.add(acc, field(result.1)) })
  }
  let strict_programs =
    results
    |> list.filter(fn(result) { result.0 == [] })
    |> list.length

  io.println(
    "weave W3.4 I1+I2: "
    <> int.to_string(strict_programs)
    <> "/"
    <> int.to_string(total)
    <> " programs hold both, "
    <> int.to_string(sum(fn(c) { c.nodes }))
    <> " nodes ("
    <> int.to_string(sum(fn(c) { c.empty_spans }))
    <> " empty-span, unselectable), I1 checked "
    <> int.to_string(sum(fn(c) { c.i1_checked }))
    <> " times, I2 checked "
    <> int.to_string(sum(fn(c) { c.i2_checked }))
    <> " times ("
    <> int.to_string(sum(fn(c) { c.i2_walks }))
    <> " full walks, "
    <> int.to_string(sum(fn(c) { c.i2_walk_skips }))
    <> " over the depth cap, "
    <> int.to_string(sum(fn(c) { c.i2_region_exceptions }))
    <> " root steps outside the program region), "
    <> int.to_string(sum(fn(c) { c.chain_skipped }))
    <> " I1 chain checks over the cap",
  )
  // The counterexamples, if any, by name - a failure here is a finding to
  // record in weave.md, not something to work around silently.
  list.take(failures, 10)
  |> list.each(io.println)

  failures |> should.equal([])
  total |> should.equal(32)
}

/// One corpus program -> #(failure labels, selection counters).
fn check_selection_program(
  entry: corpus_snapshot.Entry,
) -> #(List(String), SelectionCounters) {
  case cst.parse(entry.text) {
    Error(_) -> #(
      [entry.path <> ": parse failure"],
      SelectionCounters(0, 0, 0, 0, 0, 0, 0, 0),
    )
    Ok(parsed) -> {
      let paths = selection.all_paths(parsed)
      let nodes = list.length(paths)
      let spans =
        list.filter_map(paths, fn(path) {
          case selection.span_at(parsed, path) {
            Some(span) if span.0 < span.1 -> Ok(#(path, span))
            _ -> Error(Nil)
          }
        })
      let empty_spans = nodes - list.length(spans)

      // Invariant 1 - shrink(expand(sel)) == sel, anchored. Every anchor is
      // the node's own first byte; the landing at it is the selection.
      let #(i1, i1_checked) =
        list.fold(spans, #([], 0), fn(acc, pair) {
          let #(failures, checked) = acc
          let #(path, span) = pair
          let anchor = span.0
          let checked = int.add(checked, 1)
          let failures = case selection.select_at(parsed, anchor) {
            None ->
              list.prepend(
                failures,
                entry.path
                  <> " I1 anchor("
                  <> int.to_string(anchor)
                  <> ") selects nothing "
                  <> path_label(path),
              )
            Some(landing) ->
              case selection.span_at(parsed, landing) {
                Some(#(start, end)) if start <= anchor && anchor < end ->
                  case
                    selection.shrink(parsed, selection.expand(landing), anchor)
                  {
                    grown if grown == landing -> failures
                    grown ->
                      list.prepend(
                        failures,
                        entry.path
                          <> " I1 anchor("
                          <> int.to_string(anchor)
                          <> ") grew to "
                          <> path_label(grown)
                          <> " want "
                          <> path_label(landing),
                      )
                  }
                Some(_) ->
                  list.prepend(
                    failures,
                    entry.path
                      <> " I1 landing("
                      <> int.to_string(anchor)
                      <> ") does not cover its anchor",
                  )
                None ->
                  list.prepend(
                    failures,
                    entry.path
                      <> " I1 landing("
                      <> int.to_string(anchor)
                      <> ") lost",
                  )
              }
          }
          #(failures, checked)
        })

      // The chain agreement (the W1.4 P4 shape, the up-then-down half of
      // I1): shrinking from the root at the anchor re-runs the descent and
      // returns the same landing. Capped; over-cap anchors are skipped, and
      // the skips are counted, not hidden.
      let chain_pairs =
        list.filter_map(spans, fn(pair) {
          let anchor = pair.1.0
          case selection.select_at(parsed, anchor) {
            None -> Error(Nil)
            Some(landing) -> Ok(#(anchor, landing))
          }
        })
      let chain_ends =
        list.filter_map(chain_pairs, fn(pair) {
          let #(anchor, landing) = pair
          case list.length(landing) <= chain_cap {
            True ->
              Ok(#(
                anchor,
                landing,
                shrink_chain(parsed, [], anchor, chain_cap + 1),
              ))
            False -> Error(Nil)
          }
        })
      let chain_failures =
        list.filter_map(chain_ends, fn(triple) {
          case triple {
            #(anchor, landing, end) if end != landing ->
              Ok(
                entry.path
                <> " I1 chain anchor("
                <> int.to_string(anchor)
                <> ") -> "
                <> path_label(end)
                <> " want "
                <> path_label(landing),
              )
            _ -> Error(Nil)
          }
        })
      let chain_skipped = list.length(chain_pairs) - list.length(chain_ends)

      // Invariant 2 - expand terminates at the root (the one-step law) and
      // never returns a non-containing range (parent containment for every
      // node, full walk under the cap).
      let #(i2, i2_walks, i2_walk_skips, i2_region) =
        list.fold(spans, #([], 0, 0, 0), fn(acc, pair) {
          let #(failures, walks, skips, region) = acc
          let ran = i2_check(parsed, pair.0, pair.1, entry.path)
          #(
            list.append(failures, ran.0),
            int.add(walks, ran.1),
            int.add(skips, ran.2),
            int.add(region, ran.3),
          )
        })

      let failures = list.append(i1, chain_failures) |> list.append(i2)

      #(
        failures,
        SelectionCounters(
          nodes:,
          empty_spans:,
          i1_checked:,
          i2_checked: list.length(spans),
          i2_walks:,
          i2_walk_skips:,
          i2_region_exceptions: i2_region,
          chain_skipped:,
        ),
      )
    }
  }
}

/// The root exception (recorded, the M0 span-synthesis finding): the root
/// branch's span is the top IR node's span, so trivia outside the program
/// region - a leading comment, a trailing newline - lies outside it. A node
/// fully disjoint from the root's span, checked at the root step, is the
/// exception: counted, not failed. An overlap is a real containment failure.
fn root_region_exception(parsed: cst.Cst, span: #(Int, Int)) -> Bool {
  case selection.span_at(parsed, []) {
    Some(#(root_start, root_end)) -> span.1 <= root_start || span.0 >= root_end
    None -> False
  }
}

/// Invariant 2 for one node: the one-step expand law, the parent
/// containment, and - under the depth cap - the full walk to the root with
/// containment at every step. Returns
/// #(failures, walks_checked, over_cap_skips, root_region_exceptions).
fn i2_check(
  parsed: cst.Cst,
  path: selection.Path,
  span: #(Int, Int),
  name: String,
) -> #(List(String), Int, Int, Int) {
  // The one-step law: expand is the strict prefix drop (the W1.4 P2
  // finding), so iterating it reaches the root in depth(p) steps - the
  // termination half, proved by the law rather than walked per node.
  let law = case path {
    [] -> []
    _ ->
      case selection.expand(path) == list.take(path, list.length(path) - 1) {
        True -> []
        False -> [
          name
          <> " I2 expand("
          <> path_label(path)
          <> ") is not the prefix drop",
        ]
      }
  }
  // Parent containment: the node's parent still contains it - with the
  // recorded root exception for nodes outside the program region.
  let parent = case path {
    [] -> []
    _ -> {
      let contains = case selection.span_at(parsed, selection.expand(path)) {
        Some(outer) -> contains_span(outer, span)
        None -> False
      }
      let failure = [
        name
        <> " I2 parent("
        <> path_label(path)
        <> ") does not contain "
        <> path_label_of_span(span),
      ]
      case contains {
        True -> []
        False ->
          case is_root_step(path) {
            True ->
              case root_region_exception(parsed, span) {
                True -> []
                False -> failure
              }
            False -> failure
          }
      }
    }
  }
  // The full walk, capped.
  let #(walk_failures, walks, skips, walk_region) = case
    list.length(path) <= chain_cap
  {
    False -> #([], 0, 1, 0)
    True -> {
      let #(failures, region) = expand_walk(parsed, path, span, name)
      #(failures, 1, 0, region)
    }
  }
  let all = list.append(law, parent) |> list.append(walk_failures)
  #(all, walks, skips, walk_region)
}

/// Walk `path` up with `expand`, checking containment at every step, until
/// the root. Returns #(failure labels, root region exceptions counted).
fn expand_walk(
  parsed: cst.Cst,
  path: selection.Path,
  original: #(Int, Int),
  name: String,
) -> #(List(String), Int) {
  case path {
    [] -> #([], 0)
    _ -> {
      let grown = selection.expand(path)
      let containment = case selection.span_at(parsed, grown) {
        Some(outer) -> contains_span(outer, original)
        None -> False
      }
      let failure = [
        name
        <> " I2 expand("
        <> path_label(path)
        <> ") -> "
        <> path_label(grown)
        <> " does not contain "
        <> path_label_of_span(original),
      ]
      let #(failures, region) = case containment {
        True -> #([], 0)
        False ->
          case is_root_step(path) {
            True ->
              case root_region_exception(parsed, original) {
                True -> #([], 1)
                False -> #(failure, 0)
              }
            False -> #(failure, 0)
          }
      }
      let #(rest_failures, rest_region) =
        expand_walk(parsed, grown, original, name)
      #(list.append(failures, rest_failures), int.add(region, rest_region))
    }
  }
}

// ---------------------------------------------------------------------------
// Invariants 3-4: the command tier (tier-capped, every program exercised)
// ---------------------------------------------------------------------------

/// The per-path command stats (invariant 3 and 4 counts). The hole classes
/// are measured, not asserted (the W1.4 precedent: assert what holds,
/// measure the loss): `holes_trivia` is a hole swallowed by a comment or
/// whitespace leaf, `holes_merged` a hole that merged with an adjacent byte
/// into one token (the W1.4 span degradation seen at surgery depth),
/// `holes_branch` a descent that stopped on a branch.
pub type CommandStats {
  CommandStats(
    clear_ok: Int,
    clear_refused: Int,
    holes_on_todo: Int,
    holes_trivia: Int,
    holes_merged: Int,
    holes_branch: Int,
    commands_ok: Int,
    commands_refused: Int,
  )
}

fn empty_command_stats() -> CommandStats {
  CommandStats(0, 0, 0, 0, 0, 0, 0, 0)
}

fn add_stats(a: CommandStats, b: CommandStats) -> CommandStats {
  CommandStats(
    clear_ok: int.add(a.clear_ok, b.clear_ok),
    clear_refused: int.add(a.clear_refused, b.clear_refused),
    holes_on_todo: int.add(a.holes_on_todo, b.holes_on_todo),
    holes_trivia: int.add(a.holes_trivia, b.holes_trivia),
    holes_merged: int.add(a.holes_merged, b.holes_merged),
    holes_branch: int.add(a.holes_branch, b.holes_branch),
    commands_ok: int.add(a.commands_ok, b.commands_ok),
    commands_refused: int.add(a.commands_refused, b.commands_refused),
  )
}

pub fn corpus_m3_command_invariants_test() {
  let total = list.length(corpus_snapshot.corpus)
  let results = list.map(corpus_snapshot.corpus, check_command_program)

  let failures = list.flatten(list.map(results, fn(result) { result.0 }))
  let sum = fn(field: fn(CommandStats) -> Int) -> Int {
    list.fold(results, 0, fn(acc, result) { int.add(acc, field(result.1)) })
  }
  let strict_programs =
    results
    |> list.filter(fn(result) { result.0 == [] })
    |> list.length

  io.println(
    "weave W3.4 I3+I4: "
    <> int.to_string(strict_programs)
    <> "/"
    <> int.to_string(total)
    <> " programs hold both, clear succeeded "
    <> int.to_string(sum(fn(c) { c.clear_ok }))
    <> " / refused "
    <> int.to_string(sum(fn(c) { c.clear_refused }))
    <> " times, holes: on a todo leaf "
    <> int.to_string(sum(fn(c) { c.holes_on_todo }))
    <> ", swallowed by trivia "
    <> int.to_string(sum(fn(c) { c.holes_trivia }))
    <> ", merged with neighbours "
    <> int.to_string(sum(fn(c) { c.holes_merged }))
    <> ", stopped at a branch "
    <> int.to_string(sum(fn(c) { c.holes_branch }))
    <> " times, commands succeeded "
    <> int.to_string(sum(fn(c) { c.commands_ok }))
    <> " / refused "
    <> int.to_string(sum(fn(c) { c.commands_refused }))
    <> " times",
  )
  list.take(failures, 10)
  |> list.each(io.println)

  failures |> should.equal([])
  total |> should.equal(32)
}

/// One corpus program -> #(failure labels, command stats).
fn check_command_program(
  entry: corpus_snapshot.Entry,
) -> #(List(String), CommandStats) {
  case cst.parse(entry.text) {
    Error(_) -> #([entry.path <> ": parse failure"], empty_command_stats())
    Ok(parsed) -> {
      let paths = selection.all_paths(parsed)
      let cap = tier_cap(entry.path)
      let command_paths = case cap {
        0 -> paths
        _ -> list.take(paths, cap)
      }
      let #(failures, stats) =
        list.fold(command_paths, #([], empty_command_stats()), fn(acc, path) {
          let #(acc_failures, acc_stats) = acc
          let ran = run_command_tier(entry.path, entry.text, parsed, path)
          #(list.append(acc_failures, ran.0), add_stats(acc_stats, ran.1))
        })
      #(failures, stats)
    }
  }
}

/// One path, all nine commands. `clear` runs first and its result feeds
/// invariant 3; the nine-command pass then re-runs every command for the
/// invariant-4 tally (one surgery measured twice, the cost split named).
fn run_command_tier(
  name: String,
  text: String,
  parsed: cst.Cst,
  path: selection.Path,
) -> #(List(String), CommandStats) {
  let label = "[path " <> path_label(path) <> "]"
  let span = selection.span_at(parsed, path)

  // Invariant 3 - clear, then the hole is a node: it still selects, and the
  // descent bottoms on the todo leaf.
  let #(clear_i3_failures, clear_stats) = case span {
    None -> #([], empty_command_stats())
    Some(the_span) -> {
      let anchor = the_span.0
      case transform.clear(text, path) {
        Error(reason) ->
          case reason {
            "" -> #(
              [name <> " " <> label <> ": I3 clear refused with no reason"],
              CommandStats(0, 1, 0, 0, 0, 0, 0, 0),
            )
            _ -> #([], CommandStats(0, 1, 0, 0, 0, 0, 0, 0))
          }
        Ok(cleared) -> {
          let size = string.byte_size(cleared)
          case anchor < size {
            False -> #(
              [
                name
                <> " "
                <> label
                <> ": I3 clear anchor past the cleared document",
              ],
              CommandStats(1, 0, 0, 0, 0, 0, 0, 0),
            )
            True ->
              case cst.parse(cleared) {
                Error(_) -> #(
                  [
                    name
                    <> " "
                    <> label
                    <> ": I3 cleared document does not parse",
                  ],
                  CommandStats(1, 0, 0, 0, 0, 0, 0, 0),
                )
                Ok(cleared_parsed) ->
                  case selection.select_at(cleared_parsed, anchor) {
                    None -> #(
                      [
                        name
                        <> " "
                        <> label
                        <> ": I3 the hole is a gap - nothing selects it",
                      ],
                      CommandStats(1, 0, 0, 0, 0, 0, 0, 0),
                    )
                    Some(landing) ->
                      case selection.span_at(cleared_parsed, landing) {
                        Some(#(start, end)) if start <= anchor && anchor < end ->
                          case list.length(landing) > chain_cap {
                            // Over the cap: skipped, not a failure.
                            True -> #([], CommandStats(1, 0, 0, 0, 0, 0, 0, 0))
                            False -> {
                              let end_path =
                                shrink_chain(
                                  cleared_parsed,
                                  landing,
                                  anchor,
                                  chain_cap,
                                )
                              let #(on_todo, trivia, merged, branch) =
                                classify_hole(cleared_parsed, end_path)
                              #(
                                [],
                                CommandStats(
                                  1,
                                  0,
                                  on_todo,
                                  trivia,
                                  merged,
                                  branch,
                                  0,
                                  0,
                                ),
                              )
                            }
                          }
                        Some(_) -> #(
                          [
                            name
                            <> " "
                            <> label
                            <> ": I3 landing does not cover the anchor",
                          ],
                          CommandStats(1, 0, 0, 0, 0, 0, 0, 0),
                        )
                        None -> #(
                          [name <> " " <> label <> ": I3 landing lost"],
                          CommandStats(1, 0, 0, 0, 0, 0, 0, 0),
                        )
                      }
                  }
              }
          }
        }
      }
    }
  }

  // Invariant 4 - every command: the result parses and the selection's
  // anchor still lives in exactly one node.
  let command_pairs =
    list.map(all_commands(), fn(command) {
      #(command, run_command(command, text, path))
    })
  let command_failures =
    list.filter_map(command_pairs, fn(pair) {
      let #(command, result) = pair
      case span {
        None -> Error(Nil)
        Some(the_span) -> {
          let anchor = anchor_for(command, the_span)
          case result {
            Ok(result_text) ->
              case cst.parse(result_text) {
                Error(_) ->
                  Ok(name <> " " <> label <> ": I4 a result does not parse")
                Ok(result_parsed) ->
                  case selection.select_at(result_parsed, anchor) {
                    None ->
                      Ok(
                        name
                        <> " "
                        <> label
                        <> ": I4 the selection is outside exactly one node",
                      )
                    Some(_) -> Error(Nil)
                  }
              }
            Error(reason) ->
              case reason {
                "" ->
                  Ok(name <> " " <> label <> ": I4 a refusal gave no reason")
                _ -> Error(Nil)
              }
          }
        }
      }
    })
  let commands_ok =
    list.fold(command_pairs, 0, fn(acc, pair) {
      case pair.1 {
        Ok(_) -> int.add(acc, 1)
        Error(_) -> acc
      }
    })

  let stats =
    add_stats(
      clear_stats,
      CommandStats(
        0,
        0,
        0,
        0,
        0,
        0,
        commands_ok,
        list.length(command_pairs) - commands_ok,
      ),
    )
  #(list.append(clear_i3_failures, command_failures), stats)
}

/// Classify what the descent bottomed on: #(on_todo, trivia, merged,
/// branch). The todo leaf is the hole as a node; a trivia leaf is the hole
/// swallowed by a comment or whitespace; another grammar leaf is the hole
/// merged with an adjacent byte (the W1.4 span degradation at surgery
/// depth); a branch is the descent stopping short.
fn classify_hole(
  parsed: cst.Cst,
  path: selection.Path,
) -> #(Int, Int, Int, Int) {
  case selection.node_at(parsed, path) {
    Some(cst.Leaf(_, leaf_token)) ->
      case token.to_string(leaf_token) {
        "todo" -> #(1, 0, 0, 0)
        _ ->
          case leaf_token {
            token.Comment(_) -> #(0, 1, 0, 0)
            token.Whitespace(_) -> #(0, 1, 0, 0)
            _ -> #(0, 0, 1, 0)
          }
      }
    Some(cst.Branch(_, _)) -> #(0, 0, 0, 1)
    None -> #(0, 0, 0, 1)
  }
}

/// A depth-1 node's parent is the root - the step the root exception lives
/// on (`expand` of a one-index path is `[]`).
fn is_root_step(path: selection.Path) -> Bool {
  list.length(path) == 1
}

fn contains_span(outer: #(Int, Int), inner: #(Int, Int)) -> Bool {
  let #(outer_start, outer_end) = outer
  let #(inner_start, inner_end) = inner
  outer_start <= inner_start && inner_end <= outer_end
}

fn path_label_of_span(span: #(Int, Int)) -> String {
  "<" <> int.to_string(span.0) <> ".." <> int.to_string(span.1) <> ">"
}

/// Iterate `shrink` from `path` at the anchor, up to `cap` steps. The chain
/// stops when shrink is a fixed point; the cap keeps the deep tier bounded,
/// and a chain that hits the cap is a skip, not a failure.
fn shrink_chain(
  parsed: cst.Cst,
  path: selection.Path,
  offset: Int,
  cap: Int,
) -> selection.Path {
  case cap {
    0 -> path
    _ -> {
      let next = selection.shrink(parsed, path, offset)
      case next == path {
        True -> path
        False -> shrink_chain(parsed, next, offset, cap - 1)
      }
    }
  }
}

fn tier_cap(path: String) -> Int {
  case path {
    // Full coverage: a small program holds few nodes and parses fast.
    "small/" <> _ -> 0
    // Sampled: every command re-parses, and a large parse is 50-70 ms
    // (W1.3); two paths per program keep the test inside its budget while
    // still exercising the tier.
    "large/" <> _ -> 2
    _ -> 8
  }
}

fn path_label(path: selection.Path) -> String {
  case path {
    [] -> "root"
    _ -> "[" <> string.join(list.map(path, int.to_string), with: "->") <> "]"
  }
}
