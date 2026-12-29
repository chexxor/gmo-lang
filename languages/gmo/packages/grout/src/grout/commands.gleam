//// The headless command surface (grout.md §6/§6b; the E2E task drives exactly
//// this): one `State`, one total `apply`, one binding from keystrokes to
//// commands.
////
//// The state is the holes document plus the V1 cursor plus the in-progress
//// token — and nothing else:
////
//// - `doc` — the IR with Vacants (the holes model);
//// - `sel` — the V1 cursor, `Sel(anchor_shard, focus_shard)` over the layout;
//// - `token` — the in-progress token of §6b, `""` when none.
////
//// The shard layout is DERIVED, never authoritative: it is a pure function
//// of the document, cached in `State.layout` and recomputed only when the
//// document changes. The V1 posture re-projected on every command, which
//// made a pure motion pay a full IR→text rebuild (measured 2026-12-25:
//// motion ≈ project, 29–104 ms on the large corpus, cursor step ≤0.11 ms);
//// the cache keeps that cost on edits, where the document actually moved.
////
//// The key map: V1's motions keep the frozen §6b bindings (Tab/Shift-Tab,
//// Enter, Escape, ctrl+alt+s / ctrl+alt+up / ctrl+alt+down, arrows, typing,
//// the closing-delimiter rule). The V2 insert family binds the commands.md
//// vocabulary to fresh keys — the CLI TUI precedent (`v` insert_variable,
//// `c` call_function, `r` create_record, `m` insert_case) is the model: a
//// structural command carries its arguments the way a palette entry does, and
//// the binding table below is recorded in the V2 Review entry. V2's
//// keystroke script is the interaction regression net: it exercises the frozen
//// motions and these bindings, and a key that moves afterwards stops being a
//// regression net.
////
//// Every command is total over `(state, command)`: a command that does not
//// apply at the cursor returns a `create.Refusal` with a reason, and the state
//// is untouched (the holes posture — nothing is refused halfway).
////
//// V3 adds the repair family: `Delete` (clear-on-delete — the node at the
//// cursor becomes a `Vacant`, always legal) and `RemoveMember` (chain surgery
//// with W3.5's recorded refusal classes). The bindings join V2's table in the
//// V3 Review entry.
////
//// V3.5 adds the backpack family: `PickUp` (cut the selection into the
//// backpack, vacating the covered nodes) and `PutDown` (splice the held
//// contents at the cursor). The motions are guidance-gated while the backpack
//// is held: balanced contents move freely, imbalanced contents only traverse
//// past balanced ranges (tylr §3.2).
////
//// V4 adds the membrane: `FillWith` fills the cursor's hole with a term — a
//// body whose type does not fit goes INSIDE the hole (§7.3, review B2): the
//// document keeps the hole (and its expected type), the body and the verdict
//// become the hole's membrane record, and the error text lives AT the hole.
//// Membranes are editor state beside the document, ephemeral; full undo
//// (selection + membrane state through every edit) is P7/V6.
////
//// V6 adds the history: `State` carries the undo/redo stacks (lattice's
//// buffer pattern, reused by pattern — O-G5-A), every edit command records
//// the pre-command state as a WHOLE-state snapshot (P7: undo restores
//// document + selection + membrane state exactly; the snapshot is the whole
//// state because `PickUp` also moves backpack contents), motions and token
//// rules do not record (the buffer rule: one edit = one entry), and
//// `Undo`/`Redo` restore the snapshot with the fresh stacks around it.

import eyg/ir/tree as ir
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import grout/backpack.{type Backpack}
import grout/create.{type MemberKind, type Refusal, type WrapKind}
import grout/cursor.{
  type Sel, Sel, bounds, caret_backward, caret_column, caret_forward, expand,
  move_up, move_visual, next, next_vacant, prev_vacant, previous, shrink,
  step_past_delimiter,
}
import grout/history.{type History}
import grout/membrane.{type Membranes}
import grout/probe.{type Probes}
import grout/projection
import grout/repair
import grout/shards.{type Shard, at}
import holes/document
import tiles/tile.{type Kind, Brace, Paren, Square}

/// The editor state: the document, the cursor, the in-progress token, the
/// (V3.5) backpack and the (V4) membranes — editor state, never document state
/// (the §7.3 membrane precedent): the document stays a legal IR document at
/// every state.
pub type State {
  State(
    doc: ir.Node(Nil),
    sel: Sel,
    token: String,
    backpack: Option(Backpack),
    membranes: Membranes,
    /// The undo/redo stacks (V6, P7): whole-state snapshots, most recent
    /// first. A snapshot's own history is always EMPTY — `record` strips it
    /// before pushing and undo/redo build the fresh stacks around the
    /// restored snapshot; the invariant is what keeps the stacks from
    /// nesting (history.gleam's module doc).
    history: History(State),
    /// The (T4) probes: node path -> probe, editor state beside the
    /// document like membranes (plan §4B decision: inside State, so undo
    /// restores probes with the snapshot). Never in the document.
    probes: Probes,
    /// The (round 4, Milestone 1) intra-shard caret: grapheme offset into
    /// the focus shard's text. Set to the end of the focus shard on shard
    /// motions; moved within the token while a rename edit is in progress.
    caret: Int,
    /// The (round 4, Milestone 1) rename edit in progress: the path of the
    /// `Variable` leaf being renamed, or `None` for a hole token / no edit.
    /// The leaf never moves until `CommitToken` lands `create.rename_variable`.
    edit: Option(List(Int)),
    /// The (P2) remembered column for visual (row) motion: refreshed on
    /// horizontal motions from `caret_column`, preserved across
    /// `MoveVisualUp`/`MoveVisualDown` so a short row does not drag the
    /// column (Hazel's `Select.vertical`).
    target_col: Int,
    /// The cached projection of `doc` (text + shards), or `None` when not
    /// yet computed. Invariant: when `Some`, it is `projection.project(doc)`
    /// for the state's CURRENT doc — every doc-changing return sets it
    /// from its fresh projection, every other return preserves it via
    /// `..state`. `apply` fills it on first use and reuses it across
    /// motions, so a selection costs the step, not the rebuild.
    layout: Option(projection.Projected),
  )
}

/// The empty root hole — every build starts here (the lattice LR5 posture).
pub fn initial() -> State {
  State(
    doc: create.seed(),
    sel: Sel(anchor: 0, focus: 0),
    token: "",
    backpack: backpack.empty(),
    membranes: membrane.empty(),
    history: history.empty(),
    probes: probe.empty(),
    caret: 0,
    edit: None,
    target_col: 0,
    layout: None,
  )
}

/// Every command the surface applies: the V1 frozen motions, the §6b token
/// rules, and the V2 insert family (the commands.md vocabulary at the cursor).
pub type Command {
  // V1 frozen motion map (§6b) — the keys do not move until V7.
  /// Move to the next shard.
  MoveNext
  /// Move to the previous shard.
  MovePrevious
  /// Move up to the enclosing node's first shard.
  MoveUp
  /// Move one grapheme forward (P2, Shift+Right): inside the focus
  /// shard, crossing into the next shard at its end.
  CaretForward
  /// Move one grapheme back (P2, Shift+Left).
  CaretBackward
  /// Move one visual row up at the remembered target column (P2).
  MoveVisualUp
  /// Move one visual row down at the remembered target column (P2).
  MoveVisualDown
  /// Expand the selection to the enclosing node's span.
  Expand
  /// Shrink the selection.
  Shrink
  /// Next hole (Tab).
  NextHole
  /// Previous hole (Shift-Tab).
  PrevHole
  /// Step past a closing delimiter typed inside a group.
  StepPastDelimiter(Kind)
  // §6b token rules.
  /// Type a character: opens or extends the in-progress token at the cursor's
  /// hole. Refused when the cursor is not at a hole.
  TypeChar(String)
  /// Commit the in-progress token to a leaf (the lexical shape decides).
  CommitToken
  /// Abandon the in-progress token, then shrink to one shard (Escape).
  AbandonToken
  /// Begin editing the leaf at the cursor: seed the in-progress token
  /// with the leaf's surface text (`31`, `"Hazel"`, `!int_add`)
  /// and set the caret at its end, so typing edits the leaf in place
  /// and Enter lands it through `token_replace`. The node-mode
  /// entry point for changing a leaf's contents. Not recorded.
  EditNode
  /// Delete the grapheme before the caret while a token is in progress
  /// (a rename edit or a hole token); with no token in progress, behave
  /// exactly as `Delete` (clear-on-delete). Not recorded (like `TypeChar`);
  /// the commit records.
  Backspace
  /// Set the intra-shard caret to a grapheme offset, clamped to the focus
  /// shard's text (the token's grapheme count while a rename edit is in
  /// progress). No document change, not recorded: the host's channel for
  /// a click's intra-shard offset.
  SetCaret(Int)
  /// Extend the selection's focus to shard `index` (clamped), keeping the
  /// anchor — the host's channel for a mouse drag. No document change,
  /// not recorded; the caret lands at the end of the new focus shard.
  SelectTo(Int)
  // V2 structural commands (the insert family + wrap).
  /// Wrap at the cursor in a kind, with the kind's label.
  Wrap(WrapKind, String)
  /// Insert a chain member at the cursor's spine.
  InsertMember(MemberKind, String)
  /// Insert a sibling hole among the cursor's siblings.
  InsertSibling(String)
  /// Extract-let: bind the term at the cursor to a name.
  Abstract(String)
  /// Split: hollow out the structural term at the cursor. The snippet split
  /// hands back has nowhere to live until V3.5's backpack — V2 records the
  /// split and drops the snippet (the trigger is recorded, not hidden).
  Split
  // V2 leaf family — the producers for every corpus node shape.
  InsertVariable(String)
  InsertInteger(Int)
  InsertString(String)
  InsertBuiltin(String)
  InsertReference(String)
  InsertTagged(String)
  InsertFieldAccess(String)
  InsertOverwrite(String)
  InsertEmpty
  InsertNoCases
  InsertHole
  InsertSpread
  /// Replace a match chain's `NoCases` terminator with a hole — the else
  /// branch's expression takes its place (the corpus's else-terminated chain).
  InsertElse
  /// V3 repair family: clear-on-delete — the node at the cursor becomes a
  /// `Vacant`, in place. Always legal (the holes posture): a builtin's
  /// argument slot holds the hole, the spine intact (N2's rule).
  Delete
  /// V3 repair family: remove the chain member that contains the cursor's
  /// node and repair the spine; the refusals carry W3.5's classes (the `f()`
  /// class, the empty-match class).
  RemoveMember
  /// V3.5 backpack: pick the selection up into the backpack. The maximal
  /// covered nodes are cleared to `Vacant`; the range's shards and text go
  /// into the backpack. Refused when the backpack already holds something.
  PickUp
  /// V3.5 backpack: put the held contents down at the cursor — replace the
  /// cursor's `Vacant` shard (the fill landing), or insert before the
  /// cursor's shard. The spliced text must partition cleanly and re-parse;
  /// the vacated slots stay vacated (cut semantics).
  PutDown
  /// V4 membrane fill: fill the cursor's hole with the given term body. A
  /// body whose type FITS the hole's position is accepted — the hole becomes
  /// the term, no membrane. A body that does not fit goes INSIDE the hole
  /// (§7.3, review B2): the document keeps the hole and its expected type,
  /// and the body + the checker's verdict become the hole's membrane record —
  /// the error text lives AT the hole, never "the program is ill-typed".
  FillWith(body: ir.Node(Nil))
  /// T4 probe: toggle the probe at the cursor's node — none becomes
  /// ShowAll, ShowAll becomes ShowOne, ShowOne detaches (probe.toggle).
  /// Editor state only: the document never moves.
  ToggleProbe
  /// V6 history: restore the most recent snapshot — document, selection,
  /// token, backpack and membranes move together (P7). Refused on an empty
  /// undo stack ("nothing to undo") — the surface refuses, never guesses.
  Undo
  /// V6 history: restore the most recently undone snapshot. Refused on an
  /// empty redo stack.
  Redo
}

/// Apply one command. The shard layout is re-projected from the document
/// first; a projection refusal is itself a refusal (the document is never left
/// in a state the surface cannot see). An edit command records the
/// pre-command state on the undo stack (V6, P7); a refused command records
/// nothing — the state is untouched, and so is the history.
pub fn apply(state: State, cmd: Command) -> Result(State, Refusal) {
  // Reuse the cached layout when the document has not changed since it
  // was projected; only a `None` layout (first command, or a manually
  // built state) pays for a fresh projection here. Doc-changing returns
  // in `go` set the fresh layout themselves, so a cached layout is
  // always the projection of the state's current document.
  let projected = case state.layout {
    Some(cached) -> Ok(cached)
    None -> projection.project(state.doc)
  }
  let result = case projected {
    Ok(projected) -> go(state, projected.text, projected.shards, cmd)
    Error(projection.Unrepresentable(what, path)) ->
      Error(inherent(
        "projection refused: " <> what <> " at " <> path_text(path),
      ))
  }
  case records(cmd), result {
    True, Ok(fresh) -> Ok(record(state, cache_layout(fresh, projected)))
    _, Ok(fresh) -> Ok(cache_layout(fresh, projected))
    _, other -> other
  }
}

/// Fill a return's empty layout cache from the projection this command
/// ran over. Doc-changing returns already carry the fresh projection
/// (their `Some` wins); motion returns preserve the state's cache.
fn cache_layout(
  state: State,
  projected: Result(projection.Projected, projection.ProjectionError),
) -> State {
  case state.layout, projected {
    None, Ok(p) -> State(..state, layout: Some(p))
    _, _ -> state
  }
}

/// The commands that record an edit: the family that moves the document, the
/// membranes, the backpack or a token's landing. Motions (selection only) and
/// the token rules do not record — the buffer rule, one edit = one entry, and
/// navigation is not an edit (lattice's buffer, L0.4); undo/redo move between
/// the stacks, they do not edit.
fn records(cmd: Command) -> Bool {
  case cmd {
    MoveNext
    | MovePrevious
    | MoveUp
    | CaretForward
    | CaretBackward
    | MoveVisualUp
    | MoveVisualDown
    | Expand
    | Shrink
    | NextHole
    | PrevHole
    | StepPastDelimiter(_) -> False
    TypeChar(_)
    | AbandonToken
    | EditNode
    | Backspace
    | SetCaret(_)
    | SelectTo(_) -> False
    Undo | Redo -> False
    _ -> True
  }
}

/// Record an edit: the pre-command state — its history stripped (the snapshot
/// invariant, history.gleam) — goes on the undo stack; the redo stack clears
/// (push does it).
fn record(state: State, fresh: State) -> State {
  State(..fresh, history: history.push(state.history, strip(state)))
}

/// The state with its history stripped — the snapshot invariant.
fn strip(state: State) -> State {
  State(..state, history: history.empty())
}

/// Rebuild the state from a popped snapshot: document, selection, token,
/// backpack and membranes move together (P7 — the selection's shard indices
/// stay valid because the snapshot's document IS the document they were made
/// over), and the history is the caller's.
fn restore(snapshot: State, fresh: History(State)) -> State {
  State(
    doc: snapshot.doc,
    sel: snapshot.sel,
    token: snapshot.token,
    backpack: snapshot.backpack,
    membranes: snapshot.membranes,
    history: fresh,
    probes: snapshot.probes,
    caret: snapshot.caret,
    edit: snapshot.edit,
    target_col: snapshot.target_col,
    layout: snapshot.layout,
  )
}

fn go(
  state: State,
  text: String,
  shards: List(Shard),
  cmd: Command,
) -> Result(State, Refusal) {
  let State(
    doc: doc,
    sel: sel,
    token: token,
    backpack: held,
    membranes: membranes,
    history: hist,
    probes: probes,
    caret: caret,
    edit: edit,
    target_col: _target_col,
    layout: _layout,
  ) = state
  case cmd {
    // -- V1 frozen motions: the document does not move. With a held backpack
    // the guidance rule gates every motion (tylr §3.2): balanced contents move
    // freely; imbalanced contents only traverse past balanced ranges. -------
    MoveNext ->
      case edit {
        Some(_) if token != "" ->
          Ok(State(..state, caret: int.min(caret + 1, grapheme_count(token))))
        _ -> guided(state, text, shards, next(shards, sel))
      }
    MovePrevious ->
      case edit {
        Some(_) if token != "" ->
          Ok(State(..state, caret: int.max(caret - 1, 0)))
        _ -> guided(state, text, shards, previous(shards, sel))
      }
    MoveUp -> guided(state, text, shards, move_up(shards, sel))
    CaretForward ->
      case edit {
        Some(_) if token != "" ->
          Ok(State(..state, caret: int.min(caret + 1, grapheme_count(token))))
        _ ->
          case caret_forward(text, shards, sel, caret) {
            #(new_sel, new_caret) ->
              Ok(
                State(
                  ..state,
                  sel: new_sel,
                  caret: new_caret,
                  target_col: caret_column(text, shards, new_sel, new_caret),
                ),
              )
          }
      }
    CaretBackward ->
      case edit {
        Some(_) if token != "" ->
          Ok(State(..state, caret: int.max(caret - 1, 0)))
        _ ->
          case caret_backward(text, shards, sel, caret) {
            #(new_sel, new_caret) ->
              Ok(
                State(
                  ..state,
                  sel: new_sel,
                  caret: new_caret,
                  target_col: caret_column(text, shards, new_sel, new_caret),
                ),
              )
          }
      }
    MoveVisualUp -> visual(state, text, shards, True)
    MoveVisualDown -> visual(state, text, shards, False)
    Expand -> guided(state, text, shards, expand(shards, sel))
    Shrink -> guided(state, text, shards, shrink(shards, sel))
    NextHole -> guided(state, text, shards, next_vacant(doc, shards, sel))
    PrevHole -> guided(state, text, shards, prev_vacant(doc, shards, sel))
    StepPastDelimiter(kind) ->
      case step_past_delimiter(text, shards, sel, kind) {
        Some(new_sel) -> guided(state, text, shards, new_sel)
        None -> Error(inherent("no delimiter to step past here"))
      }
    // -- §6b token rules -----------------------------------------------------
    TypeChar(char) -> {
      // Hazel's `wrap_quote` (Insert.re): typing `"` over a selection
      // wraps the selected text in quotes instead of inserting a quote
      // into it. Grout's selection renders from the focus shard's start
      // to the caret, so the wrap fires when the caret reaches the end
      // of a single Leaf shard — the whole word is selected. A partial
      // caret selection falls through to the name-edit/token rules
      // below: a leaf cannot split into a string plus a remainder.
      // The wrap is a document edit, so it records history (the
      // ordinary TypeChar token rules do not).
      case
        char == "\""
        && token == ""
        && edit == None
        && quote_wrap_target(doc, text, shards, sel, caret)
      {
        True ->
          leaf(held, membranes, probes, shards, sel, hist, fn(path) {
            create.wrap_in_string(doc, path)
          })
          |> result.map(fn(fresh) { record(state, fresh) })
        False -> {
          let path = cursor_path(shards, sel)
          case edit {
            Some(edit_path) ->
              case path == edit_path {
                False ->
                  Error(inherent(
                    "finish the name edit first: Enter commits, Escape abandons",
                  ))
                True ->
                  Ok(
                    State(
                      ..state,
                      token: insert_grapheme_at(token, caret, char),
                      caret: caret + 1,
                      edit: Some(edit_path),
                    ),
                  )
              }
            None ->
              case at(doc, path) {
                Ok(#(ir.Vacant, _)) ->
                  Ok(
                    State(
                      ..state,
                      token: token <> char,
                      caret: grapheme_count(token) + 1,
                      edit: None,
                    ),
                  )
                Ok(_) ->
                  // Any leaf seeds an in-place edit from its surface
                  // text (text mode: typing at `31` or `"Hazel"`
                  // edits it directly). Non-leaves refuse.
                  case create.leaf_token_text(doc, path) {
                    Ok(surface) ->
                      Ok(
                        State(
                          ..state,
                          token: insert_grapheme_at(surface, caret, char),
                          caret: caret + 1,
                          edit: Some(path),
                        ),
                      )
                    Error(_) -> Error(inherent("typing edits a hole or a leaf"))
                  }
                Error(_) -> Error(inherent("no node at the cursor"))
              }
          }
        }
      }
    }
    CommitToken ->
      case token {
        "" -> Error(inherent("no token in progress"))
        _ ->
          case edit {
            Some(path) ->
              result.map(create.token_replace(doc, path, token), fn(new_doc) {
                #(path, new_doc)
              })
              |> rebuild(
                fn(_root, fresh, rename_path) { sel_at(fresh, rename_path) },
                "",
                held,
                membranes,
                probes,
                hist,
              )
            None -> {
              let path = cursor_path(shards, sel)
              result.map(create.token_commit(doc, path, token), fn(new_doc) {
                #(path, new_doc)
              })
              // The commit ends the token (§6b): the next typed character opens a
              // fresh one at whatever hole the landing rule puts the cursor on.
              |> rebuild(land_new_hole, "", held, membranes, probes, hist)
            }
          }
      }
    EditNode ->
      case token == "" && edit == None {
        True ->
          case create.leaf_token_text(doc, cursor_path(shards, sel)) {
            Ok(surface) ->
              Ok(
                State(
                  ..state,
                  token: surface,
                  caret: grapheme_count(surface),
                  edit: Some(cursor_path(shards, sel)),
                ),
              )
            Error(_) -> Error(inherent("no leaf to edit at the cursor"))
          }
        False -> Error(inherent("finish the in-progress token first"))
      }
    AbandonToken -> {
      let new_sel = shrink(shards, sel)
      Ok(
        State(
          ..state,
          sel: new_sel,
          token: "",
          caret: focus_span_length(shards, new_sel),
          edit: None,
        ),
      )
    }
    Backspace ->
      case token {
        "" ->
          case string_quote_edge(text, doc, shards, sel, caret, True) {
            True ->
              structural(held, membranes, probes, shards, sel, hist, fn(path) {
                create.unwrap_string(doc, path)
              })
            False ->
              structural(held, membranes, probes, shards, sel, hist, fn(path) {
                repair.clear(doc, path)
              })
          }
        _ ->
          case edit {
            Some(edit_path) ->
              Ok(
                State(
                  ..state,
                  token: delete_grapheme_before(token, caret),
                  caret: int.max(caret - 1, 0),
                  edit: Some(edit_path),
                ),
              )
            None ->
              Ok(
                State(
                  ..state,
                  token: delete_last_grapheme(token),
                  caret: int.max(grapheme_count(token) - 1, 0),
                ),
              )
          }
      }
    SetCaret(offset) ->
      Ok(
        State(
          ..state,
          caret: int.min(int.max(offset, 0), case edit {
            Some(_) -> grapheme_count(token)
            None -> focus_span_length(shards, sel)
          }),
        ),
      )
    SelectTo(index) ->
      Ok(
        State(
          ..state,
          sel: Sel(
            anchor: sel.anchor,
            focus: int.min(int.max(index, 0), list.length(shards) - 1),
          ),
          caret: focus_span_length(
            shards,
            Sel(
              anchor: sel.anchor,
              focus: int.min(int.max(index, 0), list.length(shards) - 1),
            ),
          ),
        ),
      )
    // -- V2 structural commands: the cursor lands on the first new hole -----
    Wrap(kind, label) ->
      structural(held, membranes, probes, shards, sel, hist, fn(path) {
        create.wrap(doc, path, kind, label)
      })
    InsertMember(kind, label) ->
      structural_resolved(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_member_resolved(doc, path, kind, label)
      })
    InsertSibling(label) ->
      structural_resolved(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_sibling_resolved(doc, path, label)
      })
    Abstract(name) ->
      structural(held, membranes, probes, shards, sel, hist, fn(path) {
        create.abstract(doc, path, name)
      })
    Split ->
      structural(held, membranes, probes, shards, sel, hist, fn(path) {
        create.split(doc, path) |> result.map(fn(pair) { pair.0 })
      })
    InsertSpread ->
      structural(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_spread(doc, path)
      })
    InsertElse ->
      structural_resolved(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_else_resolved(doc, path)
      })
    // -- V3 repair family: clear-on-delete and chain surgery ----------------
    Delete ->
      case
        token == "" && string_quote_edge(text, doc, shards, sel, caret, False)
      {
        True ->
          structural(held, membranes, probes, shards, sel, hist, fn(path) {
            create.unwrap_string(doc, path)
          })
        False ->
          structural(held, membranes, probes, shards, sel, hist, fn(path) {
            repair.clear(doc, path)
          })
      }
    RemoveMember ->
      structural(held, membranes, probes, shards, sel, hist, fn(path) {
        repair.remove_member(doc, path)
      })
    // -- V3.5 backpack family ------------------------------------------------
    PickUp ->
      case held {
        Some(_) -> Error(inherent("backpack already held"))
        None ->
          case backpack.pick_up(doc, shards, sel) {
            Error(refusal) -> Error(refusal)
            Ok(#(new_doc, picked)) ->
              case projection.project(new_doc) {
                Ok(projected_after) ->
                  Ok(
                    State(
                      ..state,
                      doc: new_doc,
                      sel: land_after_pickup(
                        new_doc,
                        projected_after.shards,
                        shards,
                        sel,
                      ),
                      token: "",
                      backpack: Some(picked),
                      caret: 0,
                      edit: None,
                      layout: Some(projected_after),
                    ),
                  )
                Error(projection.Unrepresentable(what, bad_path)) ->
                  Error(inherent(
                    "projection refused: "
                    <> what
                    <> " at "
                    <> path_text(bad_path),
                  ))
              }
          }
      }
    PutDown ->
      case held {
        None -> Error(inherent("backpack empty"))
        Some(picked) ->
          case backpack.put_down(doc, shards, picked, sel) {
            Error(refusal) -> Error(refusal)
            Ok(new_doc) ->
              case projection.project(new_doc) {
                Ok(projected_after) ->
                  Ok(
                    State(
                      ..state,
                      doc: new_doc,
                      sel: land_after_putdown(
                        projected_after.shards,
                        shards,
                        sel,
                      ),
                      token: "",
                      backpack: backpack.empty(),
                      caret: 0,
                      edit: None,
                      layout: Some(projected_after),
                    ),
                  )
                Error(projection.Unrepresentable(what, bad_path)) ->
                  Error(inherent(
                    "projection refused: "
                    <> what
                    <> " at "
                    <> path_text(bad_path),
                  ))
              }
          }
      }
    // -- V4 membrane family: a fill whose type does not fit goes INSIDE the hole
    FillWith(body) ->
      case
        with_path(shards, sel, fn(path) {
          membrane_fill(doc, membranes, path, body)
        })
      {
        Error(refusal) -> Error(refusal)
        Ok(#(path, #(new_doc, fresh_membranes))) ->
          case projection.project(new_doc) {
            Ok(projected_after) ->
              Ok(
                State(
                  ..state,
                  doc: new_doc,
                  sel: sel_at(projected_after.shards, path),
                  token: "",
                  membranes: fresh_membranes,
                  caret: 0,
                  edit: None,
                  layout: Some(projected_after),
                ),
              )
            Error(projection.Unrepresentable(what, bad_path)) ->
              Error(inherent(
                "projection refused: " <> what <> " at " <> path_text(bad_path),
              ))
          }
      }
    // -- T4 probe: toggle at the cursor's node, document untouched ---------
    // A pattern key (`let {name, age} = …`) takes the destructuring
    // head's path, which the trace never steps on; resolve it to the
    // field-extraction binding (`Apply(Select(name), Variable("$"))`)
    // so the probe reports the field's value, not "no value".
    ToggleProbe ->
      Ok(
        State(
          ..state,
          probes: probe.toggle(
            probes,
            pattern_binding_path(doc, shards, sel)
              |> option.unwrap(cursor_path(shards, sel)),
          ),
          caret: 0,
          edit: None,
        ),
      )
    // -- V6 history: undo/redo over whole-state snapshots (P7) --------------
    Undo ->
      case token {
        // Mid-token, undo steps the token back one grapheme — the
        // Backspace rule — instead of popping a snapshot recorded
        // before the token opened: typing does not record history
        // (the buffer rule), so a history pop would jump to an
        // unrelated earlier edit while the typed text stayed on
        // screen. At caret 0 of a rename there is no grapheme
        // before the caret to step back over, so the rename is
        // abandoned instead. Once the token is empty, undo falls
        // through to the history below.
        "" ->
          case history.undo(hist, strip(state)) {
            Error(Nil) -> Error(inherent("nothing to undo"))
            Ok(#(snapshot, fresh)) -> Ok(restore(snapshot, fresh))
          }
        _ ->
          case edit {
            Some(_) if caret > 0 ->
              Ok(
                State(
                  ..state,
                  token: delete_grapheme_before(token, caret),
                  caret: int.max(caret - 1, 0),
                ),
              )
            Some(_) -> Ok(State(..state, token: "", caret: 0, edit: None))
            None ->
              Ok(
                State(
                  ..state,
                  token: delete_last_grapheme(token),
                  caret: int.max(grapheme_count(token) - 1, 0),
                ),
              )
          }
      }
    Redo ->
      case history.redo(hist, strip(state)) {
        Error(Nil) -> Error(inherent("nothing to redo"))
        Ok(#(snapshot, fresh)) -> Ok(restore(snapshot, fresh))
      }
    // -- V2 leaf family: the cursor lands on the inserted leaf ---------------
    InsertVariable(label) ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_variable(doc, path, label)
      })
    InsertInteger(value) ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_integer(doc, path, value)
      })
    InsertString(value) ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_string(doc, path, value)
      })
    InsertBuiltin(identifier) ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_builtin(doc, path, identifier)
      })
    InsertReference(location) ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_reference(doc, path, location)
      })
    InsertTagged(label) ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_tagged(doc, path, label)
      })
    InsertFieldAccess(label) ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_field_access(doc, path, label)
      })
    InsertOverwrite(label) ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_overwrite(doc, path, label)
      })
    InsertEmpty ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_empty(doc, path)
      })
    InsertNoCases ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_no_cases(doc, path)
      })
    InsertHole ->
      leaf(held, membranes, probes, shards, sel, hist, fn(path) {
        create.insert_hole(doc, path)
      })
  }
}

// ---------------------------------------------------------------------------
// position resolution and state rebuilding
// ---------------------------------------------------------------------------

/// A structural command: resolve the cursor's path, run the action, rebuild the
/// state with the cursor on the first new hole.
fn structural(
  held: Option(Backpack),
  membranes: Membranes,
  probes: Probes,
  shards: List(Shard),
  sel: Sel,
  hist: History(State),
  action: fn(List(Int)) -> Result(ir.Node(Nil), Refusal),
) -> Result(State, Refusal) {
  with_path(shards, sel, fn(path) {
    result.map(action(path), fn(new_doc) { #(path, new_doc) })
  })
  |> rebuild(land_new_hole, "", held, membranes, probes, hist)
}

/// A structural command whose action climbs (chain members, else): the
/// action returns the resolved path it landed on, and the landing rule
/// searches under THAT path — the new hole lives under the climbed chain
/// root, not under the cursor's shard path (F-G1/F-G2).
fn structural_resolved(
  held: Option(Backpack),
  membranes: Membranes,
  probes: Probes,
  shards: List(Shard),
  sel: Sel,
  hist: History(State),
  action: fn(List(Int)) -> Result(#(List(Int), ir.Node(Nil)), Refusal),
) -> Result(State, Refusal) {
  with_path(shards, sel, fn(path) { action(path) })
  |> rebuild(land_new_hole, "", held, membranes, probes, hist)
}

/// A leaf command: the same, but the cursor lands on the inserted leaf.
fn leaf(
  held: Option(Backpack),
  membranes: Membranes,
  probes: Probes,
  shards: List(Shard),
  sel: Sel,
  hist: History(State),
  action: fn(List(Int)) -> Result(ir.Node(Nil), Refusal),
) -> Result(State, Refusal) {
  with_path(shards, sel, fn(path) {
    result.map(action(path), fn(new_doc) { #(path, new_doc) })
  })
  |> rebuild(
    fn(_root, fresh, path) { sel_at(fresh, path) },
    "",
    held,
    membranes,
    probes,
    hist,
  )
}

/// The membrane fill: classify the body at the hole. A body that FITS the
/// hole's position is accepted — the document takes the term and no membrane is
/// created. A body that does not fit goes INSIDE the hole (§7.3, review B2):
/// the document keeps the hole and its expected type, and the body + the
/// verdict become the hole's membrane record — the error text lives AT the
/// hole. The refusals are the language's own: the cursor is not at a hole, or
/// the pure context stops at a reference it cannot resolve.
fn membrane_fill(
  doc: ir.Node(Nil),
  membranes: Membranes,
  hole: List(Int),
  body: ir.Node(Nil),
) -> Result(#(List(Int), #(ir.Node(Nil), Membranes)), Refusal) {
  case membrane.classify(doc, hole, body) {
    Error(membrane.NotAHole(edit_error)) ->
      Error(inherent(fill_refusal_text(edit_error)))
    Error(membrane.Lookup(_)) ->
      Error(inherent(
        "fill cannot classify: the pure context stops at a reference the host must resolve",
      ))
    Ok(found) ->
      case membrane.is_fit(found) {
        True ->
          case document.fill(doc, hole, body) {
            // A fitting fill clears any membrane the hole carried: the
            // stale verdict must not outlive the hole it belonged to.
            Ok(new_doc) ->
              Ok(#(hole, #(new_doc, membrane.detach(membranes, hole))))
            // Unreachable: classify filled the same hole through the same
            // document, so the fill cannot refuse where classify did not.
            Error(_) -> Error(inherent("fill refused"))
          }
        False -> Ok(#(hole, #(doc, membrane.attach(membranes, hole, found))))
      }
  }
}

/// The fill refusal text — the cursor's node is not a fillable hole.
fn fill_refusal_text(edit_error: document.EditError) -> String {
  case edit_error {
    document.NoNode -> "no node at the cursor"
    document.NotAHole -> "fill lands at a hole"
    // Unreachable from `fill` (they are abstract's and split's refusals):
    // rendered rather than crashed, so the surface stays total.
    document.AlreadyAHole -> "the position is already a hole"
    document.NotStructural -> "not a structural position"
  }
}

/// Run `action` at the cursor's path. The action returns the new document (or
/// a refusal); `with_path` only resolves the position.
fn with_path(
  shards: List(Shard),
  sel: Sel,
  action: fn(List(Int)) -> Result(#(List(Int), a), Refusal),
) -> Result(#(List(Int), a), Refusal) {
  let path = cursor_path(shards, sel)
  action(path)
}

/// The text length (span end minus span start) of the focus shard, or 0
/// when the focus names no shard — the caret's end-of-shard landing.
/// Whether the cursor sits at a quote of a string literal, so
/// Delete/Backspace should unwrap the string (both quotes go, the
/// contents become a variable — Hazel's `unwrap_quote`) instead of
/// clearing the whole node. Forward: caret at the opening quote or
/// just inside it. Backward: caret after the closing quote or just
/// inside it. Only a single-shard selection on a `String` node counts.
fn string_quote_edge(
  text: String,
  doc: ir.Node(Nil),
  shards: List(Shard),
  sel: Sel,
  caret: Int,
  backward: Bool,
) -> Bool {
  case sel.anchor == sel.focus {
    False -> False
    True ->
      case shard_at(shards, sel.focus), at(doc, cursor_path(shards, sel)) {
        Some(shard), Ok(#(ir.String(_), _)) ->
          case string.slice(text, shard.span.0, shard.span.1 - shard.span.0) {
            "" -> False
            quoted ->
              string.first(quoted) == Ok("\"")
              && string.last(quoted) == Ok("\"")
              && case backward {
                True ->
                  caret == grapheme_count(quoted)
                  || caret == grapheme_count(quoted) - 1
                False -> caret == 0 || caret == 1
              }
          }
        _, _ -> False
      }
  }
}

/// Whether typing `"` should wrap the selection in quotes (Hazel's
/// `wrap_quote`): a single-shard selection whose caret reaches the end
/// of the focus shard — the whole leaf word is selected — on a
/// variable, tag or integer node. The surface text is the shard's own
/// span, so the selection is exactly the node's text; partial caret
/// selections and other node kinds fall through to the name-edit /
/// token rules.
fn quote_wrap_target(
  doc: ir.Node(Nil),
  text: String,
  shards: List(Shard),
  sel: Sel,
  caret: Int,
) -> Bool {
  case sel.anchor == sel.focus, caret > 0 {
    True, True ->
      case shard_at(shards, sel.focus), at(doc, cursor_path(shards, sel)) {
        Some(shard), Ok(#(ir.Variable(_), _))
        | Some(shard), Ok(#(ir.Tag(_), _))
        | Some(shard), Ok(#(ir.Integer(_), _))
        ->
          case shard.role {
            shards.Leaf ->
              caret
              == grapheme_count(string.slice(
                text,
                shard.span.0,
                shard.span.1 - shard.span.0,
              ))
            _ -> False
          }
        _, _ -> False
      }
    _, _ -> False
  }
}

fn focus_span_length(shards: List(Shard), sel: Sel) -> Int {
  case shard_at(shards, sel.focus) {
    Some(shard) -> shard.span.1 - shard.span.0
    None -> 0
  }
}

/// Grapheme count — the caret's unit (never bytes).
fn grapheme_count(text: String) -> Int {
  list.length(string.to_graphemes(text))
}

/// Insert `char` at grapheme offset `caret` (clamped), preserving the rest.
fn insert_grapheme_at(text: String, caret: Int, char: String) -> String {
  let graphemes = string.to_graphemes(text)
  let #(before, after) = split_graphemes(graphemes, int.max(caret, 0))
  string.join(list.append(before, [char, ..after]), "")
}

/// Drop the grapheme before `caret` (clamped); at offset 0, unchanged.
fn delete_grapheme_before(text: String, caret: Int) -> String {
  let graphemes = string.to_graphemes(text)
  let #(before, after) = split_graphemes(graphemes, int.max(caret, 0))
  case before {
    [] -> text
    _ ->
      string.join(
        list.append(list.take(before, list.length(before) - 1), after),
        "",
      )
  }
}

/// Drop the last grapheme; the empty string stays empty.
fn delete_last_grapheme(text: String) -> String {
  case string.to_graphemes(text) {
    [] -> ""
    graphemes ->
      string.join(list.take(graphemes, list.length(graphemes) - 1), "")
  }
}

/// Split a grapheme list at offset `n` (clamped to the list's length).
fn split_graphemes(
  graphemes: List(String),
  n: Int,
) -> #(List(String), List(String)) {
  case graphemes, n {
    _, _ if n <= 0 -> #([], graphemes)
    [], _ -> #([], [])
    [first, ..rest], _ -> {
      let #(before, after) = split_graphemes(rest, n - 1)
      #([first, ..before], after)
    }
  }
}

/// When the focus shard is a pattern key of a destructuring `let`,
/// the path of that field's extraction binding; otherwise `None`.
fn pattern_binding_path(
  doc: ir.Node(Nil),
  shards: List(Shard),
  sel: Sel,
) -> Option(List(Int)) {
  case shard_at(shards, sel.focus) {
    Some(shard) ->
      case shard.role {
        shards.Key(field) ->
          case at(doc, cursor_path(shards, sel)) {
            Ok(#(ir.Let("$", _, body), _)) ->
              peel_pattern(
                body,
                list.append(cursor_path(shards, sel), [1]),
                field,
              )
            _ -> None
          }
        _ -> None
      }
    _ -> None
  }
}

fn peel_pattern(
  node: ir.Node(Nil),
  path: List(Int),
  field: String,
) -> Option(List(Int)) {
  let #(exp, _meta) = node
  case exp {
    ir.Let(var, binding, rest) ->
      case binding {
        #(ir.Apply(func, argument), _) ->
          case func, argument {
            #(ir.Select(name), _), #(ir.Variable("$"), _) ->
              case var == field && name == field {
                True -> Some(list.append(path, [0]))
                False -> peel_pattern(rest, list.append(path, [1]), field)
              }
            _, _ -> None
          }
        _ -> None
      }
    _ -> None
  }
}

/// The cursor's path: the selection node, or — when the selection names no
/// node (an unanchored selection) — the focus shard's path, the closest thing
/// the layout has.
fn cursor_path(shards: List(Shard), sel: Sel) -> List(Int) {
  case cursor.selection_node(shards, sel) {
    [] ->
      case shard_at(shards, sel.focus) {
        Some(shard) -> shard.path
        None -> []
      }
    path -> path
  }
}

/// Rebuild the state on a `#(path, new_doc)`: re-project, place the cursor by
/// `land`, clear nothing but the token argument.
fn rebuild(
  value: Result(#(List(Int), ir.Node(Nil)), Refusal),
  land: fn(ir.Node(Nil), List(Shard), List(Int)) -> Sel,
  token: String,
  held: Option(Backpack),
  membranes: Membranes,
  probes: Probes,
  hist: History(State),
) -> Result(State, Refusal) {
  case value {
    Error(refusal) -> Error(refusal)
    Ok(#(path, new_doc)) ->
      case projection.project(new_doc) {
        Ok(projected) -> {
          let new_sel = land(new_doc, projected.shards, path)
          let new_caret = focus_span_length(projected.shards, new_sel)
          Ok(State(
            doc: new_doc,
            sel: new_sel,
            token: token,
            backpack: held,
            membranes: membranes,
            history: hist,
            probes: probes,
            caret: new_caret,
            edit: None,
            target_col: caret_column(
              projected.text,
              projected.shards,
              new_sel,
              new_caret,
            ),
            layout: Some(projected),
          ))
        }
        Error(projection.Unrepresentable(what, bad_path)) ->
          Error(inherent(
            "projection refused: " <> what <> " at " <> path_text(bad_path),
          ))
      }
  }
}

// ---------------------------------------------------------------------------
// cursor placement
// ---------------------------------------------------------------------------

/// A motion with the guidance rule applied (tylr §3.2, V3.5): a balanced
/// backpack moves freely; an imbalanced one may only traverse past balanced
/// ranges. The refusal is recorded, never silent — the Fig 10 trap made
/// visible: over-selecting flips the classification and with it the permitted
/// movement.
fn guided(
  state: State,
  text: String,
  shards: List(Shard),
  to: Sel,
) -> Result(State, Refusal) {
  let State(
    doc: doc,
    sel: from,
    token: token,
    backpack: held,
    membranes: membranes,
    history: hist,
    probes: probes,
    caret: _caret,
    edit: edit,
    target_col: _target_col,
    layout: layout,
  ) = state
  // A shard motion ends any rename edit (the edit is finished by
  // Enter/Escape; walking away strips the token/edit first) and lands the
  // caret at the end of the new focus shard's text; the target column
  // refreshes to that landing.
  let #(landed_token, landed_edit) = case edit {
    Some(_) -> #("", None)
    None -> #(token, None)
  }
  let new_caret = focus_span_length(shards, to)
  let new_target_col = caret_column(text, shards, to, new_caret)
  case held {
    None ->
      Ok(State(
        doc: doc,
        sel: to,
        token: landed_token,
        backpack: None,
        membranes: membranes,
        history: hist,
        probes: probes,
        caret: new_caret,
        edit: landed_edit,
        target_col: new_target_col,
        layout: layout,
      ))
    Some(picked) ->
      case backpack.can_traverse(text, shards, picked, from, to) {
        True ->
          Ok(State(
            doc: doc,
            sel: to,
            token: landed_token,
            backpack: Some(picked),
            membranes: membranes,
            history: hist,
            probes: probes,
            caret: new_caret,
            edit: landed_edit,
            target_col: new_target_col,
            layout: layout,
          ))
        False ->
          Error(inherent(
            "guided motion: the traversed range is imbalanced while the backpack is held",
          ))
      }
  }
}

/// Visual (row) motion: `move_visual` at the state's remembered
/// `target_col`, preserved across the move (the caller refreshes it only
/// on horizontal motions). A rename edit ends, as on a shard motion.
fn visual(
  state: State,
  text: String,
  shards: List(Shard),
  up: Bool,
) -> Result(State, Refusal) {
  let #(new_sel, new_caret) =
    move_visual(text, shards, state.sel, state.caret, state.target_col, up)
  let #(landed_token, landed_edit) = case state.edit {
    Some(_) -> #("", None)
    None -> #(state.token, None)
  }
  Ok(
    State(
      ..state,
      sel: new_sel,
      token: landed_token,
      caret: new_caret,
      edit: landed_edit,
    ),
  )
}

/// The landing rule after pick-up: the cursor goes to the first hole at or
/// under the first selected shard's path — the cut's origin is the new work.
fn land_after_pickup(
  root: ir.Node(Nil),
  fresh_shards: List(Shard),
  old_shards: List(Shard),
  old_sel: Sel,
) -> Sel {
  case bounds(old_shards, old_sel) {
    None -> Sel(anchor: 0, focus: 0)
    Some(#(lo, _hi)) ->
      case shard_at(old_shards, lo) {
        None -> Sel(anchor: 0, focus: 0)
        Some(first_shard) -> land_new_hole(root, fresh_shards, first_shard.path)
      }
  }
}

/// The landing rule after put-down: the cursor goes to the first shard at or
/// after the splice point — the inserted content is where the cursor goes.
fn land_after_putdown(
  fresh_shards: List(Shard),
  old_shards: List(Shard),
  old_sel: Sel,
) -> Sel {
  case shard_at(old_shards, old_sel.focus) {
    None -> Sel(anchor: 0, focus: 0)
    Some(focus_shard) -> go_land_offset(fresh_shards, focus_shard.span.0, 0)
  }
}

fn go_land_offset(shards: List(Shard), offset: Int, index: Int) -> Sel {
  case shards {
    [] -> Sel(anchor: 0, focus: 0)
    [shard, ..rest] ->
      case shard.span.0 >= offset {
        True -> Sel(anchor: index, focus: index)
        False -> go_land_offset(rest, offset, index + 1)
      }
  }
}

/// The landing rule for structural commands: the first hole in document order
/// at or under the action's path — the new work is where the cursor goes. When
/// the command created no hole under the path (a leaf, or a fixed shape), the
/// cursor stays on the action's path.
fn land_new_hole(
  root: ir.Node(Nil),
  shards: List(Shard),
  action_path: List(Int),
) -> Sel {
  case go_land(shards, 0, root, action_path) {
    Some(index) -> Sel(anchor: index, focus: index)
    None -> sel_at(shards, action_path)
  }
}

fn go_land(
  shards: List(Shard),
  index: Int,
  root: ir.Node(Nil),
  action_path: List(Int),
) -> Option(Int) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case
        is_prefix(action_path, shard.path)
        && case at(root, shard.path) {
          Ok(#(ir.Vacant, _)) -> True
          _ -> False
        }
      {
        True -> Some(index)
        False -> go_land(rest, index + 1, root, action_path)
      }
  }
}

/// The first shard whose path is exactly `path`, else the fixed point (the
/// layout is never empty once a document has a node, and a leaf is one shard).
fn sel_at(shards: List(Shard), path: List(Int)) -> Sel {
  case go_sel_at(shards, 0, path) {
    Some(index) -> Sel(anchor: index, focus: index)
    None -> Sel(anchor: 0, focus: 0)
  }
}

fn go_sel_at(shards: List(Shard), index: Int, path: List(Int)) -> Option(Int) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case shard.path == path {
        True -> Some(index)
        False -> go_sel_at(rest, index + 1, path)
      }
  }
}

fn shard_at(shards: List(Shard), index: Int) -> Option(Shard) {
  case shards {
    [] -> None
    [shard, ..rest] ->
      case index {
        0 -> Some(shard)
        _ -> shard_at(rest, index - 1)
      }
  }
}

/// `prefix` is a prefix of `path` (every element equal, prefix no longer).
fn is_prefix(prefix: List(Int), path: List(Int)) -> Bool {
  case prefix, path {
    [], _ -> True
    [p, ..rest_prefix], [q, ..rest_path] ->
      p == q && is_prefix(rest_prefix, rest_path)
    _, _ -> False
  }
}

fn inherent(what: String) -> Refusal {
  create.Inherent(what: what)
}

fn path_text(path: List(Int)) -> String {
  case path {
    [] -> "$"
    _ ->
      path
      |> list.map(fn(step) { int.to_string(step) })
      |> string.join(".")
  }
}

// ---------------------------------------------------------------------------
// keys: the binding table
// ---------------------------------------------------------------------------

/// A keystroke event: what a user presses. V1's motion keys keep the frozen
/// §6b bindings; the V2 insert family binds fresh keys, arguments carried the
/// way a palette entry carries them (the CLI TUI precedent: `v`
/// insert_variable, `c` call_function, `r` create_record, `m` insert_case).
pub type Key {
  // V1 frozen motion map (§6b) — unchanged until V7.
  /// Tab — next hole.
  KeyTab
  /// Shift-Tab — previous hole.
  KeyShiftTab
  /// Enter — commit the in-progress token.
  KeyEnter
  /// Escape — abandon the token, then shrink to one shard.
  KeyEscape
  /// ctrl+alt+s — expand.
  KeyExpand
  /// ctrl+alt+up — expand (weave's alternate binding).
  KeyExpandAlt
  /// ctrl+alt+down — shrink.
  KeyShrink
  /// Right arrow — one grapheme forward (plain arrows move the
  /// caret, as in Hazel; shard motions are Ctrl+Alt+arrows).
  KeyArrowRight
  /// Left arrow — one grapheme back.
  KeyArrowLeft
  /// Up arrow — one visual row up at the target column.
  KeyArrowUp
  /// Down arrow — one visual row down at the target column.
  KeyArrowDown
  /// Shift+Right — one grapheme forward (P2).
  KeyShiftArrowRight
  /// Shift+Left — one grapheme back (P2).
  KeyShiftArrowLeft
  /// Shift+Up — one visual row up at the target column (P2).
  KeyShiftArrowUp
  /// Shift+Down — one visual row down at the target column (P2).
  KeyShiftArrowDown
  /// A typed character — token edit at the cursor's hole.
  KeyChar(String)
  /// A typed closing delimiter inside a group — step past it.
  KeyCloseDelimiter(String)
  /// Backspace — delete the grapheme before the caret while a token is in
  /// progress, else clear-on-delete (round 4, Milestone 1).
  KeyBackspace
  /// Set the intra-shard caret (round 4, Milestone 1; host click offset).
  KeySetCaret(Int)
  /// Extend the selection's focus to a shard (P2-2 drag selection).
  KeySelectTo(Int)
  // V2 insert family bindings (new; recorded in the V2 Review entry).
  /// ctrl+alt+w — wrap at the cursor, kind + label.
  KeyWrap(WrapKind, String)
  /// ctrl+alt+m — insert a chain member, kind + label.
  KeyMember(MemberKind, String)
  /// ctrl+alt+n — insert a sibling hole.
  KeySibling(String)
  /// ctrl+alt+e — extract-let with a name.
  KeyAbstract(String)
  /// ctrl+alt+t — split.
  KeySplit
  /// ctrl+alt+v — insert a variable.
  KeyVariable(String)
  /// ctrl+alt+d — insert an integer.
  KeyInteger(Int)
  /// ctrl+alt+' — insert a string.
  KeyString(String)
  /// ctrl+alt+b — insert a builtin.
  KeyBuiltin(String)
  /// ctrl+alt+r — insert a reference.
  KeyReference(String)
  /// ctrl+alt+g — insert a tagged value.
  KeyTagged(String)
  /// ctrl+alt+f — insert a field access.
  KeyFieldAccess(String)
  /// ctrl+alt+o — insert a record update.
  KeyOverwrite(String)
  /// ctrl+alt+, — insert the empty record.
  KeyEmpty
  /// ctrl+alt+; — insert the empty match chain.
  KeyNoCases
  /// ctrl+alt+h — insert a hole.
  KeyHole
  /// ctrl+alt+. — turn a list tail into a spread.
  KeySpread
  /// ctrl+alt+/ — turn a match chain's NoCases into an else branch.
  KeyElse
  /// delete — clear-on-delete: the node at the cursor becomes a hole (V3).
  KeyDelete
  /// ctrl+alt+minus — remove the chain member containing the cursor (V3).
  KeyRemoveMember
  /// ctrl+alt+p — pick up the selection into the backpack (V3.5).
  KeyPickUp
  /// ctrl+alt+l — put the backpack down at the cursor (V3.5).
  KeyPutDown
  /// ctrl+alt+u — fill the cursor's hole with a term body (V4 membrane fill;
  /// the body arrives parsed — a TUI binding parses the typed term first).
  KeyFillWith(body: ir.Node(Nil))
  /// ctrl+alt+p — toggle the probe at the cursor's node (T4; the
  /// probe's own binding — PickUp's ctrl+alt+p was never wired in a
  /// host, this one is the one the host dispatches).
  KeyToggleProbe
  /// ctrl+z — undo (V6; the conventional binding — undo/redo is not an
  /// insert-family command and keeps the key every editor already teaches).
  KeyUndo
  /// ctrl+shift+z — redo (V6).
  KeyRedo
}

/// The binding: a keystroke becomes the command it carries. This table is the
/// one recorded in the V2 Review entry; V1's motion keys are frozen.
pub fn interpret(key: Key) -> Command {
  case key {
    KeyTab -> NextHole
    KeyShiftTab -> PrevHole
    KeyEnter -> CommitToken
    KeyEscape -> AbandonToken
    KeyExpand -> Expand
    KeyExpandAlt -> Expand
    KeyShrink -> Shrink
    // Plain arrows move the grapheme caret, as in Hazel; shard
    // motions stay available as the MoveNext/MovePrevious commands
    // (Ctrl+Alt+arrows in the host).
    KeyArrowRight -> CaretForward
    KeyArrowLeft -> CaretBackward
    KeyArrowUp -> MoveVisualUp
    KeyArrowDown -> MoveVisualDown
    KeyShiftArrowRight -> CaretForward
    KeyShiftArrowLeft -> CaretBackward
    KeyShiftArrowUp -> MoveVisualUp
    KeyShiftArrowDown -> MoveVisualDown
    KeyChar(char) -> TypeChar(char)
    KeyBackspace -> Backspace
    KeySetCaret(offset) -> SetCaret(offset)
    KeySelectTo(index) -> SelectTo(index)
    KeyCloseDelimiter(char) ->
      case char {
        ")" -> StepPastDelimiter(Paren)
        "}" -> StepPastDelimiter(Brace)
        "]" -> StepPastDelimiter(Square)
        // Any other character types literally: the closing-delimiter rule is
        // about the three delimiters, and a stray character is a token edit.
        _ -> TypeChar(char)
      }
    KeyWrap(kind, label) -> Wrap(kind, label)
    KeyMember(kind, label) -> InsertMember(kind, label)
    KeySibling(label) -> InsertSibling(label)
    KeyAbstract(name) -> Abstract(name)
    KeySplit -> Split
    KeyVariable(label) -> InsertVariable(label)
    KeyInteger(value) -> InsertInteger(value)
    KeyString(value) -> InsertString(value)
    KeyBuiltin(name) -> InsertBuiltin(name)
    KeyReference(location) -> InsertReference(location)
    KeyTagged(label) -> InsertTagged(label)
    KeyFieldAccess(label) -> InsertFieldAccess(label)
    KeyOverwrite(label) -> InsertOverwrite(label)
    KeyEmpty -> InsertEmpty
    KeyNoCases -> InsertNoCases
    KeyHole -> InsertHole
    KeySpread -> InsertSpread
    KeyElse -> InsertElse
    KeyDelete -> Delete
    KeyRemoveMember -> RemoveMember
    KeyPickUp -> PickUp
    KeyPutDown -> PutDown
    KeyFillWith(body) -> FillWith(body)
    KeyToggleProbe -> ToggleProbe
    KeyUndo -> Undo
    KeyRedo -> Redo
  }
}

/// Run a keystroke script: fold the keys through `apply` from the empty root
/// hole, stopping at the first refusal (a script is a sequence of events that
/// must all land — the acceptance test's shape).
pub fn run_script(keys: List(Key)) -> Result(State, Refusal) {
  go_script(initial(), keys)
}

fn go_script(state: State, keys: List(Key)) -> Result(State, Refusal) {
  case keys {
    [] -> Ok(state)
    [key, ..rest] ->
      case apply(state, interpret(key)) {
        Ok(next_state) -> go_script(next_state, rest)
        Error(refusal) -> Error(refusal)
      }
  }
}
