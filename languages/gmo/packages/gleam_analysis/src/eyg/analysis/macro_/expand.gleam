//// Transformer-macro collection over parsed IR — the
//// `notes/transformer-macros-plan.md` §2.1 half of the
//// always-on macro pipeline (gmo binary; there is no
//// `--macros` flag). The declarative `{macro: {...}}`
//// form was removed in M5; transformers are the only macro
//// form left.
////
//// Pipeline: parse → collect transformers → expand →
//// class-dictionary pass → `infer.check`. Collection is
//// pure: no IO, no effects, no new IR node. A transformer
//// is an ordinary top-level `let` binding whose value is a
//// record with a `transformer` field holding a lambda over
//// syntax-as-data encodings, one per invocation argument:
////
////   let merge = {transformer: (a, b) -> { Ok(...) }, effects: []}
////
//// `effects: []` is required: transformer bodies run at
//// expansion time, so a non-empty declaration and any
//// `Perform`/`Handle` in the body are rejected here (§3.1).
//// Transformers are collected from the top-level `let`
//// spine, removed from the tree before inference, and
//// supplied by the caller for imported (CID-pinned)
//// modules. `True`/`False` sugar remains built-in; its
//// migration is a separate follow-up.
////
//// Fuel bounds macro expansions (32). Exhaustion is a
//// distinct failure from any type error, naming the
//// bound and the invocation chain — see
//// `eyg/cli/internal/macro_expand.gleam`.
////

import eyg/ir/tree as ir
import gleam/list
import gleam/option.{type Option, None, Some}

/// The expansion fuel bound: macro expansions per program.
pub const fuel: Int = 32

pub type Failure(m) {
  Failure(at: m, reason: String)
}

/// A transformer definition: a top-level `let` whose value is
/// a record with a `transformer` field holding a lambda and an
/// `effects: []` field (Tier 1, `notes/transformer-macros-plan.md` §2.1).
/// `body` is the lambda node as written; `at` is the meta of
/// the let value.
pub type Transformer(m) {
  Transformer(name: String, body: ir.Node(m), at: m)
}

/// One entry of a module's top-level `let` spine, in source
/// order: either a transformer definition or any other let
/// (a helper a transformer may use).
pub type MacroEntry(m) {
  HelperEntry(name: String, definition: ir.Node(m))
  TransformerEntry(Transformer(m))
}

/// Collect the top-level `let` bindings whose value is a
/// `{transformer: …, effects: []}` record, returning the
/// module's spine as ordered `MacroEntry`s and the tree
/// with the transformer bindings removed. Well-formed
/// transformers are stripped in both flag modes; a
/// malformed transformer record fails when `enabled` and
/// passes through untouched when disabled. Entries are in
/// source order, so the last definition of a label wins for
/// invocation matching, and a transformer sees only the
/// helpers written above it. An importing module checks
/// and evaluates an imported transformer against those
/// preceding helpers.
pub fn collect_transformers(
  tree: ir.Node(m),
  enabled: Bool,
) -> Result(#(List(MacroEntry(m)), ir.Node(m)), Failure(m)) {
  // The spine is walked head to tail, each entry appended
  // after its body is collected, so the entries come back
  // in reverse source order; restore source order here,
  // where every caller expects it.
  case collect_transformers_spine(tree, enabled) {
    Ok(#(entries, stripped)) -> Ok(#(list.reverse(entries), stripped))
    Error(failure) -> Error(failure)
  }
}

fn collect_transformers_spine(
  node: ir.Node(m),
  enabled: Bool,
) -> Result(#(List(MacroEntry(m)), ir.Node(m)), Failure(m)) {
  case node {
    #(ir.Let(label, definition, body), _meta) ->
      case decode_transformer(label, definition) {
        Error(failure) ->
          case enabled {
            True -> Error(failure)
            False -> Ok(#([], node))
          }
        Ok(None) ->
          case collect_transformers_spine(body, enabled) {
            Ok(#(found, stripped)) ->
              Ok(#(
                list_append(found, [HelperEntry(label, definition)]),
                #(ir.Let(label, definition, stripped), node.1),
              ))
            Error(failure) -> Error(failure)
          }
        Ok(Some(transformer)) ->
          case collect_transformers_spine(body, enabled) {
            Ok(#(found, stripped)) ->
              Ok(#(
                list_append(found, [TransformerEntry(transformer)]),
                stripped,
              ))
            Error(failure) -> Error(failure)
          }
      }
    _ -> Ok(#([], node))
  }
}

/// Decode one `let` value as a transformer definition, or
/// `None` when the value is not a record carrying a
/// `transformer` field.
fn decode_transformer(
  label: String,
  value: ir.Node(m),
) -> Result(Option(Transformer(m)), Failure(m)) {
  case decode_record(value) {
    Error(_) -> Ok(None)
    Ok(fields) ->
      case lookup(fields, "transformer") {
        None -> Ok(None)
        Some(lambda_node) ->
          case lambda_node {
            #(ir.Lambda(_, _), _) ->
              case contains_effect(lambda_node) {
                True ->
                  Error(Failure(
                    at: lambda_node.1,
                    reason: "transformer `"
                      <> label
                      <> "` body performs an effect; transformer bodies run at expansion time and must be effect-free",
                  ))
                False ->
                  case lookup(fields, "effects") {
                    None ->
                      Error(Failure(
                        at: value.1,
                        reason: "transformer `"
                          <> label
                          <> "` is missing its `effects` field",
                      ))
                    Some(effects) ->
                      case is_empty_list(effects) {
                        True ->
                          Ok(
                            Some(Transformer(
                              name: label,
                              body: lambda_node,
                              at: value.1,
                            )),
                          )
                        False ->
                          Error(Failure(
                            at: effects.1,
                            reason: "transformer `"
                              <> label
                              <> "` declares effects; only effects: [] is supported",
                          ))
                      }
                  }
              }
            _ ->
              Error(Failure(
                at: lambda_node.1,
                reason: "transformer `" <> label <> "` should be a lambda",
              ))
          }
      }
  }
}

/// Whether a transformer body contains a `Perform` or
/// `Handle` node anywhere: §3.1 bans effects in code the
/// host evaluates at expansion time, while a returned tree
/// may carry them (see `syntax_encoding`).
fn contains_effect(node: ir.Node(m)) -> Bool {
  case node {
    #(ir.Perform(_), _) | #(ir.Handle(_), _) -> True
    #(ir.Lambda(_, body), _) -> contains_effect(body)
    #(ir.Apply(func, argument), _) ->
      contains_effect(func) || contains_effect(argument)
    #(ir.Let(_, definition, body), _) ->
      contains_effect(definition) || contains_effect(body)
    _ -> False
  }
}

fn is_empty_list(node: ir.Node(m)) -> Bool {
  case node {
    #(ir.Tail, _) -> True
    _ -> False
  }
}

/// Decode a record literal: an `Apply(Apply(Extend(label),
/// value), rest)` chain on an `Empty` base, as the parser
/// desugars `{label: value, ...}`.
fn decode_record(
  node: ir.Node(m),
) -> Result(List(#(String, ir.Node(m))), Failure(m)) {
  case node {
    #(ir.Empty, _) -> Ok([])
    #(ir.Apply(func, rest), _) ->
      case func {
        #(ir.Apply(#(ir.Extend(label), _), value), _) -> {
          use rest_fields <- result_then(decode_record(rest))
          Ok(list_prepend_value(#(label, value), rest_fields))
        }
        _ -> Error(Failure(at: node.1, reason: "not a record literal"))
      }
    _ -> Error(Failure(at: node.1, reason: "not a record literal"))
  }
}

fn lookup(
  fields: List(#(String, ir.Node(m))),
  name: String,
) -> Option(ir.Node(m)) {
  case fields {
    [] -> None
    [#(field, value), ..rest] ->
      case field == name {
        True -> Some(value)
        False -> lookup(rest, name)
      }
  }
}

fn result_then(
  result: Result(a, Failure(m)),
  f: fn(a) -> Result(b, Failure(m)),
) -> Result(b, Failure(m)) {
  case result {
    Ok(value) -> f(value)
    Error(failure) -> Error(failure)
  }
}

fn list_prepend_value(a: a, list: List(a)) -> List(a) {
  [a, ..list]
}

fn list_append(a: List(a), b: List(a)) -> List(a) {
  case a {
    [] -> b
    [first, ..rest] -> list_prepend_value(first, list_append(rest, b))
  }
}
