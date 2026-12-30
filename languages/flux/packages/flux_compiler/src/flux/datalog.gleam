import eyg/ir/tree as ir
import flux/ast
import gleam/list
import gleam/option.{None, Some}

/// Datalog constraints, elaborated to ordinary EYG-IR.
///
/// A `constraint` declaration becomes a record
/// `{facts: List(fact), query: fun(String) -> List(record)}` where
/// each fact is a tagged union `Tagged(pred, {_0: .., _1: ..})`.
/// The closure is computed by a naive fixpoint: `step(known)`
/// derives every fact the rules can from `known`, and iteration
/// stops when `step` adds nothing (length unchanged - sound
/// because derivation is monotone). Termination is guaranteed by
/// range-restriction, enforced in `flux/check`.
///
/// `query(pred)` returns the payload records of every derived fact
/// with that tag. Because the result is plain IR, a packet built
/// from a constraint module is importable by EYG, GMO and SEQ
/// programs with no flux-specific machinery.
pub fn lower_constraint(c: ast.Constraint) -> ir.Node(Nil) {
  let preds = predicate_names(c)
  let initial = ir.list(list.map(c.facts, fn(a) { fact_value(a) }))
  let step = step_fn(c, preds)
  let closed =
    ir.apply(ir.apply(ir.builtin("fix"), fixpoint_body(step)), initial)
  let query =
    ir.lambda(
      "_pred",
      ir.apply(
        ir.apply(ir.apply(ir.builtin("list_fold"), closed), ir.list([])),
        ir.lambda(
          "_fact",
          ir.lambda(
            "_acc",
            if_node(
              is_pred_node(ir.variable("_fact"), preds, ir.variable("_pred")),
              ir.apply(
                ir.apply(ir.cons(), payload_node(ir.variable("_fact"), preds)),
                ir.variable("_acc"),
              ),
              ir.variable("_acc"),
            ),
          ),
        ),
      ),
    )
  ir.record([
    #("facts", initial),
    #("query", query),
  ])
}

fn fixpoint_body(step: ir.Node(Nil)) -> ir.Node(Nil) {
  // fun(rec -> fun(known) -> let next = step(known) in
  //   if len(next) == len(known) then next else rec(next))
  ir.lambda(
    "_rec",
    ir.lambda(
      "_known",
      ir.let_(
        "_next",
        ir.apply(step, ir.variable("_known")),
        if_node(
          eq_len(ir.variable("_next"), ir.variable("_known")),
          ir.variable("_next"),
          ir.apply(ir.variable("_rec"), ir.variable("_next")),
        ),
      ),
    ),
  )
}

/// `step(known)` = known ++ derivations of every rule from known,
/// keeping only facts not already present (derivation is monotone
/// but not idempotent without this filter, and the fixpoint test
/// is length equality).
fn step_fn(c: ast.Constraint, preds: List(String)) -> ir.Node(Nil) {
  ir.lambda(
    "_known",
    ir.apply(
      ir.apply(
        ir.apply(
          ir.builtin("list_fold"),
          ir.list(list.map(c.rules, fn(rule) { derive_rule(rule, preds) })),
        ),
        ir.variable("_known"),
      ),
      ir.lambda(
        "_derived",
        ir.lambda(
          "_acc",
          append_lists(
            filter_new(ir.variable("_derived"), ir.variable("_known")),
            ir.variable("_acc"),
          ),
        ),
      ),
    ),
  )
}

/// Facts in `xs` that do not already occur in `known`.
fn filter_new(xs: ir.Node(Nil), known: ir.Node(Nil)) -> ir.Node(Nil) {
  ir.apply(
    ir.apply(ir.apply(ir.builtin("list_fold"), xs), ir.list([])),
    ir.lambda(
      "_fact",
      ir.lambda(
        "_acc",
        if_node(
          contains_fact(ir.variable("_fact"), known),
          ir.variable("_acc"),
          ir.apply(
            ir.apply(ir.cons(), ir.variable("_fact")),
            ir.variable("_acc"),
          ),
        ),
      ),
    ),
  )
}

fn contains_fact(fact: ir.Node(Nil), known: ir.Node(Nil)) -> ir.Node(Nil) {
  ir.apply(
    ir.apply(ir.apply(ir.builtin("list_fold"), known), ir.false()),
    ir.lambda(
      "_other",
      ir.lambda(
        "_seen",
        if_node(
          ir.variable("_seen"),
          ir.true(),
          equal(fact, ir.variable("_other")),
        ),
      ),
    ),
  )
}

fn append_lists(xs: ir.Node(Nil), ys: ir.Node(Nil)) -> ir.Node(Nil) {
  // Fold xs onto ys, preserving order.
  ir.apply(
    ir.apply(ir.apply(ir.builtin("list_fold"), xs), ys),
    ir.lambda(
      "_x",
      ir.lambda(
        "_acc",
        ir.apply(ir.apply(ir.cons(), ir.variable("_x")), ir.variable("_acc")),
      ),
    ),
  )
}

/// Derive all facts one rule can produce from `_known`.
/// Nested joins over the body atoms, with substitutions carried
/// as records `{v_name: value}`; boundness is tracked statically
/// at generation time, so no runtime key-existence test is needed.
fn derive_rule(rule: ast.DRule, preds: List(String)) -> ir.Node(Nil) {
  let initial_subs = ir.list([ir.unit()])
  case list.first(rule.body) {
    Error(_) -> ir.list([])
    Ok(_) ->
      join_atoms(rule.body, initial_subs, [], preds)
      |> finish_rule(rule)
  }
}

fn join_atoms(
  atoms: List(ast.DAtom),
  subs: ir.Node(Nil),
  bound: List(String),
  preds: List(String),
) -> ir.Node(Nil) {
  case atoms {
    [] -> subs
    [atom, ..rest] ->
      join_atom(atom, subs, bound, preds)
      |> fn(joined) { join_atoms(rest, joined, bound_vars(bound, atom), preds) }
  }
}

fn bound_vars(bound: List(String), atom: ast.DAtom) -> List(String) {
  list.unique(
    list.flatten([
      bound,
      list.filter_map(atom.args, fn(t) {
        case t {
          ast.DVar(name) -> Ok(name)
          ast.DLit(_) -> Error(Nil)
        }
      }),
    ]),
  )
}

/// One join step: for each known fact with this atom's tag, extend
/// each current substitution by matching the atom's terms against
/// the fact's payload fields.
fn join_atom(
  atom: ast.DAtom,
  subs: ir.Node(Nil),
  bound: List(String),
  preds: List(String),
) -> ir.Node(Nil) {
  ir.apply(
    ir.apply(ir.apply(ir.builtin("list_fold"), subs), ir.list([])),
    ir.lambda(
      "_sub",
      ir.lambda(
        "_acc",
        ir.apply(
          ir.apply(
            ir.apply(ir.builtin("list_fold"), ir.variable("_known")),
            ir.list([]),
          ),
          ir.lambda(
            "_fact",
            ir.lambda(
              "_acc2",
              if_node(
                is_pred_tag(ir.variable("_fact"), atom.pred, preds),
                append_lists(
                  match_terms(atom.args, 0, bound, preds),
                  ir.variable("_acc2"),
                ),
                ir.variable("_acc2"),
              ),
            ),
          ),
        ),
      ),
    ),
  )
}

/// Match the atom's terms against the fact payload, threading the
/// current substitution. Yields a list of extended substitutions
/// (empty when the fact does not match).
fn match_terms(
  terms: List(ast.DTerm),
  index: Int,
  bound: List(String),
  preds: List(String),
) -> ir.Node(Nil) {
  case terms {
    [] -> ir.list([ir.variable("_sub")])
    [term, ..rest] -> {
      let field =
        ir.get(
          payload_node(ir.variable("_fact"), preds),
          "_" <> int_to_string(index),
        )
      case term {
        ast.DLit(expr) ->
          if_node(
            equal(field, literal_node(expr)),
            match_terms(rest, index + 1, bound, preds),
            ir.list([]),
          )
        ast.DVar(name) ->
          case list.contains(bound, name) {
            True ->
              if_node(
                equal(field, ir.get(ir.variable("_sub"), name)),
                match_terms(rest, index + 1, bound, preds),
                ir.list([]),
              )
            False ->
              match_terms(rest, index + 1, [name, ..bound], preds)
              |> extend_sub(name, field)
          }
      }
    }
  }
}

/// Extend every substitution in a result list with a new binding.
/// (Pipe order: body first.)
fn extend_sub(
  body: ir.Node(Nil),
  name: String,
  value: ir.Node(Nil),
) -> ir.Node(Nil) {
  ir.apply(
    ir.apply(ir.apply(ir.builtin("list_fold"), body), ir.list([])),
    ir.lambda(
      "_sub",
      ir.lambda(
        "_acc",
        ir.apply(
          ir.apply(
            ir.cons(),
            ir.apply(ir.apply(ir.extend(name), value), ir.variable("_sub")),
          ),
          ir.variable("_acc"),
        ),
      ),
    ),
  )
}

fn finish_rule(subs: ir.Node(Nil), rule: ast.DRule) -> ir.Node(Nil) {
  let mapped =
    ir.apply(
      ir.apply(ir.apply(ir.builtin("list_fold"), subs), ir.list([])),
      ir.lambda(
        "_sub",
        ir.lambda("_acc", {
          let fact =
            ir.tagged(
              rule.head.pred,
              ir.record(
                list.index_map(rule.head.args, fn(term, i) {
                  #("_" <> int_to_string(i), case term {
                    ast.DVar(name) -> ir.get(ir.variable("_sub"), name)
                    ast.DLit(expr) -> literal_node(expr)
                  })
                }),
              ),
            )
          ir.apply(ir.apply(ir.cons(), fact), ir.variable("_acc"))
        }),
      ),
    )
  case rule.guard {
    None -> mapped
    Some(guard) ->
      ir.apply(
        ir.apply(ir.apply(ir.builtin("list_fold"), subs), ir.list([])),
        ir.lambda(
          "_sub",
          ir.lambda(
            "_acc",
            if_node(
              guard_node(guard),
              ir.apply(
                ir.apply(ir.cons(), head_fact(rule.head)),
                ir.variable("_acc"),
              ),
              ir.variable("_acc"),
            ),
          ),
        ),
      )
  }
}

fn head_fact(atom: ast.DAtom) -> ir.Node(Nil) {
  ir.tagged(
    atom.pred,
    ir.record(
      list.index_map(atom.args, fn(term, i) {
        #("_" <> int_to_string(i), case term {
          ast.DVar(name) -> ir.get(ir.variable("_sub"), name)
          ast.DLit(expr) -> literal_node(expr)
        })
      }),
    ),
  )
}

fn guard_node(guard: ast.DGuard) -> ir.Node(Nil) {
  let cmp =
    ir.apply(
      ir.apply(
        ir.builtin("int_compare"),
        ir.get(ir.variable("_sub"), guard.var),
      ),
      ir.integer(guard.lit),
    )
  let accepted = case guard.op {
    ">=" -> ["Eq", "Gt"]
    "<=" -> ["Eq", "Lt"]
    ">" -> ["Gt"]
    "<" -> ["Lt"]
    _ -> ["Eq"]
  }
  ir.match(
    cmp,
    list.map(["Lt", "Eq", "Gt"], fn(t) {
      case list.contains(accepted, t) {
        True -> #(t, ir.lambda("_ignored", ir.true()))
        False -> #(t, ir.lambda("_ignored", ir.false()))
      }
    }),
  )
}

fn predicate_names(c: ast.Constraint) -> List(String) {
  let from_rules =
    list.flatten(
      list.map(c.rules, fn(r) {
        [r.head.pred, ..list.map(r.body, fn(a) { a.pred })]
      }),
    )
  list.unique(list.flatten([list.map(c.facts, fn(a) { a.pred }), from_rules]))
}

fn fact_value(atom: ast.DAtom) -> ir.Node(Nil) {
  ir.tagged(
    atom.pred,
    ir.record(
      list.index_map(atom.args, fn(term, i) {
        #("_" <> int_to_string(i), term_value(term))
      }),
    ),
  )
}

fn term_value(term: ast.DTerm) -> ir.Node(Nil) {
  case term {
    ast.DVar(_) -> panic as "variables do not occur in ground facts"
    ast.DLit(expr) -> literal_node(expr)
  }
}

fn literal_node(expr: ast.Expr) -> ir.Node(Nil) {
  case expr {
    ast.Int(n) -> ir.integer(n)
    ast.Str(s) -> ir.string(s)
    ast.Bool(True) -> ir.true()
    ast.Bool(False) -> ir.false()
    _ -> panic as "only literals are allowed in Datalog terms"
  }
}

fn int_to_string(n: Int) -> String {
  case n {
    0 -> "0"
    1 -> "1"
    2 -> "2"
    3 -> "3"
    4 -> "4"
    5 -> "5"
    6 -> "6"
    7 -> "7"
    8 -> "8"
    9 -> "9"
    _ -> "n"
  }
}

/// `if cond then a else b`, where cond is a tagged Bool.
fn if_node(
  cond: ir.Node(Nil),
  then_: ir.Node(Nil),
  else_: ir.Node(Nil),
) -> ir.Node(Nil) {
  ir.match(cond, [
    #("True", ir.lambda("_ignored", then_)),
    #("False", ir.lambda("_ignored", else_)),
  ])
}

fn equal(a: ir.Node(Nil), b: ir.Node(Nil)) -> ir.Node(Nil) {
  ir.apply(ir.apply(ir.builtin("equal"), a), b)
}

fn eq_len(a: ir.Node(Nil), b: ir.Node(Nil)) -> ir.Node(Nil) {
  equal(length_of(a), length_of(b))
}

fn length_of(xs: ir.Node(Nil)) -> ir.Node(Nil) {
  ir.apply(
    ir.apply(ir.apply(ir.builtin("list_fold"), xs), ir.integer(0)),
    ir.lambda("_x", ir.lambda("_n", add(ir.variable("_n"), ir.integer(1)))),
  )
}

fn add(a: ir.Node(Nil), b: ir.Node(Nil)) -> ir.Node(Nil) {
  ir.apply(ir.apply(ir.builtin("int_add"), a), b)
}

/// Is this fact's tag exactly `pred`? Match over every known
/// predicate (exhaustive by construction); the matching branch
/// returns True, the rest False.
fn is_pred_tag(
  fact: ir.Node(Nil),
  pred: String,
  preds: List(String),
) -> ir.Node(Nil) {
  case list.first(preds) {
    Ok(_) ->
      ir.match(
        fact,
        list.map(preds, fn(p) {
          case p == pred {
            True -> #(p, ir.lambda("_payload", ir.true()))
            False -> #(p, ir.lambda("_payload", ir.false()))
          }
        }),
      )
    Error(_) -> ir.false()
  }
}

/// Does this fact's tag equal the runtime predicate name?
fn is_pred_node(
  fact: ir.Node(Nil),
  preds: List(String),
  pred_node: ir.Node(Nil),
) -> ir.Node(Nil) {
  case list.first(preds) {
    Ok(_) ->
      ir.match(
        fact,
        list.map(preds, fn(p) {
          #(p, ir.lambda("_payload", equal(pred_node, ir.string(p))))
        }),
      )
    Error(_) -> ir.false()
  }
}

/// Payload of a fact: match over all predicates, identity branch.
fn payload_node(fact: ir.Node(Nil), preds: List(String)) -> ir.Node(Nil) {
  case list.first(preds) {
    Ok(_) ->
      ir.match(
        fact,
        list.map(preds, fn(p) {
          #(p, ir.lambda("_payload", ir.variable("_payload")))
        }),
      )
    Error(_) -> ir.unit()
  }
}
