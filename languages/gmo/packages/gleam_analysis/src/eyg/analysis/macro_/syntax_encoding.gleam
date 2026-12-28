//// Syntax-as-data encoding for transformer macros (Tier 1,
//// `notes/transformer-macros-plan.md` §2.2).
////
//// A transformer receives and returns a syntax value encoded
//// only from existing runtime value shapes — `Record`,
//// `LinkedList`, `Integer`, `String`, `Tagged`, `Binary`.
//// The guest-facing shape is `Tagged(constructor, payload)`:
//// multi-field nodes carry a named-field record payload,
//// single-field nodes carry the leaf directly, and leaves
//// carry the empty record (see `notes/syntax-type-design.md`).
//// This module is pure: it does not depend on the interpreter,
//// so it works over its own `Syntax` type, a structural
//// mirror of those value shapes. `gleam_cli` converts
//// between `Syntax` and interpreter `Value` when it evaluates
//// a transformer; the encoding itself lives here so it can be
//// unit-tested against every `ir.Expression` constructor.
////
//// Encoding is meta-free: `encode` drops node metadata and
//// `decode` stamps every node it builds with the invocation's
//// meta. Plain `{name: …}` binders are preserved verbatim —
//// the decoder performs no resolution; binding is decided
//// downstream by inference over the emitted tree. The Tier 2
//// spellings (`{bind}`, `{fresh}`, `mark`) are rejected, and
//// kind-specific rejections fire before generic exact-field
//// validation so a Tier 2 spelling is never reported as a
//// malformed record.

import eyg/ir/tree as ir
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result.{try}
import gleam/string
import multiformats/base32
import multiformats/cid/v1
import multiformats/hashes

/// The syntax-as-data value a transformer sees. Mirrors the
/// interpreter's value shapes, minus closures, partials and
/// continuations, which a transformer never produces.
pub type Syntax {
  Binary(value: BitArray)
  Integer(value: Int)
  String(value: String)
  LinkedList(elements: List(Syntax))
  Record(fields: Dict(String, Syntax))
  Tagged(label: String, value: Syntax)
}

/// A decode failure, naming the transformer whose returned
/// encoding was rejected.
pub type Failure(m) {
  Failure(at: m, reason: String)
}

fn fail(meta: m, transformer: String, reason: String) -> Result(a, Failure(m)) {
  Error(Failure(
    at: meta,
    reason: "transformer `" <> transformer <> "`: " <> reason,
  ))
}

fn kind_name(syntax: Syntax) -> String {
  case syntax {
    Binary(_) -> "binary"
    Integer(_) -> "integer"
    String(_) -> "string"
    LinkedList(_) -> "list"
    Record(_) -> "record"
    Tagged(_, _) -> "tagged value"
  }
}

fn record_syntax(fields: List(#(String, Syntax))) -> Syntax {
  Record(dict.from_list(fields))
}

fn tagged_payload(label: String, fields: List(#(String, Syntax))) -> Syntax {
  Tagged(label, record_syntax(fields))
}

fn tagged_leaf(label: String) -> Syntax {
  Tagged(label, record_syntax([]))
}

fn binder_syntax(label: String) -> Syntax {
  record_syntax([#("name", String(label))])
}

/// Encode an IR tree as syntax-as-data. Metadata is dropped;
/// binders are always written as plain `{name: …}`. Multi-field
/// nodes carry a named-field record payload, single-field nodes
/// carry the leaf directly, and leaves carry the empty record.
pub fn encode(node: ir.Node(a)) -> Syntax {
  let #(expression, _meta) = node
  case expression {
    ir.Variable(label) -> Tagged("Var", String(label))
    ir.Lambda(label, body) ->
      tagged_payload("Lambda", [
        #("binder", binder_syntax(label)),
        #("body", encode(body)),
      ])
    ir.Apply(func, argument) ->
      tagged_payload("Apply", [
        #("func", encode(func)),
        #("arg", encode(argument)),
      ])
    ir.Let(label, definition, body) ->
      tagged_payload("Let", [
        #("binder", binder_syntax(label)),
        #("value", encode(definition)),
        #("body", encode(body)),
      ])
    ir.Binary(value) -> Tagged("Binary", Binary(value))
    ir.Integer(value) -> Tagged("Int", Integer(value))
    ir.String(value) -> Tagged("Str", String(value))
    ir.Tail -> tagged_leaf("Tail")
    ir.Cons -> tagged_leaf("Cons")
    ir.Vacant -> tagged_leaf("Vacant")
    ir.Empty -> tagged_leaf("Empty")
    ir.Extend(label) -> Tagged("Extend", String(label))
    ir.Select(label) -> Tagged("Select", String(label))
    ir.Overwrite(label) -> Tagged("Overwrite", String(label))
    ir.Tag(label) -> Tagged("Tag", String(label))
    ir.Case(label) -> Tagged("Case", String(label))
    ir.NoCases -> tagged_leaf("NoCases")
    ir.Perform(label) -> Tagged("Perform", String(label))
    ir.Handle(label) -> Tagged("Handle", String(label))
    ir.Builtin(identifier) -> Tagged("Builtin", String(identifier))
    ir.Reference(reference) ->
      Tagged("Reference", String(ir.reference_to_string(reference)))
  }
}

/// Decode a syntax value back to an IR tree, stamping every
/// node with `meta` (the invocation's meta). Tier 2 spellings
/// (`{bind}` / `{fresh}` binders, `mark` references) are
/// rejected when `tier2` is `False`, before any generic field
/// validation, and accepted with scope-stack hygiene when it
/// is `True`.
pub fn decode(
  syntax: Syntax,
  meta: m,
  transformer: String,
  tier2: Bool,
) -> Result(ir.Node(m), Failure(m)) {
  case decode_with_stack(syntax, meta, transformer, tier2, [], [], 0) {
    Ok(#(node, _next)) -> Ok(node)
    Error(failure) -> Error(failure)
  }
}

/// A binder on the hygiene scope stack, innermost first.
/// `Bind`/`Fresh` entries carry the minting token (pre-order)
/// and the label the binder was written with; plain entries
/// are copied binders, untouched by hygiene.
type ScopeEntry {
  Plain(label: String)
  Bind(token: Int, label: String)
  Fresh(token: Int, label: String)
}

/// Decode with a hygiene scope stack and a rename map from
/// minting tokens to the deterministic `label_n` names Tier 2
/// emits, minting tokens pre-order. The stack, the map and the
/// counter are inert in Tier 1. Returns the tree and the next
/// token to mint.
fn decode_with_stack(
  syntax: Syntax,
  meta: m,
  transformer: String,
  tier2: Bool,
  stack: List(ScopeEntry),
  renames: List(#(Int, String)),
  next_token: Int,
) -> Result(#(ir.Node(m), Int), Failure(m)) {
  case syntax {
    Tagged(label, payload) ->
      decode_tagged(
        label,
        payload,
        meta,
        transformer,
        tier2,
        stack,
        renames,
        next_token,
      )
    other ->
      fail(
        meta,
        transformer,
        "encoding should be a tagged value, got " <> kind_name(other),
      )
  }
}

fn decode_tagged(
  label: String,
  payload: Syntax,
  meta: m,
  transformer: String,
  tier2: Bool,
  stack: List(ScopeEntry),
  renames: List(#(Int, String)),
  next_token: Int,
) -> Result(#(ir.Node(m), Int), Failure(m)) {
  let leaf = fn(node: ir.Node(m)) { #(node, next_token) }
  case label {
    "Var" ->
      decode_var(payload, meta, transformer, tier2, stack, renames, next_token)
    "Lambda" ->
      decode_lambda(
        payload,
        meta,
        transformer,
        tier2,
        stack,
        renames,
        next_token,
      )
    "Let" ->
      decode_let(payload, meta, transformer, tier2, stack, renames, next_token)
    "Apply" ->
      decode_apply(
        payload,
        meta,
        transformer,
        tier2,
        stack,
        renames,
        next_token,
      )
    "Int" -> decode_int(payload, meta, transformer) |> result.map(leaf)
    "Str" -> decode_str(payload, meta, transformer) |> result.map(leaf)
    "Binary" -> decode_binary(payload, meta, transformer) |> result.map(leaf)
    "Reference" ->
      decode_reference(payload, meta, transformer) |> result.map(leaf)
    "Cons" ->
      decode_leaf("Cons", payload, meta, transformer, fn() { ir.Cons })
      |> result.map(leaf)
    "Tail" ->
      decode_leaf("Tail", payload, meta, transformer, fn() { ir.Tail })
      |> result.map(leaf)
    "Vacant" ->
      decode_leaf("Vacant", payload, meta, transformer, fn() { ir.Vacant })
      |> result.map(leaf)
    "Empty" ->
      decode_leaf("Empty", payload, meta, transformer, fn() { ir.Empty })
      |> result.map(leaf)
    "NoCases" ->
      decode_leaf("NoCases", payload, meta, transformer, fn() { ir.NoCases })
      |> result.map(leaf)
    "Extend" ->
      decode_string_leaf("Extend", payload, meta, transformer, ir.Extend)
      |> result.map(leaf)
    "Select" ->
      decode_string_leaf("Select", payload, meta, transformer, ir.Select)
      |> result.map(leaf)
    "Overwrite" ->
      decode_string_leaf("Overwrite", payload, meta, transformer, ir.Overwrite)
      |> result.map(leaf)
    "Tag" ->
      decode_string_leaf("Tag", payload, meta, transformer, ir.Tag)
      |> result.map(leaf)
    "Case" ->
      decode_string_leaf("Case", payload, meta, transformer, ir.Case)
      |> result.map(leaf)
    "Builtin" ->
      decode_string_leaf("Builtin", payload, meta, transformer, ir.Builtin)
      |> result.map(leaf)
    "Perform" ->
      decode_string_leaf("Perform", payload, meta, transformer, ir.Perform)
      |> result.map(leaf)
    "Handle" ->
      decode_string_leaf("Handle", payload, meta, transformer, ir.Handle)
      |> result.map(leaf)
    _ -> fail(meta, transformer, "unknown syntax constructor `" <> label <> "`")
  }
}

/// The record payload of a multi-field node, or a failure
/// naming the constructor whose payload was not a record.
fn decode_record_payload(
  label: String,
  payload: Syntax,
  meta: m,
  transformer: String,
) -> Result(Dict(String, Syntax), Failure(m)) {
  case payload {
    Record(fields) -> Ok(fields)
    other ->
      fail(
        meta,
        transformer,
        "`" <> label <> "` payload should be a record, got " <> kind_name(other),
      )
  }
}

fn decode_leaf(
  label: String,
  payload: Syntax,
  meta: m,
  transformer: String,
  build: fn() -> ir.Expression(m),
) -> Result(ir.Node(m), Failure(m)) {
  use fields <- result.try(decode_record_payload(
    label,
    payload,
    meta,
    transformer,
  ))
  case require_exact(fields, [], meta, transformer, label) {
    Error(failure) -> Error(failure)
    Ok(Nil) -> Ok(#(build(), meta))
  }
}

/// A single-field node whose payload is a string leaf.
fn decode_string_leaf(
  label: String,
  payload: Syntax,
  meta: m,
  transformer: String,
  build: fn(String) -> ir.Expression(m),
) -> Result(ir.Node(m), Failure(m)) {
  case payload {
    String(value) -> Ok(#(build(value), meta))
    other ->
      fail(
        meta,
        transformer,
        "`" <> label <> "` payload should be a string, got " <> kind_name(other),
      )
  }
}

fn decode_var(
  payload: Syntax,
  meta: m,
  transformer: String,
  tier2: Bool,
  stack: List(ScopeEntry),
  renames: List(#(Int, String)),
  next_token: Int,
) -> Result(#(ir.Node(m), Int), Failure(m)) {
  // Kind-specific rejection first: a `mark` is a Tier 2
  // spelling, not a malformed `Var`.
  case payload {
    Record(fields) ->
      case dict.has_key(fields, "mark"), tier2 {
        True, False ->
          fail(
            meta,
            transformer,
            "a `mark` reference is a Tier 2 spelling and is rejected in Tier 1",
          )
        True, True ->
          decode_mark(fields, meta, transformer, stack, renames)
          |> result.map(fn(node) { #(node, next_token) })
        False, _ ->
          fail(
            meta,
            transformer,
            "`Var` payload should be a string, got record",
          )
      }
    _other ->
      decode_string_leaf("Var", payload, meta, transformer, ir.Variable)
      |> result.map(fn(node) { #(node, next_token) })
  }
}

/// Resolve a `mark` reference against the innermost active
/// introduced binder on the scope stack. A `mark` naming a
/// `fresh` binder fails as such; a `mark` whose name differs
/// from the innermost introduced binder's label is a
/// mismatched `mark`; only a `mark` with no active introduced
/// binder at all is dangling. Plain binders are never targets
/// of a `mark`.
fn decode_mark(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
  stack: List(ScopeEntry),
  renames: List(#(Int, String)),
) -> Result(ir.Node(m), Failure(m)) {
  case require_exact(fields, ["mark", "name"], meta, transformer, "Var") {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case
        as_string(fields, "mark", meta, transformer, "Var"),
        as_string(fields, "name", meta, transformer, "Var")
      {
        Ok(_mark), Ok(name) ->
          case innermost_introduced(stack) {
            None ->
              fail(
                meta,
                transformer,
                "`mark` `" <> name <> "` has no active binder to resolve",
              )
            Some(Bind(token, label)) ->
              case label == name {
                True ->
                  case list.find(renames, fn(pair) { pair.0 == token }) {
                    Ok(#(_, renamed)) -> Ok(#(ir.Variable(renamed), meta))
                    Error(Nil) ->
                      fail(
                        meta,
                        transformer,
                        "`mark` `" <> name <> "` lost its rename",
                      )
                  }
                False ->
                  fail(
                    meta,
                    transformer,
                    "`mark` `"
                      <> name
                      <> "` mismatches the active `bind` `"
                      <> label
                      <> "`",
                  )
              }
            Some(Fresh(_, label)) ->
              case label == name {
                True ->
                  fail(
                    meta,
                    transformer,
                    "`mark` `" <> name <> "` names a `fresh` binder",
                  )
                False ->
                  fail(
                    meta,
                    transformer,
                    "`mark` `"
                      <> name
                      <> "` mismatches the active `fresh` binder `"
                      <> label
                      <> "`",
                  )
              }
            Some(Plain(_)) ->
              fail(
                meta,
                transformer,
                "`mark` `" <> name <> "` has no active binder to resolve",
              )
          }
        _, _ -> fail(meta, transformer, "`Var` `mark` fields should be strings")
      }
  }
}

/// The innermost binder on the stack that was introduced by
/// this invocation (`bind` or `fresh`), skipping plain
/// binders.
fn innermost_introduced(stack: List(ScopeEntry)) -> Option(ScopeEntry) {
  case stack {
    [] -> None
    [entry, ..rest] ->
      case entry {
        Bind(..) | Fresh(..) -> Some(entry)
        Plain(_) -> innermost_introduced(rest)
      }
  }
}

fn decode_lambda(
  payload: Syntax,
  meta: m,
  transformer: String,
  tier2: Bool,
  stack: List(ScopeEntry),
  renames: List(#(Int, String)),
  next_token: Int,
) -> Result(#(ir.Node(m), Int), Failure(m)) {
  use fields <- result.try(decode_record_payload(
    "Lambda",
    payload,
    meta,
    transformer,
  ))
  case tier2 {
    True ->
      case decode_binder_tier2(fields, meta, transformer, renames, next_token) {
        Error(failure) -> Error(failure)
        Ok(#(label, entry, next_token)) ->
          case
            decode_child(
              fields,
              "body",
              meta,
              transformer,
              tier2,
              [entry, ..stack],
              renames,
              next_token,
              "Lambda",
            )
          {
            Error(failure) -> Error(failure)
            Ok(#(body, next)) -> Ok(#(#(ir.Lambda(label, body), meta), next))
          }
      }
    False ->
      case decode_binder(fields, meta, transformer) {
        Error(failure) -> Error(failure)
        Ok(label) ->
          case
            decode_child(
              fields,
              "body",
              meta,
              transformer,
              tier2,
              stack,
              renames,
              next_token,
              "Lambda",
            )
          {
            Error(failure) -> Error(failure)
            Ok(#(body, next)) -> Ok(#(#(ir.Lambda(label, body), meta), next))
          }
      }
  }
}

fn decode_let(
  payload: Syntax,
  meta: m,
  transformer: String,
  tier2: Bool,
  stack: List(ScopeEntry),
  renames: List(#(Int, String)),
  next_token: Int,
) -> Result(#(ir.Node(m), Int), Failure(m)) {
  use fields <- result.try(decode_record_payload(
    "Let",
    payload,
    meta,
    transformer,
  ))
  // The binder scopes over the body only, never over the
  // value: decode the value before pushing the entry.
  case tier2 {
    True ->
      case decode_binder_tier2(fields, meta, transformer, renames, next_token) {
        Error(failure) -> Error(failure)
        Ok(#(label, entry, next_token)) ->
          case
            decode_child(
              fields,
              "value",
              meta,
              transformer,
              tier2,
              stack,
              renames,
              next_token,
              "Let",
            )
          {
            Error(failure) -> Error(failure)
            Ok(#(value, next)) ->
              case
                decode_child(
                  fields,
                  "body",
                  meta,
                  transformer,
                  tier2,
                  [entry, ..stack],
                  renames,
                  next,
                  "Let",
                )
              {
                Error(failure) -> Error(failure)
                Ok(#(body, next)) ->
                  Ok(#(#(ir.Let(label, value, body), meta), next))
              }
          }
      }
    False ->
      case decode_binder(fields, meta, transformer) {
        Error(failure) -> Error(failure)
        Ok(label) ->
          case
            decode_child(
              fields,
              "value",
              meta,
              transformer,
              tier2,
              stack,
              renames,
              next_token,
              "Let",
            )
          {
            Error(failure) -> Error(failure)
            Ok(#(value, next)) ->
              case
                decode_child(
                  fields,
                  "body",
                  meta,
                  transformer,
                  tier2,
                  stack,
                  renames,
                  next,
                  "Let",
                )
              {
                Error(failure) -> Error(failure)
                Ok(#(body, next)) ->
                  Ok(#(#(ir.Let(label, value, body), meta), next))
              }
          }
      }
  }
}

fn decode_apply(
  payload: Syntax,
  meta: m,
  transformer: String,
  tier2: Bool,
  stack: List(ScopeEntry),
  renames: List(#(Int, String)),
  next_token: Int,
) -> Result(#(ir.Node(m), Int), Failure(m)) {
  use fields <- result.try(decode_record_payload(
    "Apply",
    payload,
    meta,
    transformer,
  ))
  case require_exact(fields, ["func", "arg"], meta, transformer, "Apply") {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case
        decode_child(
          fields,
          "func",
          meta,
          transformer,
          tier2,
          stack,
          renames,
          next_token,
          "Apply",
        )
      {
        Error(failure) -> Error(failure)
        Ok(#(func, next)) ->
          case
            decode_child(
              fields,
              "arg",
              meta,
              transformer,
              tier2,
              stack,
              renames,
              next,
              "Apply",
            )
          {
            Error(failure) -> Error(failure)
            Ok(#(argument, next)) ->
              Ok(#(#(ir.Apply(func, argument), meta), next))
          }
      }
  }
}

fn decode_int(
  payload: Syntax,
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case payload {
    Integer(value) -> Ok(#(ir.Integer(value), meta))
    other ->
      fail(
        meta,
        transformer,
        "`Int` payload should be an integer, got " <> kind_name(other),
      )
  }
}

fn decode_str(
  payload: Syntax,
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case payload {
    String(value) -> Ok(#(ir.String(value), meta))
    other ->
      fail(
        meta,
        transformer,
        "`Str` payload should be a string, got " <> kind_name(other),
      )
  }
}

fn decode_binary(
  payload: Syntax,
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case payload {
    Binary(value) -> Ok(#(ir.Binary(value), meta))
    other ->
      fail(
        meta,
        transformer,
        "`Binary` payload should be binary, got " <> kind_name(other),
      )
  }
}

fn decode_reference(
  payload: Syntax,
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case payload {
    String(text) ->
      case parse_reference(text) {
        Ok(reference) -> Ok(#(ir.Reference(reference), meta))
        Error(Nil) ->
          fail(
            meta,
            transformer,
            "reference `" <> text <> "` cannot be rebuilt",
          )
      }
    other ->
      fail(
        meta,
        transformer,
        "`Reference` payload should be a string, got " <> kind_name(other),
      )
  }
}

/// Decode the `binder` field of a `Lambda` / `Let` payload.
/// The Tier 2 spellings `{bind: …}` and `{fresh: …}` are
/// rejected here, before the outer exact-field check runs.
fn decode_binder(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(String, Failure(m)) {
  case dict.has_key(fields, "binder") {
    False -> fail(meta, transformer, "encoding is missing its `binder` field")
    True ->
      case dict.get(fields, "binder") {
        Error(Nil) ->
          fail(meta, transformer, "encoding is missing its `binder` field")
        Ok(Record(binder_fields)) ->
          case dict.has_key(binder_fields, "bind") {
            True ->
              fail(
                meta,
                transformer,
                "a `{bind: …}` binder is a Tier 2 spelling and is rejected in Tier 1",
              )
            False ->
              case dict.has_key(binder_fields, "fresh") {
                True ->
                  fail(
                    meta,
                    transformer,
                    "a `{fresh: …}` binder is a Tier 2 spelling and is rejected in Tier 1",
                  )
                False ->
                  case
                    require_exact(
                      binder_fields,
                      ["name"],
                      meta,
                      transformer,
                      "binder",
                    )
                  {
                    Error(failure) -> Error(failure)
                    Ok(Nil) ->
                      as_string(
                        binder_fields,
                        "name",
                        meta,
                        transformer,
                        "binder",
                      )
                  }
              }
          }
        Ok(other) ->
          fail(
            meta,
            transformer,
            "`binder` should be a record, got " <> kind_name(other),
          )
      }
  }
}

fn decode_child(
  fields: Dict(String, Syntax),
  field: String,
  meta: m,
  transformer: String,
  tier2: Bool,
  stack: List(ScopeEntry),
  renames: List(#(Int, String)),
  next_token: Int,
  context: String,
) -> Result(#(ir.Node(m), Int), Failure(m)) {
  case
    require_exact(
      fields,
      case context {
        "Lambda" -> ["binder", "body"]
        "Let" -> ["binder", "value", "body"]
        "Apply" -> ["func", "arg"]
        _ -> [field]
      },
      meta,
      transformer,
      context,
    )
  {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case dict.get(fields, field) {
        Error(Nil) ->
          fail(
            meta,
            transformer,
            "`" <> context <> "` encoding has no `" <> field <> "`",
          )
        Ok(child) ->
          decode_with_stack(
            child,
            meta,
            transformer,
            tier2,
            stack,
            renames,
            next_token,
          )
      }
  }
}

/// Decode a `binder` field under Tier 2: `{name}`, `{bind}`
/// or `{fresh}`, each a single-field record. Returns the
/// label to emit (renamed for introduced binders), the scope
/// entry to push, and the next token to mint.
fn decode_binder_tier2(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
  renames: List(#(Int, String)),
  token: Int,
) -> Result(#(String, ScopeEntry, Int), Failure(m)) {
  case dict.get(fields, "binder") {
    Error(Nil) ->
      fail(meta, transformer, "encoding is missing its `binder` field")
    Ok(Record(binder_fields)) ->
      case
        list.find(["name", "bind", "fresh"], fn(key) {
          dict.has_key(binder_fields, key)
        })
      {
        Error(Nil) ->
          fail(meta, transformer, "`binder` should be a single-field record")
        Ok(key) ->
          case
            require_exact(binder_fields, [key], meta, transformer, "binder")
          {
            Error(failure) -> Error(failure)
            Ok(Nil) ->
              case as_string(binder_fields, key, meta, transformer, "binder") {
                Error(failure) -> Error(failure)
                Ok(label) ->
                  case key {
                    "name" -> Ok(#(label, Plain(label), token))
                    "bind" ->
                      case list.find(renames, fn(pair) { pair.0 == token }) {
                        Ok(#(_, renamed)) ->
                          Ok(#(renamed, Bind(token, label), token + 1))
                        Error(Nil) ->
                          fail(
                            meta,
                            transformer,
                            "`bind` binder lost its rename",
                          )
                      }
                    _ ->
                      case list.find(renames, fn(pair) { pair.0 == token }) {
                        Ok(#(_, renamed)) ->
                          Ok(#(renamed, Fresh(token, label), token + 1))
                        Error(Nil) ->
                          fail(
                            meta,
                            transformer,
                            "`fresh` binder lost its rename",
                          )
                      }
                  }
              }
          }
      }
    Ok(other) ->
      fail(
        meta,
        transformer,
        "`binder` should be a record, got " <> kind_name(other),
      )
  }
}

/// The field set must be exactly `expected`: a missing or
/// extra field is a failure naming the transformer and the
/// offending encoding's tag.
fn require_exact(
  fields: Dict(String, Syntax),
  expected: List(String),
  meta: m,
  transformer: String,
  context: String,
) -> Result(Nil, Failure(m)) {
  case list.find(expected, fn(name) { !dict.has_key(fields, name) }) {
    Ok(missing) ->
      fail(
        meta,
        transformer,
        "`" <> context <> "` encoding is missing its `" <> missing <> "` field",
      )
    Error(Nil) ->
      case
        list.find(dict.keys(fields), fn(key) { !list.contains(expected, key) })
      {
        Ok(extra) ->
          fail(
            meta,
            transformer,
            "`"
              <> context
              <> "` encoding has an unexpected `"
              <> extra
              <> "` field",
          )
        Error(Nil) -> Ok(Nil)
      }
  }
}

fn as_string(
  fields: Dict(String, Syntax),
  field: String,
  meta: m,
  transformer: String,
  context: String,
) -> Result(String, Failure(m)) {
  case dict.get(fields, field) {
    Error(Nil) ->
      fail(
        meta,
        transformer,
        "`" <> context <> "` encoding has no `" <> field <> "`",
      )
    Ok(String(value)) -> Ok(value)
    Ok(other) ->
      fail(
        meta,
        transformer,
        "`"
          <> field
          <> "` field of `"
          <> context
          <> "` should be a string, got "
          <> kind_name(other),
      )
  }
}

/// Rebuild an `ir.Reference` from its `reference_to_string`
/// spelling. `#cid` is a Content reference, `@pkg` a Package,
/// `@pkg:version` a Version, `@pkg:version:cid` a Pinned
/// release, and any other text a Relative location. A
/// spelling that does not parse is an error, never a guess.
fn parse_reference(text: String) -> Result(ir.Reference, Nil) {
  case text {
    "#" <> rest ->
      case parse_cid(rest) {
        Ok(cid) -> Ok(ir.Content(cid))
        Error(Nil) -> Error(Nil)
      }
    "@" <> rest ->
      case string.split(rest, ":") {
        [package] -> Ok(ir.Package(package))
        [package, version] ->
          case int.parse(version) {
            Ok(version) -> Ok(ir.Version(package, version))
            Error(_) -> Error(Nil)
          }
        [package, version, module] ->
          case int.parse(version), parse_cid(module) {
            Ok(version), Ok(cid) ->
              Ok(ir.Pinned(ir.Release(package, version, cid)))
            _, _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    "" -> Error(Nil)
    _ -> Ok(ir.Relative(text))
  }
}

/// Rebuild a version 1 CID from its base32 string form.
///
/// This parses locally instead of delegating to
/// `multiformats/cid/v1.from_string`: that path decodes
/// the LEB128 fields through `gleb128`'s 64-bit fast path,
/// which is broken on the JavaScript target (the first
/// byte of the value is lost, so a version 1 CID is
/// rejected and content types are misread). The base32
/// step itself is correct on both targets, so only the
/// LEB128 and multihash decoding is done here, byte by
/// byte, over plain integers.
fn parse_cid(text: String) -> Result(v1.Cid, Nil) {
  case text {
    "b" <> rest -> parse_cid_bytes(rest)
    _ -> Error(Nil)
  }
}

fn parse_cid_bytes(text: String) -> Result(v1.Cid, Nil) {
  use bytes <- try(base32.try_decode(text))
  use #(version, rest) <- try(decode_leb128(bytes))
  use Nil <- try(case version == 1 {
    True -> Ok(Nil)
    False -> Error(Nil)
  })
  use #(content_type, rest) <- try(decode_leb128(rest))
  use #(code, rest) <- try(decode_leb128(rest))
  use algorithm <- try(hashes.from_code(code))
  use #(length, rest) <- try(decode_leb128(rest))
  case rest {
    <<digest:bytes-size(length), _rest:bytes>> ->
      Ok(v1.Cid(content_type:, content: hashes.Multihash(algorithm:, digest:)))
    _ -> Error(Nil)
  }
}

fn decode_leb128(buffer: BitArray) -> Result(#(Int, BitArray), Nil) {
  decode_leb128_loop(buffer, 0, 0)
}

fn decode_leb128_loop(
  buffer: BitArray,
  shift: Int,
  acc: Int,
) -> Result(#(Int, BitArray), Nil) {
  case buffer {
    <<byte, rest:bytes>> -> {
      let chunk = int.bitwise_and(byte, 127)
      let value = int.bitwise_or(acc, int.bitwise_shift_left(chunk, shift))
      case int.bitwise_shift_right(byte, 7) {
        0 -> Ok(#(value, rest))
        _ ->
          case shift >= 63 {
            True -> Error(Nil)
            False -> decode_leb128_loop(rest, shift + 7, value)
          }
      }
    }
    <<>> -> Error(Nil)
    _ -> Error(Nil)
  }
}

/// Decode a returned encoding and check the §2.2
/// binder-introduction rule: every `Let`/`Lambda` binder
/// label in the returned tree must occur as a binder label
/// in the invocation's argument encodings (head excluded).
/// This is a sound over-approximation — it catches every new
/// label and misses only a coincident label already a binder
/// somewhere in the arguments.
pub fn decode_checked(
  syntax: Syntax,
  arguments: List(Syntax),
  meta: m,
  transformer: String,
  tier2: Bool,
) -> Result(ir.Node(m), Failure(m)) {
  case tier2 {
    False ->
      case decode(syntax, meta, transformer, False) {
        Error(failure) -> Error(failure)
        Ok(decoded) ->
          check_introduction(decoded, arguments, [], meta, transformer)
      }
    True -> {
      // Pre-pass: mint tokens pre-order and choose each
      // introduced binder's rename, a pure function of the
      // returned tree and the argument encodings.
      let introductions = collect_introductions(syntax, 0)
      let used =
        list.flatten([
          collect_syntax_labels(syntax),
          ..list.map(arguments, collect_syntax_labels)
        ])
      let renames = assign_renames(introductions, used)
      case decode_with_stack(syntax, meta, transformer, True, [], renames, 0) {
        Error(failure) -> Error(failure)
        Ok(#(decoded, _next)) ->
          check_introduction(
            decoded,
            arguments,
            list.map(renames, fn(pair) { pair.1 }),
            meta,
            transformer,
          )
      }
    }
  }
}

/// The §2.2 binder-introduction check, with `introduced`
/// exempting Tier 2's hygienically renamed binders.
fn check_introduction(
  decoded: ir.Node(m),
  arguments: List(Syntax),
  introduced: List(String),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  let allowed = list.flatten(list.map(arguments, collect_syntax_binders))
  case
    list.find(tree_binders(decoded), fn(label) {
      !list.contains(allowed, label) && !list.contains(introduced, label)
    })
  {
    Ok(introduced_label) ->
      fail(
        meta,
        transformer,
        "returned binder `"
          <> introduced_label
          <> "` is introduced: it is not a binder in the invocation arguments",
      )
    Error(Nil) -> Ok(decoded)
  }
}

/// Every introduced binder in the returned encoding, pre-order:
/// binder first, then `value` then `body` for `let`, `body` for
/// `lambda` — the same order decode walks, so minting agrees.
fn collect_introductions(syntax: Syntax, token: Int) -> List(#(Int, String)) {
  case syntax {
    Tagged("Lambda", Record(fields)) ->
      case dict.get(fields, "binder"), dict.get(fields, "body") {
        Ok(Record(binder_fields)), Ok(body) ->
          case introduced_label(binder_fields) {
            Some(label) ->
              list.append(
                [#(token, label)],
                collect_introductions(body, token + 1),
              )
            None -> collect_introductions(body, token)
          }
        _, _ -> []
      }
    Tagged("Let", Record(fields)) ->
      case
        dict.get(fields, "binder"),
        dict.get(fields, "value"),
        dict.get(fields, "body")
      {
        Ok(Record(binder_fields)), Ok(value), Ok(body) ->
          case introduced_label(binder_fields) {
            Some(label) ->
              list.append(
                [#(token, label)],
                list.append(
                  collect_introductions(value, token + 1),
                  collect_introductions(
                    body,
                    token + 1 + count_introductions(value),
                  ),
                ),
              )
            None ->
              list.append(
                collect_introductions(value, token),
                collect_introductions(body, token + count_introductions(value)),
              )
          }
        _, _, _ -> []
      }
    Tagged("Apply", Record(fields)) ->
      case dict.get(fields, "func"), dict.get(fields, "arg") {
        Ok(func), Ok(arg) ->
          list.append(
            collect_introductions(func, token),
            collect_introductions(arg, token + count_introductions(func)),
          )
        _, _ -> []
      }
    Tagged(_, inner) -> collect_introductions(inner, token)
    Record(fields) ->
      list.flatten(
        list.map(dict.values(fields), fn(child) {
          collect_introductions(child, token)
        }),
      )
    LinkedList(elements) -> collect_introductions_list(elements, token)
    _ -> []
  }
}

fn count_introductions(syntax: Syntax) -> Int {
  list.length(collect_introductions(syntax, 0))
}

fn collect_introductions_list(
  elements: List(Syntax),
  token: Int,
) -> List(#(Int, String)) {
  case elements {
    [] -> []
    [first, ..rest] ->
      list.append(
        collect_introductions(first, token),
        collect_introductions_list(rest, token + count_introductions(first)),
      )
  }
}

/// The label of a `{bind: …}` / `{fresh: …}` binder record, or
/// `None` for a plain `{name: …}` binder.
fn introduced_label(binder_fields: Dict(String, Syntax)) -> Option(String) {
  case
    list.find(["bind", "fresh"], fn(key) { dict.has_key(binder_fields, key) })
  {
    Error(Nil) -> None
    Ok(key) ->
      case dict.get(binder_fields, key) {
        Ok(String(label)) -> Some(label)
        _ -> None
      }
  }
}

/// Every label the returned tree or an argument encoding mentions:
/// binder labels and reference names. Renames must avoid all of
/// them, so a renamed binder can capture nothing written.
fn collect_syntax_labels(syntax: Syntax) -> List(String) {
  case syntax {
    Tagged("Var", String(name)) -> [name]
    Tagged("Var", Record(fields)) ->
      list.filter_map(["name", "mark"], fn(key) {
        dict.get(fields, key)
        |> result.map(fn(value) {
          case value {
            String(s) -> s
            _ -> ""
          }
        })
      })
      |> list.filter(fn(s) { s != "" })
    Tagged("Lambda", Record(fields)) | Tagged("Let", Record(fields)) ->
      case dict.get(fields, "binder") {
        Ok(Record(binder_fields)) ->
          list.flatten([
            list.filter_map(["name", "bind", "fresh"], fn(key) {
              dict.get(binder_fields, key)
              |> result.map(fn(value) {
                case value {
                  String(s) -> s
                  _ -> ""
                }
              })
            })
              |> list.filter(fn(s) { s != "" }),
            ..list.map(dict.values(fields), collect_syntax_labels)
          ])
        _ ->
          list.map(dict.values(fields), collect_syntax_labels) |> list.flatten
      }
    Tagged(_, inner) -> collect_syntax_labels(inner)
    Record(fields) ->
      list.flatten(list.map(dict.values(fields), collect_syntax_labels))
    LinkedList(elements) ->
      list.flatten(list.map(elements, collect_syntax_labels))
    _ -> []
  }
}

/// Choose each introduced binder's rename: `label_n` for the
/// smallest `n >= 1` occurring nowhere in `used`, including
/// renames already chosen for earlier tokens.
fn assign_renames(
  introductions: List(#(Int, String)),
  used: List(String),
) -> List(#(Int, String)) {
  list.fold(introductions, #([], used), fn(acc, pair) {
    let #(chosen, forbidden) = acc
    let #(token, label) = pair
    let renamed = fresh_label(label, forbidden)
    #([#(token, renamed), ..chosen], list.append(forbidden, [renamed]))
  })
  |> fn(acc) { list.reverse(acc.0) }
}

fn fresh_label(label: String, forbidden: List(String)) -> String {
  fresh_label_from(label, forbidden, 1)
}

fn fresh_label_from(label: String, forbidden: List(String), n: Int) -> String {
  let candidate = label <> "_" <> int.to_string(n)
  case list.contains(forbidden, candidate) {
    True -> fresh_label_from(label, forbidden, n + 1)
    False -> candidate
  }
}

fn collect_syntax_binders(syntax: Syntax) -> List(String) {
  case syntax {
    Tagged(label, Record(fields)) ->
      case label, dict.get(fields, "binder") {
        "Lambda", Ok(Record(binder_fields))
        | "Let", Ok(Record(binder_fields))
        ->
          case dict.get(binder_fields, "name") {
            Ok(String(name)) ->
              list.append([name], collect_syntax_binders(Record(fields)))
            _ -> collect_syntax_binders(Record(fields))
          }
        _, _ -> collect_syntax_binders(Record(fields))
      }
    Tagged(_, value) -> collect_syntax_binders(value)
    Record(fields) ->
      list.flatten(list.map(dict.values(fields), collect_syntax_binders))
    LinkedList(elements) ->
      list.flatten(list.map(elements, collect_syntax_binders))
    _ -> []
  }
}

fn tree_binders(node: ir.Node(a)) -> List(String) {
  let #(expression, _meta) = node
  case expression {
    ir.Lambda(label, body) -> [label, ..tree_binders(body)]
    ir.Let(label, definition, body) -> [
      label,
      ..list.append(tree_binders(definition), tree_binders(body))
    ]
    ir.Apply(func, argument) ->
      list.append(tree_binders(func), tree_binders(argument))
    _ -> []
  }
}
