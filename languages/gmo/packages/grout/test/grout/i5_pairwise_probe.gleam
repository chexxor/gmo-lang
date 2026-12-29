//// TEMPORARY PROBE — delete after running. Not part of the V3 suite.
////
//// The I5 pairwise injectivity check over the P2 fuzz's reachable states.
//// I5: distinct IR states never project to the same shard layout. The
//// collision probe established the mechanism for the decisive T1/T2 pair
//// (same text, different shards); this probe checks the universal claim
//// over every one of the fuzz's 10,000 final states: group the projectable
//// states by their shard-layout key, and flag any group that holds two
//// distinct IRs. It also re-counts the I4 violations as a consistency check
//// that this probe's state generation is the fuzz's (expected: 1477).

import eyg/ir/dag_json
import eyg/ir/tree as ir
import eyg/parser/cst
import gleam/dict
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import grout/commands.{
  type Command, CommitToken, Delete, Expand, InsertMember, MoveNext,
  MovePrevious, Shrink, State, TypeChar, Wrap, apply,
}
import grout/corpus_snapshot.{programs}
import grout/create.{
  type MemberKind, type WrapKind, MemberArgument, MemberList, MemberMatch,
  MemberRecord, WrapApplyArg, WrapApplyFun, WrapLambda, WrapLet, WrapList,
  WrapMatch, WrapRecord, seed,
}
import grout/cursor.{Sel}
import grout/history
import grout/projection.{project}
import grout/shards.{
  type Role, type Shard, Arrow, Bang, Bar, Binder, Close, Colon, Dot, Equals,
  Key, KeywordImport, KeywordLet, KeywordMatch, Leaf, Open, Sep, Spread,
}

pub fn i5_pairwise_probe_test() {
  let seed_programs =
    list.filter(programs, fn(entry) { tier_of(entry.0) != "large" })
  let states = collect_states(seed_programs, 0, 10_000, [])

  io.println("I5 pairwise probe over the P2 fuzz's final states")

  // Split into projectable and refused; count the I4 violations among the
  // projectable ones (the consistency check against the fuzz's own count).
  let rows =
    list.fold(states, #([], 0), fn(acc, entry) {
      let #(sequence, name, doc) = entry
      case project(doc) {
        Error(_) -> {
          let #(kept, refused) = acc
          #(kept, refused + 1)
        }
        Ok(projected) -> {
          let #(kept, refused) = acc
          let i4 = i4_violation(projected.text, doc)
          #(
            [
              Row(
                sequence: sequence,
                name: name,
                key: shard_key(projected.shards),
                text: projected.text,
                ir: ir_text(doc),
                i4: i4,
              ),
              ..kept
            ],
            refused,
          )
        }
      }
    })
  let #(row_list, refused) = rows
  let rows = list.reverse(row_list)

  let projectable = list.length(rows)
  let i4_violations =
    list.fold(rows, 0, fn(acc, row) {
      case row.i4 {
        True -> acc + 1
        False -> acc
      }
    })
  io.println(
    "  states: 10000  projectable: "
    <> int.to_string(projectable)
    <> "  projection refused: "
    <> int.to_string(refused),
  )
  io.println(
    "  I4 violations re-counted here: "
    <> int.to_string(i4_violations)
    <> " (fuzz reported 1477)",
  )

  // Context: how many distinct documents the 10,000 states actually reach.
  let distinct_docs =
    list.fold(rows, dict.new(), fn(acc, row) { dict.insert(acc, row.ir, True) })
    |> dict.to_list
    |> list.length
  let distinct_texts =
    list.fold(rows, dict.new(), fn(acc, row) {
      dict.insert(acc, row.text, True)
    })
    |> dict.to_list
    |> list.length
  let distinct_shards =
    list.fold(rows, dict.new(), fn(acc, row) { dict.insert(acc, row.key, True) })
    |> dict.to_list
    |> list.length
  io.println(
    "  distinct IRs: "
    <> int.to_string(distinct_docs)
    <> "  distinct texts: "
    <> int.to_string(distinct_texts)
    <> "  distinct shard layouts: "
    <> int.to_string(distinct_shards),
  )

  // The three groupings. A group is "shared" when it holds >= 2 distinct IRs.
  //   by_shard: one shard layout, distinct IRs. Benign IF their texts differ
  //     (the leaf content rides in the text, not the layout).
  //   by_text:  one text, distinct IRs. The T1/T2 story — rescued iff the
  //     shard layouts differ (then the shard map adds information).
  //   by_joint: one shard layout AND one text, distinct IRs. GENUINE — the
  //     two IRs are indistinguishable on both layers. This is the real I5
  //     failure; if it is 0 the structured representation is sound.
  let by_shard =
    list.fold(rows, dict.new(), fn(acc, row) {
      add_row(acc, row.key, row.ir, row.sequence)
    })
  let by_text =
    list.fold(rows, dict.new(), fn(acc, row) {
      add_row(acc, row.text, row.ir, row.sequence)
    })
  let by_joint =
    list.fold(rows, dict.new(), fn(acc, row) {
      add_row(acc, row.key <> "\u{1}" <> row.text, row.ir, row.sequence)
    })

  let shared_shard = shared_group_count(by_shard)
  let shared_text = shared_group_count(by_text)
  let shared_joint = shared_group_count(by_joint)

  io.println(
    "  shared shard layout, distinct IRs:      " <> int.to_string(shared_shard),
  )
  io.println(
    "  shared text, distinct IRs:             " <> int.to_string(shared_text),
  )
  io.println(
    "  GENUINE ambiguity (same shard AND text): " <> int.to_string(shared_joint),
  )

  // Samples of each, for the operator to eyeball.
  io.println("  -- shared shard-layout samples --")
  sample_shared(by_shard)
  io.println("  -- shared text samples --")
  sample_shared(by_text)
  io.println("  -- genuine-ambiguity samples --")
  sample_shared(by_joint)

  // The probe's kill condition: genuine ambiguity means the structured
  // representation is unsound (two IRs indistinguishable on text+shards).
  shared_joint |> should.equal(0)
  Nil
}

type Row {
  Row(
    sequence: Int,
    name: String,
    key: String,
    text: String,
    ir: String,
    i4: Bool,
  )
}

type Bucket {
  Bucket(distinct_irs: List(String), sequences: List(Int))
}

/// Insert a row into a grouping dict keyed by `key`, accumulating the distinct
/// IRs seen for that key.
fn add_row(
  acc: dict.Dict(String, Bucket),
  key: String,
  ir: String,
  sequence: Int,
) -> dict.Dict(String, Bucket) {
  case dict.get(acc, key) {
    Error(Nil) ->
      dict.insert(acc, key, Bucket(distinct_irs: [ir], sequences: [sequence]))
    Ok(bucket) ->
      case member(bucket.distinct_irs, ir) {
        True ->
          dict.insert(
            acc,
            key,
            Bucket(distinct_irs: bucket.distinct_irs, sequences: [
              sequence,
              ..bucket.sequences
            ]),
          )
        False ->
          dict.insert(
            acc,
            key,
            Bucket(distinct_irs: [ir, ..bucket.distinct_irs], sequences: [
              sequence,
              ..bucket.sequences
            ]),
          )
      }
  }
}

fn member(items: List(String), value: String) -> Bool {
  case list.find(items, fn(item) { item == value }) {
    Error(Nil) -> False
    Ok(_) -> True
  }
}

/// How many grouping keys hold >= 2 distinct IRs.
fn shared_group_count(grouped: dict.Dict(String, Bucket)) -> Int {
  dict.fold(grouped, 0, fn(acc, _key, bucket) {
    case list.length(bucket.distinct_irs) {
      1 -> acc
      _ -> acc + 1
    }
  })
}

/// Print up to 4 shared-group samples (the key, the IR count, sample seqs).
fn sample_shared(grouped: dict.Dict(String, Bucket)) -> Nil {
  let samples =
    dict.fold(grouped, [], fn(acc, key, bucket) {
      case list.length(bucket.distinct_irs) {
        1 -> acc
        _ -> [#(key, bucket), ..acc]
      }
    })
  list.take(samples, 4)
  |> list.each(fn(entry) {
    let #(key, bucket) = entry
    io.println(
      "    irs="
      <> int.to_string(list.length(bucket.distinct_irs))
      <> " seqs "
      <> seqs_text(bucket.sequences)
      <> " key "
      <> string.slice(key, 0, 100),
    )
  })
}

/// The I4 check, exactly the fuzz's: parse the text, rebuild the IR, and
/// compare (spans aside). True means the state violates I4.
fn i4_violation(text: String, doc: ir.Node(Nil)) -> Bool {
  case cst.parse(text) {
    Error(_) -> True
    Ok(parsed) ->
      case cst.to_ir(parsed) {
        None -> True
        Some(rebuilt) -> ir_text(ir.clear_annotation(rebuilt)) != ir_text(doc)
      }
  }
}

/// The shard layout as a comparable key: every shard's (path, owner, role,
/// span) in order.
fn shard_key(shards: List(Shard)) -> String {
  shard_key_go(shards, "")
}

fn shard_key_go(shards: List(Shard), acc: String) -> String {
  case shards {
    [] -> acc
    [shard, ..rest] ->
      shard_key_go(
        rest,
        acc
          <> "p"
          <> path_text(shard.path)
          <> "o"
          <> path_text(shard.owner)
          <> "r"
          <> role_text(shard.role)
          <> "s"
          <> int.to_string(shard.span.0)
          <> "-"
          <> int.to_string(shard.span.1)
          <> ";",
      )
  }
}

fn seqs_text(seqs: List(Int)) -> String {
  list.take(seqs, 5)
  |> list.fold("", fn(acc, step) {
    case acc {
      "" -> int.to_string(step)
      _ -> acc <> "," <> int.to_string(step)
    }
  })
}

fn path_text(path: List(Int)) -> String {
  list.fold(path, "", fn(acc, step) { acc <> int.to_string(step) <> "," })
}

fn role_text(role: Role) -> String {
  case role {
    Open -> "open"
    Close -> "close"
    Sep -> "sep"
    Key(label) -> "key:" <> label
    Binder(label) -> "binder:" <> label
    Arrow -> "arrow"
    Dot -> "dot"
    Colon -> "colon"
    Spread -> "spread"
    Bang -> "bang"
    Equals -> "equals"
    Bar -> "bar"
    KeywordLet -> "kw-let"
    KeywordMatch -> "kw-match"
    KeywordImport -> "kw-import"
    Leaf -> "leaf"
  }
}

/// IR equality, spans aside — the V0 differential's own comparison.
fn ir_text(node: ir.Node(Nil)) -> String {
  dag_json.to_string(node)
}

fn corpus_ir(source: String) -> ir.Node(Nil) {
  let assert Ok(parsed) = cst.parse(source)
  let assert Some(node) = cst.to_ir(parsed)
  ir.clear_annotation(node)
}

fn tier_of(name: String) -> String {
  case string.split(name, "/") {
    [tier, ..] -> tier
    _ -> ""
  }
}

/// The item at `index`, or None when the list is too short.
fn nth(items: List(a), index: Int) -> Option(a) {
  case items {
    [] -> None
    [first, ..rest] ->
      case index {
        0 -> Some(first)
        _ -> nth(rest, index - 1)
      }
  }
}

// -- the fuzz generator, copied verbatim from repair_test.gleam ----------------

fn collect_states(
  seed_programs: List(#(String, String)),
  sequence: Int,
  remaining: Int,
  acc: List(#(Int, String, ir.Node(Nil))),
) -> List(#(Int, String, ir.Node(Nil))) {
  case remaining {
    0 -> list.reverse(acc)
    _ -> {
      let sequence_seed = 12_345 + sequence * 7919
      let #(doc, name) = case sequence < 5000 {
        True -> #(seed(), "seed")
        False ->
          case
            nth(seed_programs, pick(sequence_seed, list.length(seed_programs)))
          {
            Some(#(program_name, source)) -> #(corpus_ir(source), program_name)
            None -> #(seed(), "seed")
          }
      }
      let final_doc = run_sequence(doc, sequence_seed)
      collect_states(seed_programs, sequence + 1, remaining - 1, [
        #(sequence, name, final_doc),
        ..acc
      ])
    }
  }
}

fn run_sequence(doc: ir.Node(Nil), seed: Int) -> ir.Node(Nil) {
  let #(_length, actions) = fuzz_sequence(seed)
  let start =
    State(
      doc: doc,
      sel: Sel(anchor: 0, focus: 0),
      token: "",
      backpack: None,
      membranes: dict.new(),
      history: history.empty(),
      probes: dict.new(),
      caret: 0,
      edit: None,
      target_col: 0,
      layout: None,
    )
  let #(final_state, _refusals) =
    list.fold(actions, #(start, 0), fn(state_acc, cmd) {
      let #(state, count) = state_acc
      case apply(state, cmd) {
        Ok(next) -> #(next, count)
        Error(_refusal) -> #(state, count + 1)
      }
    })
  final_state.doc
}

fn fuzz_sequence(seed: Int) -> #(Int, List(Command)) {
  let first = lcg_next(seed)
  let length = 10 + pick(first, 40)
  #(length, actions_from(first, length, []))
}

fn actions_from(state: Int, count: Int, acc: List(Command)) -> List(Command) {
  case count {
    0 -> list.reverse(acc)
    _ -> {
      let after_roll = lcg_next(state)
      case pick(after_roll, 7) {
        0 -> {
          let after_move = lcg_next(after_roll)
          let cmd = case pick(after_move, 2) {
            0 -> MoveNext
            _ -> MovePrevious
          }
          actions_from(lcg_next(after_move), count - 1, [cmd, ..acc])
        }
        1 -> actions_from(lcg_next(after_roll), count - 1, [Expand, ..acc])
        2 -> actions_from(lcg_next(after_roll), count - 1, [Shrink, ..acc])
        3 -> {
          let after_char = lcg_next(after_roll)
          let ch = char_at(pick(after_char, 7))
          actions_from(lcg_next(after_char), count - 1, [
            TypeChar(ch),
            CommitToken,
            ..acc
          ])
        }
        4 -> actions_from(lcg_next(after_roll), count - 1, [Delete, ..acc])
        5 -> {
          let after_kind = lcg_next(after_roll)
          let kind = wrap_kind_at(pick(after_kind, 7))
          let after_label = lcg_next(after_kind)
          let label = label_at(pick(after_label, 4))
          actions_from(lcg_next(after_label), count - 1, [
            Wrap(kind, label),
            ..acc
          ])
        }
        _ -> {
          let after_kind = lcg_next(after_roll)
          let kind = member_kind_at(pick(after_kind, 4))
          let after_label = lcg_next(after_kind)
          let label = label_at(pick(after_label, 4))
          actions_from(lcg_next(after_label), count - 1, [
            InsertMember(kind, label),
            ..acc
          ])
        }
      }
    }
  }
}

fn char_at(index: Int) -> String {
  case index {
    0 -> "a"
    1 -> "b"
    2 -> "z"
    3 -> "0"
    4 -> "1"
    5 -> "_"
    _ -> "x"
  }
}

fn wrap_kind_at(index: Int) -> WrapKind {
  case index {
    0 -> WrapLambda
    1 -> WrapLet
    2 -> WrapApplyFun
    3 -> WrapApplyArg
    4 -> WrapRecord
    5 -> WrapList
    _ -> WrapMatch
  }
}

fn member_kind_at(index: Int) -> MemberKind {
  case index {
    0 -> MemberRecord
    1 -> MemberList
    2 -> MemberMatch
    _ -> MemberArgument
  }
}

fn label_at(index: Int) -> String {
  case index {
    0 -> "x"
    1 -> "f"
    2 -> "name"
    _ -> "y"
  }
}

fn lcg_next(state: Int) -> Int {
  case int.modulo(state * 48_271, by: 2_147_483_647) {
    Ok(value) -> value
    Error(Nil) -> 1
  }
}

fn pick(state: Int, n: Int) -> Int {
  case int.modulo(state, by: n) {
    Ok(value) -> value
    Error(Nil) -> 0
  }
}
