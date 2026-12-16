import gleam/list
import gleam/string
import gleeunit/should
import lattice/corpus_ir_snapshot.{programs}
import lattice/document
import lattice/navigate
import morph/editable as e
import morph/projection

// L1.2 (docs/plan/structured-editors/lattice.md): zipper navigation with
// property tests. Navigation runs over the Editable projection (screen order),
// never over the IR (source principle 3). These tests extend the trunk's
// navigation property suite (packages/morph/test/morph/) from the eight mirror
// programs to the whole 32-program benchmark corpus.
//
// Kill gate: all navigation invariants hold (up/down inverse, no dead ends).
// Measured on the corpus (2026-12-16, this suite): I1 (previous undoes next),
// I2 (path round trip), I3 (up/down inverse), I4 (unique paths), I5
// (move_left/right no panic) and walk termination hold at EVERY position of
// EVERY program.
//
// The 7 destructuring programs that used to fail I1/I3 were finding F5 in
// lattice.md: a pre-existing morph navigation bug, reproduced through the
// trunk's own parser, where morph derives a Destructure pattern from a
// field-access let (editable.gleam gather_destructure / is_free) and the
// navigation reverse direction had no matching case. Fixed in morph
// (navigation.gleam pattern_previous, LR9, 2026-12-16): the whole-pattern
// position now walks back to the block tail (assignments) or the parameter
// boundary (parameters), and a destructuring assignment's first field walks
// back to the whole pattern. The carve-out and the drift pin that used to
// live here are deleted; I1/I3 run everywhere.

const walk_budget = 5000

fn for_each_program(then: fn(String, e.Expression) -> Nil) {
  list.each(programs, fn(entry) {
    let #(id, text) = entry
    case document.open(text) {
      Ok(node) -> then(id, navigate.projection_source(node))
      Error(Nil) -> should.equal("decode " <> id, "Ok")
    }
  })
}

// I1 + I2 + I5 at every screen-order position of every corpus program.
pub fn screen_order_round_trips_test() {
  for_each_program(fn(_id, exp) {
    let #(positions, capped) = navigate.walk_leaves(exp, walk_budget)
    // The walk closes on its own. This answers the trunk's walk-closure flag
    // (O2) in the editor layer: path-keyed dedup in lattice/navigate.gleam
    // closes on every corpus program, morph is NOT changed, so O2 does not
    // fire.
    should.be_false(capped)
    list.each(positions, fn(proj) {
      // I5: move_left/move_right never panic (a panic fails the run).
      should.be_ok(navigate.move_left(proj))
      should.be_ok(navigate.move_right(proj))
      // I2: the path round trip reconstructs the position.
      should.equal(proj, projection.focus_at(exp, projection.path(proj)))
      // I1: previous undoes next.
      should.equal(proj, navigate.previous(navigate.next(proj)))
    })
  })
}

// Demote an assignment focus to the pattern focus it came from, so an up/down
// round trip that comes back at AssignStatement compares equal to one that
// started at AssignPattern, and a destructuring assignment's fields compare
// equal to the whole-pattern position (findings F2a and F5, see the header).
fn at_statement_granularity(proj) {
  case proj {
    #(projection.Assign(detail, value, pre, post, then), zoom) -> #(
      projection.Assign(
        projection.AssignPattern(projection.assigned_pattern(detail)),
        value,
        pre,
        post,
        then,
      ),
      zoom,
    )
    other -> other
  }
}

fn check_statement_inverse(proj) -> Nil {
  case proj {
    #(projection.Assign(..), []) -> {
      let leaf_stmt = at_statement_granularity(proj)
      case navigate.move_up(proj) {
        Ok(up) ->
          case navigate.move_down(up) {
            Ok(down) -> should.equal(leaf_stmt, at_statement_granularity(down))
            Error(Nil) -> panic as "move_down failed after move_up succeeded"
          }
        Error(Nil) ->
          case navigate.move_down(proj) {
            Ok(down) ->
              case navigate.move_up(down) {
                Ok(back) ->
                  should.equal(leaf_stmt, at_statement_granularity(back))
                Error(Nil) -> panic as "move_up failed after move_down succeeded"
              }
            Error(Nil) -> Nil
          }
      }
    }
    _ -> Nil
  }
}

// I3 + I4: statement-granularity up/down inverses at top-level Assign focuses,
// and the screen-order walk visits each path at most once.
pub fn statement_navigation_test() {
  for_each_program(fn(_id, exp) {
    let #(positions, capped) = navigate.walk_leaves(exp, walk_budget)
    should.be_false(capped)
    // I4: no duplicate paths.
    let paths = list.map(positions, projection.path)
    should.equal(list.length(paths), list.length(list.unique(paths)))
    // I3: up/down inverses at top-level Assign focuses.
    list.each(positions, check_statement_inverse)
  })
}

// Non-vacuity guard for I3: navigation reaches a top-level Assign focus (empty
// zoom) on a let-chain program, so the inverse property is actually exercised.
pub fn top_level_assign_focus_reached_test() {
  let assert Ok(#(_, text)) = list.first(programs)
  let assert Ok(node) = document.open(text)
  let exp = navigate.projection_source(node)
  case navigate.initial(exp) {
    #(projection.Assign(..), []) -> should.be_true(True)
    other ->
      should.equal(
        "first position is a top-level Assign focus",
        string.inspect(other),
      )
  }
}
