//// Transformer-macro expansion (Tier 1,
//// `notes/transformer-macros-plan.md` §2.3–§2.6, §3.1–§3.2).
////
//// `gleam_analysis` collects transformers, encodes and
//// decodes syntax, and validates returned trees; this
//// module orchestrates the evaluation `gleam_analysis`
//// cannot do: it checks transformer bodies before any
//// expansion (§2.6), builds the lazy evaluation context
//// from the transitive free-variable closure of the
//// collected transformers (§2.3), evaluates closures
//// through the interpreter's budgeted entry points with
//// an empty effect set (§3.1), decodes results under the
//// returned-tree reference policy (§3.2), and re-expands
//// results under one per-program fuel budget of 32 (§2.5).
////
//// Expansion is unconditional in the gmo binary: `with_macros`
//// always routes through this module, which collects
//// transformers via `expand.collect_transformers`.

import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/macro_/expand
import eyg/analysis/macro_/syntax_encoding
import eyg/analysis/type_/binding/debug
import eyg/analysis/type_/binding/error
import eyg/interpreter/expression as runtime
import eyg/interpreter/simple_debug
import eyg/interpreter/state
import eyg/interpreter/value as v
import eyg/ir/tree as ir
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result.{try}
import gleam/string
import loam/platform/computer
import touch_grass/interface

/// The interpreter step budget for one transformer
/// evaluation (context building and invocation alike).
/// Local transformers are trusted like the program that
/// runs them (§2.6); imported transformers ship only
/// under this budget (M4, §5).
pub const step_budget: Int = 10_000

/// An evaluated transformer closure, with the references
/// §3.2 allows it to return: references in its own
/// definition term and in the top-level lets it captures.
pub type Runtime(m) {
  Runtime(
    name: String,
    closure: state.Value(m),
    allowed_references: List(ir.Reference),
    arity: Int,
    at: m,
  )
}

type WalkState(m) {
  WalkState(
    fuel: Int,
    chain: List(String),
    // #(binder name, definition is a lambda)
    binders: List(#(String, Bool)),
    runtimes: Dict(String, Runtime(m)),
    context_building: Bool,
    later_transformers: List(String),
    // Tier-2 expansion: introduction minting pre-pass in decode_checked.
    tier2: Bool,
  )
}

type Binding(m) {
  Binding(
    name: String,
    // The let value as written, or the transformer lambda
    // for an imported transformer binding.
    definition: ir.Node(m),
    is_transformer: Bool,
    lambda: Option(ir.Node(m)),
  )
}

/// Expand a parsed tree with the transformers collected
/// from it and from CID-pinned imports (imported first,
/// in import order). On failure the command prints the
/// reasons and exits 1 without running anything.
pub fn expand_transformers(
  tree: ir.Node(m),
  // The home module's spine, in source order: helpers
  // preceding a transformer check and evaluate with it.
  imported: List(expand.MacroEntry(m)),
  tier2: Bool,
) -> Result(ir.Node(m), List(expand.Failure(m))) {
  case expand.collect_transformers(tree, True) {
    Error(failure) -> Error([failure])
    Ok(#(_locals, stripped)) -> {
      // An imported transformer arrives as a top-level
      // `let name = #cid` import let, which `collect_transformers`
      // leaves in place. Strip those bindings before the walk:
      // left in, the import let shadows the transformer runtime
      // and the invocation is treated as an ordinary call.
      let stripped =
        strip_imported_bindings(
          stripped,
          list.filter_map(imported, fn(entry) {
            case entry {
              expand.TransformerEntry(transformer) -> Ok(transformer.name)
              _ -> Error(Nil)
            }
          }),
        )
      let #(spine, _remainder) = collect_spine(tree)
      let bindings = list.append(imported_bindings(imported), spine)
      use Nil <- try(result.map_error(check_all(bindings), fn(f) { [f] }))
      use #(runtimes, fuel) <- try(
        result.map_error(build_context(bindings, tier2), fn(f) { [f] }),
      )
      expand_node(
        stripped,
        WalkState(
          fuel:,
          chain: [],
          binders: [],
          runtimes:,
          context_building: False,
          later_transformers: [],
          tier2:,
        ),
      )
      |> result_map_first
      |> result_to_list
    }
  }
}

/// Top-level `let` labels in source order.
pub fn top_level_names(tree: ir.Node(m)) -> List(String) {
  case tree {
    #(ir.Let(label, _, body), _) -> [label, ..top_level_names(body)]
    _ -> []
  }
}

/// Drop top-level lets no longer reachable from the tail
/// expression. `check` only: expansion strips transformer
/// lets, and the helpers used solely inside those bodies
/// become dead code in the expanded tree. Such helpers
/// commonly build nested `Apply` chains by recursion,
/// which inference rejects with `Recursive` even though
/// the program evaluates fine — the helper never runs
/// again, so dropping it before inference changes no
/// behaviour. Callers must only prune when expansion
/// actually stripped something (see `top_level_names`);
/// macro-free programs keep every binding, dead or not.
pub fn prune_unreachable_top_level(tree: ir.Node(m)) -> ir.Node(m) {
  let #(bindings, tail) = collect_spine(tree)
  prune_spine(tree, 0, needed_from_tail(bindings, tail))
}

/// Indices of the bindings in the transitive free-variable
/// closure of the tail expression, resolving each free
/// variable to the most recent preceding binding.
fn needed_from_tail(bindings: List(Binding(m)), tail: ir.Node(m)) -> List(Int) {
  let free = ir.free_variables(tail, [])
  list.fold(free, [], fn(acc, name) {
    case resolve_preceding(bindings, list.length(bindings), name) {
      Some(found) ->
        case list.contains(acc, found) {
          True -> acc
          False -> needed_transitively(bindings, found, [found, ..acc])
        }
      None -> acc
    }
  })
}

fn prune_spine(tree: ir.Node(m), index: Int, needed: List(Int)) -> ir.Node(m) {
  case tree {
    #(ir.Let(label, definition, body), meta) ->
      case list.contains(needed, index) {
        True -> #(
          ir.Let(label, definition, prune_spine(body, index + 1, needed)),
          meta,
        )
        False -> prune_spine(body, index + 1, needed)
      }
    _ -> tree
  }
}

/// Drop top-level `let name = Reference(..)` bindings whose
/// name is one of the imported transformers, leaving every
/// other binding — including ordinary module imports — in
/// place.
fn strip_imported_bindings(
  tree: ir.Node(m),
  imported_names: List(String),
) -> ir.Node(m) {
  case tree {
    #(ir.Let(label, definition, body), meta) ->
      case definition, list.contains(imported_names, label) {
        #(ir.Reference(_), _), True ->
          strip_imported_bindings(body, imported_names)
        _, _ -> #(
          ir.Let(
            label,
            definition,
            strip_imported_bindings(body, imported_names),
          ),
          meta,
        )
      }
    _ -> tree
  }
}

fn imported_bindings(imported: List(expand.MacroEntry(m))) -> List(Binding(m)) {
  list.map(imported, fn(entry) {
    case entry {
      expand.HelperEntry(name, definition) ->
        Binding(name:, definition:, is_transformer: False, lambda: None)
      expand.TransformerEntry(transformer) ->
        Binding(
          name: transformer.name,
          definition: transformer.body,
          is_transformer: True,
          lambda: Some(transformer.body),
        )
    }
  })
}

/// The top-level `let` spine of a tree, in source order,
/// plus the remainder after the last top-level `let`.
fn collect_spine(tree: ir.Node(m)) -> #(List(Binding(m)), ir.Node(m)) {
  case tree {
    #(ir.Let(label, definition, body), _meta) -> {
      let #(rest, remainder) = collect_spine(body)
      let binding = case decode_transformer_shape(definition) {
        Some(lambda) ->
          Binding(
            name: label,
            definition:,
            is_transformer: True,
            lambda: Some(lambda),
          )
        None ->
          Binding(name: label, definition:, is_transformer: False, lambda: None)
      }
      #([binding, ..rest], remainder)
    }
    _ -> #([], tree)
  }
}

/// The lambda a top-level `let` value carries when it is
/// a `{transformer: …, effects: []}` record, or `None`.
/// Collection has already validated the record shape; this
/// only re-reads it to mark the spine binding.
fn decode_transformer_shape(value: ir.Node(m)) -> Option(ir.Node(m)) {
  case list.find(record_fields(value), fn(pair) { pair.0 == "transformer" }) {
    Ok(#(_, lambda)) ->
      case lambda {
        #(ir.Lambda(_, _), _) -> Some(lambda)
        _ -> None
      }
    Error(Nil) -> None
  }
}

/// The fields of a record literal: an
/// `Apply(Apply(Extend(label), value), rest)` chain.
fn record_fields(node: ir.Node(m)) -> List(#(String, ir.Node(m))) {
  case node {
    #(ir.Apply(func, rest), _) ->
      case func {
        #(ir.Apply(#(ir.Extend(label), _), value), _) -> [
          #(label, value),
          ..record_fields(rest)
        ]
        _ -> []
      }
    _ -> []
  }
}

/// Check every transformer body in `bindings`, in source
/// order, against the top-level lets preceding it (§2.6).
fn check_all(bindings: List(Binding(m))) -> Result(Nil, expand.Failure(m)) {
  check_all_from(bindings, [])
}

fn check_all_from(
  remaining: List(Binding(m)),
  preceding: List(Binding(m)),
) -> Result(Nil, expand.Failure(m)) {
  case remaining {
    [] -> Ok(Nil)
    [first, ..rest] ->
      case first.is_transformer {
        False -> check_all_from(rest, list.append(preceding, [first]))
        True ->
          case check_transformer(first, preceding) {
            Error(failure) -> Error(failure)
            Ok(Nil) -> check_all_from(rest, list.append(preceding, [first]))
          }
      }
  }
}

fn check_transformer(
  transformer: Binding(m),
  preceding: List(Binding(m)),
) -> Result(Nil, expand.Failure(m)) {
  case transformer.lambda {
    None -> Ok(Nil)
    Some(body) -> {
      let spine =
        list.fold_right(preceding, body, fn(acc, binding) {
          #(ir.Let(binding.name, binding.definition, acc), acc.1)
        })
      let context =
        infer.pure() |> infer.with_effects(interface.types(computer.effects()))
      case infer.check(context, spine) {
        infer.Done(analysis) ->
          case first_lambda_error(analysis.tree) {
            Error(reason) ->
              Error(expand.Failure(
                at: transformer.definition.1,
                reason: "transformer `"
                  <> transformer.name
                  <> "` does not check: "
                  <> debug.render_reason(reason),
              ))
            Ok(Nil) -> Ok(Nil)
          }
        infer.Lookup(..) ->
          Error(expand.Failure(
            at: transformer.definition.1,
            reason: "transformer `"
              <> transformer.name
              <> "` could not be checked: it references an imported module",
          ))
      }
    }
  }
}

/// Scan only the transformer lambda at the end of the
/// preceding-lets spine: §2.6 checks transformer bodies,
/// not helper bodies in isolation — a preceding let whose
/// definition invokes a transformer is expanded before
/// evaluation (§2.3), so its raw definition must not
/// fail the body check.
fn first_lambda_error(
  node: ir.Node(#(Result(Nil, error.Reason), a, b, c)),
) -> Result(Nil, error.Reason) {
  let #(expression, _meta) = node
  case expression {
    ir.Lambda(_, _) -> first_check_error(node)
    ir.Let(_, _definition, body) -> first_lambda_error(body)
    _ -> Ok(Nil)
  }
}

fn first_check_error(
  node: ir.Node(#(Result(Nil, error.Reason), a, b, c)),
) -> Result(Nil, error.Reason) {
  case node.1 {
    #(Error(reason), _, _, _) -> Error(reason)
    #(Ok(Nil), _, _, _) -> check_children(node)
  }
}

fn check_children(
  node: ir.Node(#(Result(Nil, error.Reason), a, b, c)),
) -> Result(Nil, error.Reason) {
  let #(expression, _meta) = node
  case expression {
    ir.Lambda(_, body) -> first_check_error(body)
    ir.Apply(func, argument) ->
      case first_check_error(func) {
        Error(reason) -> Error(reason)
        Ok(Nil) -> first_check_error(argument)
      }
    ir.Let(_, definition, body) ->
      case first_check_error(definition) {
        Error(reason) -> Error(reason)
        Ok(Nil) -> first_check_error(body)
      }
    _ -> Ok(Nil)
  }
}

/// Evaluate exactly the transitive free-variable closure
/// of the collected transformers (§2.3), in source order.
/// Bindings the transformers never mention are never
/// evaluated. Returns the evaluated runtimes and the
/// fuel left for the main walk.
fn build_context(
  bindings: List(Binding(m)),
  tier2: Bool,
) -> Result(#(Dict(String, Runtime(m)), Int), expand.Failure(m)) {
  let needed = needed_bindings(bindings)
  build_context_from(
    bindings,
    0,
    needed,
    dict.new(),
    [],
    expand.fuel,
    [],
    tier2,
  )
}

fn build_context_from(
  bindings: List(Binding(m)),
  index: Int,
  needed: List(Int),
  runtimes: Dict(String, Runtime(m)),
  scope: List(#(String, state.Value(m))),
  fuel: Int,
  evaluated: List(#(Int, ir.Node(m))),
  tier2: Bool,
) -> Result(#(Dict(String, Runtime(m)), Int), expand.Failure(m)) {
  case bindings {
    [] -> Ok(#(runtimes, fuel))
    _ ->
      case index >= list.length(bindings) {
        True -> Ok(#(runtimes, fuel))
        False ->
          case list.contains(needed, index) {
            False ->
              build_context_from(
                bindings,
                index + 1,
                needed,
                runtimes,
                scope,
                fuel,
                evaluated,
                tier2,
              )
            True ->
              case
                evaluate_binding(
                  bindings,
                  index,
                  binding_at_from(bindings, index),
                  runtimes,
                  scope,
                  fuel,
                  evaluated,
                  tier2,
                )
              {
                Error(failure) -> Error(failure)
                Ok(#(runtimes, scope, fuel, evaluated)) ->
                  build_context_from(
                    bindings,
                    index + 1,
                    needed,
                    runtimes,
                    scope,
                    fuel,
                    evaluated,
                    tier2,
                  )
              }
          }
      }
  }
}

/// Evaluate one needed binding into the context: a
/// transformer lambda becomes a `Runtime`, an ordinary
/// let is expanded first (fuel-charged) and its expanded
/// definition evaluated. Expansion can introduce names
/// the raw definition did not mention (e.g. `add_int`
/// inserted by `add`), so preceding bindings the expanded
/// definition needs are evaluated on demand first.
fn evaluate_binding(
  bindings: List(Binding(m)),
  index: Int,
  binding: Binding(m),
  runtimes: Dict(String, Runtime(m)),
  scope: List(#(String, state.Value(m))),
  fuel: Int,
  evaluated: List(#(Int, ir.Node(m))),
  tier2: Bool,
) -> Result(
  #(
    Dict(String, Runtime(m)),
    List(#(String, state.Value(m))),
    Int,
    List(#(Int, ir.Node(m))),
  ),
  expand.Failure(m),
) {
  case binding.is_transformer, binding.lambda {
    True, Some(body) ->
      case runtime.execute_with_budget(body, scope, step_budget) {
        Error(#(reason, _meta, _env, _stack)) ->
          Error(expand.Failure(
            at: body.1,
            reason: "transformer `"
              <> binding.name
              <> "` could not be evaluated: "
              <> simple_debug.describe(reason),
          ))
        Ok(closure) -> {
          let allowed = allowed_references(bindings, index, evaluated, body)
          let runtime_ =
            Runtime(
              name: binding.name,
              closure:,
              allowed_references: allowed,
              arity: count_params(body),
              at: body.1,
            )
          Ok(#(
            dict.insert(runtimes, binding.name, runtime_),
            list.prepend(scope, #(binding.name, closure)),
            fuel,
            list.prepend(evaluated, #(index, body)),
          ))
        }
      }
    _, _ -> {
      let later = later_transformer_names(bindings, index + 1)
      case
        expand_node(
          binding.definition,
          WalkState(
            fuel:,
            chain: [],
            binders: [],
            runtimes:,
            context_building: True,
            later_transformers: later,
            tier2:,
          ),
        )
      {
        Error(failure) -> Error(failure)
        Ok(#(expanded, state)) -> {
          case
            ensure_preceding(
              bindings,
              index,
              expanded,
              runtimes,
              scope,
              state.fuel,
              evaluated,
              tier2,
            )
          {
            Error(failure) -> Error(failure)
            Ok(#(runtimes, scope, fuel, evaluated)) ->
              case runtime.execute_with_budget(expanded, scope, step_budget) {
                Error(#(reason, _meta, _env, _stack)) ->
                  Error(expand.Failure(
                    at: binding.definition.1,
                    reason: "top-level let `"
                      <> binding.name
                      <> "` needed by a transformer could not be evaluated: "
                      <> simple_debug.describe(reason),
                  ))
                Ok(value) ->
                  Ok(#(
                    runtimes,
                    list.prepend(scope, #(binding.name, value)),
                    fuel,
                    list.prepend(evaluated, #(index, expanded)),
                  ))
              }
          }
        }
      }
    }
  }
}

/// Evaluate, in source order, every preceding binding the
/// expanded definition mentions that is not in `scope` yet.
/// Indices strictly decrease, so the recursion terminates.
fn ensure_preceding(
  bindings: List(Binding(m)),
  index: Int,
  expanded: ir.Node(m),
  runtimes: Dict(String, Runtime(m)),
  scope: List(#(String, state.Value(m))),
  fuel: Int,
  evaluated: List(#(Int, ir.Node(m))),
  tier2: Bool,
) -> Result(
  #(
    Dict(String, Runtime(m)),
    List(#(String, state.Value(m))),
    Int,
    List(#(Int, ir.Node(m))),
  ),
  expand.Failure(m),
) {
  let missing =
    ir.free_variables(expanded, [])
    |> list.filter_map(fn(name) {
      case resolve_preceding(bindings, index, name) {
        Some(found) -> Ok(found)
        None -> Error(Nil)
      }
    })
    |> list.unique()
    |> list.filter(fn(found) {
      !list.any(evaluated, fn(pair) { pair.0 == found })
    })
    |> list.sort(int.compare)
  ensure_preceding_from(
    bindings,
    missing,
    runtimes,
    scope,
    fuel,
    evaluated,
    tier2,
  )
}

fn ensure_preceding_from(
  bindings: List(Binding(m)),
  missing: List(Int),
  runtimes: Dict(String, Runtime(m)),
  scope: List(#(String, state.Value(m))),
  fuel: Int,
  evaluated: List(#(Int, ir.Node(m))),
  tier2: Bool,
) -> Result(
  #(
    Dict(String, Runtime(m)),
    List(#(String, state.Value(m))),
    Int,
    List(#(Int, ir.Node(m))),
  ),
  expand.Failure(m),
) {
  case missing {
    [] -> Ok(#(runtimes, scope, fuel, evaluated))
    [first, ..rest] ->
      // Check the binding itself, not the name: a transformer
      // closure already bound under the same name (e.g. `add`)
      // must not stand in for the core binding the expanded
      // definition actually calls.
      case list.any(evaluated, fn(pair) { pair.0 == first }) {
        True ->
          ensure_preceding_from(
            bindings,
            rest,
            runtimes,
            scope,
            fuel,
            evaluated,
            tier2,
          )
        False ->
          case
            evaluate_binding(
              bindings,
              first,
              binding_at_from(bindings, first),
              runtimes,
              scope,
              fuel,
              evaluated,
              tier2,
            )
          {
            Error(failure) -> Error(failure)
            Ok(#(runtimes, scope, fuel, evaluated)) ->
              ensure_preceding_from(
                bindings,
                rest,
                runtimes,
                scope,
                fuel,
                evaluated,
                tier2,
              )
          }
      }
  }
}

/// The references §3.2 allows a transformer to return:
/// references in its own body and in the definitions of
/// the lets evaluated into its closure scope.
fn allowed_references(
  _bindings: List(Binding(m)),
  index: Int,
  evaluated: List(#(Int, ir.Node(m))),
  body: ir.Node(m),
) -> List(ir.Reference) {
  let captured =
    list.filter_map(evaluated, fn(pair) {
      case pair.0 < index {
        True -> Ok(pair.1)
        False -> Error(Nil)
      }
    })
  list.flatten(list.map([body, ..captured], collect_references))
}

fn later_transformer_names(
  bindings: List(Binding(m)),
  from: Int,
) -> List(String) {
  later_transformer_names_from(bindings, 0, from, [])
}

fn later_transformer_names_from(
  bindings: List(Binding(m)),
  index: Int,
  from: Int,
  acc: List(String),
) -> List(String) {
  case bindings {
    [] -> acc
    [first, ..rest] ->
      case index >= from && first.is_transformer {
        True ->
          later_transformer_names_from(rest, index + 1, from, [
            first.name,
            ..acc
          ])
        False -> later_transformer_names_from(rest, index + 1, from, acc)
      }
  }
}

/// Indices of the bindings in the transitive free-variable
/// closure of every transformer binding, resolving each
/// free variable to the most recent preceding binding.
fn needed_bindings(bindings: List(Binding(m))) -> List(Int) {
  needed_bindings_from(bindings, 0, bindings, [])
}

fn needed_bindings_from(
  remaining: List(Binding(m)),
  index: Int,
  all: List(Binding(m)),
  acc: List(Int),
) -> List(Int) {
  case remaining {
    [] -> acc
    [first, ..rest] -> {
      let acc = case first.is_transformer {
        True -> {
          // Transformers are roots: their closures must be
          // evaluated even when they mention no preceding let.
          let acc = case list.contains(acc, index) {
            True -> acc
            False -> [index, ..acc]
          }
          let free = ir.free_variables(first.definition, [])
          list.fold(free, acc, fn(acc, name) {
            case resolve_preceding(all, index, name) {
              Some(found) -> {
                let acc = case list.contains(acc, found) {
                  True -> acc
                  False -> [found, ..acc]
                }
                // Transitive closure: free variables of the
                // resolved binding resolve one step further.
                needed_transitively(all, found, acc)
              }
              None -> acc
            }
          })
        }
        False -> acc
      }
      needed_bindings_from(rest, index + 1, all, acc)
    }
  }
}

fn needed_transitively(
  bindings: List(Binding(m)),
  index: Int,
  acc: List(Int),
) -> List(Int) {
  let free =
    binding_at_from(bindings, index).definition |> ir.free_variables([])
  list.fold(free, acc, fn(acc, name) {
    case resolve_preceding(bindings, index, name) {
      Some(found) ->
        case list.contains(acc, found) {
          True -> acc
          False -> needed_transitively(bindings, found, [found, ..acc])
        }
      None -> acc
    }
  })
}

fn binding_at_from(bindings: List(Binding(m)), index: Int) -> Binding(m) {
  case bindings {
    [] -> panic as "binding index out of range"
    [first, ..rest] ->
      case index == 0 {
        True -> first
        False -> binding_at_from(rest, index - 1)
      }
  }
}

fn resolve_preceding(
  bindings: List(Binding(m)),
  index: Int,
  name: String,
) -> Option(Int) {
  resolve_preceding_from(bindings, index - 1, name)
}

fn resolve_preceding_from(
  bindings: List(Binding(m)),
  index: Int,
  name: String,
) -> Option(Int) {
  case index < 0 {
    True -> None
    False ->
      case binding_at_from(bindings, index).name == name {
        True -> Some(index)
        False -> resolve_preceding_from(bindings, index - 1, name)
      }
  }
}

fn collect_references(node: ir.Node(m)) -> List(ir.Reference) {
  let #(expression, _meta) = node
  case expression {
    ir.Reference(reference) -> [reference]
    ir.Lambda(_, body) -> collect_references(body)
    ir.Apply(func, argument) ->
      list.append(collect_references(func), collect_references(argument))
    ir.Let(_, definition, body) ->
      list.append(collect_references(definition), collect_references(body))
    _ -> []
  }
}

fn expand_node(
  node: ir.Node(m),
  state: WalkState(m),
) -> Result(#(ir.Node(m), WalkState(m)), expand.Failure(m)) {
  case node {
    #(ir.Lambda(label, body), meta) -> {
      let state =
        WalkState(..state, binders: [#(label, False), ..state.binders])
      use #(body, state) <- try(expand_node(body, state))
      Ok(#(#(ir.Lambda(label, body), meta), state))
    }
    #(ir.Let(label, definition, body), meta) -> {
      use #(definition, state) <- try(expand_node(definition, state))
      let state =
        WalkState(..state, binders: [
          #(label, is_lambda(definition)),
          ..state.binders
        ])
      use #(body, state) <- try(expand_node(body, state))
      Ok(#(#(ir.Let(label, definition, body), meta), state))
    }
    #(ir.Apply(_, _), meta) -> expand_apply(node, meta, state)
    #(ir.Variable(name), meta) ->
      case shadowed(state, name) {
        True -> Ok(#(node, state))
        False ->
          case name {
            "True" -> rewrite(state, #(ir.Variable("true"), meta), "True")
            "False" -> rewrite(state, #(ir.Variable("false"), meta), "False")
            _ -> Ok(#(node, state))
          }
      }
    _ -> Ok(#(node, state))
  }
}

/// The number of parameters a transformer lambda takes:
/// one per nested `Lambda` in its spine. An invocation with
/// a different arity is an ordinary call to the core the
/// transformer targets, not an invocation.
fn count_params(node: ir.Node(m)) -> Int {
  case node {
    #(ir.Lambda(_, body), _) -> 1 + count_params(body)
    _ -> 0
  }
}

fn is_lambda(node: ir.Node(m)) -> Bool {
  case node {
    #(ir.Lambda(_, _), _) -> True
    _ -> False
  }
}

fn shadowed(state: WalkState(m), name: String) -> Bool {
  case state.binders {
    [] -> False
    [#(binder, is_function), ..rest] ->
      case binder == name && !is_function {
        True -> True
        False -> shadowed(WalkState(..state, binders: rest), name)
      }
  }
}

fn expand_apply(
  node: ir.Node(m),
  meta: m,
  state: WalkState(m),
) -> Result(#(ir.Node(m), WalkState(m)), expand.Failure(m)) {
  let #(head, paired) = flatten_apply(node)
  let args = list.map(paired, fn(pair) { pair.0 })
  let arity = list.length(args)
  case head {
    #(ir.Variable(name), _head_meta) ->
      case dict.get(state.runtimes, name), shadowed(state, name) {
        Ok(runtime_), False ->
          case arity == runtime_.arity {
            True -> invoke_transformer(name, args, meta, state)
            // Right name, wrong arity: an ordinary call to
            // the core (e.g. `add(add_int, 1, 2)`), not an
            // invocation, so it is left for inference.
            False -> expand_children(paired, head, meta, state)
          }
        _, _ ->
          case
            state.context_building
            && !shadowed(state, name)
            && list.contains(state.later_transformers, name)
          {
            True ->
              Error(expand.Failure(
                at: meta,
                reason: "transformer `"
                  <> name
                  <> "` is defined below this invocation; move it above",
              ))
            False -> expand_children(paired, head, meta, state)
          }
      }
    _ -> expand_children(paired, head, meta, state)
  }
}

fn invoke_transformer(
  name: String,
  args: List(ir.Node(m)),
  meta: m,
  state: WalkState(m),
) -> Result(#(ir.Node(m), WalkState(m)), expand.Failure(m)) {
  let assert Ok(runtime_) = dict.get(state.runtimes, name)
  case state.fuel > 0 {
    False ->
      Error(expand.Failure(
        at: meta,
        reason: "macro expansion fuel exhausted ("
          <> int.to_string(expand.fuel)
          <> "): invocation chain "
          <> string.join(list.append(state.chain, [name]), " -> "),
      ))
    True -> {
      let state =
        WalkState(
          ..state,
          fuel: state.fuel - 1,
          chain: list.append(state.chain, [name]),
        )
      use #(expanded_args, state) <- try(expand_all(args, state))
      let encoded = list.map(expanded_args, syntax_encoding.encode)
      let values = list.map(encoded, syntax_to_value)
      let call_args =
        list.zip(values, list.map(expanded_args, fn(node) { node.1 }))
      case
        runtime.call_with_budget(runtime_.closure, call_args, step_budget, meta)
      {
        Error(#(reason, _meta, _env, _stack)) ->
          Error(expand.Failure(
            at: meta,
            reason: "transformer `"
              <> name
              <> "` failed: "
              <> simple_debug.describe(reason),
          ))
        Ok(result) ->
          handle_result(result, encoded, expanded_args, meta, state, runtime_)
      }
    }
  }
}

fn handle_result(
  result: state.Value(m),
  encoded: List(syntax_encoding.Syntax),
  expanded_args: List(ir.Node(m)),
  meta: m,
  state: WalkState(m),
  runtime_: Runtime(m),
) -> Result(#(ir.Node(m), WalkState(m)), expand.Failure(m)) {
  case result {
    v.Tagged("Ok", inner) ->
      case value_to_syntax(inner) {
        Error(Nil) ->
          Error(expand.Failure(
            at: meta,
            reason: "transformer `"
              <> runtime_.name
              <> "` returned a value that is not syntax data",
          ))
        Ok(syntax) ->
          case
            syntax_encoding.decode_checked(
              syntax,
              encoded,
              meta,
              runtime_.name,
              state.tier2,
            )
          {
            Error(failure) ->
              Error(expand.Failure(at: failure.at, reason: failure.reason))
            Ok(decoded) ->
              case check_returned_references(decoded, expanded_args, runtime_) {
                Error(failure) -> Error(failure)
                Ok(Nil) -> expand_node(decoded, state)
              }
          }
      }
    v.Tagged("Error", v.String(message)) ->
      Error(expand.Failure(
        at: meta,
        reason: "transformer `" <> runtime_.name <> "`: " <> message,
      ))
    _ ->
      Error(expand.Failure(
        at: meta,
        reason: "transformer `"
          <> runtime_.name
          <> "` should return {Ok: <syntax>} or {Error: \"...\"}",
      ))
  }
}

fn check_returned_references(
  decoded: ir.Node(m),
  expanded_args: List(ir.Node(m)),
  runtime_: Runtime(m),
) -> Result(Nil, expand.Failure(m)) {
  let allowed =
    list.append(
      list.flatten(list.map(expanded_args, collect_references)),
      runtime_.allowed_references,
    )
  case
    list.find(collect_references(decoded), fn(reference) {
      !list.contains(allowed, reference)
    })
  {
    Ok(reference) ->
      Error(expand.Failure(
        at: runtime_.at,
        reason: "transformer `"
          <> runtime_.name
          <> "` returned reference `"
          <> ir.reference_to_string(reference)
          <> "`, which is not in the invocation arguments or its own definition",
      ))
    Error(Nil) -> Ok(Nil)
  }
}

fn expand_children(
  paired: List(#(ir.Node(m), m)),
  head: ir.Node(m),
  meta: m,
  state: WalkState(m),
) -> Result(#(ir.Node(m), WalkState(m)), expand.Failure(m)) {
  use #(head, state) <- try(expand_node(head, state))
  use #(state, expanded) <- try(
    list.try_fold(paired, #(state, []), fn(acc, pair) {
      let #(state, done) = acc
      case expand_node(pair.0, state) {
        Error(failure) -> Error(failure)
        Ok(#(node, state)) -> Ok(#(state, [#(node, pair.1), ..done]))
      }
    })
    |> result.map(fn(pair) { #(pair.0, list.reverse(pair.1)) }),
  )
  Ok(#(fold_apply(head, expanded), state))
  |> result_with_meta(meta)
}

fn result_with_meta(
  result: Result(#(ir.Node(m), WalkState(m)), expand.Failure(m)),
  meta: m,
) -> Result(#(ir.Node(m), WalkState(m)), expand.Failure(m)) {
  case result {
    Ok(#(#(expr, _), state)) -> Ok(#(#(expr, meta), state))
    Error(failure) -> Error(failure)
  }
}

fn expand_all(
  args: List(ir.Node(m)),
  state: WalkState(m),
) -> Result(#(List(ir.Node(m)), WalkState(m)), expand.Failure(m)) {
  case args {
    [] -> Ok(#([], state))
    [first, ..rest] -> {
      use #(first, state) <- try(expand_node(first, state))
      use #(rest, state) <- try(expand_all(rest, state))
      Ok(#([first, ..rest], state))
    }
  }
}

/// Flatten an application chain to its head and its arguments,
/// each argument paired with the meta of the `Apply` node that
/// consumed it, so `fold_apply` can rebuild the chain without
/// losing a node's span: the outer Apply of `!int_add(x, 1)`
/// must keep its own meta, not the `!int_add` variable's.
fn flatten_apply(node: ir.Node(m)) -> #(ir.Node(m), List(#(ir.Node(m), m))) {
  case node {
    #(ir.Apply(func, argument), meta) -> {
      let #(head, args) = flatten_apply(func)
      #(head, list.append(args, [#(argument, meta)]))
    }
    _ -> #(node, [])
  }
}

fn fold_apply(head: ir.Node(m), args: List(#(ir.Node(m), m))) -> ir.Node(m) {
  case args {
    [] -> head
    [#(first, meta), ..rest] -> fold_apply(#(ir.Apply(head, first), meta), rest)
  }
}

fn rewrite(
  state: WalkState(m),
  node: ir.Node(m),
  name: String,
) -> Result(#(ir.Node(m), WalkState(m)), expand.Failure(m)) {
  case state.fuel > 0 {
    False ->
      Error(expand.Failure(
        at: node.1,
        reason: "macro expansion fuel exhausted ("
          <> int.to_string(expand.fuel)
          <> "): macro "
          <> name
          <> " exceeded the expansion bound",
      ))
    True -> Ok(#(node, WalkState(..state, fuel: state.fuel - 1)))
  }
}

fn syntax_to_value(syntax: syntax_encoding.Syntax) -> state.Value(m) {
  case syntax {
    syntax_encoding.Binary(value) -> v.Binary(value)
    syntax_encoding.Integer(value) -> v.Integer(value)
    syntax_encoding.String(value) -> v.String(value)
    syntax_encoding.LinkedList(elements) ->
      v.LinkedList(list.map(elements, syntax_to_value))
    syntax_encoding.Record(fields) ->
      v.Record(dict.map_values(fields, fn(_, value) { syntax_to_value(value) }))
    syntax_encoding.Tagged(label, value) ->
      v.Tagged(label, syntax_to_value(value))
  }
}

fn value_to_syntax(
  value: state.Value(m),
) -> Result(syntax_encoding.Syntax, Nil) {
  case value {
    v.Binary(value) -> Ok(syntax_encoding.Binary(value))
    v.Integer(value) -> Ok(syntax_encoding.Integer(value))
    v.String(value) -> Ok(syntax_encoding.String(value))
    v.LinkedList(elements) ->
      list.try_map(elements, value_to_syntax)
      |> result.map(syntax_encoding.LinkedList)
    v.Record(fields) ->
      dict.to_list(fields)
      |> list.try_map(fn(pair) {
        value_to_syntax(pair.1)
        |> result.map(fn(converted) { #(pair.0, converted) })
      })
      |> result.map(fn(pairs) { syntax_encoding.Record(dict.from_list(pairs)) })
    v.Tagged(label, value) ->
      value_to_syntax(value)
      |> result.map(fn(inner) { syntax_encoding.Tagged(label, inner) })
    _ -> Error(Nil)
  }
}

fn result_map_first(
  result: Result(#(ir.Node(m), WalkState(m)), expand.Failure(m)),
) -> Result(ir.Node(m), expand.Failure(m)) {
  case result {
    Ok(#(tree, _)) -> Ok(tree)
    Error(failure) -> Error(failure)
  }
}

fn result_to_list(
  result: Result(ir.Node(m), expand.Failure(m)),
) -> Result(ir.Node(m), List(expand.Failure(m))) {
  case result {
    Ok(tree) -> Ok(tree)
    Error(failure) -> Error([failure])
  }
}
